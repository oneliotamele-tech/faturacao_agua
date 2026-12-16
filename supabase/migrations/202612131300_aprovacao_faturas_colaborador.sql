-- ============================================================================
-- Aprovação de faturas geradas por colaboradores e pedidos de cliente
--
-- Regras:
--  * o colaborador pode sugerir um novo cliente; o pedido fica pendente para
--    aprovação do administrador da empresa;
--  * uma leitura/fatura registada por um colaborador fica pendente de
--    aprovação (`faturas.aprovacao_estado = 'pendente'`) e aparece no
--    separador Pendentes até o administrador decidir;
--  * leituras registadas pelo administrador ou pelo próprio cliente continuam
--    a ser aprovadas automaticamente;
--  * uma fatura só pode receber comprovativo de pagamento depois de aprovada;
--  * uma leitura rejeitada não é usada como leitura anterior na próxima
--    leitura do contador.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

-- 1. Estado de aprovação das faturas -----------------------------------------
alter table public.faturas
  add column if not exists aprovacao_estado text not null default 'aprovada';
alter table public.faturas
  add column if not exists aprovacao_decidida_por uuid
    references public.profiles(id) on delete set null;
alter table public.faturas
  add column if not exists aprovacao_decidida_em timestamptz;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'faturas_aprovacao_estado_check'
      and conrelid = 'public.faturas'::regclass
  ) then
    alter table public.faturas
      add constraint faturas_aprovacao_estado_check
      check (aprovacao_estado in ('pendente', 'aprovada', 'rejeitada'));
  end if;
end;
$$;

comment on column public.faturas.aprovacao_estado is
  'Estado de aprovação da fatura gerada pela leitura: pendente, aprovada ou rejeitada.';
comment on column public.faturas.aprovacao_decidida_por is
  'Administrador que aprovou ou rejeitou a fatura gerada por um colaborador.';
comment on column public.faturas.aprovacao_decidida_em is
  'Data em que a fatura foi aprovada ou rejeitada pelo administrador.';

create index if not exists faturas_aprovacao_pendente_idx
  on public.faturas (cliente_id, data_emissao desc)
  where aprovacao_estado = 'pendente';

-- 2. Pedidos de adesão enviados pelo colaborador -----------------------------
-- O colaborador sugere clientes da própria empresa; a linha entra sempre como
-- pedido pendente e só o administrador a aprova. A política existente continua
-- a cobrir o administrador.
drop policy if exists solicitacoes_adesao_insert_colaborador_tenant
  on public.solicitacoes_adesao;
create policy solicitacoes_adesao_insert_colaborador_tenant
  on public.solicitacoes_adesao
  for insert to authenticated
  with check (
    public.conta_autenticada_ativa()
    and public.current_profile_role() = 'colaborador'
    and empresa_id = public.current_user_empresa_id()
    and coalesce(estado, 'pendente') = 'pendente'
    and coalesce(tipo_conta, 'client') = 'client'
  );

-- 3. Visibilidade das faturas ------------------------------------------------
-- O cliente só vê faturas já aprovadas; administrador e colaborador da empresa
-- continuam a ver também as pendentes/rejeitadas para poderem decidir.
drop policy if exists faturas_select_tenant on public.faturas;
create policy faturas_select_tenant on public.faturas
  for select to authenticated
  using (
    public.conta_autenticada_ativa()
    and exists (
      select 1 from public.clientes c
      where c.id = faturas.cliente_id
        and (
          (
            c.profile_id = auth.uid()
            and faturas.aprovacao_estado = 'aprovada'
          )
          or (
            c.empresa_id = public.current_user_empresa_id()
            and public.current_profile_role() in ('admin', 'colaborador')
          )
        )
    )
  );

