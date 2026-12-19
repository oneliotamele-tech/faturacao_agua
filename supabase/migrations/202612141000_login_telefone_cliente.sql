-- ============================================================================
-- Entrada na conta por número de telefone (exclusivo de clientes) e
-- autorização do administrador para o cliente alterar a password.
--
-- Regras do operador:
--  * o cliente, ao criar a conta, escolhe entrar com email (recomendado) ou
--    com número de telefone; colaboradores/administradores continuam só com
--    email;
--  * a conta é sempre aprovada pelo administrador da empresa;
--  * para contas de telefone, depois de aprovadas, o cliente que tenta entrar
--    (telefone + qualquer password) ou toca em "Esqueci-me da password" é
--    levado diretamente ao ecrã de definição da nova password — não há
--    código nem email;
--  * o administrador tem um botão no registo do cliente que autoriza a
--    alteração da password durante 10 minutos; passado esse tempo sem
--    alteração, só um novo clique reabre a autorização;
--  * a password é guardada em `auth.users` tal como nas contas normais; o
--    "login por telefone" usa um email interno determinístico
--    (`tel.<dígitos>@telefone.faturacaoagua.mz`) que nunca recebe correio e
--    não é mostrado ao cliente.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

-- 1. Colunas -----------------------------------------------------------------
alter table public.profiles
  add column if not exists metodo_login text not null default 'email';
alter table public.profiles
  add column if not exists password_alteracao_solicitada_em timestamptz;
alter table public.profiles
  add column if not exists password_alteracao_solicitada_por uuid
    references public.profiles(id) on delete set null;

alter table public.solicitacoes_adesao
  add column if not exists metodo_login text not null default 'email';

comment on column public.profiles.metodo_login is
  'Como a conta entra: email (todos os perfis) ou telefone (apenas clientes).';
comment on column public.profiles.password_alteracao_solicitada_em is
  'Momento em que o administrador autorizou o cliente a alterar a password. A autorização vale 10 minutos.';
comment on column public.profiles.password_alteracao_solicitada_por is
  'Administrador que autorizou a última alteração de password do cliente.';
comment on column public.solicitacoes_adesao.metodo_login is
  'Método de entrada escolhido pelo cliente no pedido de adesão (email ou telefone).';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_metodo_login_check'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_metodo_login_check
      check (metodo_login in ('email', 'telefone'));
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'profiles_metodo_login_cliente_check'
      and conrelid = 'public.profiles'::regclass
  ) then
    alter table public.profiles
      add constraint profiles_metodo_login_cliente_check
      check (metodo_login <> 'telefone' or role = 'client');
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'solicitacoes_adesao_metodo_login_check'
      and conrelid = 'public.solicitacoes_adesao'::regclass
  ) then
    alter table public.solicitacoes_adesao
      add constraint solicitacoes_adesao_metodo_login_check
      check (metodo_login in ('email', 'telefone'));
  end if;
end;
$$;

-- 2. Telefone normalizado e email interno -------------------------------------
create or replace function public.normalizar_telefone_login(p_telefone text)
returns text
language sql
immutable
set search_path = public, pg_temp
as $$
  select nullif(
    regexp_replace(
      regexp_replace(
        regexp_replace(coalesce(p_telefone, ''), '[^0-9]', '', 'g'),
        '^00',
        ''
      ),
      '^258(?=.{9})',
      ''
    ),
    ''
  )
$$;

comment on function public.normalizar_telefone_login(text) is
  'Devolve apenas os dígitos do telefone, sem indicativo (ex.: +258 84 123 4567 -> 841234567).';

create or replace function public.email_interno_telefone(p_telefone text)
returns text
language sql
immutable
set search_path = public, pg_temp
as $$
  select case
    when public.normalizar_telefone_login(p_telefone) is null then null
    else 'tel.'
      || public.normalizar_telefone_login(p_telefone)
      || '@telefone.faturacaoagua.mz'
  end
$$;

comment on function public.email_interno_telefone(text) is
  'Email técnico usado em auth.users para contas de cliente que entram por telefone. Nunca recebe correio.';

-- Um número de telefone só pode identificar uma conta de cliente.
create unique index if not exists profiles_telefone_login_key
  on public.profiles (public.normalizar_telefone_login(telefone))
  where metodo_login = 'telefone';

revoke all on function public.normalizar_telefone_login(text)
  from public, anon;
revoke all on function public.email_interno_telefone(text)
  from public, anon;
grant execute on function public.normalizar_telefone_login(text)
  to anon, authenticated, service_role;
