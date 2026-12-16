-- Company tenancy, company onboarding and programmer-level operations.
-- Existing application data is assigned to the confirmed legacy company.

create table if not exists public.empresas (
  id uuid primary key default extensions.uuid_generate_v4(),
  nome text not null,
  criada_em timestamptz not null default now(),
  criada_por uuid references auth.users(id) on delete set null
);

create unique index if not exists empresas_nome_normalizado_key
  on public.empresas (lower(btrim(nome)));

insert into public.empresas (nome)
values ('Teste 1 empreendimentos')
on conflict (lower(btrim(nome))) do nothing;

alter table public.profiles
  add column if not exists empresa_id uuid references public.empresas(id);
alter table public.clientes
  add column if not exists empresa_id uuid references public.empresas(id);
alter table public.solicitacoes_adesao
  add column if not exists empresa_id uuid references public.empresas(id);
alter table public.tarifas
  add column if not exists empresa_id uuid references public.empresas(id);
alter table public.solicitacoes_eliminacao
  add column if not exists empresa_id uuid references public.empresas(id);
alter table public.pedidos_alteracao
  add column if not exists empresa_id uuid references public.empresas(id);
alter table public.lixeira
  add column if not exists empresa_id uuid references public.empresas(id);

update public.profiles
set empresa_id = (select id from public.empresas
                  where lower(btrim(nome)) = lower('Teste 1 empreendimentos'))
where role <> 'programador' and empresa_id is null;

update public.clientes c
set empresa_id = p.empresa_id
from public.profiles p
where p.id = c.profile_id and c.empresa_id is null;

update public.solicitacoes_adesao
set empresa_id = (select id from public.empresas
                  where lower(btrim(nome)) = lower('Teste 1 empreendimentos'))
where empresa_id is null;

update public.tarifas
set empresa_id = (select id from public.empresas
                  where lower(btrim(nome)) = lower('Teste 1 empreendimentos'))
where empresa_id is null;

update public.solicitacoes_eliminacao s
set empresa_id = p.empresa_id
from public.profiles p
where p.id = s.solicitado_por and s.empresa_id is null;

update public.pedidos_alteracao p
set empresa_id = pr.empresa_id
from public.profiles pr
where pr.id = p.solicitado_por and p.empresa_id is null;

update public.lixeira l
set empresa_id = p.empresa_id
from public.profiles p
where p.id = l.eliminado_por and l.empresa_id is null;

update public.solicitacoes_eliminacao
set empresa_id = (select id from public.empresas
                  where lower(btrim(nome)) = lower('Teste 1 empreendimentos'))
where empresa_id is null;
update public.pedidos_alteracao
set empresa_id = (select id from public.empresas
                  where lower(btrim(nome)) = lower('Teste 1 empreendimentos'))
where empresa_id is null;
update public.lixeira
set empresa_id = (select id from public.empresas
                  where lower(btrim(nome)) = lower('Teste 1 empreendimentos'))
where empresa_id is null;

alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in ('admin', 'client', 'colaborador', 'programador', 'pendente'));

alter table public.profiles
  drop constraint if exists profiles_empresa_role_check;
alter table public.profiles
  add constraint profiles_empresa_role_check check (
    (role in ('admin', 'client', 'colaborador') and empresa_id is not null)
    or (role in ('programador', 'pendente') and empresa_id is null)
  ) not valid;
alter table public.profiles validate constraint profiles_empresa_role_check;

alter table public.clientes
  alter column empresa_id set not null;
alter table public.tarifas
  alter column empresa_id set not null;
alter table public.solicitacoes_adesao
  alter column empresa_id set not null;
alter table public.solicitacoes_eliminacao
  alter column empresa_id set not null;
alter table public.pedidos_alteracao
  alter column empresa_id set not null;
alter table public.lixeira
  alter column empresa_id set not null;

create index if not exists profiles_empresa_role_idx
  on public.profiles (empresa_id, role);
create index if not exists clientes_empresa_idx
  on public.clientes (empresa_id, id);
create index if not exists solicitacoes_adesao_empresa_estado_idx
  on public.solicitacoes_adesao (empresa_id, estado, created_at desc);
create index if not exists tarifas_empresa_idx
  on public.tarifas (empresa_id, ativo);

