-- ============================================================================
-- Pausa individual de contas, correção do upload pelo colaborador e
-- reutilização do email depois da eliminação definitiva na lixeira.
--
-- Regras:
--  * o administrador da empresa pode pausar/reativar clientes e colaboradores;
--  * uma conta pausada não inicia sessão, não lê dados da empresa e não pode
--    escrever através de RPCs (mesmo que ainda tenha um token antigo);
--  * o colaborador da mesma empresa pode registar a foto/leitura do contador;
--  * eliminar definitivamente uma conta da lixeira remove também o respetivo
--    utilizador de auth.users, para o email poder voltar a ser usado;
--  * enquanto a conta está apenas na lixeira, o utilizador de autenticação é
--    preservado, permitindo restaurar o registo.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

-- 1. Estado de pausa na conta ------------------------------------------------
alter table public.profiles
  add column if not exists pausado boolean not null default false;
alter table public.profiles
  add column if not exists pausado_em timestamptz;
alter table public.profiles
  add column if not exists pausado_por uuid
    references public.profiles(id) on delete set null;

comment on column public.profiles.pausado is
  'Quando verdadeiro, a conta está temporariamente sem acesso à empresa.';
comment on column public.profiles.pausado_em is
  'Data em que a conta foi pausada ou reativada pela última vez.';
comment on column public.profiles.pausado_por is
  'Administrador que aplicou a última pausa/reativação.';

create index if not exists profiles_pausado_empresa_idx
  on public.profiles (empresa_id, pausado)
  where pausado;

-- 2. Helpers de autorização --------------------------------------------------
create or replace function public.conta_autenticada_ativa()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and not p.pausado
      and p.role in ('admin', 'client', 'colaborador', 'programador')
  )
$$;

revoke all on function public.conta_autenticada_ativa()
  from public, anon;
grant execute on function public.conta_autenticada_ativa()
  to authenticated;

create or replace function public.conta_autenticada_pausada()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.pausado
  )
$$;

revoke all on function public.conta_autenticada_pausada()
  from public, anon;
grant execute on function public.conta_autenticada_pausada()
  to authenticated;

create or replace function public.current_user_empresa_id()
returns uuid
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select p.empresa_id
  from public.profiles p
  join public.empresas e on e.id = p.empresa_id
  where p.id = auth.uid()
    and not p.pausado
    and e.estado = 'ativa'
    and not public.perfil_com_eliminacao_bloqueada(p.id)
  limit 1
$$;

create or replace function public.current_profile_role()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select p.role
  from public.profiles p
  left join public.empresas e on e.id = p.empresa_id
  where p.id = auth.uid()
    and not p.pausado
    and not public.perfil_com_eliminacao_bloqueada(p.id)
    and (p.role = 'programador' or e.estado = 'ativa')
  limit 1
$$;

create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.current_profile_role() in ('admin', 'colaborador')
$$;

create or replace function public.is_empresa_admin(p_empresa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles p
    join public.empresas e on e.id = p.empresa_id
    where p.id = auth.uid()
      and p.role = 'admin'
      and p.empresa_id = p_empresa_id
      and not p.pausado
      and e.estado = 'ativa'
      and not public.perfil_com_eliminacao_bloqueada(p.id)
  )
$$;

create or replace function public.is_empresa_staff(p_empresa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.profiles p
    join public.empresas e on e.id = p.empresa_id
    where p.id = auth.uid()
      and p.role in ('admin', 'colaborador')
      and p.empresa_id = p_empresa_id
      and not p.pausado
      and e.estado = 'ativa'
      and not public.perfil_com_eliminacao_bloqueada(p.id)
  )
$$;

revoke all on function public.current_user_empresa_id() from public, anon;
revoke all on function public.current_profile_role() from public, anon;
revoke all on function public.is_staff() from public, anon;
revoke all on function public.is_empresa_admin(uuid) from public, anon;
revoke all on function public.is_empresa_staff(uuid) from public, anon;
grant execute on function public.current_user_empresa_id() to authenticated;
grant execute on function public.current_profile_role() to authenticated;
grant execute on function public.is_staff() to authenticated;
grant execute on function public.is_empresa_admin(uuid) to authenticated;
grant execute on function public.is_empresa_staff(uuid) to authenticated;

-- O ecrã inicial usa esta função para distinguir empresa pausada de conta
-- pausada. Deve continuar acessível a uma conta pausada.
create or replace function public.obter_estado_empresa_atual()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case
    when public.perfil_com_eliminacao_bloqueada(auth.uid()) then
      jsonb_build_object(
        'estado',
        case
          when exists (
            select 1
            from public.solicitacoes_eliminacao_conta d
            where d.profile_id = auth.uid() and d.estado = 'arquivada'
          ) then 'conta_arquivada'
          else 'eliminacao_conta_pendente'
        end,
        'empresa', e.nome
      )
    when p.pausado then
      jsonb_build_object('estado', 'conta_pausada', 'empresa', e.nome)
    else jsonb_build_object(
      'estado', case
        when p.role = 'arquivada' then 'arquivada'
        else coalesce(e.estado, 'sem_empresa')
      end,
      'empresa', e.nome
    )
  end
  from public.profiles p
  left join public.empresas e on e.id = p.empresa_id
  where p.id = auth.uid()
  union all
  select jsonb_build_object('estado', 'sem_empresa')
  where not exists (
    select 1 from public.profiles p where p.id = auth.uid()
  )
  limit 1
