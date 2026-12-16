-- ============================================================================
-- Leitura inicial do cliente (m³ da fatura anterior).
--
-- Regras do operador:
--  * ao criar a conta do cliente pode indicar-se a leitura do contador na
--    fatura anterior (em m³); o campo é opcional;
--  * a primeira fatura de um cliente NÃO pode ser emitida sem essa leitura —
--    caso contrário o consumo começaria em zero e a fatura sairia errada;
--  * depois de a primeira leitura/fatura ser registada, o valor fica fixo
--    para clientes/colaboradores; a migração seguinte
--    (`202612131000_alteracao_leitura_inicial`) permite ao administrador
--    corrigi-lo e cria o fluxo de pedido/aprovação para os restantes perfis.
--
-- O que esta migração faz:
--  1. acrescenta `clientes.leitura_inicial` e `solicitacoes_adesao.leitura_inicial`
--     (com validação de valor não negativo);
--  2. cria um trigger que impede alterar `clientes.leitura_inicial` depois de
--     estar definida ou depois de existir alguma leitura do cliente (a
--     migração `202612131000` acrescenta a exceção para o administrador);
--  3. recria `aprovar_cliente_seguro` para copiar a leitura inicial do pedido
--     de adesão para o cliente criado;
--  4. recria `registar_leitura_e_fatura` com `p_leitura_inicial`: na primeira
--     leitura usa esse valor como leitura anterior (e guarda-o no cliente),
--     recusando o registo quando não existe leitura anterior conhecida.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

-- 1. Colunas ---------------------------------------------------------------
alter table public.clientes
  add column if not exists leitura_inicial numeric(10,2);

alter table public.solicitacoes_adesao
  add column if not exists leitura_inicial numeric(10,2);

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'clientes_leitura_inicial_check'
      and conrelid = 'public.clientes'::regclass
  ) then
    alter table public.clientes
      add constraint clientes_leitura_inicial_check
      check (leitura_inicial is null or leitura_inicial >= 0);
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conname = 'solicitacoes_adesao_leitura_inicial_check'
      and conrelid = 'public.solicitacoes_adesao'::regclass
  ) then
    alter table public.solicitacoes_adesao
      add constraint solicitacoes_adesao_leitura_inicial_check
      check (leitura_inicial is null or leitura_inicial >= 0);
  end if;
end;
$$;

comment on column public.clientes.leitura_inicial is
  'Leitura do contador (m³) na fatura anterior, usada como ponto de partida da primeira fatura. A migração 202612131000 permite a correção pelo administrador.';

comment on column public.solicitacoes_adesao.leitura_inicial is
  'Leitura do contador (m³) na fatura anterior indicada no pedido de adesão; é copiada para clientes na aprovação.';

-- 2. Imutabilidade da leitura inicial --------------------------------------
create or replace function public.proteger_leitura_inicial_cliente()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- Já fixada: nunca mais muda (nem por engano do administrador).
  if old.leitura_inicial is not null
     and new.leitura_inicial is distinct from old.leitura_inicial then
    raise exception
      'A leitura da fatura anterior (%) já foi registada e não pode ser alterada.',
      old.leitura_inicial;
  end if;

  -- Ainda não estava registada mas o cliente já tem faturas/leituras: também
  -- não pode ser definida agora (o consumo das faturas existentes dependia
  -- desse ponto de partida).
  if old.leitura_inicial is null
     and new.leitura_inicial is not null
     and exists (
       select 1
       from public.leituras
       where cliente_id = new.id
     ) then
    raise exception
      'A leitura da fatura anterior só pode ser indicada antes da primeira fatura.';
  end if;

  return new;
end;
$$;

drop trigger if exists clientes_proteger_leitura_inicial on public.clientes;
create trigger clientes_proteger_leitura_inicial
  before update on public.clientes
  for each row
  execute function public.proteger_leitura_inicial_cliente();