grant execute on function public.email_interno_telefone(text)
  to anon, authenticated, service_role;

-- 3. Pedido de adesão: escolha do método de entrada -------------------------
drop function if exists public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text,
  text, boolean, numeric
);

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
  p_solicitar_empresa boolean default false,
  p_leitura_inicial numeric default null,
  p_metodo_login text default 'email'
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
  v_email text := nullif(lower(btrim(coalesce(p_email, ''))), '');
  v_tipo text := coalesce(p_tipo_conta, '');
  v_metodo text := lower(btrim(coalesce(nullif(p_metodo_login, ''), 'email')));
  v_telefone text := nullif(btrim(coalesce(p_telefone, '')), '');
  v_telefone_digits text := public.normalizar_telefone_login(p_telefone);
begin
  if v_metodo not in ('email', 'telefone') then
    raise exception 'Método de entrada inválido.';
  end if;

  if v_tipo not in ('client', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;

  if v_nome_empresa is null or btrim(coalesce(p_nome, '')) = ''
     or btrim(coalesce(p_endereco, '')) = ''
     or coalesce(btrim(p_documento_url), '') = '' then
    raise exception 'Preencha os campos obrigatórios e anexe o documento.';
  end if;

  if v_metodo = 'email' then
    if v_email is null or position('@' in v_email) < 2 then
      raise exception 'Preencha os campos obrigatórios e anexe o documento.';
    end if;
  else
    -- Entrada por telefone: exclusiva de clientes; nunca para pedidos de
    -- criação de empresa (essa conta será administradora).
    if v_tipo <> 'client' or coalesce(p_solicitar_empresa, false) then
      raise exception 'A entrada por número de telefone é exclusiva dos clientes.';
    end if;
    if v_telefone_digits is null
       or length(v_telefone_digits) < 9
       or length(v_telefone_digits) > 15 then
      raise exception 'Indique um número de telefone válido (mínimo 9 dígitos).';
    end if;
  end if;

  -- Email de contacto (opcional quando a entrada é por telefone).
  if v_email is not null
     and (position('@' in v_email) < 2
          or position('.' in split_part(v_email, '@', 2)) < 2) then
    raise exception 'O email indicado não é válido.';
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

  if p_leitura_inicial is not null and p_leitura_inicial < 0 then
    raise exception 'A leitura da fatura anterior não pode ser negativa.';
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
      v_nome_empresa, btrim(p_nome), v_email, v_telefone,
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

  if v_metodo = 'telefone' then
    if exists (
      select 1 from public.profiles p
      where p.empresa_id = v_empresa.id
        and p.metodo_login = 'telefone'
        and public.normalizar_telefone_login(p.telefone) = v_telefone_digits
    ) then
      raise exception 'Este número de telefone já está associado a uma conta desta empresa.';
    end if;
    if exists (
      select 1 from public.solicitacoes_adesao s
      where s.empresa_id = v_empresa.id
        and s.estado = 'pendente'
        and s.metodo_login = 'telefone'
        and public.normalizar_telefone_login(s.telefone) = v_telefone_digits
    ) then
      raise exception 'Já existe um pedido pendente com este número de telefone.';
    end if;
    if exists (
      select 1 from auth.users u
      where lower(u.email) = public.email_interno_telefone(v_telefone_digits)
    ) then
      raise exception 'Este número de telefone já está associado a outra conta.';
    end if;
  end if;

  insert into public.solicitacoes_adesao (
    nome, telefone, email, endereco, latitude, longitude,
    documento_url, tipo_conta, estado, empresa_id, leitura_inicial,
    metodo_login
  ) values (
    btrim(p_nome), coalesce(v_telefone, ''), coalesce(v_email, ''),
    btrim(p_endereco), p_latitude, p_longitude, p_documento_url, v_tipo,
    'pendente', v_empresa.id, p_leitura_inicial, v_metodo
  )
  returning id into v_solicitacao_id;

  return jsonb_build_object('estado', 'aguarda_admin', 'id', v_solicitacao_id);
end;
$$;

revoke execute on function public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text,
  text, boolean, numeric, text
) from public, authenticated;
grant execute on function public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text,
  text, boolean, numeric, text
) to anon, authenticated;

