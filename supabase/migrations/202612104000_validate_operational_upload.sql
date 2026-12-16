-- Validate upload constraints through PostgREST before sending bytes to
-- Storage, so the app can display the specific database rejection.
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
      )
        ~ '^[0-9]+([.][0-9]+)?$'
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