create table if not exists public.solicitacoes_empresa (
  id uuid primary key default extensions.uuid_generate_v4(),
  nome_empresa text not null,
  nome text not null,
  email text not null,
  telefone text,
  endereco text not null,
  latitude double precision,
  longitude double precision,
  documento_url text not null,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'aprovada', 'rejeitada')),
  created_at timestamptz not null default now(),
  decidido_por uuid references public.profiles(id) on delete set null,
  decidido_em timestamptz
);

create index if not exists solicitacoes_empresa_estado_idx
  on public.solicitacoes_empresa (estado, created_at desc);
create unique index if not exists solicitacoes_empresa_nome_pendente_key
  on public.solicitacoes_empresa (lower(btrim(nome_empresa)))
  where estado = 'pendente';
create unique index if not exists solicitacoes_empresa_email_pendente_key
  on public.solicitacoes_empresa (lower(btrim(email)))
  where estado = 'pendente';

update storage.buckets
set file_size_limit = 20971520,
    allowed_mime_types = array[
      'image/jpeg', 'image/png', 'image/heic', 'image/heif', 'image/webp'
    ]::text[]
where id = 'documentos';

create or replace function public.current_user_empresa_id()
returns uuid
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select empresa_id
  from public.profiles
  where id = auth.uid()
  limit 1
$$;

create or replace function public.is_programador()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'programador' and empresa_id is null
  )
$$;

create or replace function public.is_empresa_admin(p_empresa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and role = 'admin'
      and empresa_id = p_empresa_id
  )
$$;

create or replace function public.is_empresa_staff(p_empresa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and role in ('admin', 'colaborador')
      and empresa_id = p_empresa_id
  )
$$;

alter table public.clientes
  alter column empresa_id set default public.current_user_empresa_id();
alter table public.solicitacoes_adesao
  alter column empresa_id set default public.current_user_empresa_id();
alter table public.tarifas
  alter column empresa_id set default public.current_user_empresa_id();
alter table public.solicitacoes_eliminacao
  alter column empresa_id set default public.current_user_empresa_id();
alter table public.pedidos_alteracao
  alter column empresa_id set default public.current_user_empresa_id();
