-- One package only: 300 MZN, up to 2 admins, 3 collaborators, 50 clients,
-- 1 GiB of company files, with a 10 MiB maximum per uploaded file.

create or replace function public.validar_limites_pacote_contas()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_estado text;
  v_maximo integer;
  v_existentes integer;
  v_nome_limite text;
begin
  if tg_op = 'UPDATE'
     and old.role is not distinct from new.role
     and old.empresa_id is not distinct from new.empresa_id then
    return new;
  end if;

  if new.role not in ('admin', 'colaborador', 'client') then
    return new;
  end if;
  if new.empresa_id is null then
    raise exception 'Uma conta do pacote tem de estar associada a uma empresa.';
  end if;

  select estado into v_estado
  from public.empresas
  where id = new.empresa_id
  for update;
  if not found or v_estado <> 'ativa' then
    raise exception 'Não é possível adicionar contas a uma empresa inativa ou pausada.';
  end if;

  v_maximo := case new.role
    when 'admin' then 2
    when 'colaborador' then 3
    when 'client' then 50
  end;
  v_nome_limite := case new.role
    when 'admin' then 'administradores'
    when 'colaborador' then 'colaboradores'
    when 'client' then 'clientes'
  end;

  select count(*)::integer into v_existentes
  from public.profiles p
  where p.empresa_id = new.empresa_id
    and p.role = new.role
    and p.id <> new.id
    and not exists (
      select 1
      from public.solicitacoes_eliminacao_conta d
      where d.profile_id = p.id
        and d.estado = 'arquivada'
    );

  if v_existentes >= v_maximo then
    raise exception 'Limite do pacote atingido: máximo de % % por empresa.',
      v_maximo, v_nome_limite;
  end if;

  return new;
end;
$$;

revoke all on function public.validar_limites_pacote_contas()
  from public, anon, authenticated;

drop trigger if exists validar_limites_pacote_contas on public.profiles;
create trigger validar_limites_pacote_contas
  before insert or update on public.profiles
  for each row
  execute function public.validar_limites_pacote_contas();

create or replace function public.validar_limite_storage_pacote()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid_text text;
  v_empresa_id uuid;
  v_estado text;
  v_bytes numeric;
  v_usado numeric;
begin
  if new.bucket_id not in ('comprovativos', 'contadores', 'faturas') then
    return new;
  end if;

  v_uid_text := split_part(new.name, '/', 1);
  if v_uid_text !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'O ficheiro tem de estar associado à conta que o enviou.';
  end if;

  select p.empresa_id, e.estado
  into v_empresa_id, v_estado
  from public.profiles p
  join public.empresas e on e.id = p.empresa_id
  where p.id = v_uid_text::uuid;
  if v_empresa_id is null or v_estado <> 'ativa' then
    raise exception 'Não é possível carregar ficheiros para uma empresa inativa ou pausada.';
  end if;

  if coalesce(new.metadata ->> 'size', '') !~ '^[0-9]+([.][0-9]+)?$' then
    raise exception 'Não foi possível determinar o tamanho do ficheiro.';
  end if;
  v_bytes := (new.metadata ->> 'size')::numeric;
  if v_bytes <= 0 then
    raise exception 'O ficheiro está vazio ou tem um tamanho inválido.';
  end if;
  if v_bytes > 10485760 then
    raise exception 'O limite por ficheiro é 10 MB. Reduza o tamanho e tente novamente.';
  end if;

  select estado into v_estado
  from public.empresas
  where id = v_empresa_id
  for update;
  if not found or v_estado <> 'ativa' then
    raise exception 'Não é possível carregar ficheiros para uma empresa inativa ou pausada.';
  end if;

  select coalesce(sum(
    case
      when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
        then (o.metadata ->> 'size')::numeric
      else 0
    end
  ), 0)
  into v_usado
  from storage.objects o
  join public.profiles p
    on p.id::text = split_part(o.name, '/', 1)
  where p.empresa_id = v_empresa_id
    and o.bucket_id in ('comprovativos', 'contadores', 'faturas')
    and (
      tg_op <> 'UPDATE'
      or o.id <> new.id
    );

  if v_usado + v_bytes > 1073741824 then
    raise exception 'Limite de armazenamento do pacote atingido (1 GB). Apague ficheiros desnecessários ou contacte o programador.';
  end if;

  return new;
end;
$$;

revoke all on function public.validar_limite_storage_pacote()
  from public, anon, authenticated;

drop trigger if exists validar_limite_storage_pacote on storage.objects;
create trigger validar_limite_storage_pacote
  before insert or update on storage.objects
  for each row
  execute function public.validar_limite_storage_pacote();

create or replace function public.obter_uso_pacote_empresa()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa_id uuid := public.current_user_empresa_id();
  v_admins integer;
  v_colaboradores integer;
  v_clientes integer;
  v_storage_bytes bigint;
begin
  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador de uma empresa ativa pode consultar o pacote.';
  end if;

  select
    count(*) filter (where p.role = 'admin')::integer,
    count(*) filter (where p.role = 'colaborador')::integer,
    count(*) filter (where p.role = 'client')::integer
  into v_admins, v_colaboradores, v_clientes
  from public.profiles p
  where p.empresa_id = v_empresa_id
    and not exists (
      select 1
      from public.solicitacoes_eliminacao_conta d
      where d.profile_id = p.id
        and d.estado = 'arquivada'
    );

  select coalesce(sum(
    case
      when (o.metadata ->> 'size') ~ '^[0-9]+([.][0-9]+)?$'
        then (o.metadata ->> 'size')::numeric
      else 0
    end
  ), 0)::bigint
  into v_storage_bytes
  from storage.objects o
  join public.profiles p
    on p.id::text = split_part(o.name, '/', 1)
  where p.empresa_id = v_empresa_id
    and o.bucket_id in ('comprovativos', 'contadores', 'faturas');

  return jsonb_build_object(
    'pacote', 'único',
    'preco_mzn', 300,
    'administradores', coalesce(v_admins, 0),
    'max_administradores', 2,
    'colaboradores', coalesce(v_colaboradores, 0),
    'max_colaboradores', 3,
    'clientes', coalesce(v_clientes, 0),
    'max_clientes', 50,
    'storage_bytes', coalesce(v_storage_bytes, 0),
    'max_storage_bytes', 1073741824,
    'max_ficheiro_bytes', 10485760
  );
end;
$$;

revoke all on function public.obter_uso_pacote_empresa()
  from public, anon;
grant execute on function public.obter_uso_pacote_empresa()
  to authenticated;
