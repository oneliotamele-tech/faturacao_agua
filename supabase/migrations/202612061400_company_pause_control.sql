-- Reversible company access pause controlled by the programmer.

alter table public.empresas
  drop constraint if exists empresas_estado_check;
alter table public.empresas
  add constraint empresas_estado_check
  check (estado in (
    'ativa',
    'pausada',
    'eliminacao_pendente',
    'arquivada'
  ));

create or replace function public.alterar_estado_acesso_empresa(
  p_empresa_id uuid,
  p_pausada boolean
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_estado text;
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode pausar ou reativar empresas.';
  end if;
  if p_empresa_id is null or p_pausada is null then
    raise exception 'Empresa ou ação inválida.';
  end if;

  select estado into v_estado
  from public.empresas
  where id = p_empresa_id
  for update;
  if not found then
    raise exception 'Empresa não encontrada.';
  end if;

  if p_pausada then
    if v_estado <> 'ativa' then
      raise exception 'Só é possível pausar uma empresa ativa.';
    end if;
    update public.empresas set estado = 'pausada' where id = p_empresa_id;
    return 'pausada';
  end if;

  if v_estado <> 'pausada' then
    raise exception 'Só é possível reativar uma empresa pausada.';
  end if;
  update public.empresas set estado = 'ativa' where id = p_empresa_id;
  return 'ativa';
end;
$$;

revoke all on function public.alterar_estado_acesso_empresa(uuid, boolean)
  from public, anon;
grant execute on function public.alterar_estado_acesso_empresa(uuid, boolean)
  to authenticated;