$$;

revoke all on function public.obter_estado_empresa_atual()
  from public, anon;
grant execute on function public.obter_estado_empresa_atual()
  to authenticated;

-- 3. Pausar/reativar uma conta individual ------------------------------------
create or replace function public.alterar_pausa_conta(
  p_profile_id uuid,
  p_pausado boolean
)
returns boolean
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_admin_id uuid := auth.uid();
  v_empresa_id uuid := public.current_user_empresa_id();
  v_alvo public.profiles%rowtype;
begin
  if v_admin_id is null
     or v_empresa_id is null
     or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas o administrador da empresa pode pausar contas.';
  end if;

  if p_profile_id is null or p_pausado is null then
    raise exception 'Conta ou ação inválida.';
  end if;

  select * into v_alvo
  from public.profiles
  where id = p_profile_id
  for update;

  if not found or v_alvo.empresa_id is distinct from v_empresa_id then
    raise exception 'Conta não encontrada nesta empresa.';
  end if;

  if v_alvo.role not in ('client', 'colaborador') then
    raise exception 'Só é possível pausar clientes e colaboradores.';
  end if;

  if public.perfil_com_eliminacao_bloqueada(p_profile_id) then
    raise exception 'A conta está num processo de eliminação e não pode ser alterada.';
  end if;

  if v_alvo.pausado = p_pausado then
    return p_pausado;
  end if;

  update public.profiles
  set pausado = p_pausado,
      pausado_em = now(),
      pausado_por = v_admin_id
  where id = p_profile_id;

  if p_pausado then
    -- O bloqueio em auth.users impede um novo login. As sessões abertas são
    -- removidas para forçar a renovação do token; as políticas RLS também
    -- passam a negar os dados enquanto a conta estiver pausada.
    update auth.users
    set banned_until = '9999-12-31 23:59:59+00'::timestamptz,
        updated_at = now()
    where id = p_profile_id;

    delete from auth.sessions where user_id = p_profile_id;
  else
    update auth.users
    set banned_until = null,
        updated_at = now()
    where id = p_profile_id;
  end if;

  return p_pausado;
end;
$$;

comment on function public.alterar_pausa_conta(uuid, boolean) is
  'Pausa ou reativa um cliente/colaborador da empresa do administrador.';

revoke all on function public.alterar_pausa_conta(uuid, boolean)
  from public, anon;
grant execute on function public.alterar_pausa_conta(uuid, boolean)
  to authenticated;

-- 4. Bloqueio de escrita para contas pausadas --------------------------------
-- As RPCs são SECURITY DEFINER e, por isso, não passam pelas políticas RLS das
-- tabelas onde escrevem. Este trigger garante que um token antigo de uma conta
-- pausada também não consegue criar leituras, faturas, pedidos, etc.
create or replace function public.impedir_escrita_conta_pausada()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is not null
     and public.conta_autenticada_pausada() then
    raise exception
      'A sua conta está pausada. Contacte o administrador da empresa.';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke all on function public.impedir_escrita_conta_pausada()
  from public, anon, authenticated;

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'clientes',
    'leituras',
    'faturas',
    'comprovativos',
    'faturas_anexadas',
    'pedidos_alteracao',
    'solicitacoes_eliminacao',
    'solicitacoes_adesao',
    'solicitacoes_empresa',
    'solicitacoes_eliminacao_conta',
    'solicitacoes_eliminacao_empresa',
    'lixeira'
  ] loop
    if to_regclass('public.' || v_table) is not null then
      execute format(
        'drop trigger if exists impedir_escrita_conta_pausada on public.%I',
        v_table
      );
      execute format(
        'create trigger impedir_escrita_conta_pausada '
        'before insert or update or delete on public.%I '
        'for each row execute function public.impedir_escrita_conta_pausada()',
        v_table
      );
    end if;
  end loop;
end;
$$;

-- A política de inserção de faturas anexadas também permite o próprio cliente.
-- O caminho próprio não pode continuar aberto quando a conta está pausada.
drop policy if exists faturas_anexadas_insert_tenant
  on public.faturas_anexadas;