-- 4. Decisão do administrador sobre a fatura gerada por um colaborador ------
create or replace function public.decidir_aprovacao_fatura(
  p_fatura_id uuid,
  p_aprovada boolean
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_fatura public.faturas%rowtype;
  v_empresa_id uuid;
begin
  if not public.conta_autenticada_ativa() then
    raise exception 'A sua conta está pausada ou sem acesso.';
  end if;

  if p_fatura_id is null or p_aprovada is null then
    raise exception 'Fatura ou decisão inválida.';
  end if;

  select * into v_fatura
  from public.faturas
  where id = p_fatura_id
  for update;

  if not found then
    raise exception 'Fatura não encontrada.';
  end if;

  select c.empresa_id into v_empresa_id
  from public.clientes c
  where c.id = v_fatura.cliente_id;

  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador da empresa pode aprovar leituras.';
  end if;

  if v_fatura.aprovacao_estado <> 'pendente' then
    raise exception 'Esta fatura já foi aprovada ou rejeitada.';
  end if;

  update public.faturas
  set aprovacao_estado = case
        when p_aprovada then 'aprovada'
        else 'rejeitada'
      end,
      aprovacao_decidida_por = auth.uid(),
      aprovacao_decidida_em = now()
  where id = p_fatura_id;
end;
$$;

comment on function public.decidir_aprovacao_fatura(uuid, boolean) is
  'O administrador da empresa aprova ou rejeita uma fatura gerada por um colaborador.';

revoke all on function public.decidir_aprovacao_fatura(uuid, boolean)
  from public, anon;
grant execute on function public.decidir_aprovacao_fatura(uuid, boolean)
  to authenticated;

-- 5. Registo da leitura: leitura do colaborador fica pendente de aprovação ----
create or replace function public.registar_leitura_e_fatura (
  p_cliente_id       uuid,
  p_leitura_actual   numeric,
  p_foto_url         text,
  p_ocr_raw          text    DEFAULT NULL::text,
  p_corrigido_manual boolean DEFAULT false,
  p_leitura_inicial  numeric DEFAULT NULL::numeric
)
  returns uuid
  language plpgsql
  security definer
  set search_path to 'public', 'storage'
  as $function$
declare
  v_actual numeric;
  v_anterior numeric;
  v_inicial numeric;
  v_tem_leitura boolean;
  v_consumo numeric;
  v_empresa_id uuid;
  v_cliente_profile_id uuid;
  v_role text := public.current_profile_role();
  v_aprovacao text;
  v_user_empresa_id uuid := public.current_user_empresa_id();
  v_tarifa numeric;
  v_minimo numeric;
  v_valor numeric;
  v_leitura_id uuid;
  v_fatura_id uuid;
  v_numero text;
begin
  if not public.conta_autenticada_ativa() then
    raise exception 'A sua conta está pausada ou sem acesso.';
  end if;

  v_aprovacao := case
    when v_role = 'colaborador' then 'pendente'
    else 'aprovada'
  end;

  -- `for update` bloqueia o cliente durante o registo: duas leituras
  -- simultâneas não conseguem fixar leituras iniciais diferentes.
  select empresa_id, leitura_inicial, profile_id
    into v_empresa_id, v_inicial, v_cliente_profile_id
  from public.clientes
  where id = p_cliente_id
  for update;

  if not found or v_empresa_id is null then
    raise exception 'Cliente sem empresa associada.';
  end if;

  -- O colaborador só pode registar em clientes da sua empresa. O cliente só
  -- pode registar no próprio contador; o administrador tem de ser da empresa.
  if not (
    public.is_empresa_admin(v_empresa_id)
    or (
      v_role = 'colaborador'
      and v_user_empresa_id = v_empresa_id
    )
    or v_cliente_profile_id = auth.uid()
  ) then
    raise exception 'Sem permissão para este cliente.';
  end if;

  if p_leitura_actual is null then
    raise exception 'Indique a leitura do contador.';
  end if;

  if nullif(btrim(coalesce(p_foto_url, '')), '') is null then
    raise exception 'Foto do contador obrigatória.';
  end if;

  if not public.is_admin()
     and p_foto_url not like (auth.uid()::text || '/%') then
    raise exception 'Caminho de foto inválido.';
  end if;

  if not exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'contadores'
      and o.name = p_foto_url
  ) then
    raise exception 'A foto do contador não foi encontrada no storage.';
  end if;

  -- A coluna é numeric(10,2); arredondar aqui mantém o consumo gravado na
  -- leitura igual ao consumo faturado.
  v_actual := round(p_leitura_actual, 2);
  if v_actual < 0 then
    raise exception 'Leitura inválida (%)', p_leitura_actual;
  end if;

  -- Uma leitura rejeitada pelo administrador não conta como leitura anterior:
  -- a próxima leitura parte da última aprovada (ou da leitura inicial).
  select l.leitura_actual into v_anterior
  from public.leituras l
  left join public.faturas f on f.leitura_id = l.id
  where l.cliente_id = p_cliente_id
    and coalesce(f.aprovacao_estado, 'aprovada') <> 'rejeitada'
  order by l.data_leitura desc, l.id desc
  limit 1;
  v_tem_leitura := found;

  if not v_tem_leitura then
    -- Primeira fatura: o ponto de partida é a leitura da fatura anterior.
    if v_inicial is null and p_leitura_inicial is not null then
      v_inicial := round(p_leitura_inicial, 2);
      if v_inicial < 0 then
        raise exception 'Leitura da fatura anterior inválida (%)',
          p_leitura_inicial;
      end if;
      update public.clientes
      set leitura_inicial = v_inicial
      where id = p_cliente_id
        and leitura_inicial is null;
    end if;

    if v_inicial is null then
      raise exception
        'Indique a leitura da fatura anterior (m³) antes de registar a primeira fatura.';
    end if;

    v_anterior := v_inicial;
  elsif p_leitura_inicial is not null
        and v_inicial is not null
        and round(p_leitura_inicial, 2) <> v_inicial then
    raise exception
      'A leitura da fatura anterior já foi fixada em % m³ e não pode ser alterada.',
      v_inicial;
  end if;

  if v_actual < v_anterior then
    raise exception 'Leitura atual (%) inferior à anterior (%)',
      v_actual, v_anterior;
  end if;

  v_consumo := v_actual - v_anterior;
  -- Tarifa ativa da empresa. Se a empresa ainda não tiver tarifa, é criada a
  -- tarifa padrão para a leitura não ficar bloqueada.
  select preco_por_m3, coalesce(valor_minimo, 0)
    into v_tarifa, v_minimo
  from public.tarifas
  where ativo and empresa_id = v_empresa_id
  order by vigente_desde desc
  limit 1;

  if v_tarifa is null then
    insert into public.tarifas (
      nome, preco_por_m3, valor_minimo, ativo, vigente_desde, empresa_id
    ) values (
      'Tarifa padrão', 65.00, 365.00, true, current_date, v_empresa_id
    )
    returning preco_por_m3, valor_minimo into v_tarifa, v_minimo;
  end if;

  v_valor := public.calcular_valor_fatura(v_consumo, v_tarifa, v_minimo);

  insert into public.leituras (
    cliente_id, leitura_anterior, leitura_actual,
    foto_contador_url, ocr_raw_value, corrigido_manual
  ) values (
    p_cliente_id, v_anterior, v_actual,
    p_foto_url, p_ocr_raw, p_corrigido_manual
  ) returning id into v_leitura_id;

  v_numero := 'FT-' || to_char(now(),'YYYY') || '-' ||
              lpad(nextval('public.fatura_seq')::text, 6, '0');

  insert into public.faturas (
    cliente_id, leitura_id, numero_fatura, valor,
    consumo, tarifa_aplicada, estado, aprovacao_estado,
    data_emissao, data_vencimento
  ) values (
    p_cliente_id, v_leitura_id, v_numero, v_valor,
    v_consumo, v_tarifa, 'pendente', v_aprovacao,
    now(), (now() + interval '15 days')::date
  ) returning id into v_fatura_id;

  return v_fatura_id;
