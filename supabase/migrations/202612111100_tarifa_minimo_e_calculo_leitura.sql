-- =============================================================================
-- Tarifa da água: preço por m³, valor mínimo da fatura e cálculo da leitura.
--
-- Regras do operador:
--  * 1 m³ custa o `preco_por_m3` da tarifa ativa da empresa (padrão 65,00 MZN);
--  * a fatura nunca fica abaixo do `valor_minimo` (padrão 365,00 MZN);
--  * exemplo: leitura anterior 10 e leitura atual 25
--      → consumo 15 m³ → 15 × 65,00 = 975,00 MZN.
--
-- O que esta migração faz:
--  1. acrescenta `tarifas.valor_minimo` (default 365,00) e garante uma tarifa
--     ativa (65,00 / 365,00) em todas as empresas que ainda não têm nenhuma;
--  2. cria `calcular_valor_fatura`, usada pelas escritas de faturas;
--  3. recria `registar_leitura_e_fatura` para gravar
--     `greatest(consumo × preço por m³, valor mínimo)` e criar a tarifa padrão
--     quando a empresa ainda não tem nenhuma;
--  4. cria `obter_tarifa_ativa` (leitura, usada pela app para mostrar o custo
--     antes de confirmar) e `definir_tarifa_ativa` (só administradores);
--  5. restringe a leitura/escrita de `tarifas` à empresa da conta.
--
-- As faturas já emitidas não são alteradas: a regra aplica-se às leituras
-- registadas depois desta migração.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- =============================================================================

-- 1. Valor mínimo da fatura ---------------------------------------------------
alter table public.tarifas
  add column if not exists valor_minimo numeric(10,2) not null default 365.00;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'tarifas_valor_minimo_check'
      and conrelid = 'public.tarifas'::regclass
  ) then
    alter table public.tarifas
      add constraint tarifas_valor_minimo_check check (valor_minimo >= 0);
  end if;
end;
$$;

comment on column public.tarifas.valor_minimo is
  'Valor mínimo da fatura em MZN. A fatura é greatest(consumo × preco_por_m3, valor_minimo).';

-- 2. Uma tarifa ativa por empresa (preço e mínimo padrão) ---------------------
insert into public.tarifas (
  nome, preco_por_m3, valor_minimo, ativo, vigente_desde, empresa_id
)
select 'Tarifa padrão', 65.00, 365.00, true, current_date, e.id
from public.empresas e
where not exists (
  select 1
  from public.tarifas t
  where t.empresa_id = e.id and t.ativo
);

-- 3. Cálculo único do valor da fatura -----------------------------------------
create or replace function public.calcular_valor_fatura(
  p_consumo numeric,
  p_preco_por_m3 numeric,
  p_valor_minimo numeric
)
returns numeric
language sql
immutable
as $$
  select round(
    greatest(
      coalesce(p_consumo, 0) * coalesce(p_preco_por_m3, 0),
      coalesce(p_valor_minimo, 0)
    ),
    2
  );
$$;

comment on function public.calcular_valor_fatura(numeric, numeric, numeric) is
  'Valor da fatura: consumo × preço por m³, nunca abaixo do valor mínimo.';

grant execute on function public.calcular_valor_fatura(numeric, numeric, numeric)
  to public, anon, authenticated, service_role;

