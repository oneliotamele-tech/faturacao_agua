-- =============================================================================
-- Correções de integridade após o endurecimento de segurança
--
-- - Reforça a RPC de leitura/fatura (consumo é coluna gerada).
-- - Um comprovativo só pode ser submetido para faturas pendentes/rejeitadas.
-- - A decisão de eliminação exige uma decisão booleana explícita.
-- =============================================================================

create or replace function public.registar_leitura_e_fatura(
  p_cliente_id uuid,
  p_leitura_actual numeric,
  p_foto_url text,
  p_ocr_raw text default null,
  p_corrigido_manual boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_anterior numeric;
  v_consumo numeric;
  v_tarifa numeric;
  v_leitura_id uuid;
  v_fatura_id uuid;
  v_numero text;
begin
  if not (
    public.is_admin()
    or public.current_profile_role() = 'colaborador'
    or exists (
      select 1
      from public.clientes
      where id = p_cliente_id
        and profile_id = auth.uid()
    )
  ) then
    raise exception 'Sem permissão para este cliente';
  end if;

  if p_leitura_actual is null or p_leitura_actual < 0 then
    raise exception 'Leitura inválida.';
  end if;

  if p_foto_url is null or btrim(p_foto_url) = '' then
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

  select leitura_actual into v_anterior
  from public.leituras
  where cliente_id = p_cliente_id
  order by data_leitura desc
  limit 1;

  v_anterior := coalesce(v_anterior, 0);

  if p_leitura_actual < v_anterior then
    raise exception 'Leitura atual (%) inferior à anterior (%)',
      p_leitura_actual, v_anterior;
  end if;

  v_consumo := p_leitura_actual - v_anterior;

  select preco_por_m3 into v_tarifa
  from public.tarifas
  where ativo
  order by vigente_desde desc
  limit 1;

  if v_tarifa is null then
    raise exception 'Nenhuma tarifa ativa configurada';
  end if;

  -- A coluna consumo é gerada (leitura_actual - leitura_anterior).
  insert into public.leituras (
    cliente_id, leitura_anterior, leitura_actual,
    foto_contador_url, ocr_raw_value, corrigido_manual
  ) values (
    p_cliente_id, v_anterior, p_leitura_actual,
    p_foto_url, p_ocr_raw, p_corrigido_manual
  ) returning id into v_leitura_id;

  v_numero := 'FT-' || to_char(now(), 'YYYY') || '-' ||
              lpad(nextval('public.fatura_seq')::text, 6, '0');

  insert into public.faturas (
    cliente_id, leitura_id, numero_fatura, valor,
    consumo, tarifa_aplicada, estado,
    data_emissao, data_vencimento
  ) values (
    p_cliente_id, v_leitura_id, v_numero, v_consumo * v_tarifa,
    v_consumo, v_tarifa, 'pendente',
    now(), (now() + interval '15 days')::date
  ) returning id into v_fatura_id;

  return v_fatura_id;
end;
$$;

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

  select f.estado into v_fatura_estado
  from public.faturas f
  where f.id = p_fatura_id
  for update;

  if not found then
    raise exception 'Fatura não encontrada.';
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

create or replace function public.decidir_eliminacao_registo(
  p_pedido_id uuid,
  p_aprovado boolean,
  p_motivo text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pedido record;
  v_uid uuid := auth.uid();
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem decidir pedidos de eliminação.';
  end if;

  if p_aprovado is null then
    raise exception 'Decisão de eliminação inválida.';
  end if;

  select *
  into v_pedido
  from public.solicitacoes_eliminacao
  where id = p_pedido_id
  for update;

  if not found then
    raise exception 'Pedido de eliminação não encontrado.';
  end if;

  if v_pedido.estado <> 'pendente' then
    raise exception 'Este pedido já foi processado.';
  end if;

  if p_aprovado then
    if v_pedido.entidade = 'faturas' then
      delete from public.faturas
      where id = v_pedido.registo_id;

      if not found then
        raise exception 'A fatura já não existe.';
      end if;
    elsif v_pedido.entidade = 'leituras' then
      if exists (
        select 1
        from public.faturas
        where leitura_id = v_pedido.registo_id
      ) then
        raise exception
          'Esta leitura tem uma fatura associada. Elimine primeiro a fatura.';
      end if;

      delete from public.leituras
      where id = v_pedido.registo_id;

      if not found then
        raise exception 'A leitura já não existe.';
      end if;
    end if;
  end if;

  update public.solicitacoes_eliminacao
  set estado = case when p_aprovado then 'aprovada' else 'rejeitada' end,
      decidido_por = v_uid,
      decidido_em = now(),
      motivo_decisao = nullif(left(coalesce(trim(p_motivo), ''), 500), '')
  where id = p_pedido_id;
end;
$$;
