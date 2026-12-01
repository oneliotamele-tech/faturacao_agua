-- ============================================================================
-- Baseline schema: faturacao_agua
-- ----------------------------------------------------------------------------
-- Captured from the linked project hrrfiduoaupeijqiwpux (PostgreSQL 17.11)
-- on 2026-11-30 with:
--   supabase db pull --remote --declarative
-- plus the Storage bucket rows read through the Management API.
--
-- This migration is intentionally idempotent:
--   * on the existing project every object already exists, so it is a no-op;
--   * on an empty project it creates the complete application schema.
--
-- It assumes the Supabase platform schemas `auth`, `storage` and `extensions`
-- already exist. Platform-owned ACLs on schema `public` are not reproduced.
--
-- Timestamp note: the four pre-existing migrations use 12-digit versions
-- (202611211921, ...). This baseline uses 202611210000 so it sorts and runs
-- before them on a fresh database. Those migrations are idempotent on top of
-- the final schema.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Extensions
-- ----------------------------------------------------------------------------
create extension if not exists "pgcrypto" with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;

-- ----------------------------------------------------------------------------
-- Sequence used to number invoices
-- ----------------------------------------------------------------------------
create sequence if not exists public.fatura_seq
  as bigint
  increment by 1
  minvalue 1
  maxvalue 9223372036854775807
  start with 1
  cache 1
  no cycle;

-- ----------------------------------------------------------------------------
-- Tables
-- ----------------------------------------------------------------------------
create table if not exists public.profiles (
  id         uuid                     not null,
  nome       text                     not null,
  telefone   text,
  role       text                     not null default 'client'::text,
  created_at timestamp with time zone not null default now(),
  email      text,
  constraint profiles_id_fkey foreign key (id) references auth.users(id) on delete cascade,
  constraint profiles_pkey primary key (id),
  constraint profiles_role_check check ((role = any (array['admin'::text, 'client'::text, 'colaborador'::text])))
);

create table if not exists public.clientes (
  id             uuid                     not null default extensions.uuid_generate_v4(),
  profile_id     uuid                     not null,
  codigo_cliente text                     not null,
  endereco       text,
  ativo          boolean                  not null default true,
  created_at     timestamp with time zone not null default now(),
  latitude       double precision,
  longitude      double precision,
  nome           text,
  email          text,
  constraint clientes_codigo_cliente_key unique (codigo_cliente),
  constraint clientes_pkey primary key (id),
  constraint clientes_profile_id_key unique (profile_id),
  constraint clientes_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade
);

create table if not exists public.solicitacoes_adesao (
  id            uuid                     not null default extensions.uuid_generate_v4(),
  nome          text                     not null,
  telefone      text                     not null,
  email         text                     not null,
  endereco      text                     not null,
  latitude      double precision,
  longitude     double precision,
  documento_url text                     not null,
  estado        text                     not null default 'pendente'::text,
  created_at    timestamp with time zone not null default now(),
  tipo_conta    text                     default 'client'::text,
  constraint solicitacoes_adesao_estado_check check ((estado = any (array['pendente'::text, 'aprovado'::text, 'rejeitado'::text]))),
  constraint solicitacoes_adesao_pkey primary key (id),
  constraint solicitacoes_adesao_tipo_conta_check check ((tipo_conta = any (array['client'::text, 'colaborador'::text])))
);

create table if not exists public.tarifas (
  id            uuid          not null default extensions.uuid_generate_v4(),
  nome          text          not null,
  preco_por_m3  numeric(10,2) not null,
  ativo         boolean       not null default true,
  vigente_desde date          not null default current_date,
  constraint tarifas_pkey primary key (id),
  constraint tarifas_preco_por_m3_check check ((preco_por_m3 >= (0)::numeric))
);