-- 3. Aprovação de adesões: copiar a leitura inicial para o cliente ---------
create or replace function public.aprovar_cliente_seguro(p_solicitacao_id uuid)
returns text
language plpgsql
security definer
set search_path = public, auth, extensions, pg_temp
as $$
declare
  v_sol public.solicitacoes_adesao%rowtype;
  v_empresa_id uuid := public.current_user_empresa_id();
  v_email text;
  v_uid uuid;
  v_linhas integer;
  v_tipo text;
  v_senha text := encode(extensions.gen_random_bytes(32), 'hex');
begin
  if v_empresa_id is null or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador da empresa pode aprovar.';
  end if;

  select *
  into v_sol
  from public.solicitacoes_adesao
  where id = p_solicitacao_id
  for update;

  if not found or v_sol.estado <> 'pendente' then
    raise exception 'Pedido inexistente ou já processado.';
  end if;

  if v_sol.empresa_id <> v_empresa_id then
    raise exception 'Este pedido pertence a outra empresa.';
  end if;

  v_email := lower(btrim(coalesce(v_sol.email, '')));
  if v_email = '' or position('@' in v_email) < 2 then
    raise exception 'O pedido não tem um email válido.';
  end if;

  if exists (
    select 1
    from public.profiles
    where empresa_id = v_empresa_id
      and lower(btrim(email)) = v_email
  ) then
    raise exception 'Este email já está associado a uma conta desta empresa.';
  end if;

  v_tipo := coalesce(v_sol.tipo_conta, 'client');
  if v_tipo not in ('client', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;

  select u.id
  into v_uid
  from auth.users u
  where lower(btrim(u.email)) = v_email
  limit 1;

  if v_uid is not null then
    if exists (
      select 1
      from public.profiles
      where id = v_uid
        and role = 'programador'
    ) then
      raise exception 'Não é permitido alterar a conta do programador.';
    end if;

    raise exception 'Este email já está associado a uma conta noutra empresa.';
  end if;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token,
    reauthentication_token
  ) values (
    '00000000-0000-0000-0000-000000000000',
    extensions.uuid_generate_v4(), 'authenticated', 'authenticated',
    v_email, extensions.crypt(v_senha, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}',
    jsonb_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
    now(), now(), '', '', '', '', '', '', '', ''
  ) returning id into v_uid;

  insert into public.profiles (
    id, role, nome, telefone, email, empresa_id
  ) values (
    v_uid, v_tipo, v_sol.nome, v_sol.telefone, v_email, v_empresa_id
  )
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email,
      empresa_id = excluded.empresa_id
  where profiles.role = 'pendente'
    and profiles.empresa_id is null;

  get diagnostics v_linhas = row_count;
  if v_linhas = 0 then
    raise exception 'Não foi possível converter o perfil pendente da nova conta.';
  end if;

  if v_tipo = 'client' then
    insert into public.clientes (
      profile_id, nome, email, codigo_cliente, endereco,
      latitude, longitude, empresa_id, leitura_inicial
    ) values (
      v_uid, v_sol.nome, v_email,
      'CLI-' || to_char(now(), 'YYYYMMDDHH24MISS'),
      v_sol.endereco, v_sol.latitude, v_sol.longitude, v_empresa_id,
      v_sol.leitura_inicial
    );
  end if;

  update public.solicitacoes_adesao
  set estado = 'aprovado'
  where id = p_solicitacao_id;

  return v_email;
end;
$$;

revoke all on function public.aprovar_cliente_seguro(uuid)
  from public, anon;
grant execute on function public.aprovar_cliente_seguro(uuid)
  to authenticated, service_role;

-- 4. Registo da leitura: exige a leitura anterior na primeira fatura -------
drop function if exists public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean
);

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
  set search_path to 'public'
  as $function$
declare
  v_actual numeric;
  v_anterior numeric;
  v_inicial numeric;
  v_tem_leitura boolean;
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

  -- `for update` bloqueia o cliente durante o registo: duas leituras
  -- simultâneas não conseguem fixar leituras iniciais diferentes.
  select empresa_id, leitura_inicial
    into v_empresa_id, v_inicial
  from clientes
  where id = p_cliente_id
  for update;

  if v_empresa_id is null then
    raise exception 'Cliente sem empresa associada';
  end if;

  select leitura_actual into v_anterior
  from leituras
  where cliente_id = p_cliente_id
  order by data_leitura desc, id desc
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
      update clientes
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

