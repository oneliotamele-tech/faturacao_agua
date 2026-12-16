-- =============================================================================
-- Endurecimento de segurança (RLS, grants, storage e fluxo de eliminação)
--
-- Contexto: o schema remoto tem grants muito amplos para anon/authenticated
-- (ALL em todas as tabelas públicas e na sequência fatura_seq), políticas que
-- permitem eliminar faturas/leituras sem aprovação e uploads de documentos
-- para qualquer caminho. Esta migração é idempotente e deve ser aplicada ao
-- projeto remoto.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0. Helpers de autorização
-- -----------------------------------------------------------------------------

create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.profiles
    where id = auth.uid()
      and role in ('admin', 'colaborador')
  );
$$;

comment on function public.is_staff() is
  'Verdadeiro quando o utilizador autenticado é administrador ou colaborador.';

revoke execute on function public.is_staff() from public;
grant execute on function public.is_staff() to authenticated, anon;

-- -----------------------------------------------------------------------------
-- 1. Fluxo de pedido de eliminação de registos pelo cliente
--    O cliente deixa de poder apagar diretamente. Pede; o administrador aprova.
-- -----------------------------------------------------------------------------

create table if not exists public.solicitacoes_eliminacao (
  id uuid primary key default extensions.uuid_generate_v4(),
  solicitado_por uuid not null default auth.uid()
    references public.profiles(id) on delete cascade,
  solicitante_nome text,
  solicitante_email text,
  entidade text not null
    check (entidade in ('faturas', 'leituras')),
  registo_id uuid not null,
  referencia text,
  motivo_solicitacao text,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'aprovada', 'rejeitada')),
  decidido_por uuid references public.profiles(id) on delete set null,
  decidido_em timestamptz,
  motivo_decisao text,
  created_at timestamptz not null default now()
);

comment on table public.solicitacoes_eliminacao is
  'Pedidos de eliminação de faturas/leituras. Só um administrador os executa.';

create index if not exists solicitacoes_eliminacao_estado_idx
  on public.solicitacoes_eliminacao (estado, created_at desc);

create index if not exists solicitacoes_eliminacao_solicitante_idx
  on public.solicitacoes_eliminacao (solicitado_por, created_at desc);

create unique index if not exists solicitacoes_eliminacao_pendente_unica_idx
  on public.solicitacoes_eliminacao (solicitado_por, entidade, registo_id)
  where estado = 'pendente';

alter table public.solicitacoes_eliminacao enable row level security;

drop policy if exists solicitacao_eliminacao_select_own on public.solicitacoes_eliminacao;
create policy solicitacao_eliminacao_select_own
  on public.solicitacoes_eliminacao
  for select
  to authenticated
  using (solicitado_por = auth.uid());

drop policy if exists solicitacao_eliminacao_select_admin on public.solicitacoes_eliminacao;
create policy solicitacao_eliminacao_select_admin
  on public.solicitacoes_eliminacao
  for select
  to authenticated
  using (public.is_admin());

revoke all on table public.solicitacoes_eliminacao from anon, authenticated;
grant select on table public.solicitacoes_eliminacao to authenticated;