end;
$function$;

comment on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) is
  'Regista a leitura e emite a fatura. Leituras de colaboradores ficam pendentes de aprovação do administrador.';

revoke all on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) from public, anon;
grant execute on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) to authenticated, service_role;

-- 6. Comprovativo de pagamento só depois da aprovação ------------------------
create or replace function public.submeter_comprovativo(
  p_fatura_id uuid,
  p_ficheiro_url text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
  v_fatura_estado text;
  v_aprovacao_estado text;
begin
  if not (
    public.is_admin()
    or exists (
      select 1
      from public.faturas f
      join public.clientes c on c.id = f.cliente_id
      where f.id = p_fatura_id
        and c.profile_id = auth.uid()
    )
  ) then
    raise exception 'Sem permissão para esta fatura';
  end if;

  if p_ficheiro_url is null or btrim(p_ficheiro_url) = '' then
    raise exception 'Comprovativo obrigatório.';
  end if;

  -- Formato esperado: <uid>/<fatura_id>/<ficheiro>
  if not public.is_admin()
     and p_ficheiro_url not like (
       auth.uid()::text || '/' || p_fatura_id::text || '/%'
     ) then
    raise exception 'Caminho do comprovativo inválido.';
  end if;

  if not exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'comprovativos'
      and o.name = p_ficheiro_url
  ) then
    raise exception 'O comprovativo não foi encontrado no storage.';
  end if;

  select f.estado, f.aprovacao_estado
    into v_fatura_estado, v_aprovacao_estado
  from public.faturas f
  where f.id = p_fatura_id
  for update;

  if not found then
    raise exception 'Fatura não encontrada.';
  end if;

  if coalesce(v_aprovacao_estado, 'aprovada') <> 'aprovada' then
    raise exception
      'A fatura ainda aguarda aprovação do administrador.';
  end if;

  if v_fatura_estado not in ('pendente', 'rejeitado') then
    raise exception
      'Só é possível submeter comprovativo para faturas pendentes ou rejeitadas.';
  end if;

  insert into public.comprovativos (fatura_id, ficheiro_url)
  values (p_fatura_id, p_ficheiro_url)
  returning id into v_id;

  update public.faturas
  set estado = 'aguardando_confirmacao'
  where id = p_fatura_id;

  return v_id;
end;
$$;

comment on function public.submeter_comprovativo(uuid, text) is
  'Submete comprovativo próprio. A fatura tem de estar aprovada e pendente/rejeitada no pagamento.';

revoke all on function public.submeter_comprovativo(uuid, text)
  from public, anon;
grant execute on function public.submeter_comprovativo(uuid, text)
  to authenticated;