alter table public.lixeira
  alter column empresa_id set default public.current_user_empresa_id();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles (id, nome, telefone, email, role, empresa_id)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'nome', 'Sem nome'),
    new.raw_user_meta_data->>'telefone',
    new.email,
    'pendente',
    null
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create or replace function public.submeter_solicitacao_empresa_ou_adesao(
  p_nome_empresa text,
  p_nome text,
  p_email text,
  p_telefone text,
  p_endereco text,
  p_latitude double precision,
  p_longitude double precision,
  p_documento_url text,
  p_tipo_conta text,
  p_solicitar_empresa boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa public.empresas%rowtype;
  v_solicitacao_id uuid;
  v_nome_empresa text := nullif(btrim(p_nome_empresa), '');
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if v_nome_empresa is null or btrim(coalesce(p_nome, '')) = ''
     or v_email = '' or position('@' in v_email) < 2
     or btrim(coalesce(p_endereco, '')) = ''
     or coalesce(btrim(p_documento_url), '') = '' then
    raise exception 'Preencha os campos obrigatórios e anexe o documento.';
  end if;

  if coalesce(p_tipo_conta, '') not in ('client', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;
  if p_documento_url not like 'adesoes/%' or not exists (
    select 1 from storage.objects
    where bucket_id = 'documentos' and name = p_documento_url
  ) then
    raise exception 'O documento de adesão não foi encontrado.';
  end if;
  if exists (
    select 1 from public.solicitacoes_empresa
    where documento_url = p_documento_url
  ) or exists (
    select 1 from public.solicitacoes_adesao
    where documento_url = p_documento_url
  ) then
    raise exception 'Este documento já foi utilizado num pedido.';
  end if;

  select * into v_empresa
  from public.empresas
  where lower(btrim(nome)) = lower(v_nome_empresa)
  limit 1;

  if p_solicitar_empresa then
    if found then
      raise exception 'A empresa já existe. Envie um pedido para aderir a ela.';
    end if;

    insert into public.solicitacoes_empresa (
      nome_empresa, nome, email, telefone, endereco, latitude,
      longitude, documento_url
    ) values (
      v_nome_empresa, btrim(p_nome), v_email, nullif(btrim(p_telefone), ''),
      btrim(p_endereco), p_latitude, p_longitude, p_documento_url
    )
    returning id into v_solicitacao_id;

    return jsonb_build_object(
      'estado', 'aguarda_programador',
      'id', v_solicitacao_id
    );
  end if;

  if not found then
    return jsonb_build_object('estado', 'empresa_nao_encontrada');
  end if;

  insert into public.solicitacoes_adesao (
    nome, telefone, email, endereco, latitude, longitude,
    documento_url, tipo_conta, estado, empresa_id
  ) values (
    btrim(p_nome), coalesce(p_telefone, ''), v_email, btrim(p_endereco),
    p_latitude, p_longitude, p_documento_url, p_tipo_conta,
    'pendente', v_empresa.id
  )
  returning id into v_solicitacao_id;

  return jsonb_build_object('estado', 'aguarda_admin', 'id', v_solicitacao_id);
end;
$$;

create or replace function public.aprovar_solicitacao_empresa(p_id uuid)
returns text
language plpgsql
security definer
set search_path = public, auth, extensions, pg_temp
as $$
declare
  v_pedido public.solicitacoes_empresa%rowtype;
  v_empresa_id uuid;
  v_uid uuid;
  v_existing_empresa uuid;
  v_existing_role text;
  v_email text;
  v_senha text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode aprovar a criação de empresas.';
  end if;

  select * into v_pedido
  from public.solicitacoes_empresa
  where id = p_id
  for update;

  if not found or v_pedido.estado <> 'pendente' then
    raise exception 'Pedido de empresa inexistente ou já processado.';
  end if;

  if exists (
    select 1 from public.empresas
    where lower(btrim(nome)) = lower(btrim(v_pedido.nome_empresa))
  ) then
    raise exception 'Já existe uma empresa com esse nome.';
  end if;

  v_email := lower(btrim(v_pedido.email));
  insert into public.empresas (nome, criada_por)
  values (btrim(v_pedido.nome_empresa), auth.uid())
  returning id into v_empresa_id;

  select id into v_uid from auth.users
  where lower(email) = v_email
  limit 1;

  if v_uid is not null then
    select empresa_id, role
    into v_existing_empresa, v_existing_role
    from public.profiles
    where id = v_uid;
    if v_existing_empresa is not null
       or (v_existing_role is not null and v_existing_role <> 'pendente') then
      raise exception 'Este email já está associado a uma conta ativa.';
    end if;
    update auth.users
    set email_confirmed_at = coalesce(email_confirmed_at, now()),
        raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)
          || jsonb_build_object('role', 'admin'),
        raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb)
          || jsonb_build_object('nome', v_pedido.nome, 'telefone', v_pedido.telefone),
        updated_at = now()
    where id = v_uid;
  else
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token,
      reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000',
      extensions.uuid_generate_v4(),
      'authenticated',
      'authenticated',
      v_email,
      extensions.crypt(v_senha, extensions.gen_salt('bf')),
      now(),
      '{"provider":"email","providers":["email"]}',
      jsonb_build_object('nome', v_pedido.nome, 'telefone', v_pedido.telefone),
      now(),
      now(),
      '', '', '', '', '', '', '', ''
    ) returning id into v_uid;
  end if;

  insert into public.profiles (id, nome, telefone, email, role, empresa_id)
  values (
    v_uid, v_pedido.nome, v_pedido.telefone, v_email, 'admin', v_empresa_id
  )
  on conflict (id) do update
  set nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      role = excluded.role,
      empresa_id = excluded.empresa_id;

  update public.solicitacoes_empresa
  set estado = 'aprovada', decidido_por = auth.uid(), decidido_em = now()
  where id = p_id;

  return v_email;
end;
$$;

