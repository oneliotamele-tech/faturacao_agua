-- ============================================================================
-- Notificações push (Firebase Cloud Messaging) e notificações na aplicação
--
-- Peças:
--  * `dispositivos_tokens` — tokens FCM de cada dispositivo, um registo por
--    conta/dispositivo. O cliente só vê/insere/apaga os seus; o envio é feito
--    pelo Cloudflare Worker com a chave `service_role`.
--  * `notificacoes` — caixa de entrada do sino (uma linha por destinatário).
--    O cliente só lê e marca como lida as suas; ninguém insere diretamente
--    (só funções internas / service_role).
--  * `preferencias_notificacao` — interruptor geral, categorias e tipos
--    silenciados temporariamente. Sem linha = tudo ativo.
--  * Funções `criar_notificacao` / `notificar_admins_empresa` e triggers nos
--    eventos principais (fatura emitida/aprovada/rejeitada/paga, comprovativo
--    enviado, fatura anexada, pedido de alteração/adesão/eliminação).
--  * `push_estado` em cada notificação: o Worker procura as `pendente`,
--    envia por FCM e marca `enviado` / `ignorado` / `erro`.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

-- 1. Dispositivos (tokens FCM) ------------------------------------------------
create table if not exists public.dispositivos_tokens (
  id uuid primary key default extensions.uuid_generate_v4(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  token text not null,
  plataforma text not null default 'android',
  created_at timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  constraint dispositivos_tokens_profile_token_key unique (profile_id, token),
  constraint dispositivos_tokens_token_key unique (token),
  constraint dispositivos_tokens_plataforma_check
    check (plataforma in ('android', 'ios', 'web', 'macos'))
);

comment on table public.dispositivos_tokens is
  'Tokens FCM dos dispositivos de cada conta. Um token pertence a uma só conta.';

create index if not exists dispositivos_tokens_profile_idx
  on public.dispositivos_tokens (profile_id);

alter table public.dispositivos_tokens enable row level security;

drop policy if exists utilizador_ve_seus_tokens on public.dispositivos_tokens;
create policy utilizador_ve_seus_tokens
  on public.dispositivos_tokens for select to authenticated
  using (profile_id = auth.uid());

drop policy if exists utilizador_insere_seus_tokens on public.dispositivos_tokens;
create policy utilizador_insere_seus_tokens
  on public.dispositivos_tokens for insert to authenticated
  with check (profile_id = auth.uid());

drop policy if exists utilizador_actualiza_seus_tokens on public.dispositivos_tokens;
create policy utilizador_actualiza_seus_tokens
  on public.dispositivos_tokens for update to authenticated
  using (profile_id = auth.uid())
  with check (profile_id = auth.uid());

drop policy if exists utilizador_apaga_seus_tokens on public.dispositivos_tokens;
create policy utilizador_apaga_seus_tokens
  on public.dispositivos_tokens for delete to authenticated
  using (profile_id = auth.uid());

revoke all on table public.dispositivos_tokens from anon, authenticated;
grant select, insert, update, delete on table public.dispositivos_tokens
  to authenticated;
grant all on table public.dispositivos_tokens to service_role;

-- 2. Preferências de notificação ---------------------------------------------
create table if not exists public.preferencias_notificacao (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  receber_todas boolean not null default true,
  categorias jsonb not null default '{}'::jsonb,
  silenciadas jsonb not null default '{}'::jsonb,
  atualizado_em timestamptz not null default now(),
  constraint preferencias_notificacao_categorias_check
    check (jsonb_typeof(categorias) = 'object'),
  constraint preferencias_notificacao_silenciadas_check
    check (jsonb_typeof(silenciadas) = 'object')
);

comment on table public.preferencias_notificacao is
  'Preferências de notificação por conta. Sem linha, a conta recebe tudo.';
comment on column public.preferencias_notificacao.receber_todas is
  'Interruptor geral: com false não é criada nenhuma notificação para a conta.';
comment on column public.preferencias_notificacao.categorias is
  'Mapa categoria -> booleano (ex.: {"faturas": false}). Categoria em falta = ativa.';
comment on column public.preferencias_notificacao.silenciadas is
  'Mapa tipo -> data/hora limite (ISO 8601). Enquanto now() < limite o tipo é ignorado.';

alter table public.preferencias_notificacao enable row level security;

drop policy if exists utilizador_ve_suas_preferencias on public.preferencias_notificacao;
create policy utilizador_ve_suas_preferencias
  on public.preferencias_notificacao for select to authenticated
  using (profile_id = auth.uid());

drop policy if exists utilizador_insere_suas_preferencias on public.preferencias_notificacao;
create policy utilizador_insere_suas_preferencias
  on public.preferencias_notificacao for insert to authenticated
  with check (profile_id = auth.uid());

drop policy if exists utilizador_actualiza_suas_preferencias on public.preferencias_notificacao;
create policy utilizador_actualiza_suas_preferencias
  on public.preferencias_notificacao for update to authenticated
  using (profile_id = auth.uid())
  with check (profile_id = auth.uid());

drop policy if exists utilizador_apaga_suas_preferencias on public.preferencias_notificacao;
create policy utilizador_apaga_suas_preferencias
  on public.preferencias_notificacao for delete to authenticated
  using (profile_id = auth.uid());

revoke all on table public.preferencias_notificacao from anon, authenticated;
grant select, insert, update, delete on table public.preferencias_notificacao
  to authenticated;
grant all on table public.preferencias_notificacao to service_role;

-- Todas as contas existentes começam com as preferências por omissão.
insert into public.preferencias_notificacao (profile_id)
select p.id from public.profiles p
on conflict (profile_id) do nothing;

-- Contas novas ganham a linha automaticamente (o update passa a ser direto).
create or replace function public.criar_preferencias_notificacao_padrao()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.preferencias_notificacao (profile_id)
  values (new.id)
  on conflict (profile_id) do nothing;
  return new;
end;
$$;

revoke all on function public.criar_preferencias_notificacao_padrao()
  from public, anon, authenticated;

drop trigger if exists trg_criar_preferencias_notificacao on public.profiles;
create trigger trg_criar_preferencias_notificacao
  after insert on public.profiles
  for each row execute function public.criar_preferencias_notificacao_padrao();

-- 3. Caixa de notificações (sino) ---------------------------------------------
create table if not exists public.notificacoes (
  id uuid primary key default extensions.uuid_generate_v4(),
  empresa_id uuid references public.empresas(id) on delete cascade,
  destinatario_id uuid not null references public.profiles(id) on delete cascade,
  tipo text not null default 'geral',
  titulo text not null,
  mensagem text not null,
  fatura_id uuid references public.faturas(id) on delete set null,
  acao_url text,
  lida boolean not null default false,
  lida_em timestamptz,
  push_estado text not null default 'pendente',
  push_enviado_em timestamptz,
  push_erro text,
  dedupe_key text,
  created_at timestamptz not null default now(),
  constraint notificacoes_push_estado_check
    check (push_estado in ('pendente', 'enviado', 'ignorado', 'erro'))
);

comment on table public.notificacoes is
  'Notificações na aplicação (sino). Só o destinatário as lê e marca como lidas.';
comment on column public.notificacoes.push_estado is
  'Estado do envio push: pendente, enviado, ignorado (sem dispositivo/preferência) ou erro.';
comment on column public.notificacoes.dedupe_key is
  'Chave opcional para não repetir o mesmo aviso (ex.: lembrete semanal de uma fatura).';

create index if not exists notificacoes_destinatario_idx
  on public.notificacoes (destinatario_id, created_at desc);

create index if not exists notificacoes_nao_lidas_idx
  on public.notificacoes (destinatario_id)
  where lida = false;

create index if not exists notificacoes_push_pendente_idx
  on public.notificacoes (created_at)
  where push_estado = 'pendente';

create unique index if not exists notificacoes_dedupe_idx
  on public.notificacoes (destinatario_id, dedupe_key)
  where dedupe_key is not null;

alter table public.notificacoes enable row level security;

drop policy if exists utilizador_ve_suas_notificacoes on public.notificacoes;
create policy utilizador_ve_suas_notificacoes
  on public.notificacoes for select to authenticated
  using (destinatario_id = auth.uid());

drop policy if exists utilizador_marca_suas_notificacoes on public.notificacoes;
create policy utilizador_marca_suas_notificacoes
  on public.notificacoes for update to authenticated
  using (destinatario_id = auth.uid())
  with check (destinatario_id = auth.uid());

drop policy if exists utilizador_apaga_suas_notificacoes on public.notificacoes;
create policy utilizador_apaga_suas_notificacoes
  on public.notificacoes for delete to authenticated
  using (destinatario_id = auth.uid());

-- Não há política de insert: as notificações nascem só das funções internas
-- (security definer) ou do Worker com a chave service_role.
revoke all on table public.notificacoes from anon, authenticated;
grant select on table public.notificacoes to authenticated;
grant update (lida, lida_em) on table public.notificacoes to authenticated;
grant delete on table public.notificacoes to authenticated;
grant all on table public.notificacoes to service_role;

-- 4. Funções auxiliares -------------------------------------------------------
-- Categoria de cada tipo de notificação (usada nas preferências). O Worker
-- repete este mapa em JavaScript; manter os dois em sintonia.
create or replace function public.categoria_notificacao(p_tipo text)
returns text
language sql
immutable
set search_path = public, pg_temp
as $$
  select case lower(btrim(coalesce(p_tipo, '')))
    when 'fatura_emitida' then 'faturas'
    when 'fatura_aprovada' then 'faturas'
    when 'fatura_rejeitada' then 'faturas'
    when 'fatura_anexada_aprovada' then 'faturas'
    when 'fatura_anexada_rejeitada' then 'faturas'
    when 'fatura_pendente_aprovacao' then 'pedidos'
    when 'fatura_anexada_pendente' then 'pedidos'
    when 'pagamento_recebido' then 'pagamentos'
    when 'pagamento_confirmado' then 'pagamentos'
    when 'pagamento_rejeitado' then 'pagamentos'
    when 'lembrete_pagamento' then 'pagamentos'
    when 'pedido_alteracao' then 'pedidos'
    when 'pedido_aprovado' then 'pedidos'
    when 'pedido_rejeitado' then 'pedidos'
    when 'pedido_adesao' then 'pedidos'
    when 'pedido_eliminacao' then 'pedidos'
    when 'eliminacao_aprovada' then 'pedidos'
    when 'eliminacao_rejeitada' then 'pedidos'
    when 'conta_pausada' then 'conta'
    when 'conta_reativada' then 'conta'
    when 'senha_autorizada' then 'conta'
    else 'geral'
  end;
$$;

comment on function public.categoria_notificacao(text) is
  'Categoria de preferência associada a um tipo de notificação.';

revoke all on function public.categoria_notificacao(text) from public, anon;
grant execute on function public.categoria_notificacao(text)
  to authenticated, service_role;

-- Cria uma notificação para uma conta, respeitando as preferências. Devolve
-- null quando não foi criada (preferência desligada, tipo silenciado ou aviso
-- repetido pela chave de deduplicação).
create or replace function public.criar_notificacao(
  p_destinatario_id uuid,
  p_tipo text,
  p_titulo text,
  p_mensagem text,
  p_fatura_id uuid default null,
  p_acao_url text default null,
  p_empresa_id uuid default null,
  p_dedupe_key text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_tipo text := lower(btrim(coalesce(p_tipo, 'geral')));
  v_titulo text := btrim(coalesce(p_titulo, ''));
  v_mensagem text := btrim(coalesce(p_mensagem, ''));
  v_dedupe text := nullif(btrim(coalesce(p_dedupe_key, '')), '');
  v_categoria text := public.categoria_notificacao(p_tipo);
  v_pref public.preferencias_notificacao%rowtype;
  v_silencio text;
  v_empresa_id uuid := p_empresa_id;
  v_id uuid;
begin
  if p_destinatario_id is null or v_titulo = '' or v_mensagem = '' then
    return null;
  end if;

  if not exists (select 1 from public.profiles p where p.id = p_destinatario_id) then
    return null;
  end if;

  select * into v_pref
  from public.preferencias_notificacao
  where profile_id = p_destinatario_id;

  if found then
    if not v_pref.receber_todas then
      return null;
    end if;

    if lower(coalesce(v_pref.categorias ->> v_categoria, 'true')) = 'false' then
      return null;
    end if;

    v_silencio := v_pref.silenciadas ->> v_tipo;
    if v_silencio is not null and btrim(v_silencio) <> '' then
      begin
        if btrim(v_silencio)::timestamptz > now() then
          return null;
        end if;
      exception when others then
        -- Valor inválido em `silenciadas`: ignora o silêncio.
        null;
      end;
    end if;
  end if;

  if v_empresa_id is null then
    select p.empresa_id into v_empresa_id
    from public.profiles p
    where p.id = p_destinatario_id;
  end if;

  insert into public.notificacoes (
    empresa_id, destinatario_id, tipo, titulo, mensagem, fatura_id,
    acao_url, dedupe_key
  ) values (
    v_empresa_id, p_destinatario_id, v_tipo, v_titulo, v_mensagem, p_fatura_id,
    nullif(btrim(coalesce(p_acao_url, '')), ''), v_dedupe
  )
  on conflict (destinatario_id, dedupe_key) where dedupe_key is not null
  do nothing
  returning id into v_id;

  return v_id;
end;
$$;

comment on function public.criar_notificacao(uuid, text, text, text, uuid, text, uuid, text) is
  'Cria uma notificação para uma conta respeitando as preferências e a deduplicação.';

revoke all on function public.criar_notificacao(uuid, text, text, text, uuid, text, uuid, text)
  from public, anon, authenticated;
grant execute on function public.criar_notificacao(uuid, text, text, text, uuid, text, uuid, text)
  to service_role;

-- Notifica todos os administradores ativos de uma empresa (usado pelos triggers).
create or replace function public.notificar_admins_empresa(
  p_empresa_id uuid,
  p_tipo text,
  p_titulo text,
  p_mensagem text,
  p_fatura_id uuid default null,
  p_acao_url text default null,
  p_excluir_profile_id uuid default null
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_admin record;
  v_total integer := 0;
begin
  if p_empresa_id is null then
    return 0;
  end if;

  for v_admin in
    select p.id
    from public.profiles p
    where p.empresa_id = p_empresa_id
      and p.role = 'admin'
      and coalesce(p.pausado, false) = false
      and (p_excluir_profile_id is null or p.id <> p_excluir_profile_id)
  loop
    if public.criar_notificacao(
      v_admin.id, p_tipo, p_titulo, p_mensagem, p_fatura_id, p_acao_url,
      p_empresa_id, null
    ) is not null then
      v_total := v_total + 1;
    end if;
  end loop;

  return v_total;
end;
$$;

revoke all on function public.notificar_admins_empresa(uuid, text, text, text, uuid, text, uuid)
  from public, anon, authenticated;
grant execute on function public.notificar_admins_empresa(uuid, text, text, text, uuid, text, uuid)
  to service_role;

-- 5. Eventos que geram notificações -------------------------------------------

-- 5.1 Nova fatura (emitida para o cliente ou pendente de aprovação do admin).
create or replace function public.notificar_nova_fatura()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cliente record;
  v_valor text := replace(to_char(new.valor, 'FM999999990.00'), '.', ',');
begin
  select c.profile_id, c.empresa_id,
         coalesce(nullif(btrim(c.nome), ''), 'Cliente') as nome
  into v_cliente
  from public.clientes c
  where c.id = new.cliente_id;

  if not found then
    return new;
  end if;

  if new.aprovacao_estado = 'pendente' then
    perform public.notificar_admins_empresa(
      v_cliente.empresa_id,
      'fatura_pendente_aprovacao',
      'Fatura aguarda aprovação',
      format('%s · fatura %s (%s MZN) aguarda a sua aprovação.',
             v_cliente.nome, new.numero_fatura, v_valor),
      new.id,
      'pedidos',
      null
    );
  else
    perform public.criar_notificacao(
      v_cliente.profile_id,
      'fatura_emitida',
      'Nova fatura',
      format('Foi emitida a fatura %s no valor de %s MZN.',
             new.numero_fatura, v_valor),
      new.id,
      'faturas',
      v_cliente.empresa_id,
      null
    );
  end if;

  return new;
end;
$$;

revoke all on function public.notificar_nova_fatura() from public, anon, authenticated;

drop trigger if exists trg_notificar_nova_fatura on public.faturas;
create trigger trg_notificar_nova_fatura
  after insert on public.faturas
  for each row execute function public.notificar_nova_fatura();

-- 5.2 Decisão de aprovação e estado de pagamento da fatura.
create or replace function public.notificar_decisao_fatura()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cliente record;
  v_valor text := replace(to_char(new.valor, 'FM999999990.00'), '.', ',');
begin
  select c.profile_id, c.empresa_id,
         coalesce(nullif(btrim(c.nome), ''), 'Cliente') as nome
  into v_cliente
  from public.clientes c
  where c.id = new.cliente_id;

  if not found then
    return new;
  end if;

  if new.aprovacao_estado is distinct from old.aprovacao_estado then
    if new.aprovacao_estado = 'aprovada' then
      perform public.criar_notificacao(
        v_cliente.profile_id,
        'fatura_aprovada',
        'Fatura aprovada',
        format('A fatura %s (%s MZN) foi aprovada e já pode ser paga.',
               new.numero_fatura, v_valor),
        new.id,
        'faturas',
        v_cliente.empresa_id,
        null
      );
    elsif new.aprovacao_estado = 'rejeitada' then
      perform public.criar_notificacao(
        v_cliente.profile_id,
        'fatura_rejeitada',
        'Fatura rejeitada',
        format('A fatura %s (%s MZN) foi rejeitada pelo administrador.',
               new.numero_fatura, v_valor),
        new.id,
        'faturas',
        v_cliente.empresa_id,
        null
      );
    end if;
  end if;

  if new.estado is distinct from old.estado then
    if new.estado = 'pago' then
      perform public.criar_notificacao(
        v_cliente.profile_id,
        'pagamento_confirmado',
        'Pagamento confirmado',
        format('O pagamento da fatura %s (%s MZN) foi confirmado.',
               new.numero_fatura, v_valor),
        new.id,
        'faturas',
        v_cliente.empresa_id,
        null
      );
    elsif new.estado = 'rejeitado' then
      perform public.criar_notificacao(
        v_cliente.profile_id,
        'pagamento_rejeitado',
        'Comprovativo rejeitado',
        format('O comprovativo da fatura %s (%s MZN) foi rejeitado. '
               'Envie um novo comprovativo ou contacte o administrador.',
               new.numero_fatura, v_valor),
        new.id,
        'faturas',
        v_cliente.empresa_id,
        null
      );
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.notificar_decisao_fatura() from public, anon, authenticated;

drop trigger if exists trg_notificar_decisao_fatura on public.faturas;
create trigger trg_notificar_decisao_fatura
  after update of estado, aprovacao_estado on public.faturas
  for each row execute function public.notificar_decisao_fatura();

-- 5.3 Comprovativo de pagamento submetido: avisa os administradores.
create or replace function public.notificar_comprovativo()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_info record;
begin
  select c.empresa_id,
         coalesce(nullif(btrim(c.nome), ''), 'Cliente') as nome,
         f.numero_fatura, f.valor
  into v_info
  from public.faturas f
  join public.clientes c on c.id = f.cliente_id
  where f.id = new.fatura_id;

  if not found then
    return new;
  end if;

  perform public.notificar_admins_empresa(
    v_info.empresa_id,
    'pagamento_recebido',
    'Comprovativo para validar',
    format('%s enviou o comprovativo da fatura %s (%s MZN).',
           v_info.nome, v_info.numero_fatura,
           replace(to_char(v_info.valor, 'FM999999990.00'), '.', ',')),
    new.fatura_id,
    'pagamentos',
    null
  );

  return new;
end;
$$;

revoke all on function public.notificar_comprovativo() from public, anon, authenticated;

drop trigger if exists trg_notificar_comprovativo on public.comprovativos;
create trigger trg_notificar_comprovativo
  after insert on public.comprovativos
  for each row execute function public.notificar_comprovativo();

-- 5.4 Faturas anexadas: pedido de aprovação e decisão.
create or replace function public.notificar_fatura_anexada()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_info record;
  v_valor text := replace(to_char(new.valor, 'FM999999990.00'), '.', ',');
begin
  select c.profile_id, c.empresa_id,
         coalesce(nullif(btrim(c.nome), ''), 'Cliente') as nome
  into v_info
  from public.clientes c
  where c.id = new.cliente_id;

  if not found then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.estado = 'pendente' then
      perform public.notificar_admins_empresa(
        v_info.empresa_id,
        'fatura_anexada_pendente',
        'Fatura anexada para aprovar',
        format('%s anexou a fatura %s (%s MZN) para aprovação.',
               v_info.nome, new.numero_fatura, v_valor),
        null,
        'pedidos',
        auth.uid()
      );
    end if;
    return new;
  end if;

  if new.estado is distinct from old.estado then
    if new.estado = 'aprovada' then
      perform public.criar_notificacao(
        v_info.profile_id,
        'fatura_anexada_aprovada',
        'Fatura anexada aprovada',
        format('A fatura anexada %s (%s MZN) foi aprovada.',
               new.numero_fatura, v_valor),
        null,
        'faturas',
        v_info.empresa_id,
        null
      );
    elsif new.estado = 'rejeitada' then
      perform public.criar_notificacao(
        v_info.profile_id,
        'fatura_anexada_rejeitada',
        'Fatura anexada rejeitada',
        format('A fatura anexada %s (%s MZN) foi rejeitada pelo administrador.',
               new.numero_fatura, v_valor),
        null,
        'faturas',
        v_info.empresa_id,
        null
      );
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.notificar_fatura_anexada() from public, anon, authenticated;

drop trigger if exists trg_notificar_fatura_anexada on public.faturas_anexadas;
create trigger trg_notificar_fatura_anexada
  after insert or update of estado on public.faturas_anexadas
  for each row execute function public.notificar_fatura_anexada();

-- 5.5 Pedidos de alteração: avisa os administradores e, depois, o solicitante.
create or replace function public.notificar_pedido_alteracao()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_empresa_id uuid;
  v_nome text;
  v_alvo text;
  v_actor uuid := auth.uid();
begin
  v_empresa_id := coalesce(
    new.empresa_id,
    (select p.empresa_id from public.profiles p where p.id = new.solicitado_por)
  );
  v_nome := coalesce(nullif(btrim(new.solicitante_nome), ''), 'Um utilizador');
  v_alvo := coalesce(
    nullif(btrim(new.referencia), ''),
    case when new.entidade = 'clientes' then 'um cliente' else 'uma conta' end
  );

  if tg_op = 'INSERT' then
    if new.estado = 'pendente' then
      perform public.notificar_admins_empresa(
        v_empresa_id,
        'pedido_alteracao',
        'Novo pedido de alteração',
        format('%s pediu alteração de %s.', v_nome, v_alvo),
        null,
        'pedidos',
        new.solicitado_por
      );
    end if;
    return new;
  end if;

  if old.estado = 'pendente'
     and new.estado in ('aprovado', 'rejeitado', 'aplicado')
     and new.solicitado_por is distinct from new.decidido_por
     and new.solicitado_por is distinct from v_actor then
    if new.estado = 'rejeitado' then
      perform public.criar_notificacao(
        new.solicitado_por,
        'pedido_rejeitado',
        'Pedido rejeitado',
        format('O seu pedido de alteração de %s foi rejeitado.', v_alvo)
          || coalesce(' Motivo: ' || nullif(btrim(new.motivo_decisao), '') || '.', ''),
        null,
        'pedidos',
        v_empresa_id,
        null
      );
    else
      perform public.criar_notificacao(
        new.solicitado_por,
        'pedido_aprovado',
        'Pedido aprovado',
        format('O seu pedido de alteração de %s foi aprovado.', v_alvo),
        null,
        'pedidos',
        v_empresa_id,
        null
      );
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.notificar_pedido_alteracao() from public, anon, authenticated;

drop trigger if exists trg_notificar_pedido_alteracao on public.pedidos_alteracao;
create trigger trg_notificar_pedido_alteracao
  after insert or update of estado on public.pedidos_alteracao
  for each row execute function public.notificar_pedido_alteracao();

-- 5.6 Pedidos de adesão: avisa os administradores da empresa escolhida.
create or replace function public.notificar_adesao()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_perfil text := case
    when new.tipo_conta = 'colaborador' then 'colaborador'
    else 'cliente'
  end;
begin
  if new.estado = 'pendente' and new.empresa_id is not null then
    perform public.notificar_admins_empresa(
      new.empresa_id,
      'pedido_adesao',
      'Novo pedido de adesão',
      format('%s pediu para aderir à empresa como %s.',
             coalesce(nullif(btrim(new.nome), ''), 'Novo utilizador'), v_perfil),
      null,
      'pedidos',
      auth.uid()
    );
  end if;

  return new;
end;
$$;

revoke all on function public.notificar_adesao() from public, anon, authenticated;

drop trigger if exists trg_notificar_adesao on public.solicitacoes_adesao;
create trigger trg_notificar_adesao
  after insert on public.solicitacoes_adesao
  for each row execute function public.notificar_adesao();

-- 5.7 Pedidos de eliminação: avisa os administradores e, depois, o solicitante.
create or replace function public.notificar_eliminacao()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_empresa_id uuid;
  v_nome text;
  v_alvo text;
  v_actor uuid := auth.uid();
begin
  v_empresa_id := coalesce(
    new.empresa_id,
    (select p.empresa_id from public.profiles p where p.id = new.solicitado_por)
  );
  v_nome := coalesce(nullif(btrim(new.solicitante_nome), ''), 'Um utilizador');
  v_alvo := coalesce(nullif(btrim(new.referencia), ''), new.entidade);

  if tg_op = 'INSERT' then
    if new.estado = 'pendente' then
      perform public.notificar_admins_empresa(
        v_empresa_id,
        'pedido_eliminacao',
        'Pedido de eliminação',
        format('%s pediu para eliminar %s.', v_nome, v_alvo),
        null,
        'pedidos',
        new.solicitado_por
      );
    end if;
    return new;
  end if;

  if old.estado = 'pendente'
     and new.estado in ('aprovada', 'rejeitada')
     and new.solicitado_por is distinct from new.decidido_por
     and new.solicitado_por is distinct from v_actor then
    if new.estado = 'rejeitada' then
      perform public.criar_notificacao(
        new.solicitado_por,
        'eliminacao_rejeitada',
        'Pedido de eliminação rejeitado',
        format('O seu pedido para eliminar %s foi rejeitado.', v_alvo),
        null,
        'pedidos',
        v_empresa_id,
        null
      );
    else
      perform public.criar_notificacao(
        new.solicitado_por,
        'eliminacao_aprovada',
        'Pedido de eliminação aprovado',
        format('O seu pedido para eliminar %s foi aprovado.', v_alvo),
        null,
        'pedidos',
        v_empresa_id,
        null
      );
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.notificar_eliminacao() from public, anon, authenticated;

drop trigger if exists trg_notificar_eliminacao on public.solicitacoes_eliminacao;
create trigger trg_notificar_eliminacao
  after insert or update of estado on public.solicitacoes_eliminacao
  for each row execute function public.notificar_eliminacao();

-- 6. RPCs dos dispositivos ----------------------------------------------------
create or replace function public.guardar_token_dispositivo(
  p_token text,
  p_plataforma text default 'android'
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_token text := btrim(coalesce(p_token, ''));
  v_plataforma text := lower(btrim(coalesce(nullif(p_plataforma, ''), 'android')));
begin
  if v_uid is null then
    raise exception 'Sessão inválida. Entre novamente.';
  end if;

  if length(v_token) < 20 or length(v_token) > 4096 then
    raise exception 'Token de notificação inválido.';
  end if;

  if v_plataforma not in ('android', 'ios', 'web', 'macos') then
    v_plataforma := 'android';
  end if;

  -- O mesmo telemóvel pode mudar de conta: o token passa a pertencer a quem
  -- está a entrar agora (um token só pode ter um destinatário).
  delete from public.dispositivos_tokens
  where token = v_token and profile_id <> v_uid;

  insert into public.dispositivos_tokens (profile_id, token, plataforma)
  values (v_uid, v_token, v_plataforma)
  on conflict (profile_id, token)
  do update set plataforma = excluded.plataforma, atualizado_em = now();
end;
$$;

comment on function public.guardar_token_dispositivo(text, text) is
  'Regista (ou actualiza) o token FCM do dispositivo para a conta autenticada.';

revoke all on function public.guardar_token_dispositivo(text, text) from public, anon;
grant execute on function public.guardar_token_dispositivo(text, text) to authenticated;

create or replace function public.remover_token_dispositivo(p_token text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_token text := btrim(coalesce(p_token, ''));
begin
  if v_uid is null or v_token = '' then
    return;
  end if;

  delete from public.dispositivos_tokens
  where profile_id = v_uid and token = v_token;
end;
$$;

comment on function public.remover_token_dispositivo(text) is
  'Remove o token FCM do dispositivo da conta autenticada (usado no logout).';

revoke all on function public.remover_token_dispositivo(text) from public, anon;
grant execute on function public.remover_token_dispositivo(text) to authenticated;







