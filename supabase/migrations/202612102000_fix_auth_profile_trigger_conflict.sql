-- Auth cria automaticamente um perfil pendente pelo trigger
-- on_auth_user_created. Ao provisionar uma conta, converter apenas esse perfil
-- pendente em perfil da empresa em vez de inserir a mesma chave novamente.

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
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_nome text := btrim(coalesce(p_nome, ''));
  v_telefone text := nullif(btrim(coalesce(p_telefone, '')), '');
  v_role text := lower(btrim(coalesce(p_role, '')));
  v_uid uuid;
  v_linhas integer;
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

  if exists (
    select 1
    from public.profiles
    where empresa_id = v_empresa_id
      and lower(btrim(email)) = v_email
  ) then
    raise exception 'Este email já está associado a uma conta desta empresa.';
  end if;

  select u.id
  into v_uid
  from auth.users u
  where lower(btrim(u.email)) = v_email
  limit 1;

  if v_uid is not null then
    if exists (
      select 1
      from public.profiles
      where id = v_uid
        and role = 'programador'
    ) then
      raise exception 'Não é permitido alterar a conta do programador.';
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
    v_email, extensions.crypt(v_senha, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}',
    jsonb_build_object('nome', v_nome, 'telefone', v_telefone),
    now(), now(), '', '', '', '', '', '', '', ''
  ) returning id into v_uid;

  insert into public.profiles (
    id, role, nome, telefone, email, empresa_id
  ) values (
    v_uid, v_role, v_nome, v_telefone, v_email, v_empresa_id
  )
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      empresa_id = excluded.empresa_id
  where profiles.role = 'pendente'
    and profiles.empresa_id is null;

  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    raise exception 'Não foi possível converter o perfil pendente da nova conta.';
  end if;

  return v_email;
end;
$$;

revoke all on function public.criar_utilizador_staff(text, text, text, text)
  from public, anon;
grant execute on function public.criar_utilizador_staff(text, text, text, text)
  to authenticated, service_role;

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
  v_uid uuid;
  v_linhas integer;
  v_tipo text;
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

  v_email := lower(btrim(coalesce(v_sol.email, '')));
  if v_email = '' or position('@' in v_email) < 2 then
    raise exception 'O pedido não tem um email válido.';
  end if;

  if exists (
    select 1
    from public.profiles
    where empresa_id = v_empresa_id
      and lower(btrim(email)) = v_email
  ) then
    raise exception 'Este email já está associado a uma conta desta empresa.';
  end if;

  v_tipo := coalesce(v_sol.tipo_conta, 'client');
  if v_tipo not in ('client', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;

  select u.id
  into v_uid
  from auth.users u
  where lower(btrim(u.email)) = v_email
  limit 1;

  if v_uid is not null then
    if exists (
      select 1
      from public.profiles
      where id = v_uid
        and role = 'programador'
    ) then
      raise exception 'Não é permitido alterar a conta do programador.';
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
    v_email, extensions.crypt(v_senha, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}',
    jsonb_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
    now(), now(), '', '', '', '', '', '', '', ''
  ) returning id into v_uid;

  insert into public.profiles (
    id, role, nome, telefone, email, empresa_id
  ) values (
    v_uid, v_tipo, v_sol.nome, v_sol.telefone, v_email, v_empresa_id
  )
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      empresa_id = excluded.empresa_id
  where profiles.role = 'pendente'
    and profiles.empresa_id is null;

  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    raise exception 'Não foi possível converter o perfil pendente da nova conta.';
  end if;

  if v_tipo = 'client' then
    insert into public.clientes (
      profile_id, nome, email, codigo_cliente, endereco,
      latitude, longitude, empresa_id
    ) values (
      v_uid, v_sol.nome, v_email,
      'CLI-' || to_char(now(), 'YYYYMMDDHH24MISS'),
      v_sol.endereco, v_sol.latitude, v_sol.longitude, v_empresa_id
    );
  end if;

  update public.solicitacoes_adesao
  set estado = 'aprovado'
  where id = p_solicitacao_id;

  return v_email;
end;
$$;

revoke all on function public.aprovar_cliente_seguro(uuid)
  from public, anon;
grant execute on function public.aprovar_cliente_seguro(uuid)
  to authenticated, service_role;