create or replace function public.rejeitar_solicitacao_empresa(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode decidir pedidos de empresa.';
  end if;

  update public.solicitacoes_empresa
  set estado = 'rejeitada', decidido_por = auth.uid(), decidido_em = now()
  where id = p_id and estado = 'pendente';

  if not found then
    raise exception 'Pedido de empresa inexistente ou já processado.';
  end if;
end;
$$;

create or replace function public.obter_estatisticas_programador()
returns jsonb
language plpgsql
security definer
set search_path = public, storage, pg_temp
as $$
declare
  v_resultado jsonb;
  v_storage_bytes bigint;
begin
  if not public.is_programador() then
    raise exception 'Acesso reservado ao programador.';
  end if;

  select coalesce(sum(
    case
      when (metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
        then (metadata ->> 'size')::numeric::bigint
      else 0
    end
  ), 0)::bigint
  into v_storage_bytes
  from storage.objects;

  select jsonb_build_object(
    'empresas', (select count(*) from public.empresas),
    'pedidos_empresa_pendentes', (
      select count(*) from public.solicitacoes_empresa where estado = 'pendente'
    ),
    'administradores', (select count(*) from public.profiles where role = 'admin'),
    'colaboradores', (
      select count(*) from public.profiles where role = 'colaborador'
    ),
    'clientes', (select count(*) from public.profiles where role = 'client'),
    'utilizadores_pendentes', (
      select count(*) from public.profiles where role = 'pendente'
    ),
    'faturas', (select count(*) from public.faturas),
    'leituras', (select count(*) from public.leituras),
    'comprovativos', (select count(*) from public.comprovativos),
    'faturas_anexadas', (select count(*) from public.faturas_anexadas),
    'pedidos_adesao_pendentes', (
      select count(*) from public.solicitacoes_adesao where estado = 'pendente'
    ),
    'base_dados_bytes', pg_database_size(current_database()),
    'storage_bytes', v_storage_bytes,
    'storage_objetos', (select count(*) from storage.objects)
  )
  into v_resultado;

  return v_resultado;
end;
$$;

create or replace function public.criar_utilizador_staff(
  p_nome text,
  p_email text,
  p_telefone text,
  p_role text
)
returns text
language plpgsql
security definer
set search_path = public, auth, extensions, pg_temp
as $$
declare
  v_empresa_id uuid := public.current_user_empresa_id();
  v_email text := lower(trim(coalesce(p_email, '')));
  v_nome text := trim(coalesce(p_nome, ''));
  v_telefone text := nullif(trim(coalesce(p_telefone, '')), '');
  v_role text := lower(trim(coalesce(p_role, '')));
  v_uid uuid;
  v_empresa_existente uuid;
  v_senha text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas administradores de empresa podem criar equipa.';
  end if;
  if v_role not in ('admin', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;
  if v_nome = '' or v_email = '' or position('@' in v_email) < 2 then
    raise exception 'Nome e email válidos são obrigatórios.';
  end if;

  select id into v_uid from auth.users where lower(email) = v_email limit 1;
  if v_uid is not null then
    select empresa_id into v_empresa_existente
    from public.profiles where id = v_uid;
    if v_empresa_existente is not null
       and v_empresa_existente <> v_empresa_id then
      raise exception 'Este email já pertence a outra empresa.';
    end if;
    if exists (
      select 1 from public.profiles
      where id = v_uid and role = 'programador'
    ) then
      raise exception 'Não é permitido alterar a conta do programador.';
    end if;
    update auth.users
    set email_confirmed_at = coalesce(email_confirmed_at, now()),
        raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)
          || jsonb_build_object('role', v_role),
        raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb)
          || jsonb_build_object('nome', v_nome, 'telefone', v_telefone),
        updated_at = now()
    where id = v_uid;
  else
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token,
      reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000',
      extensions.uuid_generate_v4(), 'authenticated', 'authenticated',
      v_email, extensions.crypt(v_senha, extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}',
      jsonb_build_object('nome', v_nome, 'telefone', v_telefone),
      now(), now(), '', '', '', '', '', '', '', ''
    ) returning id into v_uid;
  end if;

  insert into public.profiles (id, role, nome, telefone, email, empresa_id)
  values (v_uid, v_role, v_nome, v_telefone, v_email, v_empresa_id)
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      empresa_id = excluded.empresa_id;

  return v_email;
end;
$$;

