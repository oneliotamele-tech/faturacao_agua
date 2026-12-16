-- =============================================================================
-- Pedidos de alteração (com aprovação do administrador) e lixeira recuperável
--
-- Contexto:
--  * O dashboard do administrador já permitia criar/apagar clientes e aprovar
--    pedidos de adesão/eliminação, mas não havia como EDITAR dados de clientes
--    nem contas da equipa, nem forma de reverter uma eliminação.
--  * Esta migração acrescenta:
--      1. public.pedidos_alteracao  — pedidos de edição (cliente, colaborador
--         ou administrador), com quem iniciou, quando iniciou, quem decidiu e
--         quando decidiu.
--      2. public.lixeira            — cópia integral do registo apagado, válida
--         durante 30 dias, com restauro e eliminação definitiva.
--      3. RPCs SECURITY DEFINER que validam o papel de quem chama.
--  * É idempotente: pode ser executada mais de uma vez sem efeitos colaterais.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Pedidos de alteração
-- -----------------------------------------------------------------------------

create table if not exists public.pedidos_alteracao (
  id uuid primary key default extensions.uuid_generate_v4(),
  entidade text not null check (entidade in ('clientes', 'profiles')),
  tipo text not null default 'editar' check (tipo in ('editar', 'eliminar')),
  registo_id uuid not null,
  referencia text,
  dados_antigos jsonb,
  dados_novos jsonb not null default '{}'::jsonb,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'aprovado', 'rejeitado', 'aplicado')),
  motivo_solicitacao text,
  solicitado_por uuid not null default auth.uid()
    references public.profiles(id) on delete cascade,
  solicitante_nome text,
  solicitante_email text,
  solicitante_role text,
  decidido_por uuid references public.profiles(id) on delete set null,
  decidido_em timestamptz,
  motivo_decisao text,
  created_at timestamptz not null default now()
);

comment on table public.pedidos_alteracao is
  'Pedidos de alteração de dados (clientes e contas da equipa). O administrador '
  'aprova; as suas próprias alterações ficam registadas como aplicadas.';

create index if not exists pedidos_alteracao_estado_idx
  on public.pedidos_alteracao (estado, created_at desc);

create index if not exists pedidos_alteracao_solicitante_idx
  on public.pedidos_alteracao (solicitado_por, created_at desc);

alter table public.pedidos_alteracao enable row level security;

drop policy if exists pedido_alteracao_select_own on public.pedidos_alteracao;
create policy pedido_alteracao_select_own
  on public.pedidos_alteracao
  for select
  to authenticated
  using (solicitado_por = auth.uid());

drop policy if exists pedido_alteracao_select_admin on public.pedidos_alteracao;
create policy pedido_alteracao_select_admin
  on public.pedidos_alteracao
  for select
  to authenticated
  using (public.is_admin());

revoke all on table public.pedidos_alteracao from anon, authenticated;
grant select on table public.pedidos_alteracao to authenticated;

-- -----------------------------------------------------------------------------
-- 2. Lixeira (30 dias)
-- -----------------------------------------------------------------------------

create table if not exists public.lixeira (
  id uuid primary key default extensions.uuid_generate_v4(),
  entidade text not null check (
    entidade in (
      'profiles',
      'clientes',
      'faturas',
      'leituras',
      'faturas_anexadas',
      'comprovativos',
      'solicitacoes_adesao'
    )
  ),
  registo_id uuid not null,
  referencia text,
  -- Snapshot completo: {"registo": {...}, "clientes": {...}, "leituras": [...]}
  dados jsonb not null,
  motivo text,
  eliminado_por uuid references public.profiles(id) on delete set null,
  eliminado_por_nome text,
  eliminado_em timestamptz not null default now(),
  expira_em timestamptz not null default now() + interval '30 days',
  estado text not null default 'na_lixeira'
    check (estado in ('na_lixeira', 'restaurado', 'eliminado_definitivo')),
  restaurado_em timestamptz,
  restaurado_por uuid references public.profiles(id) on delete set null
);

comment on table public.lixeira is
  'Registos apagados pelo administrador, recuperáveis durante 30 dias.';
comment on column public.lixeira.dados is
  'Cópia integral do registo e dos dependentes eliminados em cascata.';

create index if not exists lixeira_estado_idx
  on public.lixeira (estado, eliminado_em desc);