create table if not exists public.leituras (
  id                uuid                     not null default extensions.uuid_generate_v4(),
  cliente_id        uuid                     not null,
  leitura_anterior  numeric(10,2)            not null,
  leitura_actual    numeric(10,2)            not null,
  consumo           numeric(10,2)            generated always as ((leitura_actual - leitura_anterior)) stored,
  foto_contador_url text,
  ocr_raw_value     text,
  corrigido_manual  boolean                  not null default false,
  data_leitura      timestamp with time zone not null default now(),
  constraint leituras_check check ((leitura_actual >= leitura_anterior)),
  constraint leituras_cliente_id_fkey foreign key (cliente_id) references public.clientes(id) on delete cascade,
  constraint leituras_pkey primary key (id)
);

create table if not exists public.faturas (
  id              uuid                     not null default extensions.uuid_generate_v4(),
  cliente_id      uuid                     not null,
  leitura_id      uuid                     not null,
  numero_fatura   text                     not null,
  valor           numeric(10,2)            not null,
  consumo         numeric(10,2)            not null,
  tarifa_aplicada numeric(10,2)            not null,
  estado          text                     not null default 'pendente'::text,
  data_emissao    timestamp with time zone not null default now(),
  data_vencimento date                     not null,
  constraint faturas_cliente_id_fkey foreign key (cliente_id) references public.clientes(id),
  constraint faturas_estado_check check ((estado = any (array['pendente'::text, 'aguardando_confirmacao'::text, 'pago'::text, 'rejeitado'::text]))),
  constraint faturas_leitura_id_key unique (leitura_id),
  constraint faturas_numero_fatura_key unique (numero_fatura),
  constraint faturas_pkey primary key (id),
  constraint faturas_valor_check check ((valor >= (0)::numeric)),
  constraint faturas_leitura_id_fkey foreign key (leitura_id) references public.leituras(id)
);

create table if not exists public.comprovativos (
  id              uuid                     not null default extensions.uuid_generate_v4(),
  fatura_id       uuid                     not null,
  ficheiro_url    text                     not null,
  estado          text                     not null default 'pendente'::text,
  motivo_rejeicao text,
  validado_por    uuid,
  data_validacao  timestamp with time zone,
  data_upload     timestamp with time zone not null default now(),
  constraint comprovativos_estado_check check ((estado = any (array['pendente'::text, 'aprovado'::text, 'rejeitado'::text]))),
  constraint comprovativos_pkey primary key (id),
  constraint comprovativos_fatura_id_fkey foreign key (fatura_id) references public.faturas(id) on delete cascade,
  constraint comprovativos_validado_por_fkey foreign key (validado_por) references public.profiles(id)
);

create table if not exists public.faturas_anexadas (
  id              uuid                     not null default extensions.uuid_generate_v4(),
  cliente_id      uuid                     not null,
  numero_fatura   text                     not null,
  valor           numeric                  not null,
  data_vencimento date                     not null,
  foto_fatura_url text                     not null,
  estado          text                     not null default 'pendente'::text,
  created_at      timestamp with time zone not null default now(),
  constraint faturas_anexadas_cliente_id_fkey foreign key (cliente_id) references public.clientes(id) on delete cascade,
  constraint faturas_anexadas_estado_check check ((estado = any (array['pendente'::text, 'aprovada'::text, 'rejeitada'::text]))),
  constraint faturas_anexadas_pkey primary key (id),
  constraint faturas_anexadas_valor_check check ((valor > (0)::numeric))
);

-- ----------------------------------------------------------------------------
-- Functions
-- ----------------------------------------------------------------------------
create or replace function public.current_profile_role()
  returns text
  language sql
  stable
  security definer
  set search_path to 'public'
  as $function$
  select role
  from public.profiles
  where id = auth.uid()
  limit 1;
$function$;

create or replace function public.is_admin()
  returns boolean
  language sql
  stable
  security definer
  set search_path to 'public'
  as $function$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$function$;

create or replace function public.handle_new_user()
  returns trigger
  language plpgsql
  security definer
  set search_path to 'public'
  as $function$
begin
  insert into public.profiles (id, nome, telefone, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'nome', 'Sem nome'),
    new.raw_user_meta_data->>'telefone',
    'client'  -- FORÇADO. Nunca aceitar role do cliente.
  );
  return new;
end;
$function$;

