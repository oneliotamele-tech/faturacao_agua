-- The shared tenant trigger is attached to tables without a `role` column.
-- Only inspect the role when handling a profile row.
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
  if tg_op = 'INSERT'
     and tg_table_name = 'profiles'
     and to_jsonb(new) ->> 'role' = 'pendente'
     and to_jsonb(new) ->> 'empresa_id' is null then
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