comment on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) is
  'Regista a leitura e emite a fatura. Na primeira leitura exige/guarda a leitura da fatura anterior (m³).';

revoke all on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) from public, anon;
grant execute on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) to authenticated, service_role;

-- 5. Adesão pública: aceitar a leitura da fatura anterior (opcional) -------
drop function if exists public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text,
  text, boolean
);

create or replace function public.submeter_solicitacao_empresa_ou_adesao(
  p_nome_empresa text,
  p_nome text,
  p_email text,
  p_telefone text,
  p_endereco text,
  p_latitude double precision,
  p_longitude double precision,
  p_documento_url text,
  p_tipo_conta text,
  p_solicitar_empresa boolean default false,
  p_leitura_inicial numeric default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa public.empresas%rowtype;
  v_solicitacao_id uuid;
  v_nome_empresa text := nullif(btrim(p_nome_empresa), '');
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if v_nome_empresa is null or btrim(coalesce(p_nome, '')) = ''
     or v_email = '' or position('@' in v_email) < 2
     or btrim(coalesce(p_endereco, '')) = ''
     or coalesce(btrim(p_documento_url), '') = '' then
    raise exception 'Preencha os campos obrigatórios e anexe o documento.';
  end if;

  if coalesce(p_tipo_conta, '') not in ('client', 'colaborador') then
    raise exception 'Tipo de conta inválido.';
  end if;
  if p_documento_url not like 'adesoes/%' or not exists (
    select 1 from storage.objects
    where bucket_id = 'documentos' and name = p_documento_url
  ) then
    raise exception 'O documento de adesão não foi encontrado.';
  end if;
  if exists (
    select 1 from public.solicitacoes_empresa
    where documento_url = p_documento_url
  ) or exists (
    select 1 from public.solicitacoes_adesao
    where documento_url = p_documento_url
  ) then
    raise exception 'Este documento já foi utilizado num pedido.';
  end if;

  if p_leitura_inicial is not null and p_leitura_inicial < 0 then
    raise exception 'A leitura da fatura anterior não pode ser negativa.';
  end if;

  select * into v_empresa
  from public.empresas
  where lower(btrim(nome)) = lower(v_nome_empresa)
  limit 1;

  if p_solicitar_empresa then
    if found then
      raise exception 'A empresa já existe. Envie um pedido para aderir a ela.';
    end if;

    insert into public.solicitacoes_empresa (
      nome_empresa, nome, email, telefone, endereco, latitude,
      longitude, documento_url
    ) values (
      v_nome_empresa, btrim(p_nome), v_email, nullif(btrim(p_telefone), ''),
      btrim(p_endereco), p_latitude, p_longitude, p_documento_url
    )
    returning id into v_solicitacao_id;

    return jsonb_build_object(
      'estado', 'aguarda_programador',
      'id', v_solicitacao_id
    );
  end if;

  if not found then
    return jsonb_build_object('estado', 'empresa_nao_encontrada');
  end if;
  insert into public.solicitacoes_adesao (
    nome, telefone, email, endereco, latitude, longitude,
    documento_url, tipo_conta, estado, empresa_id, leitura_inicial
  ) values (
    btrim(p_nome), coalesce(p_telefone, ''), v_email, btrim(p_endereco),
    p_latitude, p_longitude, p_documento_url, p_tipo_conta,
    'pendente', v_empresa.id, p_leitura_inicial
  )
  returning id into v_solicitacao_id;

  return jsonb_build_object('estado', 'aguarda_admin', 'id', v_solicitacao_id);
end;
$$;

revoke execute on function public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text,
  text, boolean, numeric
) from public, authenticated;
grant execute on function public.submeter_solicitacao_empresa_ou_adesao(
  text, text, text, text, text, double precision, double precision, text,
  text, boolean, numeric
) to anon, authenticated;



