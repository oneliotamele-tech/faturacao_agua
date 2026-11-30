create or replace function public.aprovar_cliente_seguro(p_solicitacao_id uuid)
returns text
language plpgsql
security definer
set search_path = public, auth, extensions
as $function$
declare
  v_sol record;
  v_novo_user_id uuid;
  v_user_existente uuid;
  v_senha_aleatoria text := encode(extensions.gen_random_bytes(32), 'hex');
  v_tipo_conta text;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem aprovar.';
  end if;

  select *
  into v_sol
  from public.solicitacoes_adesao
  where id = p_solicitacao_id
  for update;

  if not found then
    raise exception 'Pedido de adesão não encontrado.';
  end if;

  if v_sol.estado <> 'pendente' then
    raise exception 'Este pedido já foi processado.';
  end if;

  if coalesce(trim(v_sol.email), '') = '' then
    raise exception 'O pedido não tem um email válido.';
  end if;

  v_tipo_conta := coalesce(v_sol.tipo_conta, 'client');

  select u.id
  into v_user_existente
  from auth.users u
  where lower(u.email) = lower(v_sol.email)
  limit 1;

  if v_user_existente is not null then
    v_novo_user_id := v_user_existente;
    update auth.users
    set email_confirmed_at = coalesce(email_confirmed_at, now()),
        raw_app_meta_data =
          coalesce(raw_app_meta_data, '{}'::jsonb)
          || jsonb_build_object('role', v_tipo_conta),
        raw_user_meta_data =
          coalesce(raw_user_meta_data, '{}'::jsonb)
          || jsonb_build_object(
            'nome', v_sol.nome,
            'telefone', v_sol.telefone
          ),
        updated_at = now()
    where id = v_novo_user_id;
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
      v_sol.email,
      extensions.crypt(v_senha_aleatoria, extensions.gen_salt('bf')),
      now(),
      '{"provider":"email","providers":["email"]}',
      json_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
      now(),
      now(),
      '', '', '', '', '', '', '', ''
    ) returning id into v_novo_user_id;
  end if;

  insert into public.profiles (id, role, nome, telefone, email)
  values (
    v_novo_user_id,
    v_tipo_conta,
    v_sol.nome,
    v_sol.telefone,
    v_sol.email
  )
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email;

  if v_tipo_conta = 'client' then
    insert into public.clientes (
      profile_id,
      nome,
      email,
      codigo_cliente,
      endereco,
      latitude,
      longitude
    ) values (
      v_novo_user_id,
      v_sol.nome,
      v_sol.email,
      'CLI-' || to_char(now(), 'YYYYMMDDHH24MISS'),
      v_sol.endereco,
      v_sol.latitude,
      v_sol.longitude
    );
  end if;

  update public.solicitacoes_adesao
  set estado = 'aprovado'
  where id = p_solicitacao_id;

  return v_sol.email;
end;
$function$;

revoke all on function public.aprovar_cliente_seguro(uuid) from public, anon;
grant execute on function public.aprovar_cliente_seguro(uuid) to authenticated;

drop function if exists public.aprovar_cliente(uuid);