-- 4. Aprovação: contas de telefone ficam com a alteração de password aberta ---
create or replace function public.aprovar_cliente_seguro(p_solicitacao_id uuid)
returns text
language plpgsql
security definer
set search_path = public, auth, extensions, pg_temp
as $$
declare
  v_sol public.solicitacoes_adesao%rowtype;
  v_empresa_id uuid := public.current_user_empresa_id();
  v_email text;
  v_login_email text;
  v_metodo text;
  v_telefone_digits text;
  v_uid uuid;
  v_linhas integer;
  v_tipo text;
  v_abrir_alteracao boolean := false;
  v_senha text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador da empresa pode aprovar.';
  end if;

  select *
  into v_sol
  from public.solicitacoes_adesao
  where id = p_solicitacao_id
  for update;

  if not found or v_sol.estado <> 'pendente' then
    raise exception 'Pedido inexistente ou já processado.';
  end if;

  if v_sol.empresa_id <> v_empresa_id then
    raise exception 'Este pedido pertence a outra empresa.';
  end if;

  v_tipo := coalesce(v_sol.tipo_conta, 'client');
  if v_tipo not in ('client', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;

  v_metodo := coalesce(
    nullif(lower(btrim(coalesce(v_sol.metodo_login, ''))), ''),
    'email'
  );
  if v_metodo not in ('email', 'telefone') then
    raise exception 'Método de entrada inválido.';
  end if;
  if v_metodo = 'telefone' and v_tipo <> 'client' then
    raise exception 'A entrada por número de telefone é exclusiva dos clientes.';
  end if;

  v_email := nullif(lower(btrim(coalesce(v_sol.email, ''))), '');

  if v_metodo = 'telefone' then
    v_telefone_digits := public.normalizar_telefone_login(v_sol.telefone);
    if v_telefone_digits is null
       or length(v_telefone_digits) < 9
       or length(v_telefone_digits) > 15 then
      raise exception 'O pedido não tem um número de telefone válido.';
    end if;
    v_login_email := public.email_interno_telefone(v_telefone_digits);
    -- Depois de aprovada, a conta de telefone entra logo na janela de 10
    -- minutos para o cliente definir a password.
    v_abrir_alteracao := true;

    if exists (
      select 1 from public.profiles p
      where p.empresa_id = v_empresa_id
        and p.metodo_login = 'telefone'
        and public.normalizar_telefone_login(p.telefone) = v_telefone_digits
    ) then
      raise exception 'Este número de telefone já está associado a uma conta desta empresa.';
    end if;
  else
    if v_email is null or position('@' in v_email) < 2 then
      raise exception 'O pedido não tem um email válido.';
    end if;
    v_login_email := v_email;

    if exists (
      select 1
      from public.profiles p
      where p.empresa_id = v_empresa_id
        and coalesce(p.metodo_login, 'email') = 'email'
        and lower(btrim(coalesce(p.email, ''))) = v_email
    ) then
      raise exception 'Este email já está associado a uma conta desta empresa.';
    end if;
  end if;

  if v_email is not null
     and (position('@' in v_email) < 2
          or position('.' in split_part(v_email, '@', 2)) < 2) then
    raise exception 'O email de contacto do pedido não é válido.';
  end if;

  select u.id
  into v_uid
  from auth.users u
  where lower(btrim(u.email)) = v_login_email
  limit 1;

  if v_uid is not null then
    if exists (
      select 1
      from public.profiles p
      where p.id = v_uid
        and p.role = 'programador'
    ) then
      raise exception 'Não é permitido alterar a conta do programador.';
    end if;

    if v_metodo = 'telefone' then
      raise exception 'Este número de telefone já está associado a outra conta.';
    end if;
    raise exception 'Este email já está associado a uma conta noutra empresa.';
  end if;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token,
    reauthentication_token
  ) values (
    '00000000-0000-0000-0000-000000000000',
    extensions.uuid_generate_v4(), 'authenticated', 'authenticated',
    v_login_email, extensions.crypt(v_senha, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}',
    jsonb_build_object(
      'nome', v_sol.nome,
      'telefone', v_sol.telefone,
      'metodo_login', v_metodo
    ),
    now(), now(), '', '', '', '', '', '', '', ''
  ) returning id into v_uid;

  insert into public.profiles (
    id, role, nome, telefone, email, empresa_id, metodo_login,
    password_alteracao_solicitada_em
  ) values (
    v_uid, v_tipo, v_sol.nome, v_sol.telefone, v_email, v_empresa_id,
    v_metodo,
    case when v_abrir_alteracao then now() end
  )
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      empresa_id = excluded.empresa_id,
      metodo_login = excluded.metodo_login,
      password_alteracao_solicitada_em =
        excluded.password_alteracao_solicitada_em,
      password_alteracao_solicitada_por = null
  where profiles.role = 'pendente'
    and profiles.empresa_id is null;

  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    raise exception 'Não foi possível converter o perfil pendente da nova conta.';
  end if;

  if v_tipo = 'client' then
    insert into public.clientes (
      profile_id, nome, email, codigo_cliente, endereco,
      latitude, longitude, empresa_id, leitura_inicial
    ) values (
      v_uid, v_sol.nome, v_email,
      'CLI-' || to_char(now(), 'YYYYMMDDHH24MISS'),
      v_sol.endereco, v_sol.latitude, v_sol.longitude, v_empresa_id,
      v_sol.leitura_inicial
    );
  end if;

  update public.solicitacoes_adesao
  set estado = 'aprovado'
  where id = p_solicitacao_id;

  -- Contas de telefone devolvem o número (sem @) para o painel não tentar
  -- enviar email; as contas de email devolvem o email como antes.
  if v_metodo = 'telefone' then
    return v_telefone_digits;
  end if;

  return v_email;