create or replace function public.aprovar_cliente_seguro(p_solicitacao_id uuid)
returns text
language plpgsql
security definer
set search_path = public, auth, extensions, pg_temp
as $$
declare
  v_sol public.solicitacoes_adesao%rowtype;
  v_empresa_id uuid := public.current_user_empresa_id();
  v_uid uuid;
  v_empresa_existente uuid;
  v_tipo text;
  v_senha text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador da empresa pode aprovar.';
  end if;

  select * into v_sol
  from public.solicitacoes_adesao
  where id = p_solicitacao_id
  for update;
  if not found or v_sol.estado <> 'pendente' then
    raise exception 'Pedido inexistente ou já processado.';
  end if;
  if v_sol.empresa_id <> v_empresa_id then
    raise exception 'Este pedido pertence a outra empresa.';
  end if;
  if nullif(trim(v_sol.email), '') is null then
    raise exception 'O pedido não tem um email válido.';
  end if;

  v_tipo := coalesce(v_sol.tipo_conta, 'client');
  select id into v_uid
  from auth.users
  where lower(email) = lower(v_sol.email)
  limit 1;

  if v_uid is not null then
    select empresa_id into v_empresa_existente
    from public.profiles where id = v_uid;
    if v_empresa_existente is not null
       and v_empresa_existente <> v_empresa_id then
      raise exception 'Este email já pertence a outra empresa.';
    end if;
    if exists (
      select 1 from public.profiles
      where id = v_uid and role <> 'pendente'
    ) then
      raise exception 'Este email já está associado a uma conta ativa.';
    end if;
    if exists (
      select 1 from public.profiles
      where id = v_uid and role = 'programador'
    ) then
      raise exception 'Não é permitido alterar a conta do programador.';
    end if;
    update auth.users
    set email_confirmed_at = coalesce(email_confirmed_at, now()),
        raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)
          || jsonb_build_object('role', v_tipo),
        raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb)
          || jsonb_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
        updated_at = now()
    where id = v_uid;
  else
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token,
      reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000',
      extensions.uuid_generate_v4(), 'authenticated', 'authenticated',
      lower(v_sol.email),
      extensions.crypt(v_senha, extensions.gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}',
      jsonb_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
      now(), now(), '', '', '', '', '', '', '', ''
    ) returning id into v_uid;
  end if;

  insert into public.profiles (id, role, nome, telefone, email, empresa_id)
  values (v_uid, v_tipo, v_sol.nome, v_sol.telefone, lower(v_sol.email), v_empresa_id)
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      empresa_id = excluded.empresa_id;

  if v_tipo = 'client' and not exists (
    select 1 from public.clientes where profile_id = v_uid
  ) then
    insert into public.clientes (
      profile_id, nome, email, codigo_cliente, endereco,
      latitude, longitude, empresa_id
    ) values (
      v_uid, v_sol.nome, lower(v_sol.email),
      'CLI-' || to_char(now(), 'YYYYMMDDHH24MISS'),
      v_sol.endereco, v_sol.latitude, v_sol.longitude, v_empresa_id
    );
  end if;

  update public.solicitacoes_adesao
  set estado = 'aprovado'
  where id = p_solicitacao_id;
  return lower(v_sol.email);
end;
$$;

create or replace function public.limpar_lixeira_expirada()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa_id uuid := public.current_user_empresa_id();
  v_total integer;
begin
  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas administradores podem limpar a lixeira da empresa.';
  end if;

  with expirados as (
    update public.lixeira
    set estado = 'eliminado_definitivo'
    where empresa_id = v_empresa_id
      and estado = 'na_lixeira'
      and expira_em < now()
    returning 1
  )
  select count(*)::integer into v_total from expirados;

  return coalesce(v_total, 0);
end;
$$;

-- Tenant checks also protect writes performed inside SECURITY DEFINER RPCs.
create or replace function public.validar_empresa_da_linha()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa_id uuid;
  v_cliente_id uuid;
  v_fatura_id uuid;