create index if not exists lixeira_registo_idx
  on public.lixeira (entidade, registo_id);

alter table public.lixeira enable row level security;

drop policy if exists lixeira_select_admin on public.lixeira;
create policy lixeira_select_admin
  on public.lixeira
  for select
  to authenticated
  using (public.is_admin());

revoke all on table public.lixeira from anon, authenticated;
grant select on table public.lixeira to authenticated;

-- -----------------------------------------------------------------------------
-- 3. Decisão dos pedidos de adesão (quem aprovou/rejeitou e quando)
--    O fluxo de aprovação continua a ser public.aprovar_cliente_seguro();
--    o trigger apenas preenche os campos de auditoria.
-- -----------------------------------------------------------------------------

alter table public.solicitacoes_adesao
  add column if not exists decidido_por uuid
    references public.profiles(id) on delete set null;
alter table public.solicitacoes_adesao
  add column if not exists decidido_em timestamptz;

create or replace function public.registar_decisao_adesao()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.estado is distinct from old.estado
     and new.estado in ('aprovado', 'rejeitado') then
    new.decidido_por := coalesce(new.decidido_por, auth.uid());
    new.decidido_em := coalesce(new.decidido_em, now());
  end if;
  return new;
end;
$$;

comment on function public.registar_decisao_adesao() is
  'Preenche decidido_por/decidido_em quando um pedido de adesão é decidido.';

drop trigger if exists trg_registar_decisao_adesao on public.solicitacoes_adesao;
create trigger trg_registar_decisao_adesao
  before update on public.solicitacoes_adesao
  for each row
  execute function public.registar_decisao_adesao();

revoke execute on function public.registar_decisao_adesao()
  from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 4. Aplicação de alterações a clientes e contas da equipa
-- -----------------------------------------------------------------------------

create or replace function public.aplicar_alteracao_registo(
  p_entidade text,
  p_registo_id uuid,
  p_dados jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cliente public.clientes%rowtype;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Alteração inválida.';
  end if;

  if p_entidade = 'clientes' then
    update public.clientes
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        endereco = coalesce(nullif(trim(p_dados ->> 'endereco'), ''), endereco)
    where id = p_registo_id
    returning * into v_cliente;

    if not found then
      raise exception 'Cliente não encontrado.';
    end if;

    update public.profiles
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        telefone = coalesce(nullif(trim(p_dados ->> 'telefone'), ''), telefone)
    where id = v_cliente.profile_id;

  elsif p_entidade = 'profiles' then
    update public.profiles
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        telefone = coalesce(nullif(trim(p_dados ->> 'telefone'), ''), telefone),
        role = case
          when p_dados ->> 'role' in ('admin', 'colaborador', 'client')
            then p_dados ->> 'role'
          else role
        end
    where id = p_registo_id;

    if not found then
      raise exception 'Conta não encontrada.';
    end if;

    update public.clientes
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email)
    where profile_id = p_registo_id;

  else
    raise exception 'Entidade não suportada para alteração.';
  end if;
end;
$$;

comment on function public.aplicar_alteracao_registo(text, uuid, jsonb) is
  'Aplica alterações de nome/email/telefone/endereço/perfil. Uso interno.';

revoke execute on function public.aplicar_alteracao_registo(text, uuid, jsonb)
  from public, anon, authenticated;

