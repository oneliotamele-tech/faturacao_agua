-- Raise the per-image cap to 50 MiB and read both Storage metadata size keys.
update storage.buckets
set file_size_limit = 52428800
where id in ('faturas', 'contadores', 'comprovativos');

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
  v_tamanho_text text;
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

  v_tamanho_text := coalesce(
    nullif(new.metadata ->> 'size', ''),
    nullif(new.metadata ->> 'contentLength', '')
  );
  if coalesce(v_tamanho_text, '') !~ '^[0-9]+([.][0-9]+)?$' then
    raise exception 'Não foi possível determinar o tamanho do ficheiro.';
  end if;

  v_bytes := v_tamanho_text::numeric;
  if v_bytes <= 0 then
    raise exception 'O ficheiro está vazio ou tem um tamanho inválido.';
  end if;

  if v_bytes > 52428800 then
    raise exception 'O limite por ficheiro é 50 MB. Reduza o tamanho e tente novamente.';
  end if;

  select estado
  into v_estado
  from public.empresas
  where id = v_empresa_id
  for update;

  if not found or v_estado <> 'ativa' then
    raise exception 'Não é possível carregar ficheiros para uma empresa inativa ou pausada.';
  end if;

  select coalesce(sum(
    case
      when coalesce(
        nullif(o.metadata ->> 'size', ''),
        nullif(o.metadata ->> 'contentLength', ''),
        ''
      ) ~ '^[0-9]+([.][0-9]+)?$'
        then coalesce(
          nullif(o.metadata ->> 'size', ''),
          nullif(o.metadata ->> 'contentLength', '')
        )::numeric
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

create or replace function public.validar_upload_operacional(
  p_bucket text,
  p_tamanho_bytes bigint
)
returns boolean
language plpgsql
security definer
set search_path = public, storage, pg_temp
as $$
declare
  v_empresa_id uuid;
  v_estado text;
  v_usado numeric;
begin
  if auth.uid() is null then
    raise exception 'É necessário iniciar sessão para enviar ficheiros.';
  end if;

  if p_bucket not in ('comprovativos', 'contadores', 'faturas') then
    raise exception 'Bucket de ficheiros inválido.';
  end if;

  if p_tamanho_bytes is null or p_tamanho_bytes <= 0 then
    raise exception 'A imagem está vazia ou tem um tamanho inválido.';
  end if;

  if p_tamanho_bytes > 52428800 then
    raise exception 'O limite por imagem é 50 MB. Reduza o tamanho e tente novamente.';
  end if;

  select p.empresa_id, e.estado
  into v_empresa_id, v_estado
  from public.profiles p
  join public.empresas e on e.id = p.empresa_id
  where p.id = auth.uid()
    and p.role in ('admin', 'colaborador', 'client');

  if not found or v_empresa_id is null then
    raise exception 'A conta não está associada a uma empresa ativa.';
  end if;

  if v_estado <> 'ativa' then
    raise exception 'A empresa está pausada ou em eliminação e não aceita uploads.';
  end if;

  select coalesce(sum(
    case
      when coalesce(
        nullif(o.metadata ->> 'size', ''),
        nullif(o.metadata ->> 'contentLength', ''),
        ''
      ) ~ '^[0-9]+([.][0-9]+)?$'
        then coalesce(
          nullif(o.metadata ->> 'size', ''),
          nullif(o.metadata ->> 'contentLength', '')
        )::numeric
      else 0
    end
  ), 0)
  into v_usado
  from storage.objects o
  join public.profiles p
    on p.id::text = split_part(o.name, '/', 1)
  where p.empresa_id = v_empresa_id
    and o.bucket_id in ('comprovativos', 'contadores', 'faturas');

  if v_usado + p_tamanho_bytes > 1073741824 then
    raise exception 'A empresa atingiu o limite de armazenamento de 1 GB.';
  end if;

  return true;
end;
$$;

revoke all on function public.validar_upload_operacional(text, bigint)
  from public, anon;
grant execute on function public.validar_upload_operacional(text, bigint)
  to authenticated;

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
      when coalesce(
        nullif(o.metadata ->> 'size', ''),
        nullif(o.metadata ->> 'contentLength', ''),
        ''
      ) ~ '^[0-9]+([.][0-9]+)?$'
        then coalesce(
          nullif(o.metadata ->> 'size', ''),
          nullif(o.metadata ->> 'contentLength', '')
        )::numeric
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
    'max_ficheiro_bytes', 52428800
  );
end;
$$;

revoke all on function public.obter_uso_pacote_empresa()
  from public, anon;
grant execute on function public.obter_uso_pacote_empresa()
  to authenticated;