begin
  if tg_op = 'INSERT' and new.role = 'pendente' and new.empresa_id is null then
    return new;
  end if;

  if auth.uid() is null or public.is_programador() then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    if tg_table_name in ('profiles', 'clientes', 'tarifas',
                         'solicitacoes_adesao', 'solicitacoes_eliminacao',
                         'pedidos_alteracao', 'lixeira') then
      v_empresa_id := old.empresa_id;
    elsif tg_table_name in ('faturas', 'leituras', 'faturas_anexadas') then
      v_cliente_id := old.cliente_id;
    elsif tg_table_name = 'comprovativos' then
      v_fatura_id := old.fatura_id;
    end if;
  else
    if tg_table_name in ('profiles', 'clientes', 'tarifas',
                         'solicitacoes_adesao', 'solicitacoes_eliminacao',
                         'pedidos_alteracao', 'lixeira') then
      v_empresa_id := new.empresa_id;
    elsif tg_table_name in ('faturas', 'leituras', 'faturas_anexadas') then
      v_cliente_id := new.cliente_id;
    elsif tg_table_name = 'comprovativos' then
      v_fatura_id := new.fatura_id;
    end if;
  end if;

  if v_cliente_id is not null then
    select empresa_id into v_empresa_id
    from public.clientes where id = v_cliente_id;
  elsif v_fatura_id is not null then
    select c.empresa_id into v_empresa_id
    from public.faturas f
    join public.clientes c on c.id = f.cliente_id
    where f.id = v_fatura_id;
  end if;

  if v_empresa_id is distinct from public.current_user_empresa_id() then
    raise exception 'Operação não permitida fora da empresa da sua conta.';
  end if;

  if tg_op = 'UPDATE' and tg_table_name = 'profiles'
     and old.empresa_id is not null
     and old.empresa_id is distinct from new.empresa_id then
    raise exception 'A empresa de um perfil não pode ser alterada.';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

do $$
declare
  v_table text;
  v_policy record;
begin
  foreach v_table in array array[
    'profiles', 'clientes', 'solicitacoes_adesao', 'tarifas', 'faturas',
    'leituras', 'comprovativos', 'faturas_anexadas', 'solicitacoes_eliminacao',
    'pedidos_alteracao', 'lixeira', 'empresas', 'solicitacoes_empresa'
  ] loop
    if to_regclass('public.' || v_table) is not null then
      for v_policy in
        select policyname
        from pg_policies
        where schemaname = 'public' and tablename = v_table
      loop
        execute format('drop policy %I on public.%I', v_policy.policyname, v_table);
      end loop;
    end if;
  end loop;
end;
$$;

alter table public.empresas enable row level security;
alter table public.solicitacoes_empresa enable row level security;
alter table public.profiles enable row level security;
alter table public.clientes enable row level security;
alter table public.solicitacoes_adesao enable row level security;
alter table public.tarifas enable row level security;
alter table public.faturas enable row level security;
alter table public.leituras enable row level security;
alter table public.comprovativos enable row level security;
alter table public.faturas_anexadas enable row level security;
alter table public.solicitacoes_eliminacao enable row level security;
alter table public.pedidos_alteracao enable row level security;
alter table public.lixeira enable row level security;

create policy empresas_select_tenant on public.empresas
  for select to authenticated
  using (id = public.current_user_empresa_id() or public.is_programador());
create policy solicitacoes_empresa_programador on public.solicitacoes_empresa
  for select to authenticated using (public.is_programador());
create policy profiles_select_tenant on public.profiles
  for select to authenticated
  using (
    id = auth.uid()
    or (empresa_id = public.current_user_empresa_id()
        and public.current_profile_role() in ('admin', 'colaborador'))
  );
create policy profiles_update_own_tenant on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (
    id = auth.uid()
    and role = public.current_profile_role()
    and empresa_id = public.current_user_empresa_id()
  );
create policy profiles_update_admin_tenant on public.profiles
  for update to authenticated
  using (
    empresa_id = public.current_user_empresa_id()
    and public.is_empresa_admin(empresa_id)
  )
  with check (
    empresa_id = public.current_user_empresa_id()
    and public.is_empresa_admin(empresa_id)
  );

create policy clientes_select_tenant on public.clientes
  for select to authenticated
  using (
    profile_id = auth.uid()
    or (empresa_id = public.current_user_empresa_id()
        and public.current_profile_role() in ('admin', 'colaborador'))
  );
create policy clientes_admin_write_tenant on public.clientes
  for all to authenticated
  using (public.is_empresa_admin(empresa_id))
  with check (public.is_empresa_admin(empresa_id));

create policy solicitacoes_adesao_admin_tenant on public.solicitacoes_adesao
  for select to authenticated
  using (public.is_empresa_admin(empresa_id));
