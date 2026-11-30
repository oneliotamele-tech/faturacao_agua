alter table public.clientes
  add column if not exists nome text,
  add column if not exists email text;

update public.clientes c
set
  nome = coalesce(p.nome, c.nome, 'Cliente sem nome'),
  email = coalesce(p.email, u.email, c.email)
from public.profiles p
left join auth.users u on u.id = p.id
where c.profile_id = p.id;

update public.profiles p
set nome = 'Orfidia'
from auth.users u
where p.id = u.id
  and lower(u.email) = 'orfidiatamele@gmail.com';

update public.clientes c
set nome = 'Orfidia',
    email = 'orfidiatamele@gmail.com'
from auth.users u
where c.profile_id = u.id
  and lower(u.email) = 'orfidiatamele@gmail.com';

create or replace function public.aprovar_cliente(p_solicitacao_id uuid)
returns text
language plpgsql
security definer
as $function$
declare
  v_sol record;
  v_novo_user_id uuid;
  v_senha_provisoria text := '123456';
begin
  if not is_admin() then
    raise exception 'Apenas administradores podem aprovar.';
  end if;

  select * into v_sol
  from solicitacoes_adesao
  where id = p_solicitacao_id;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token,
    reauthentication_token
  ) values (
    '00000000-0000-0000-0000-000000000000',
    uuid_generate_v4(),
    'authenticated',
    'authenticated',
    v_sol.email,
    crypt(v_senha_provisoria, gen_salt('bf')),
    now(),
    '{"provider":"email","providers":["email"]}',
    json_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
    now(),
    now(),
    '', '', '', '', '', '', '', ''
  ) returning id into v_novo_user_id;

  update public.profiles
  set role = coalesce(v_sol.tipo_conta, 'client'),
      nome = v_sol.nome,
      telefone = v_sol.telefone,
      email = v_sol.email
  where id = v_novo_user_id;

  if coalesce(v_sol.tipo_conta, 'client') = 'client' then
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

  return v_senha_provisoria;
end;
$function$;