create or replace function public.registar_leitura_e_fatura (
  p_cliente_id       uuid,
  p_leitura_actual   numeric,
  p_foto_url         text,
  p_ocr_raw          text    default null::text,
  p_corrigido_manual boolean default false
)
  returns uuid
  language plpgsql
  security definer
  set search_path to 'public'
  as $function$
declare
  v_anterior numeric;
  v_consumo numeric;
  v_tarifa numeric;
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

  select leitura_actual into v_anterior
  from leituras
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
  from tarifas
  where ativo
  order by vigente_desde desc
  limit 1;

  if v_tarifa is null then
    raise exception 'Nenhuma tarifa ativa configurada';
  end if;

  insert into leituras (
    cliente_id, leitura_anterior, leitura_actual,
    foto_contador_url, ocr_raw_value, corrigido_manual
  ) values (
    p_cliente_id, v_anterior, p_leitura_actual,
    p_foto_url, p_ocr_raw, p_corrigido_manual
  ) returning id into v_leitura_id;

  v_numero := 'FT-' || to_char(now(),'YYYY') || '-' ||
              lpad(nextval('fatura_seq')::text, 6, '0');

  insert into faturas (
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
$function$;

create or replace function public.submeter_comprovativo (
  p_fatura_id    uuid,
  p_ficheiro_url text
)
  returns uuid
  language plpgsql
  security definer
  set search_path to 'public'
  as $function$
declare
  v_id uuid;
begin
  -- verifica que a fatura pertence ao cliente
  if not (
    is_admin()
    or exists (
      select 1 from faturas f
      join clientes c on c.id = f.cliente_id
      where f.id = p_fatura_id and c.profile_id = auth.uid()
    )
  ) then
    raise exception 'Sem permissão para esta fatura';
  end if;

  insert into comprovativos (fatura_id, ficheiro_url)
  values (p_fatura_id, p_ficheiro_url)
  returning id into v_id;

  update faturas set estado = 'aguardando_confirmacao'
  where id = p_fatura_id and estado in ('pendente','rejeitado');

  return v_id;
end;
$function$;

create or replace function public.validar_comprovativo (
  p_comprovativo_id uuid,
  p_aprovado        boolean,
  p_motivo          text    default null::text
)
  returns void
  language plpgsql
  security definer
  set search_path to 'public'
  as $function$
declare
  v_fatura_id uuid;
begin
  if not is_admin() then
    raise exception 'Apenas administradores podem validar pagamentos';
  end if;

  select fatura_id into v_fatura_id
  from comprovativos
  where id = p_comprovativo_id;

  if v_fatura_id is null then
    raise exception 'Comprovativo não encontrado';
  end if;

  update comprovativos set
    estado = case when p_aprovado then 'aprovado' else 'rejeitado' end,
    motivo_rejeicao = case when p_aprovado then null else p_motivo end,
    validado_por = auth.uid(),
    data_validacao = now()
  where id = p_comprovativo_id;

  update faturas set
    estado = case when p_aprovado then 'pago' else 'rejeitado' end
  where id = v_fatura_id;
end;
$function$;

create or replace function public.aprovar_cliente_seguro (
  p_solicitacao_id uuid
)
  returns text
  language plpgsql
  security definer
  set search_path to 'public', 'auth', 'extensions'
  as $function$
declare
  v_sol record;
  v_novo_user_id uuid;
  v_user_existente uuid;
  v_senha_aleatoria text := encode(extensions.gen_random_bytes(32), 'hex');
  v_tipo_conta text;
begin
  if not public.is_admin() then
    raise exception 'Apenas administradores podem aprovar.';
  end if;

  select *
  into v_sol
  from public.solicitacoes_adesao
  where id = p_solicitacao_id
  for update;

  if not found then
    raise exception 'Pedido de adesão não encontrado.';
  end if;

  if v_sol.estado <> 'pendente' then
    raise exception 'Este pedido já foi processado.';
  end if;

  if coalesce(trim(v_sol.email), '') = '' then
    raise exception 'O pedido não tem um email válido.';
  end if;

  v_tipo_conta := coalesce(v_sol.tipo_conta, 'client');

  select u.id
  into v_user_existente
  from auth.users u
  where lower(u.email) = lower(v_sol.email)
  limit 1;

  if v_user_existente is not null then
    v_novo_user_id := v_user_existente;
    update auth.users
    set email_confirmed_at = coalesce(email_confirmed_at, now()),
        raw_app_meta_data =
          coalesce(raw_app_meta_data, '{}'::jsonb)
          || jsonb_build_object('role', v_tipo_conta),
        raw_user_meta_data =
          coalesce(raw_user_meta_data, '{}'::jsonb)
          || jsonb_build_object(
            'nome', v_sol.nome,
            'telefone', v_sol.telefone
          ),
        updated_at = now()
    where id = v_novo_user_id;
  else
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change,
      email_change_token_current, phone_change, phone_change_token,
      reauthentication_token
    ) values (
      '00000000-0000-0000-0000-000000000000',
      extensions.uuid_generate_v4(),
      'authenticated',
      'authenticated',
      v_sol.email,
      extensions.crypt(v_senha_aleatoria, extensions.gen_salt('bf')),
      now(),
      '{"provider":"email","providers":["email"]}',
      json_build_object('nome', v_sol.nome, 'telefone', v_sol.telefone),
      now(),
      now(),
      '', '', '', '', '', '', '', ''
    ) returning id into v_novo_user_id;
  end if;

  insert into public.profiles (id, role, nome, telefone, email)
  values (
    v_novo_user_id,
    v_tipo_conta,
    v_sol.nome,
    v_sol.telefone,
    v_sol.email
  )
  on conflict (id) do update
  set role = excluded.role,
      nome = excluded.nome,
      telefone = excluded.telefone,
      email = excluded.email;

  if v_tipo_conta = 'client' then
    insert into public.clientes (
      profile_id,
      nome,
      email,
      codigo_cliente,
      endereco,
      latitude,
      longitude
    ) values (
      v_novo_user_id,
      v_sol.nome,
      v_sol.email,
      'CLI-' || to_char(now(), 'YYYYMMDDHH24MISS'),
      v_sol.endereco,
      v_sol.latitude,
      v_sol.longitude
    );
  end if;

  update public.solicitacoes_adesao
  set estado = 'aprovado'
  where id = p_solicitacao_id;

  return v_sol.email;