-- Cliente, colaborador ou administrador pedem a alteração. O administrador
-- aplica de imediato (fica registado como aplicado); os restantes ficam
-- pendentes de aprovação.
create or replace function public.pedir_alteracao_registo(
  p_entidade text,
  p_registo_id uuid,
  p_dados_novos jsonb,
  p_motivo text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_nome text;
  v_email text;
  v_cliente public.clientes%rowtype;
  v_antigos jsonb;
  v_referencia text;
  v_admin boolean;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sessão inválida. Entre novamente.';
  end if;

  if p_dados_novos is null
     or jsonb_typeof(p_dados_novos) <> 'object'
     or p_dados_novos = '{}'::jsonb then
    raise exception 'Nenhuma alteração indicada.';
  end if;

  select role, nome, email
  into v_role, v_nome, v_email
  from public.profiles
  where id = v_uid;

  if v_role is null then
    raise exception 'Perfil não encontrado.';
  end if;

  v_admin := v_role = 'admin';

  if p_entidade = 'clientes' then
    select * into v_cliente
    from public.clientes
    where id = p_registo_id;

    if not found then
      raise exception 'Cliente não encontrado.';
    end if;

    if v_role not in ('admin', 'colaborador')
       and v_cliente.profile_id <> v_uid then
      raise exception 'Só pode pedir alterações aos seus próprios dados.';
    end if;

    select jsonb_build_object(
      'nome', v_cliente.nome,
      'email', v_cliente.email,
      'endereco', v_cliente.endereco,
      'telefone', p.telefone
    )
    into v_antigos
    from public.profiles p
    where p.id = v_cliente.profile_id;

    v_referencia := coalesce(
      nullif(trim(v_cliente.nome), ''),
      nullif(trim(v_cliente.email), ''),
      'Cliente ' || coalesce(v_cliente.codigo_cliente, '')
    );

  elsif p_entidade = 'profiles' then
    if not v_admin then
      raise exception 'Apenas administradores alteram contas da equipa.';
    end if;

    select jsonb_build_object(
      'nome', p.nome,
      'email', p.email,
      'telefone', p.telefone,
      'role', p.role
    ),
    coalesce(nullif(trim(p.nome), ''), p.email)
    into v_antigos, v_referencia
    from public.profiles p
    where p.id = p_registo_id;

    if v_antigos is null then
      raise exception 'Conta não encontrada.';
    end if;

  else
    raise exception 'Entidade não suportada para alteração.';
  end if;

  if v_admin then
    perform public.aplicar_alteracao_registo(
      p_entidade, p_registo_id, p_dados_novos
    );
  end if;

  insert into public.pedidos_alteracao (
    entidade,
    tipo,
    registo_id,
    referencia,
    dados_antigos,
    dados_novos,
    estado,
    motivo_solicitacao,
    solicitado_por,
    solicitante_nome,
    solicitante_email,
    solicitante_role,
    decidido_por,
    decidido_em
  ) values (
    p_entidade,
    'editar',
    p_registo_id,
    v_referencia,
    v_antigos,
    p_dados_novos,
    case when v_admin then 'aplicado' else 'pendente' end,
    nullif(left(coalesce(trim(p_motivo), ''), 500), ''),
    v_uid,
    v_nome,
    v_email,
    v_role,
    case when v_admin then v_uid else null end,
    case when v_admin then now() else null end
  )
  returning id into v_id;

  return v_id;
end;
$$;

comment on function public.pedir_alteracao_registo(text, uuid, jsonb, text) is
  'Regista (e aplica, se for administrador) uma alteração de dados.';

revoke execute on function public.pedir_alteracao_registo(text, uuid, jsonb, text)
  from public, anon;
grant execute on function public.pedir_alteracao_registo(text, uuid, jsonb, text)
  to authenticated;

create or replace function public.decidir_pedido_alteracao(
  p_pedido_id uuid,
  p_aprovado boolean,
  p_motivo text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pedido public.pedidos_alteracao%rowtype;
  v_uid uuid := auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem decidir pedidos de alteração.';
  end if;

  if p_aprovado is null then
    raise exception 'Decisão inválida.';
  end if;

  select * into v_pedido
  from public.pedidos_alteracao
  where id = p_pedido_id
  for update;

  if not found then
    raise exception 'Pedido de alteração não encontrado.';
  end if;

  if v_pedido.estado <> 'pendente' then
    raise exception 'Este pedido já foi processado.';
  end if;

  if p_aprovado then
    perform public.aplicar_alteracao_registo(
      v_pedido.entidade,
      v_pedido.registo_id,
      coalesce(v_pedido.dados_novos, '{}'::jsonb)
    );
  end if;

  update public.pedidos_alteracao
  set estado = case when p_aprovado then 'aprovado' else 'rejeitado' end,
      decidido_por = v_uid,
      decidido_em = now(),
      motivo_decisao = nullif(left(coalesce(trim(p_motivo), ''), 500), '')
  where id = p_pedido_id;
end;
$$;

comment on function public.decidir_pedido_alteracao(uuid, boolean, text) is
  'Aprova/rejeita um pedido de alteração. Só administradores.';

revoke execute on function public.decidir_pedido_alteracao(uuid, boolean, text)
  from public, anon;
grant execute on function public.decidir_pedido_alteracao(uuid, boolean, text)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 5. Lixeira: apagar, restaurar e limpar
-- -----------------------------------------------------------------------------

-- Normalização defensiva: a autoria da validação não deve bloquear a
-- eliminação de uma conta. Ao apagar o perfil, o campo fica vazio.
alter table public.comprovativos
  drop constraint if exists comprovativos_validado_por_fkey;
alter table public.comprovativos
  add constraint comprovativos_validado_por_fkey
  foreign key (validado_por) references public.profiles(id) on delete set null;

create or replace function public.enviar_para_lixeira(
  p_entidade text,
  p_registo_id uuid,
  p_motivo text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_nome text;
  v_entidade text := lower(coalesce(trim(p_entidade), ''));
  v_dados jsonb;
  v_referencia text;
  v_cliente_id uuid;
  v_lixeira_id uuid;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem apagar registos.';
  end if;

  if v_entidade not in (
    'profiles',
    'clientes',
    'faturas',
    'leituras',
    'faturas_anexadas',
    'comprovativos',
    'solicitacoes_adesao'
  ) then
    raise exception 'Entidade inválida para a lixeira.';
  end if;

  if p_registo_id is null then
    raise exception 'Registo inválido.';
  end if;

  select nome into v_nome from public.profiles where id = v_uid;

  if v_entidade = 'profiles' then
    select id into v_cliente_id
    from public.clientes
    where profile_id = p_registo_id;
  elsif v_entidade = 'clientes' then
    v_cliente_id := p_registo_id;
  end if;

  if v_entidade in ('profiles', 'clientes') then
    if v_entidade = 'profiles' then
      select jsonb_build_object(
        'registo',
        (select to_jsonb(p) from public.profiles p where p.id = p_registo_id)
      ) into v_dados;
    else
      select jsonb_build_object(
        'registo',
        (select to_jsonb(c) from public.clientes c where c.id = p_registo_id)
      ) into v_dados;
    end if;

    if v_dados ->> 'registo' is null then
      raise exception 'Registo não encontrado.';
    end if;

    if v_cliente_id is not null then
      v_dados := v_dados || jsonb_build_object(
        'clientes',
        (select to_jsonb(c) from public.clientes c where c.id = v_cliente_id),
        'leituras',
        coalesce(
          (
            select jsonb_agg(to_jsonb(l))
            from public.leituras l
            where l.cliente_id = v_cliente_id
          ),
          '[]'::jsonb
        ),
        'faturas',
        coalesce(
          (
            select jsonb_agg(to_jsonb(f))
            from public.faturas f
            where f.cliente_id = v_cliente_id
          ),
          '[]'::jsonb
        ),
        'faturas_anexadas',
        coalesce(
          (
            select jsonb_agg(to_jsonb(a))
            from public.faturas_anexadas a
            where a.cliente_id = v_cliente_id
          ),
          '[]'::jsonb
        ),
        'comprovativos',
        coalesce(
          (
            select jsonb_agg(to_jsonb(cp))
            from public.comprovativos cp
            join public.faturas f2 on f2.id = cp.fatura_id
            where f2.cliente_id = v_cliente_id
          ),
          '[]'::jsonb
        )
      );
    end if;

  elsif v_entidade = 'faturas' then
    select jsonb_build_object(
      'registo',
      (select to_jsonb(f) from public.faturas f where f.id = p_registo_id),
      'comprovativos',
      coalesce(
        (
          select jsonb_agg(to_jsonb(cp))
          from public.comprovativos cp
          where cp.fatura_id = p_registo_id
        ),
        '[]'::jsonb
      )
    ) into v_dados;

    if v_dados ->> 'registo' is null then
      raise exception 'Registo não encontrado.';
    end if;

  else
    execute format(
      'select jsonb_build_object(''registo'', to_jsonb(t)) '
      'from public.%I t where t.id = $1',
      v_entidade
    ) into v_dados using p_registo_id;

    if v_dados ->> 'registo' is null then
      raise exception 'Registo não encontrado.';
    end if;
  end if;

  v_referencia := coalesce(
    v_dados -> 'registo' ->> 'numero_fatura',
    v_dados -> 'registo' ->> 'nome',
    v_dados -> 'registo' ->> 'email',
    v_dados -> 'registo' ->> 'ficheiro_url',
    v_entidade || ': ' || left(p_registo_id::text, 8)
  );

  insert into public.lixeira (
    entidade,
    registo_id,
    referencia,
    dados,
    motivo,
    eliminado_por,
    eliminado_por_nome
  ) values (
    v_entidade,
    p_registo_id,
    nullif(left(v_referencia, 200), ''),
    v_dados,
    nullif(left(coalesce(trim(p_motivo), ''), 500), ''),
    v_uid,
    v_nome
  )
  returning id into v_lixeira_id;

  -- Eliminação efetiva. A cópia já está na lixeira e a transação é atómica:
  -- se alguma eliminação falhar, nada é apagado nem copiado.
  if v_entidade in ('profiles', 'clientes') then
    if v_cliente_id is not null then
      delete from public.comprovativos
      where fatura_id in (
        select f.id from public.faturas f where f.cliente_id = v_cliente_id
      );
      delete from public.faturas_anexadas where cliente_id = v_cliente_id;
      delete from public.faturas where cliente_id = v_cliente_id;
      delete from public.leituras where cliente_id = v_cliente_id;
      delete from public.clientes where id = v_cliente_id;
    end if;

    if v_entidade = 'profiles' then
      delete from public.profiles where id = p_registo_id;
    end if;

  elsif v_entidade = 'faturas' then
    delete from public.comprovativos where fatura_id = p_registo_id;
    delete from public.faturas where id = p_registo_id;

  elsif v_entidade = 'leituras' then
    if exists (
      select 1 from public.faturas where leitura_id = p_registo_id
    ) then
      raise exception
        'Esta leitura tem uma fatura associada. Elimine primeiro a fatura.';
    end if;

    delete from public.leituras where id = p_registo_id;

  else
    execute format('delete from public.%I where id = $1', v_entidade)
      using p_registo_id;
  end if;

  return v_lixeira_id;
end;
$$;

comment on function public.enviar_para_lixeira(text, uuid, text) is
  'Copia o registo (e dependentes) para a lixeira e elimina-o. Só administradores.';

revoke execute on function public.enviar_para_lixeira(text, uuid, text)
  from public, anon;
grant execute on function public.enviar_para_lixeira(text, uuid, text)
  to authenticated;

create or replace function public.restaurar_da_lixeira(p_lixeira_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_item public.lixeira%rowtype;
  v_dados jsonb;
  v_tabela text;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem restaurar registos.';
  end if;

  select * into v_item
  from public.lixeira
  where id = p_lixeira_id
  for update;

  if not found then
    raise exception 'Registo não encontrado na lixeira.';
  end if;

  if v_item.estado <> 'na_lixeira' then
    raise exception
      'Este registo já foi restaurado ou eliminado definitivamente.';
  end if;

  if v_item.expira_em < now() then
    raise exception 'O prazo de recuperação (30 dias) já terminou.';
  end if;

  v_dados := v_item.dados;

  if v_item.entidade = 'profiles' then
    insert into public.profiles
    select *
    from jsonb_populate_record(null::public.profiles, v_dados -> 'registo')
    on conflict do nothing;
  end if;

  if v_item.entidade in ('profiles', 'clientes') then
    if jsonb_typeof(v_dados -> 'clientes') = 'object' then
      insert into public.clientes
      select *
      from jsonb_populate_record(
        null::public.clientes, v_dados -> 'clientes'
      )
      on conflict do nothing;
    end if;

    -- A ordem respeita as chaves estrangeiras: leituras -> faturas ->
    -- anexos -> comprovativos.
    if jsonb_typeof(v_dados -> 'leituras') = 'array' then
      insert into public.leituras
      select *
      from jsonb_populate_recordset(
        null::public.leituras, v_dados -> 'leituras'
      )
      on conflict do nothing;
    end if;

    if jsonb_typeof(v_dados -> 'faturas') = 'array' then
      insert into public.faturas
      select *
      from jsonb_populate_recordset(
        null::public.faturas, v_dados -> 'faturas'
      )
      on conflict do nothing;
    end if;

    if jsonb_typeof(v_dados -> 'faturas_anexadas') = 'array' then
      insert into public.faturas_anexadas
      select *
      from jsonb_populate_recordset(
        null::public.faturas_anexadas, v_dados -> 'faturas_anexadas'
      )
      on conflict do nothing;
    end if;

    if jsonb_typeof(v_dados -> 'comprovativos') = 'array' then
      insert into public.comprovativos
      select *
      from jsonb_populate_recordset(
        null::public.comprovativos, v_dados -> 'comprovativos'
      )
      on conflict do nothing;
    end if;

  else
    v_tabela := v_item.entidade;
    execute format(
      'insert into public.%I select * from jsonb_populate_record('
      'null::public.%I, $1) on conflict do nothing',
      v_tabela,
      v_tabela
    ) using v_dados -> 'registo';
  end if;

  update public.lixeira
  set estado = 'restaurado',
      restaurado_em = now(),
      restaurado_por = auth.uid()
  where id = p_lixeira_id;
end;
$$;

comment on function public.restaurar_da_lixeira(uuid) is
  'Recoloca o registo apagado (e dependentes) na base de dados.';

revoke execute on function public.restaurar_da_lixeira(uuid) from public, anon;
grant execute on function public.restaurar_da_lixeira(uuid) to authenticated;

create or replace function public.eliminar_da_lixeira(p_lixeira_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem eliminar da lixeira.';
  end if;

  update public.lixeira
  set estado = 'eliminado_definitivo'
  where id = p_lixeira_id
    and estado = 'na_lixeira';

  if not found then
    raise exception 'Registo não encontrado na lixeira ou já processado.';
  end if;
end;
$$;

comment on function public.eliminar_da_lixeira(uuid) is
  'Elimina definitivamente (sem restauro) um registo da lixeira.';

revoke execute on function public.eliminar_da_lixeira(uuid) from public, anon;
grant execute on function public.eliminar_da_lixeira(uuid) to authenticated;

create or replace function public.limpar_lixeira_expirada()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_total integer;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem limpar a lixeira.';
  end if;

  with expirados as (
    update public.lixeira
    set estado = 'eliminado_definitivo'
    where estado = 'na_lixeira'
      and expira_em < now()
    returning 1
  )
  select count(*)::integer into v_total from expirados;

  return coalesce(v_total, 0);
end;
$$;

comment on function public.limpar_lixeira_expirada() is
  'Marca como eliminados definitivamente os registos com mais de 30 dias.';

revoke execute on function public.limpar_lixeira_expirada() from public, anon;
grant execute on function public.limpar_lixeira_expirada() to authenticated;

-- -----------------------------------------------------------------------------
-- Decisão de pedidos de eliminação: passa a ser recuperável
-- -----------------------------------------------------------------------------
-- Antes esta RPC apagava o registo definitivamente. Agora envia-o para a
-- lixeira (30 dias), exatamente como o apagar direto feito pelo administrador,
-- para que uma aprovação por engano possa ser revertida.
create or replace function public.decidir_eliminacao_registo(
  p_pedido_id uuid,
  p_aprovado boolean,
  p_motivo text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pedido record;
  v_uid uuid := auth.uid();
  v_motivo text := nullif(left(coalesce(trim(p_motivo), ''), 500), '');
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem decidir pedidos de eliminação.';
  end if;

  select *
  into v_pedido
  from public.solicitacoes_eliminacao
  where id = p_pedido_id
  for update;

  if not found then
    raise exception 'Pedido de eliminação não encontrado.';
  end if;

  if v_pedido.estado <> 'pendente' then
    raise exception 'Este pedido já foi processado.';
  end if;

  if p_aprovado then
    perform public.enviar_para_lixeira(
      v_pedido.entidade,
      v_pedido.registo_id,
      v_motivo
    );
  end if;

  update public.solicitacoes_eliminacao
  set estado = case when p_aprovado then 'aprovada' else 'rejeitada' end,
      decidido_por = v_uid,
      decidido_em = now(),
      motivo_decisao = v_motivo
  where id = p_pedido_id;
end;
$$;

comment on function public.decidir_eliminacao_registo(uuid, boolean, text) is
  'Aprova/rejeita um pedido de eliminação. Aprovado = registo vai para a lixeira (30 dias).';

revoke execute on function public.decidir_eliminacao_registo(uuid, boolean, text)
  from public, anon, authenticated;
grant execute on function public.decidir_eliminacao_registo(uuid, boolean, text)
  to authenticated;