create policy faturas_anexadas_insert_tenant on public.faturas_anexadas
  for insert to authenticated
  with check (
    public.conta_autenticada_ativa()
    and estado = 'pendente'
    and exists (
      select 1 from public.clientes c
      where c.id = faturas_anexadas.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );

-- 5. Uploads e limite de armazenamento --------------------------------------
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
    and p.role in ('admin', 'colaborador', 'client')
    and not p.pausado;

  if not found or v_empresa_id is null then
    raise exception 'A conta está pausada ou não está associada a uma empresa ativa.';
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
  where p.id = v_uid_text::uuid
    and not p.pausado;

  if v_empresa_id is null or v_estado <> 'ativa' then
    raise exception 'Não é possível carregar ficheiros para uma conta ou empresa inativa.';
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

-- 6. Registo da leitura: administrador, colaborador da mesma empresa ou o
--    próprio cliente ---------------------------------------------------------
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

  select leitura_actual into v_anterior
  from public.leituras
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
  'Regista a leitura e emite a fatura. Permite admin, colaborador da mesma empresa ou o cliente dono.';

revoke all on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) from public, anon;
grant execute on function public.registar_leitura_e_fatura(
  uuid, numeric, text, text, boolean, numeric
) to authenticated, service_role;

-- 7. Eliminação definitiva: libertar o email em auth.users -------------------
-- Enquanto o item está na lixeira, auth.users é preservado para permitir o
-- restauro. Só quando o item passa a `eliminado_definitivo` é que a conta de
-- autenticação é removida, deixando o email livre para uma nova conta.
create or replace function public.eliminar_conta_autenticada_do_registo(
  p_entidade text,
  p_registo_id uuid,
  p_dados jsonb
)
returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_profile_id uuid;
  v_profile public.profiles%rowtype;
begin
  if p_entidade = 'profiles' then
    v_profile_id := p_registo_id;
  elsif p_entidade = 'clientes' then
    v_profile_id := nullif(
      p_dados -> 'registo' ->> 'profile_id',
      ''
    )::uuid;
  else
    return;
  end if;

  if v_profile_id is null then
    return;
  end if;

  select * into v_profile
  from public.profiles
  where id = v_profile_id;

  if found then
    -- Um perfil ainda ativo nunca é apagado por engano: só o perfil-cliente
    -- que ficou órfão depois de o registo de cliente ser eliminado.
    if p_entidade = 'profiles' then
      return;
    end if;
    if v_profile.role <> 'client' then
      return;
    end if;
    if exists (
      select 1 from public.clientes c where c.profile_id = v_profile_id
    ) then
      return;
    end if;

    delete from public.profiles where id = v_profile_id;
  end if;

  delete from auth.identities where user_id = v_profile_id;
  delete from auth.users where id = v_profile_id;
end;
$$;

comment on function public.eliminar_conta_autenticada_do_registo(
  text, uuid, jsonb
) is
  'Remove auth.users apenas quando a conta deixou de ter perfil ativo, libertando o email.';

revoke all on function public.eliminar_conta_autenticada_do_registo(
  text, uuid, jsonb
) from public, anon, authenticated;

create or replace function public.eliminar_da_lixeira(p_lixeira_id uuid)
returns void
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_item public.lixeira%rowtype;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem eliminar da lixeira.';
  end if;

  select * into v_item
  from public.lixeira
  where id = p_lixeira_id
    and estado = 'na_lixeira'
  for update;

  if not found then
    raise exception 'Registo não encontrado na lixeira ou já processado.';
  end if;

  perform public.eliminar_conta_autenticada_do_registo(
    v_item.entidade,
    v_item.registo_id,
    v_item.dados
  );

  update public.lixeira
  set estado = 'eliminado_definitivo'
  where id = p_lixeira_id;
end;
$$;

comment on function public.eliminar_da_lixeira(uuid) is
  'Elimina definitivamente um registo da lixeira e liberta o email da conta.';

revoke all on function public.eliminar_da_lixeira(uuid)
  from public, anon;
grant execute on function public.eliminar_da_lixeira(uuid)
  to authenticated;

create or replace function public.limpar_lixeira_expirada()
returns integer
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_item public.lixeira%rowtype;
  v_total integer := 0;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem limpar a lixeira.';
  end if;

  for v_item in
    select *
    from public.lixeira
    where estado = 'na_lixeira'
      and expira_em < now()
    for update
  loop
    perform public.eliminar_conta_autenticada_do_registo(
      v_item.entidade,
      v_item.registo_id,
      v_item.dados
    );

    update public.lixeira
    set estado = 'eliminado_definitivo'
    where id = v_item.id;

    v_total := v_total + 1;
  end loop;

  return v_total;
end;
$$;

comment on function public.limpar_lixeira_expirada() is
  'Marca como definitivos os registos expirados e liberta os respetivos emails.';

revoke all on function public.limpar_lixeira_expirada()
  from public, anon;
grant execute on function public.limpar_lixeira_expirada()
  to authenticated;

-- Repara eliminações definitivas antigas, feitas antes desta migração: se a
-- conta de autenticação ainda existe sem perfil ativo, é removida agora.
do $$
declare
  v_item public.lixeira%rowtype;
begin
  for v_item in
    select *
    from public.lixeira
    where entidade in ('profiles', 'clientes')
      and estado = 'eliminado_definitivo'
  loop
    perform public.eliminar_conta_autenticada_do_registo(
      v_item.entidade,
      v_item.registo_id,
      v_item.dados
    );
  end loop;
end;
$$;
