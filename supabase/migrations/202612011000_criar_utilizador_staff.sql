-- -----------------------------------------------------------------------------
-- Criação de contas de equipa (administrador/colaborador) pelo dashboard admin.
--
-- Antes desta migração apenas existia `aprovar_cliente_seguro`, que respeita
-- `solicitacoes_adesao.tipo_conta` (limitado a `client` e `colaborador` pela
-- constraint `solicitacoes_adesao_tipo_conta_check`). Não havia forma segura de
-- um administrador criar outro administrador sem usar a `service_role`.
--
-- A função é `security definer`, valida `public.is_admin()` e só aceita os
-- papéis `admin` e `colaborador`; devolve o email para a aplicação poder enviar
-- o pedido de definição de senha (`resetPasswordForEmail`).
-- -----------------------------------------------------------------------------
create or replace function public.criar_utilizador_staff (
  p_nome text,
  p_email text,
  p_telefone text,
  p_role text
)
  returns text
  language plpgsql
  security definer
  set search_path to 'public', 'auth', 'extensions'
  as $function$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_nome text := trim(coalesce(p_nome, ''));
  v_telefone text := nullif(trim(coalesce(p_telefone, '')), '');
  v_role text := lower(trim(coalesce(p_role, '')));
  v_user_id uuid;
  v_user_existente uuid;
  v_senha_aleatoria text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem criar contas de equipa.';
  end if;

  if v_role not in ('admin', 'colaborador') then
    raise exception 'Tipo de conta inválido: %. Use admin ou colaborador.', p_role;
  end if;

  if v_nome = '' then
    raise exception 'O nome é obrigatório.';
  end if;

  if v_email = '' or position('@' in v_email) <= 1 then
    raise exception 'O email é obrigatório e tem de ser válido.';
  end if;

  select u.id
  into v_user_existente
  from auth.users u
  where lower(u.email) = v_email
  limit 1;

  if v_user_existente is not null then
    v_user_id := v_user_existente;
    update auth.users
    set email_confirmed_at = coalesce(email_confirmed_at, now()),
        raw_app_meta_data =
          coalesce(raw_app_meta_data, '{}'::jsonb)
          || jsonb_build_object('role', v_role),
        raw_user_meta_data =
          coalesce(raw_user_meta_data, '{}'::jsonb)
          || jsonb_build_object('nome', v_nome, 'telefone', v_telefone),
        updated_at = now()
    where id = v_user_id;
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
      extensions.crypt(v_senha_aleatoria, extensions.gen_salt('bf')),
      now(),
      '{"provider":"email","providers":["email"]}',
      json_build_object('nome', v_nome, 'telefone', v_telefone),
      now(),
      now(),
      '', '', '', '', '', '', '', ''
    ) returning id into v_user_id;
  end if;

  insert into public.profiles (id, role, nome, telefone, email)
  values (v_user_id, v_role, v_nome, v_telefone, v_email)
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email;

  return v_email;
end;
$function$;

revoke all on function public.criar_utilizador_staff(text, text, text, text)
  from public, anon;
grant execute on function public.criar_utilizador_staff(text, text, text, text)
  to authenticated, service_role;

comment on function public.criar_utilizador_staff(text, text, text, text) is
  'Cria/atualiza contas de equipa (admin ou colaborador). Apenas administradores; devolve o email.';