create policy solicitacoes_adesao_insert_admin_tenant on public.solicitacoes_adesao
  for insert to authenticated
  with check (
    empresa_id = public.current_user_empresa_id()
    and public.is_empresa_admin(empresa_id)
  );
create policy solicitacoes_adesao_update_admin_tenant on public.solicitacoes_adesao
  for update to authenticated
  using (public.is_empresa_admin(empresa_id))
  with check (public.is_empresa_admin(empresa_id));
create policy tarifas_read_tenant on public.tarifas
  for select to authenticated
  using (empresa_id = public.current_user_empresa_id());
create policy tarifas_admin_write_tenant on public.tarifas
  for all to authenticated
  using (public.is_empresa_admin(empresa_id))
  with check (public.is_empresa_admin(empresa_id));

create policy faturas_select_tenant on public.faturas
  for select to authenticated
  using (
    exists (
      select 1 from public.clientes c
      where c.id = faturas.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );
create policy leituras_select_tenant on public.leituras
  for select to authenticated
  using (
    exists (
      select 1 from public.clientes c
      where c.id = leituras.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );
create policy comprovativos_select_tenant on public.comprovativos
  for select to authenticated
  using (
    exists (
      select 1
      from public.faturas f
      join public.clientes c on c.id = f.cliente_id
      where f.id = comprovativos.fatura_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );
create policy faturas_anexadas_select_tenant on public.faturas_anexadas
  for select to authenticated
  using (
    exists (
      select 1 from public.clientes c
      where c.id = faturas_anexadas.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );
create policy faturas_anexadas_insert_tenant on public.faturas_anexadas
  for insert to authenticated
  with check (
    estado = 'pendente'
    and exists (
      select 1 from public.clientes c
      where c.id = faturas_anexadas.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );
create policy faturas_anexadas_update_admin_tenant on public.faturas_anexadas
  for update to authenticated
  using (
    public.is_empresa_admin(
      (select c.empresa_id from public.clientes c
       where c.id = faturas_anexadas.cliente_id)
    )
  )
  with check (
    public.is_empresa_admin(
      (select c.empresa_id from public.clientes c
       where c.id = faturas_anexadas.cliente_id)
    )
  );

create policy solicitacoes_eliminacao_read_tenant on public.solicitacoes_eliminacao
  for select to authenticated
  using (
    solicitado_por = auth.uid()
    or public.is_empresa_admin(empresa_id)
  );
create policy pedidos_alteracao_read_tenant on public.pedidos_alteracao
  for select to authenticated
  using (
    solicitado_por = auth.uid()
    or public.is_empresa_admin(empresa_id)
  );
create policy lixeira_read_tenant on public.lixeira
  for select to authenticated
  using (public.is_empresa_admin(empresa_id));

do $$
declare
  v_policy record;
begin
  for v_policy in
    select policyname
    from pg_policies
    where schemaname = 'storage' and tablename = 'objects'
  loop
    execute format('drop policy %I on storage.objects', v_policy.policyname);
  end loop;
end;
$$;

create policy company_document_upload on storage.objects
  for insert to anon, authenticated
  with check (
    bucket_id = 'documentos'
    and (storage.foldername(name))[1] = 'adesoes'
  );
create policy company_document_read on storage.objects
  for select to authenticated
  using (
    bucket_id = 'documentos'
    and (
      public.is_programador()
      and exists (
        select 1 from public.solicitacoes_empresa s
        where s.documento_url = storage.objects.name
      )
      or exists (
        select 1 from public.solicitacoes_adesao s
        where s.documento_url = storage.objects.name
          and s.empresa_id = public.current_user_empresa_id()
          and public.is_empresa_admin(s.empresa_id)
      )
    )
  );
create policy company_upload_own on storage.objects
  for insert to authenticated
  with check (
    bucket_id in ('comprovativos', 'contadores', 'faturas')
    and (storage.foldername(name))[1] = auth.uid()::text
  );
create policy company_read_own_or_staff on storage.objects
  for select to authenticated
  using (
    bucket_id in ('comprovativos', 'contadores', 'faturas')
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or (
        public.current_user_empresa_id() is not null
        and (
          (
            public.current_profile_role() in ('admin', 'colaborador')
            and (
              exists (
                select 1
                from public.leituras l
                join public.clientes c on c.id = l.cliente_id
                where l.foto_contador_url = storage.objects.name
                  and c.empresa_id = public.current_user_empresa_id()
              )
              or exists (
                select 1
                from public.comprovativos cp
                join public.faturas f on f.id = cp.fatura_id
                join public.clientes c on c.id = f.cliente_id
                where cp.ficheiro_url = storage.objects.name
                  and c.empresa_id = public.current_user_empresa_id()
              )
              or exists (
                select 1
                from public.faturas_anexadas a
                join public.clientes c on c.id = a.cliente_id
                where a.foto_fatura_url = storage.objects.name
                  and c.empresa_id = public.current_user_empresa_id()
              )
            )
          )
        )
      )
    )
  );

revoke all on public.empresas, public.solicitacoes_empresa
  from anon, authenticated;
grant select on public.empresas to authenticated;
grant select on public.solicitacoes_empresa to authenticated;
revoke all on public.profiles, public.clientes, public.solicitacoes_adesao,
  public.tarifas, public.faturas, public.leituras, public.comprovativos,
  public.faturas_anexadas, public.solicitacoes_eliminacao,
  public.pedidos_alteracao, public.lixeira
  from anon, authenticated;
grant select on public.profiles, public.clientes, public.solicitacoes_adesao,
  public.tarifas, public.faturas, public.leituras, public.comprovativos,
  public.faturas_anexadas, public.solicitacoes_eliminacao,
  public.pedidos_alteracao, public.lixeira
  to authenticated;
grant update (nome, email, telefone) on public.profiles to authenticated;
grant insert, update on public.clientes to authenticated;
grant insert, update, delete on public.tarifas to authenticated;
grant insert, update on public.solicitacoes_adesao to authenticated;
grant insert, update on public.faturas_anexadas to authenticated;

revoke execute on function public.current_user_empresa_id() from public, anon;
revoke execute on function public.is_programador() from public, anon;
revoke execute on function public.is_empresa_admin(uuid) from public, anon;
revoke execute on function public.is_empresa_staff(uuid) from public, anon;
revoke execute on function public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text, text, boolean
) from public, authenticated;
revoke execute on function public.aprovar_solicitacao_empresa(uuid)
  from public, anon;
revoke execute on function public.rejeitar_solicitacao_empresa(uuid)
  from public, anon;
revoke execute on function public.obter_estatisticas_programador()
  from public, anon;
revoke execute on function public.criar_utilizador_staff(text, text, text, text)
  from public, anon;
revoke execute on function public.aprovar_cliente_seguro(uuid)
  from public, anon;

grant execute on function public.current_user_empresa_id() to authenticated;
grant execute on function public.is_programador() to authenticated;
grant execute on function public.is_empresa_admin(uuid) to authenticated;
grant execute on function public.is_empresa_staff(uuid) to authenticated;
grant execute on function public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text, text, boolean
) to anon, authenticated;
grant execute on function public.aprovar_solicitacao_empresa(uuid)
  to authenticated;
grant execute on function public.rejeitar_solicitacao_empresa(uuid)
  to authenticated;
grant execute on function public.obter_estatisticas_programador()
  to authenticated;
grant execute on function public.criar_utilizador_staff(text, text, text, text)
  to authenticated, service_role;
grant execute on function public.aprovar_cliente_seguro(uuid)
  to authenticated;

drop trigger if exists validar_empresa_da_linha on public.profiles;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.profiles
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.clientes;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.clientes
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.solicitacoes_adesao;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.solicitacoes_adesao
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.tarifas;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.tarifas
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.solicitacoes_eliminacao;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.solicitacoes_eliminacao
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.pedidos_alteracao;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.pedidos_alteracao
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.lixeira;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.lixeira
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.faturas;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.faturas
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.leituras;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.leituras
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.faturas_anexadas;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.faturas_anexadas
  for each row execute function public.validar_empresa_da_linha();
drop trigger if exists validar_empresa_da_linha on public.comprovativos;
create trigger validar_empresa_da_linha
  before insert or update or delete on public.comprovativos
  for each row execute function public.validar_empresa_da_linha();