end;
$$;

revoke all on function public.aprovar_cliente_seguro(uuid)
  from public, anon;
grant execute on function public.aprovar_cliente_seguro(uuid)
  to authenticated, service_role;

-- 5. Estado de entrada (usado pelo ecrã de login e "Esqueci-me da password") -
-- Deve poder ser chamada sem sessão: só devolve se existe conta para o email
-- ou número indicado e se o administrador abriu a janela de alteração.
create or replace function public.estado_entrada_cliente(p_identificador text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_ident text := lower(btrim(coalesce(p_identificador, '')));
  v_digits text;
  v_perfil public.profiles%rowtype;
  v_expira timestamptz;
  v_alterar boolean := false;
begin
  if v_ident = '' then
    return jsonb_build_object('existe', false);
  end if;

  if position('@' in v_ident) > 0 then
    select p.*
    into v_perfil
    from public.profiles p
    where p.empresa_id is not null
      and coalesce(p.metodo_login, 'email') = 'email'
      and lower(btrim(coalesce(p.email, ''))) = v_ident
    order by p.created_at
    limit 1;
  else
    v_digits := public.normalizar_telefone_login(v_ident);
    if v_digits is null then
      return jsonb_build_object('existe', false);
    end if;

    select p.*
    into v_perfil
    from public.profiles p
    where p.empresa_id is not null
      and p.role = 'client'
      and p.metodo_login = 'telefone'
      and public.normalizar_telefone_login(p.telefone) = v_digits
    order by p.created_at
    limit 1;
  end if;

  if not found then
    return jsonb_build_object('existe', false);
  end if;

  v_expira := v_perfil.password_alteracao_solicitada_em + interval '10 minutes';
  v_alterar := v_perfil.role = 'client'
    and not coalesce(v_perfil.pausado, false)
    and not coalesce(public.perfil_com_eliminacao_bloqueada(v_perfil.id), false)
    and v_perfil.password_alteracao_solicitada_em is not null
    and v_expira > now();

  return jsonb_build_object(
    'existe', true,
    'metodo_login', coalesce(v_perfil.metodo_login, 'email'),
    'alterar_password', v_alterar,
    'expira_em', case when v_alterar then v_expira end,
    'pausado', coalesce(v_perfil.pausado, false)
  );
end;
$$;

comment on function public.estado_entrada_cliente(text) is
  'Indica se existe conta para o email/telefone e se a alteração de password está autorizada (10 minutos).';

revoke all on function public.estado_entrada_cliente(text)
  from public;
grant execute on function public.estado_entrada_cliente(text)
  to anon, authenticated, service_role;

-- 6. Definir a nova password (sem sessão) ------------------------------------
-- Só funciona dentro dos 10 minutos autorizados pelo administrador; ao
-- definir a password a autorização é consumida (fica anulada).
create or replace function public.definir_password_cliente(
  p_identificador text,
  p_password text
)
returns boolean
language plpgsql
security definer
set search_path = public, auth, extensions, pg_temp
as $$
declare
  v_ident text := lower(btrim(coalesce(p_identificador, '')));
  v_digits text;
  v_password text := coalesce(p_password, '');
  v_perfil public.profiles%rowtype;
  v_login_email text;
  v_expira timestamptz;
  v_linhas integer;
begin
  if length(v_password) < 6
     or v_password !~ '[[:lower:]]'
     or v_password !~ '[[:upper:]]'
     or v_password !~ '[[:digit:]]'
     or v_password !~ '[^[:alnum:][:space:]]' then
    raise exception
      'A password deve ter pelo menos 6 caracteres e incluir letras maiúsculas e minúsculas, um número e um símbolo.';
  end if;

  if v_ident = '' then
    raise exception 'Indique o email ou o número de telefone da conta.';
  end if;

  if position('@' in v_ident) > 0 then
    select p.*
    into v_perfil
    from public.profiles p
    where p.role = 'client'
      and coalesce(p.metodo_login, 'email') = 'email'
      and lower(btrim(coalesce(p.email, ''))) = v_ident
    order by p.created_at
    limit 1
    for update;
    v_login_email := v_ident;
  else
    v_digits := public.normalizar_telefone_login(v_ident);
    if v_digits is null then
      raise exception 'Não existe uma conta de cliente com esse número de telefone.';
    end if;

    select p.*
    into v_perfil
    from public.profiles p
    where p.role = 'client'
      and p.metodo_login = 'telefone'
      and public.normalizar_telefone_login(p.telefone) = v_digits
    order by p.created_at
    limit 1
    for update;
    v_login_email := public.email_interno_telefone(v_digits);
  end if;

  if not found then
    raise exception 'Não existe uma conta de cliente com esses dados.';
  end if;

  if coalesce(v_perfil.pausado, false) then
    raise exception 'A sua conta está pausada. Contacte o administrador da empresa.';
  end if;

  if coalesce(public.perfil_com_eliminacao_bloqueada(v_perfil.id), false) then
    raise exception 'A conta está num processo de eliminação e não pode ser alterada.';
  end if;

  v_expira := v_perfil.password_alteracao_solicitada_em + interval '10 minutes';
  if v_perfil.password_alteracao_solicitada_em is null or v_expira <= now() then
    raise exception
      'A autorização para alterar a password expirou. Peça ao administrador da empresa para autorizar novamente.';
  end if;

  update auth.users
  set encrypted_password =
        extensions.crypt(v_password, extensions.gen_salt('bf')),
      updated_at = now()
  where id = v_perfil.id;
  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    raise exception 'Não foi possível atualizar a password da conta.';
  end if;

  update public.profiles
  set password_alteracao_solicitada_em = null,
      password_alteracao_solicitada_por = null
  where id = v_perfil.id;

  insert into public.historico_atividade (
    tabela, acao, registo_id, referencia, utilizador_id,
    utilizador_nome, utilizador_email, utilizador_perfil
  ) values (
    'auth', 'password_change', v_perfil.id::text,
    'Password definida pelo cliente (autorização do administrador)',
    v_perfil.id, v_perfil.nome,
    coalesce(v_perfil.email, v_login_email), v_perfil.role
  );

  return true;
end;
$$;

comment on function public.definir_password_cliente(text, text) is
  'Define a password do cliente dentro da janela de 10 minutos autorizada pelo administrador.';

revoke all on function public.definir_password_cliente(text, text)
  from public;
grant execute on function public.definir_password_cliente(text, text)
  to anon, authenticated, service_role;

-- 7. Administrador autoriza a alteração (janela de 10 minutos) --------------
create or replace function public.solicitar_alteracao_password_cliente(
  p_profile_id uuid
)
returns timestamptz
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_admin_id uuid := auth.uid();
  v_empresa_id uuid := public.current_user_empresa_id();
  v_alvo public.profiles%rowtype;
begin
  if v_admin_id is null
     or v_empresa_id is null
     or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador da empresa pode autorizar a alteração de password.';
  end if;

  if p_profile_id is null then
    raise exception 'Conta inválida.';
  end if;

  select *
  into v_alvo
  from public.profiles
  where id = p_profile_id
  for update;

  if not found or v_alvo.empresa_id is distinct from v_empresa_id then
    raise exception 'Conta não encontrada nesta empresa.';
  end if;

  if v_alvo.role <> 'client' then
    raise exception 'A autorização de alteração de password só existe para clientes.';
  end if;

  if coalesce(public.perfil_com_eliminacao_bloqueada(p_profile_id), false) then
    raise exception 'A conta está num processo de eliminação e não pode ser alterada.';
  end if;

  update public.profiles
  set password_alteracao_solicitada_em = now(),
      password_alteracao_solicitada_por = v_admin_id
  where id = p_profile_id;

  return now() + interval '10 minutes';
end;
$$;

comment on function public.solicitar_alteracao_password_cliente(uuid) is
  'Autoriza o cliente a definir uma nova password durante 10 minutos. Devolve o fim da autorização.';

revoke all on function public.solicitar_alteracao_password_cliente(uuid)
  from public, anon;
grant execute on function public.solicitar_alteracao_password_cliente(uuid)
  to authenticated, service_role;