-- 4. Registo da leitura e emissão da fatura com valor mínimo ------------------
create or replace function public.registar_leitura_e_fatura (
  p_cliente_id       uuid,
  p_leitura_actual   numeric,
  p_foto_url         text,
  p_ocr_raw          text    DEFAULT NULL::text,
  p_corrigido_manual boolean DEFAULT false
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
declare
  v_actual numeric;
  v_anterior numeric;
  v_consumo numeric;
  v_empresa_id uuid;
  v_tarifa numeric;
  v_minimo numeric;
  v_valor numeric;
  v_leitura_id uuid;
  v_fatura_id uuid;
  v_numero text;
begin
  -- VERIFICAÇÃO DE SEGURANÇA RESTAURADA
  if not (
    is_admin()
    or exists (
      select 1 from clientes
      where id = p_cliente_id and profile_id = auth.uid()
    )
  ) then
    raise exception 'Sem permissão para este cliente';
  end if;

  if p_leitura_actual is null then
    raise exception 'Indique a leitura do contador';
  end if;

  -- A coluna é numeric(10,2); arredondar aqui mantém o consumo gravado na
  -- leitura igual ao consumo faturado.
  v_actual := round(p_leitura_actual, 2);
  if v_actual < 0 then
    raise exception 'Leitura inválida (%)', p_leitura_actual;
  end if;

  select empresa_id into v_empresa_id
  from clientes
  where id = p_cliente_id;

  if v_empresa_id is null then
    raise exception 'Cliente sem empresa associada';
  end if;

  select leitura_actual into v_anterior
  from leituras
  where cliente_id = p_cliente_id
  order by data_leitura desc, id desc
  limit 1;

  v_anterior := coalesce(v_anterior, 0);

  if v_actual < v_anterior then
    raise exception 'Leitura atual (%) inferior à anterior (%)',
      v_actual, v_anterior;
  end if;

  v_consumo := v_actual - v_anterior;

  -- Tarifa ativa da empresa. Se a empresa ainda não tiver tarifa, é criada a
  -- tarifa padrão para a leitura não ficar bloqueada.
  select preco_por_m3, coalesce(valor_minimo, 0)
    into v_tarifa, v_minimo
  from tarifas
  where ativo and empresa_id = v_empresa_id
  order by vigente_desde desc
  limit 1;

  if v_tarifa is null then
    insert into tarifas (
      nome, preco_por_m3, valor_minimo, ativo, vigente_desde, empresa_id
    ) values (
      'Tarifa padrão', 65.00, 365.00, true, current_date, v_empresa_id
    )
    returning preco_por_m3, valor_minimo into v_tarifa, v_minimo;
  end if;

  v_valor := calcular_valor_fatura(v_consumo, v_tarifa, v_minimo);

  insert into leituras (
    cliente_id, leitura_anterior, leitura_actual,
    foto_contador_url, ocr_raw_value, corrigido_manual
  ) values (
    p_cliente_id, v_anterior, v_actual,
    p_foto_url, p_ocr_raw, p_corrigido_manual
  ) returning id into v_leitura_id;

  v_numero := 'FT-' || to_char(now(),'YYYY') || '-' ||
              lpad(nextval('fatura_seq')::text, 6, '0');

  insert into faturas (
    cliente_id, leitura_id, numero_fatura, valor,
    consumo, tarifa_aplicada, estado,
    data_emissao, data_vencimento
  ) values (
    p_cliente_id, v_leitura_id, v_numero, v_valor,
    v_consumo, v_tarifa, 'pendente',
    now(), (now() + interval '15 days')::date
  ) returning id into v_fatura_id;

  return v_fatura_id;
end;
$function$;

-- 5. Tarifa ativa da empresa (leitura, usada pela app) ------------------------
create or replace function public.obter_tarifa_ativa()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public
as $$
declare
  v_empresa_id uuid := public.current_user_empresa_id();
  v_tarifa public.tarifas%rowtype;
begin
  select *
    into v_tarifa
  from public.tarifas
  where ativo
    and empresa_id is not distinct from v_empresa_id
  order by vigente_desde desc
  limit 1;

  if v_tarifa.id is null then
    return jsonb_build_object(
      'configurada', false,
      'nome', 'Tarifa padrão',
      'preco_por_m3', 65.00,
      'valor_minimo', 365.00
    );
  end if;

  return jsonb_build_object(
    'configurada', true,
    'id', v_tarifa.id,
    'nome', v_tarifa.nome,
    'preco_por_m3', v_tarifa.preco_por_m3,
    'valor_minimo', v_tarifa.valor_minimo,
    'vigente_desde', v_tarifa.vigente_desde,
    'empresa_id', v_tarifa.empresa_id
  );
end;
$$;

comment on function public.obter_tarifa_ativa() is
  'Tarifa ativa da empresa da conta; devolve a tarifa padrão (65,00/365,00) quando não existe.';

revoke all on function public.obter_tarifa_ativa() from public, anon;
grant execute on function public.obter_tarifa_ativa()
  to authenticated, service_role;

-- 6. Alteração da tarifa pelo administrador ----------------------------------
create or replace function public.definir_tarifa_ativa(
  p_preco_por_m3 numeric,
  p_valor_minimo numeric default 365.00,
  p_nome text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.current_user_empresa_id();
  v_preco numeric := round(coalesce(p_preco_por_m3, -1), 2);
  v_minimo numeric := round(coalesce(p_valor_minimo, -1), 2);
  v_id uuid;
begin
  if not public.is_admin() then
    raise exception 'Apenas o administrador da empresa pode alterar a tarifa.';
  end if;

  if v_empresa_id is null then
    raise exception 'A conta não está associada a uma empresa.';
  end if;

  if v_preco <= 0 then
    raise exception 'Indique um preço por m³ maior que zero.';
  end if;

  if v_minimo < 0 then
    raise exception 'Indique um valor mínimo igual ou superior a zero.';
  end if;

  update public.tarifas
  set ativo = false
  where ativo and empresa_id = v_empresa_id;

  insert into public.tarifas (
    nome, preco_por_m3, valor_minimo, ativo, vigente_desde, empresa_id
  ) values (
    coalesce(
      nullif(btrim(p_nome), ''),
      'Tarifa ' || to_char(current_date, 'DD/MM/YYYY')
    ),
    v_preco,
    v_minimo,
    true,
    current_date,
    v_empresa_id
  )
  returning id into v_id;

  return v_id;
end;
$$;

comment on function public.definir_tarifa_ativa(numeric, numeric, text) is
  'Cria a nova tarifa ativa da empresa e desativa a anterior (só administradores).';

revoke all on function public.definir_tarifa_ativa(numeric, numeric, text)
  from public, anon;
grant execute on function public.definir_tarifa_ativa(numeric, numeric, text)
  to authenticated, service_role;

-- 7. Isolamento da tarifa por empresa ----------------------------------------
drop policy if exists tarifas_select_all on public.tarifas;
drop policy if exists tarifas_select_tenant on public.tarifas;
create policy tarifas_select_tenant on public.tarifas
  for select
  to authenticated
  using (
    empresa_id = public.current_user_empresa_id()
    or public.is_programador()
  );

drop policy if exists tarifas_admin_all on public.tarifas;
drop policy if exists tarifas_admin_tenant on public.tarifas;
create policy tarifas_admin_tenant on public.tarifas
  for all
  to authenticated
  using (
    public.is_admin()
    and empresa_id = public.current_user_empresa_id()
  )
  with check (
    public.is_admin()
    and empresa_id = public.current_user_empresa_id()
  );