end;
$function$;

-- ----------------------------------------------------------------------------
-- Row level security and policies
-- ----------------------------------------------------------------------------
alter table public.profiles enable row level security;

drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select
  to authenticated
  using ((id = auth.uid()));

drop policy if exists profiles_select_staff on public.profiles;
create policy profiles_select_staff on public.profiles
  for select
  to authenticated
  using ((public.current_profile_role() = any (array['admin'::text, 'colaborador'::text])));

drop policy if exists profiles_update_admin on public.profiles;
create policy profiles_update_admin on public.profiles
  for update
  to authenticated
  using ((public.current_profile_role() = 'admin'::text))
  with check ((public.current_profile_role() = 'admin'::text));

drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles
  for update
  to authenticated
  using ((id = auth.uid()))
  with check (((id = auth.uid()) and (not (role is distinct from public.current_profile_role()))));

alter table public.clientes enable row level security;

drop policy if exists admin_apaga_clientes on public.clientes;
create policy admin_apaga_clientes on public.clientes
  for delete
  to public
  using (public.is_admin());

drop policy if exists clientes_admin_all on public.clientes;
create policy clientes_admin_all on public.clientes
  for all
  to public
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists clientes_select on public.clientes;
create policy clientes_select on public.clientes
  for select
  to public
  using (((profile_id = auth.uid()) or public.is_admin()));

drop policy if exists colaborador_ve_clientes on public.clientes;
create policy colaborador_ve_clientes on public.clientes
  for select
  to public
  using ((exists (
    select 1
    from public.profiles
    where ((profiles.id = auth.uid()) and (profiles.role = 'colaborador'::text))
  )));

alter table public.solicitacoes_adesao enable row level security;

drop policy if exists admin_apaga_solicitacoes on public.solicitacoes_adesao;
create policy admin_apaga_solicitacoes on public.solicitacoes_adesao
  for delete
  to public
  using (public.is_admin());

