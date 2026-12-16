-- =============================================================================
-- Corrige o erro `record "old" has no field "empresa_id"` (SQLSTATE 42703).
--
-- Contexto:
--  * O trigger `validar_empresa_da_linha` está ligado a tabelas que NÃO têm a
--    coluna `empresa_id`: `faturas`, `leituras`, `faturas_anexadas` e
--    `comprovativos` (a empresa é derivada do cliente/fatura).
--  * A verificação final de imutabilidade da empresa do perfil lia
--    `old.empresa_id` / `new.empresa_id` dentro de uma condição que é sempre
--    avaliada. Em PL/pgSQL a expressão é analisada quando a instrução corre,
--    pelo que o campo inexistente rebentava mesmo sem entrar no ramo.
--  * Resultado: qualquer escrita nessas quatro tabelas falhava — por exemplo
--    confirmar uma leitura em «Foto do Contador», que chama a RPC
--    `registar_leitura_e_fatura` e insere em `leituras` + `faturas`:
--        Falha ao processar: PostgresException(message: record "old" has no
--        field "empresa_id", code: 42703, ...)
--
-- Correção:
--  * As leituras de `empresa_id` do perfil passam a ser feitas por `to_jsonb`,
--    que devolve NULL em vez de falhar quando o campo não existe.
--  * O resto da lógica mantém-se intacta: mesmas validações de empresa para
--    perfis/clientes/tarifas/pedidos/lixeira, mesmas mensagens de erro e a
--    derivação da empresa via `cliente_id` / `fatura_id`.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- =============================================================================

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
  v_old jsonb := '{}'::jsonb;
  v_new jsonb := '{}'::jsonb;
begin
  if tg_op in ('UPDATE', 'DELETE') then
    v_old := to_jsonb(old);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_new := to_jsonb(new);
  end if;

  if tg_op = 'INSERT'
     and tg_table_name = 'profiles'
     and v_new ->> 'role' = 'pendente'
     and v_new ->> 'empresa_id' is null then
    return new;
  end if;

  if auth.uid() is null or public.is_programador() then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  -- A empresa é lida através de jsonb: nem todas as tabelas com este trigger
  -- têm a coluna `empresa_id` (faturas, leituras, anexos e comprovativos).
  if tg_op = 'DELETE' then
    if tg_table_name in ('profiles', 'clientes', 'tarifas',
                         'solicitacoes_adesao', 'solicitacoes_eliminacao',
                         'pedidos_alteracao', 'lixeira') then
      v_empresa_id := (v_old ->> 'empresa_id')::uuid;
    elsif tg_table_name in ('faturas', 'leituras', 'faturas_anexadas') then
      v_cliente_id := (v_old ->> 'cliente_id')::uuid;
    elsif tg_table_name = 'comprovativos' then
      v_fatura_id := (v_old ->> 'fatura_id')::uuid;
    end if;
  else
    if tg_table_name in ('profiles', 'clientes', 'tarifas',
                         'solicitacoes_adesao', 'solicitacoes_eliminacao',
                         'pedidos_alteracao', 'lixeira') then
      v_empresa_id := (v_new ->> 'empresa_id')::uuid;
    elsif tg_table_name in ('faturas', 'leituras', 'faturas_anexadas') then
      v_cliente_id := (v_new ->> 'cliente_id')::uuid;
    elsif tg_table_name = 'comprovativos' then
      v_fatura_id := (v_new ->> 'fatura_id')::uuid;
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

  if tg_op = 'UPDATE' and tg_table_name = 'profiles' then
    if v_old ->> 'empresa_id' is not null
       and v_old ->> 'empresa_id' is distinct from v_new ->> 'empresa_id' then
      raise exception 'A empresa de um perfil não pode ser alterada.';
    end if;
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

comment on function public.validar_empresa_da_linha() is
  'Garante que cada escrita fica dentro da empresa da conta; lê empresa_id via '
  'jsonb porque nem todas as tabelas alvo têm essa coluna.';