-- Cliente (ou colaborador, em nome do cliente) cria o pedido. Não apaga nada.
create or replace function public.solicitar_eliminacao_registo(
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
  v_cliente_id uuid;
  v_referencia text;
  v_nome text;
  v_email text;
  v_pedido_id uuid;
begin
  if v_uid is null then
    raise exception 'Sessão inválida. Entre novamente.';
  end if;

  if p_entidade is null or p_entidade not in ('faturas', 'leituras') then
    raise exception 'Tipo de registo inválido.';
  end if;

  select nome, email
  into v_nome, v_email
  from public.profiles
  where id = v_uid;

  if p_entidade = 'faturas' then
    select f.cliente_id, f.numero_fatura
    into v_cliente_id, v_referencia
    from public.faturas f
    where f.id = p_registo_id;

    if not found then
      raise exception 'Fatura não encontrada.';
    end if;
  else
    select l.cliente_id, to_char(l.data_leitura, 'DD/MM/YYYY HH24:MI')
    into v_cliente_id, v_referencia
    from public.leituras l
    where l.id = p_registo_id;

    if not found then
      raise exception 'Leitura não encontrada.';
    end if;
  end if;

  if not public.is_admin() then
    if not exists (
      select 1
      from public.clientes c
      where c.id = v_cliente_id
        and c.profile_id = v_uid
    ) then
      raise exception 'Só pode pedir a eliminação dos seus próprios registos.';
    end if;
  end if;

  if exists (
    select 1
    from public.solicitacoes_eliminacao s
    where s.solicitado_por = v_uid
      and s.entidade = p_entidade
      and s.registo_id = p_registo_id
      and s.estado = 'pendente'
  ) then
    raise exception 'Já existe um pedido pendente para este registo.';
  end if;

  insert into public.solicitacoes_eliminacao (
    solicitado_por,
    solicitante_nome,
    solicitante_email,
    entidade,
    registo_id,
    referencia,
    motivo_solicitacao
  ) values (
    v_uid,
    v_nome,
    v_email,
    p_entidade,
    p_registo_id,
    v_referencia,
    nullif(left(coalesce(trim(p_motivo), ''), 500), '')
  )
  returning id into v_pedido_id;

  return v_pedido_id;
end;
$$;

comment on function public.solicitar_eliminacao_registo(text, uuid, text) is
  'Cria um pedido de eliminação de fatura/leitura. A eliminação só ocorre após aprovação.';

-- Administrador aprova/rejeita. A eliminação efetiva acontece aqui, nunca no cliente.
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
    if v_pedido.entidade = 'faturas' then
      delete from public.faturas
      where id = v_pedido.registo_id;

      if not found then
        raise exception 'A fatura já não existe.';
      end if;
    elsif v_pedido.entidade = 'leituras' then
      if exists (
        select 1
        from public.faturas
        where leitura_id = v_pedido.registo_id
      ) then
        raise exception
          'Esta leitura tem uma fatura associada. Elimine primeiro a fatura.';
      end if;

      delete from public.leituras
      where id = v_pedido.registo_id;

      if not found then
        raise exception 'A leitura já não existe.';
      end if;
    end if;
  end if;

  update public.solicitacoes_eliminacao
  set estado = case when p_aprovado then 'aprovada' else 'rejeitada' end,
      decidido_por = v_uid,
      decidido_em = now(),
      motivo_decisao = nullif(left(coalesce(trim(p_motivo), ''), 500), '')
  where id = p_pedido_id;
end;
$$;

comment on function public.decidir_eliminacao_registo(uuid, boolean, text) is
  'Aprova/rejeita um pedido de eliminação. Apenas administradores, com eliminação atómica.';

revoke execute on function public.solicitar_eliminacao_registo(text, uuid, text)
  from public, anon, authenticated;
revoke execute on function public.decidir_eliminacao_registo(uuid, boolean, text)
  from public, anon, authenticated;
grant execute on function public.solicitar_eliminacao_registo(text, uuid, text)
  to authenticated;
grant execute on function public.decidir_eliminacao_registo(uuid, boolean, text)
  to authenticated;

-- -----------------------------------------------------------------------------
-- 2. RLS: remover escritas diretas perigosas
-- -----------------------------------------------------------------------------

-- Qualquer pessoa podia inserir pedidos de adesão com estado/role arbitrários.
drop policy if exists qualquer_um_pode_solicitar on public.solicitacoes_adesao;
drop policy if exists solicitacoes_adesao_insert_publica on public.solicitacoes_adesao;
create policy solicitacoes_adesao_insert_publica
  on public.solicitacoes_adesao
  for insert
  to anon, authenticated
  with check (
    (
      coalesce(estado, 'pendente') = 'pendente'
      and coalesce(tipo_conta, 'client') in ('client', 'colaborador')
    )
    or public.is_admin()
    or public.current_profile_role() = 'colaborador'
  );

-- O cliente já não apaga diretamente faturas/leituras; usa o pedido aprovado.
drop policy if exists clientes_apagam_suas_faturas on public.faturas;
drop policy if exists clientes_apagam_suas_leituras on public.leituras;

-- Escritas diretas em faturas/leituras só fazem sentido dentro das RPCs.
drop policy if exists colaborador_insere_faturas on public.faturas;
drop policy if exists colaborador_insere_leituras on public.leituras;
drop policy if exists leituras_insert_own on public.leituras;
drop policy if exists faturas_admin_update on public.faturas;
drop policy if exists admin_apaga_faturas on public.faturas;
drop policy if exists admin_apaga_leituras on public.leituras;

-- Comprovativos são criados/validados exclusivamente pelas RPCs.
drop policy if exists comprov_insert_own on public.comprovativos;
drop policy if exists comprov_admin_update on public.comprovativos;
drop policy if exists admin_apaga_comprovativos on public.comprovativos;

-- Esta política ALL já cobre o delete do admin (grant é retirado mais abaixo).
drop policy if exists admin_apaga_clientes on public.clientes;

-- -----------------------------------------------------------------------------
-- 3. Privilégios de tabelas/sequência (least privilege)
-- -----------------------------------------------------------------------------

revoke all on table
  public.profiles,
  public.clientes,
  public.faturas,
  public.leituras,
  public.comprovativos,
  public.faturas_anexadas,
  public.tarifas,
  public.solicitacoes_adesao,
  public.solicitacoes_eliminacao
from anon, authenticated;

revoke all on sequence public.fatura_seq from anon, authenticated;

-- Perfil: cada utilizador só pode alterar os próprios dados de contacto.
grant select on table public.profiles to authenticated;
grant update (nome, telefone, email) on table public.profiles to authenticated;

-- Clientes: admin gere diretamente; cliente/colaborador só leem via RLS.
grant select, insert, update, delete on table public.clientes to authenticated;

-- Faturas/leituras: leitura via RLS; escrita exclusivamente por RPC.
grant select on table public.faturas to authenticated;
grant select on table public.leituras to authenticated;

-- Comprovativos: leitura via RLS; INSERT/UPDATE só por RPC.
grant select on table public.comprovativos to authenticated;

-- Faturas anexadas: cliente/colaborador insere pendente; admin atualiza estado.
grant select, insert, update on table public.faturas_anexadas to authenticated;

-- Tarifas: leitura para utilizadores autenticados.
grant select on table public.tarifas to authenticated;

-- Pedidos de adesão: anon só pode criar pedido pendente com colunas públicas.
grant select, insert, update, delete on table public.solicitacoes_adesao
  to authenticated;
grant insert (
  nome,
  telefone,
  email,
  endereco,
  latitude,
  longitude,
  documento_url,
  tipo_conta
) on table public.solicitacoes_adesao to anon;

-- Pedidos de eliminação: leitura própria/admin; criação/decisão via RPC.
grant select on table public.solicitacoes_eliminacao to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Execução de funções SECURITY DEFINER
-- -----------------------------------------------------------------------------

revoke execute on function public.is_admin() from public, anon, authenticated;
revoke execute on function public.current_profile_role() from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.registar_leitura_e_fatura(uuid, numeric, text, text, boolean)
  from public, anon, authenticated;
revoke execute on function public.submeter_comprovativo(uuid, text)
  from public, anon, authenticated;
revoke execute on function public.validar_comprovativo(uuid, boolean, text)
  from public, anon, authenticated;
revoke execute on function public.aprovar_cliente_seguro(uuid)
  from public, anon, authenticated;

grant execute on function public.is_admin() to authenticated, anon;
grant execute on function public.current_profile_role() to authenticated, anon;
grant execute on function public.registar_leitura_e_fatura(uuid, numeric, text, text, boolean)
  to authenticated;
grant execute on function public.submeter_comprovativo(uuid, text) to authenticated;
grant execute on function public.validar_comprovativo(uuid, boolean, text) to authenticated;
grant execute on function public.aprovar_cliente_seguro(uuid) to authenticated;

-- handle_new_user é apenas trigger; não deve ser chamável via PostgREST.

-- -----------------------------------------------------------------------------
-- 5. Endurecer RPCs existentes (colaborador + caminhos de storage)
-- -----------------------------------------------------------------------------

create or replace function public.registar_leitura_e_fatura(
  p_cliente_id uuid,
  p_leitura_actual numeric,
  p_foto_url text,
  p_ocr_raw text default null,
  p_corrigido_manual boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_anterior numeric;
  v_consumo numeric;
  v_tarifa numeric;
  v_leitura_id uuid;
  v_fatura_id uuid;
  v_numero text;
begin
  if not (
    public.is_admin()
    or public.current_profile_role() = 'colaborador'
    or exists (
      select 1
      from public.clientes
      where id = p_cliente_id
        and profile_id = auth.uid()
    )
  ) then
    raise exception 'Sem permissão para este cliente';
  end if;

  if p_leitura_actual is null or p_leitura_actual < 0 then
    raise exception 'Leitura inválida.';
  end if;

  if p_foto_url is null or btrim(p_foto_url) = '' then
    raise exception 'Foto do contador obrigatória.';
  end if;

  if not public.is_admin()
     and p_foto_url not like (auth.uid()::text || '/%') then
    raise exception 'Caminho de foto inválido.';
  end if;

  if not exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'contadores'
      and o.name = p_foto_url
  ) then
    raise exception 'A foto do contador não foi encontrada no storage.';
  end if;

  select leitura_actual into v_anterior
  from public.leituras
  where cliente_id = p_cliente_id
  order by data_leitura desc
  limit 1;

  v_anterior := coalesce(v_anterior, 0);

  if p_leitura_actual < v_anterior then
    raise exception 'Leitura atual (%) inferior à anterior (%)',
      p_leitura_actual, v_anterior;
  end if;

  v_consumo := p_leitura_actual - v_anterior;

  select preco_por_m3 into v_tarifa
  from public.tarifas
  where ativo
  order by vigente_desde desc
  limit 1;

  if v_tarifa is null then
    raise exception 'Nenhuma tarifa ativa configurada';
  end if;

  insert into public.leituras (
    cliente_id, leitura_anterior, leitura_actual,
    foto_contador_url, ocr_raw_value, corrigido_manual
  ) values (
    p_cliente_id, v_anterior, p_leitura_actual,
    p_foto_url, p_ocr_raw, p_corrigido_manual
  ) returning id into v_leitura_id;

  v_numero := 'FT-' || to_char(now(), 'YYYY') || '-' ||
              lpad(nextval('public.fatura_seq')::text, 6, '0');

  insert into public.faturas (
    cliente_id, leitura_id, numero_fatura, valor,
    consumo, tarifa_aplicada, estado,
    data_emissao, data_vencimento
  ) values (
    p_cliente_id, v_leitura_id, v_numero, v_consumo * v_tarifa,
    v_consumo, v_tarifa, 'pendente',
    now(), (now() + interval '15 days')::date
  ) returning id into v_fatura_id;

  return v_fatura_id;
end;
$$;

comment on function public.registar_leitura_e_fatura(uuid, numeric, text, text, boolean) is
  'Regista leitura e gera fatura. Permitido ao cliente dono, admin e colaborador.';

create or replace function public.submeter_comprovativo(
  p_fatura_id uuid,
  p_ficheiro_url text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
begin
  if not (
    public.is_admin()
    or exists (
      select 1
      from public.faturas f
      join public.clientes c on c.id = f.cliente_id
      where f.id = p_fatura_id
        and c.profile_id = auth.uid()
    )
  ) then
    raise exception 'Sem permissão para esta fatura';
  end if;

  if p_ficheiro_url is null or btrim(p_ficheiro_url) = '' then
    raise exception 'Comprovativo obrigatório.';
  end if;

  -- Formato esperado: <uid>/<fatura_id>/<ficheiro>
  if not public.is_admin()
     and p_ficheiro_url not like (
       auth.uid()::text || '/' || p_fatura_id::text || '/%'
     ) then
    raise exception 'Caminho do comprovativo inválido.';
  end if;

  if not exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'comprovativos'
      and o.name = p_ficheiro_url
  ) then
    raise exception 'O comprovativo não foi encontrado no storage.';
  end if;

  insert into public.comprovativos (fatura_id, ficheiro_url)
  values (p_fatura_id, p_ficheiro_url)
  returning id into v_id;

  update public.faturas
  set estado = 'aguardando_confirmacao'
  where id = p_fatura_id
    and estado in ('pendente', 'rejeitado');

  return v_id;
end;
$$;

comment on function public.submeter_comprovativo(uuid, text) is
  'Submete comprovativo próprio. O caminho deve ser <uid>/<fatura_id>/<ficheiro>.';

create or replace function public.validar_comprovativo(
  p_comprovativo_id uuid,
  p_aprovado boolean,
  p_motivo text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_fatura_id uuid;
  v_comprovativo_estado text;
  v_fatura_estado text;
  v_ficheiro_url text;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem validar pagamentos';
  end if;

  if p_aprovado is null then
    raise exception 'Decisão de validação inválida.';
  end if;

  select c.fatura_id, c.estado, f.estado, c.ficheiro_url
  into v_fatura_id, v_comprovativo_estado, v_fatura_estado, v_ficheiro_url
  from public.comprovativos c
  join public.faturas f on f.id = c.fatura_id
  where c.id = p_comprovativo_id
  for update of c, f;

  if not found then
    raise exception 'Comprovativo não encontrado.';
  end if;

  if v_comprovativo_estado <> 'pendente' then
    raise exception 'Este comprovativo já foi validado.';
  end if;

  if v_fatura_estado not in ('aguardando_confirmacao', 'pendente', 'rejeitado') then
    raise exception 'A fatura não está em estado válido para validação.';
  end if;

  if v_ficheiro_url is null or btrim(v_ficheiro_url) = '' then
    raise exception 'O comprovativo não tem ficheiro associado.';
  end if;

  if not exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'comprovativos'
      and o.name = v_ficheiro_url
  ) then
    raise exception 'O ficheiro do comprovativo não foi encontrado no storage.';
  end if;

  update public.comprovativos
  set estado = case when p_aprovado then 'aprovado' else 'rejeitado' end,
      motivo_rejeicao = case
        when p_aprovado then null
        else nullif(left(coalesce(trim(p_motivo), ''), 500), '')
      end,
      validado_por = auth.uid(),
      data_validacao = now()
  where id = p_comprovativo_id;

  update public.faturas
  set estado = case when p_aprovado then 'pago' else 'rejeitado' end
  where id = v_fatura_id;
end;
$$;

comment on function public.validar_comprovativo(uuid, boolean, text) is
  'Valida/rejeita um comprovativo pendente. Apenas administradores; atualiza a fatura atomicamente.';

-- -----------------------------------------------------------------------------
-- 6. Storage: caminhos restritos, MIME e tamanho máximo
-- -----------------------------------------------------------------------------

-- Antes: qualquer pessoa (incluindo anon) podia escrever em qualquer caminho do
-- bucket documentos. Agora só pedidos de adesão em "adesoes/..." ou pasta própria.
drop policy if exists qualquer_um_pode_upload_documento on storage.objects;
drop policy if exists documentos_insert_adesao on storage.objects;
create policy documentos_insert_adesao
  on storage.objects
  for insert
  to anon, authenticated
  with check (
    bucket_id = 'documentos'
    and (
      (storage.foldername(name))[1] = 'adesoes'
      or (
        auth.uid() is not null
        and (storage.foldername(name))[1] = auth.uid()::text
      )
      or public.is_staff()
    )
  );

-- Comprovativos: <uid>/<fatura_id>/<ficheiro>, com a fatura pertencente ao uid.
drop policy if exists comprov_insert_own on storage.objects;
create policy comprov_insert_own
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'comprovativos'
    and (storage.foldername(name))[1] = auth.uid()::text
    and exists (
      select 1
      from public.faturas f
      join public.clientes c on c.id = f.cliente_id
      where f.id::text = (storage.foldername(name))[2]
        and c.profile_id = auth.uid()
    )
  );