drop policy if exists admin_atualiza_solicitacoes on public.solicitacoes_adesao;
create policy admin_atualiza_solicitacoes on public.solicitacoes_adesao
  for update
  to public
  using (public.is_admin());

drop policy if exists admin_ve_solicitacoes on public.solicitacoes_adesao;
create policy admin_ve_solicitacoes on public.solicitacoes_adesao
  for select
  to public
  using (public.is_admin());

drop policy if exists qualquer_um_pode_solicitar on public.solicitacoes_adesao;
create policy qualquer_um_pode_solicitar on public.solicitacoes_adesao
  for insert
  to public
  with check (true);

alter table public.tarifas enable row level security;

drop policy if exists tarifas_admin_all on public.tarifas;
create policy tarifas_admin_all on public.tarifas
  for all
  to public
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists tarifas_select_all on public.tarifas;
create policy tarifas_select_all on public.tarifas
  for select
  to public
  using (true);

alter table public.faturas enable row level security;

drop policy if exists admin_apaga_faturas on public.faturas;
create policy admin_apaga_faturas on public.faturas
  for delete
  to public
  using (public.is_admin());

drop policy if exists clientes_apagam_suas_faturas on public.faturas;
create policy clientes_apagam_suas_faturas on public.faturas
  for delete
  to public
  using ((cliente_id in (
    select clientes.id
    from public.clientes
    where (clientes.profile_id = auth.uid())
  )));

drop policy if exists colaborador_insere_faturas on public.faturas;
create policy colaborador_insere_faturas on public.faturas
  for insert
  to public
  with check ((exists (
    select 1
    from public.profiles
    where ((profiles.id = auth.uid()) and (profiles.role = 'colaborador'::text))
  )));

drop policy if exists colaborador_ve_faturas on public.faturas;
create policy colaborador_ve_faturas on public.faturas
  for select
  to public
  using ((exists (
    select 1
    from public.profiles
    where ((profiles.id = auth.uid()) and (profiles.role = 'colaborador'::text))
  )));

drop policy if exists faturas_admin_update on public.faturas;
create policy faturas_admin_update on public.faturas
  for update
  to public
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists faturas_select on public.faturas;
create policy faturas_select on public.faturas
  for select
  to public
  using ((public.is_admin() or (cliente_id in (
    select clientes.id
    from public.clientes
    where (clientes.profile_id = auth.uid())
  ))));

alter table public.leituras enable row level security;

drop policy if exists admin_apaga_leituras on public.leituras;
create policy admin_apaga_leituras on public.leituras
  for delete
  to public
  using (public.is_admin());

drop policy if exists clientes_apagam_suas_leituras on public.leituras;
create policy clientes_apagam_suas_leituras on public.leituras
  for delete
  to public
  using ((cliente_id in (
    select clientes.id
    from public.clientes
    where (clientes.profile_id = auth.uid())
  )));

drop policy if exists colaborador_insere_leituras on public.leituras;
create policy colaborador_insere_leituras on public.leituras
  for insert
  to public
  with check ((exists (
    select 1
    from public.profiles
    where ((profiles.id = auth.uid()) and (profiles.role = 'colaborador'::text))
  )));

drop policy if exists colaborador_ve_leituras on public.leituras;
create policy colaborador_ve_leituras on public.leituras
  for select
  to public
  using ((exists (
    select 1
    from public.profiles
    where ((profiles.id = auth.uid()) and (profiles.role = 'colaborador'::text))
  )));

drop policy if exists leituras_insert_own on public.leituras;
create policy leituras_insert_own on public.leituras
  for insert
  to public
  with check ((cliente_id in (
    select clientes.id
    from public.clientes
    where (clientes.profile_id = auth.uid())
  )));

drop policy if exists leituras_select on public.leituras;
create policy leituras_select on public.leituras
  for select
  to public
  using ((public.is_admin() or (cliente_id in (
    select clientes.id
    from public.clientes
    where (clientes.profile_id = auth.uid())
  ))));

alter table public.comprovativos enable row level security;

drop policy if exists admin_apaga_comprovativos on public.comprovativos;
create policy admin_apaga_comprovativos on public.comprovativos
  for delete
  to public
  using (public.is_admin());