-- Contadores: apenas a pasta do próprio utilizador (cliente ou colaborador).
drop policy if exists contadores_insert_own on storage.objects;
create policy contadores_insert_own
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'contadores'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- Limites de tamanho/MIME por bucket (5 MiB; apenas imagens e PDF em documentos).
update storage.buckets
set file_size_limit = 5242880,
    allowed_mime_types = array[
      'image/jpeg',
      'image/png',
      'image/heic',
      'image/heif',
      'image/webp'
    ]
where id in ('faturas', 'contadores', 'comprovativos');

update storage.buckets
set file_size_limit = 5242880,
    allowed_mime_types = array[
      'image/jpeg',
      'image/png',
      'image/heic',
      'image/heif',
      'image/webp',
      'application/pdf'
    ]
where id = 'documentos';

-- -----------------------------------------------------------------------------
-- 7. Default privileges: novas tabelas/funções não herdam acesso amplo
-- -----------------------------------------------------------------------------

alter default privileges in schema public
  revoke all on tables from anon, authenticated;

alter default privileges in schema public
  revoke all on sequences from anon, authenticated;

alter default privileges in schema public
  revoke execute on functions from public, anon, authenticated;

-- Nota: a aplicação usa RPCs SECURITY DEFINER para escritas críticas. Qualquer
-- nova tabela/função terá de receber GRANT explícito e política RLS própria.