drop policy if exists comprov_admin_update on public.comprovativos;
create policy comprov_admin_update on public.comprovativos
  for update
  to public
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists comprov_insert_own on public.comprovativos;
create policy comprov_insert_own on public.comprovativos
  for insert
  to public
  with check ((fatura_id in (
    select f.id
    from (public.faturas f
      join public.clientes c on ((c.id = f.cliente_id)))
    where (c.profile_id = auth.uid())
  )));

drop policy if exists comprov_select on public.comprovativos;
create policy comprov_select on public.comprovativos
  for select
  to public
  using ((public.is_admin() or (fatura_id in (
    select f.id
    from (public.faturas f
      join public.clientes c on ((c.id = f.cliente_id)))
    where (c.profile_id = auth.uid())
  ))));

alter table public.faturas_anexadas enable row level security;

drop policy if exists faturas_anexadas_insert_own on public.faturas_anexadas;
create policy faturas_anexadas_insert_own on public.faturas_anexadas
  for insert
  to authenticated
  with check (((exists (
    select 1
    from public.clientes c
    where ((c.id = faturas_anexadas.cliente_id) and (c.profile_id = auth.uid()))
  )) and (estado = 'pendente'::text)));

drop policy if exists faturas_anexadas_insert_staff on public.faturas_anexadas;
create policy faturas_anexadas_insert_staff on public.faturas_anexadas
  for insert
  to authenticated
  with check (((public.current_profile_role() = any (array['admin'::text, 'colaborador'::text])) and (estado = 'pendente'::text)));

drop policy if exists faturas_anexadas_select_own on public.faturas_anexadas;
create policy faturas_anexadas_select_own on public.faturas_anexadas
  for select
  to authenticated
  using ((exists (
    select 1
    from public.clientes c
    where ((c.id = faturas_anexadas.cliente_id) and (c.profile_id = auth.uid()))
  )));

drop policy if exists faturas_anexadas_select_staff on public.faturas_anexadas;
create policy faturas_anexadas_select_staff on public.faturas_anexadas
  for select
  to authenticated
  using ((public.current_profile_role() = any (array['admin'::text, 'colaborador'::text])));

drop policy if exists faturas_anexadas_update_admin on public.faturas_anexadas;
create policy faturas_anexadas_update_admin on public.faturas_anexadas
  for update
  to authenticated
  using ((public.current_profile_role() = 'admin'::text))
  with check ((public.current_profile_role() = 'admin'::text));

-- ----------------------------------------------------------------------------
-- Storage object policies (the storage schema is platform-managed)
-- ----------------------------------------------------------------------------
drop policy if exists admin_ve_documentos on storage.objects;
create policy admin_ve_documentos on storage.objects
  for select
  to public
  using (((bucket_id = 'documentos'::text) and public.is_admin()));

drop policy if exists comprov_insert_own on storage.objects;
create policy comprov_insert_own on storage.objects
  for insert
  to public
  with check (((bucket_id = 'comprovativos'::text) and ((storage.foldername(name))[1] = (auth.uid())::text)));

drop policy if exists comprov_read_own on storage.objects;
create policy comprov_read_own on storage.objects
  for select
  to public
  using (((bucket_id = 'comprovativos'::text) and (public.is_admin() or ((storage.foldername(name))[1] = (auth.uid())::text))));

drop policy if exists contadores_insert_own on storage.objects;
create policy contadores_insert_own on storage.objects
  for insert
  to public
  with check (((bucket_id = 'contadores'::text) and ((storage.foldername(name))[1] = (auth.uid())::text)));

drop policy if exists contadores_read_own on storage.objects;
create policy contadores_read_own on storage.objects
  for select
  to public
  using (((bucket_id = 'contadores'::text) and (public.is_admin() or ((storage.foldername(name))[1] = (auth.uid())::text))));

drop policy if exists faturas_storage_insert_own on storage.objects;
create policy faturas_storage_insert_own on storage.objects
  for insert
  to authenticated
  with check (((bucket_id = 'faturas'::text) and ((storage.foldername(name))[1] = (auth.uid())::text)));

drop policy if exists faturas_storage_insert_staff on storage.objects;
create policy faturas_storage_insert_staff on storage.objects
  for insert
  to authenticated
  with check (((bucket_id = 'faturas'::text) and (public.current_profile_role() = any (array['admin'::text, 'colaborador'::text]))));

drop policy if exists faturas_storage_select_own on storage.objects;
create policy faturas_storage_select_own on storage.objects
  for select
  to authenticated
  using (((bucket_id = 'faturas'::text) and ((storage.foldername(name))[1] = (auth.uid())::text)));

drop policy if exists faturas_storage_select_staff on storage.objects;
create policy faturas_storage_select_staff on storage.objects
  for select
  to authenticated
  using (((bucket_id = 'faturas'::text) and (public.current_profile_role() = any (array['admin'::text, 'colaborador'::text]))));

drop policy if exists qualquer_um_pode_upload_documento on storage.objects;
create policy qualquer_um_pode_upload_documento on storage.objects
  for insert
  to public
  with check ((bucket_id = 'documentos'::text));

-- ----------------------------------------------------------------------------
-- Indexes
-- ----------------------------------------------------------------------------
create index if not exists idx_faturas_cliente
  on public.faturas using btree (cliente_id, data_emissao desc);

create index if not exists idx_faturas_estado
  on public.faturas using btree (estado);

create index if not exists idx_leituras_cliente
  on public.leituras using btree (cliente_id, data_leitura desc);

create index if not exists idx_comprovativos_fatura
  on public.comprovativos using btree (fatura_id);

-- ----------------------------------------------------------------------------
-- Table and sequence grants
-- ----------------------------------------------------------------------------
grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.profiles to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.clientes to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.solicitacoes_adesao to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.tarifas to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.leituras to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.faturas to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.comprovativos to anon, authenticated, service_role;

grant delete, insert, maintain, references, select, trigger, truncate, update
  on table public.faturas_anexadas to anon, authenticated, service_role;

grant select, update, usage
  on sequence public.fatura_seq to anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Function grants
-- ----------------------------------------------------------------------------
revoke all on function public.current_profile_role() from public;
grant execute on function public.current_profile_role() to anon, authenticated, service_role;

grant execute on function public.is_admin() to public, anon, authenticated, service_role;

grant execute on function public.handle_new_user() to public, anon, authenticated, service_role;

grant execute on function public.registar_leitura_e_fatura(uuid, numeric, text, text, boolean)
  to public, anon, authenticated, service_role;

grant execute on function public.submeter_comprovativo(uuid, text)
  to public, anon, authenticated, service_role;

grant execute on function public.validar_comprovativo(uuid, boolean, text)
  to public, anon, authenticated, service_role;

revoke all on function public.aprovar_cliente_seguro(uuid) from public, anon;
grant execute on function public.aprovar_cliente_seguro(uuid) to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Default privileges for future objects created by the postgres role
-- (matches the current project; platform bootstrap already sets most of it)
-- ----------------------------------------------------------------------------
alter default privileges for role postgres in schema public
  grant select, update, usage on sequences to anon, authenticated, service_role;

alter default privileges for role postgres in schema public
  revoke all on functions from public;

alter default privileges for role postgres in schema public
  grant execute on functions to anon, authenticated, service_role;

alter default privileges for role postgres in schema public
  grant delete, insert, maintain, references, select, trigger, truncate, update
  on tables to anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Storage buckets (rows, not schema; captured through the Management API)
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('comprovativos', 'comprovativos', false, null::bigint, array['image/jpeg', 'image/png']::text[]),
  ('contadores',    'contadores',    false, null::bigint, array['image/jpeg', 'image/png']::text[]),
  ('documentos',    'documentos',    false, null::bigint, null::text[]),
  ('faturas',       'faturas',       false, null::bigint, null::text[])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- ----------------------------------------------------------------------------
-- New auth users get a profile row (role is always forced to 'client')
-- ----------------------------------------------------------------------------
create or replace trigger on_auth_user_created
  after insert on auth.users
  for each row
  execute function public.handle_new_user();

-- ============================================================================
-- End of baseline
-- ============================================================================
