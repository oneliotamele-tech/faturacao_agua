alter table public.empresas
  add column if not exists estado text not null default 'ativa'
    check (estado in ('ativa', 'eliminacao_pendente', 'arquivada'));

alter table public.profiles
  drop constraint if exists profiles_role_check;
alter table public.profiles
  add constraint profiles_role_check
  check (role in (
    'admin', 'client', 'colaborador', 'programador', 'pendente', 'arquivada'
  ));
alter table public.profiles
  drop constraint if exists profiles_empresa_role_check;
alter table public.profiles
  add constraint profiles_empresa_role_check check (
    (role in ('admin', 'client', 'colaborador') and empresa_id is not null)
    or (role in ('programador', 'pendente', 'arquivada') and empresa_id is null)
  ) not valid;
alter table public.profiles
  validate constraint profiles_empresa_role_check;

create table if not exists public.solicitacoes_eliminacao_empresa (
  id uuid primary key default extensions.uuid_generate_v4(),
  empresa_id uuid not null references public.empresas(id),
  empresa_nome text not null,
  solicitado_por uuid references public.profiles(id) on delete set null,
  solicitado_em timestamptz not null default now(),
  elimina_em timestamptz not null default now() + interval '30 days',
  estado text not null default 'pendente'
    check (estado in ('pendente', 'revertida', 'finalizada')),
  decidido_por uuid references public.profiles(id) on delete set null,
  decidido_em timestamptz
);

create unique index if not exists solicitacoes_eliminacao_empresa_ativa_idx
  on public.solicitacoes_eliminacao_empresa (empresa_id)
  where estado = 'pendente';
create index if not exists solicitacoes_eliminacao_empresa_pendentes_idx
  on public.solicitacoes_eliminacao_empresa (elimina_em)
  where estado = 'pendente';

alter table public.solicitacoes_eliminacao_empresa enable row level security;
revoke all on public.solicitacoes_eliminacao_empresa from anon, authenticated;
grant select on public.solicitacoes_eliminacao_empresa to authenticated;
drop policy if exists solicitacoes_eliminacao_empresa_programador
  on public.solicitacoes_eliminacao_empresa;
create policy solicitacoes_eliminacao_empresa_programador
  on public.solicitacoes_eliminacao_empresa
  for select to authenticated
  using (public.is_programador());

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
    and e.estado = 'ativa'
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
    and (
      p.role = 'programador'
      or e.estado = 'ativa'
    )
  limit 1
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.current_profile_role() = 'admin'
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
      and e.estado = 'ativa'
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
      and e.estado = 'ativa'
  )
$$;

revoke all on function public.current_profile_role() from public, anon;
revoke all on function public.is_admin() from public, anon;
revoke all on function public.is_staff() from public, anon;
grant execute on function public.current_profile_role() to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_staff() to authenticated;

drop policy if exists clientes_select_tenant on public.clientes;
create policy clientes_select_tenant on public.clientes
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
    and (
      profile_id = auth.uid()
      or (empresa_id = public.current_user_empresa_id()
          and public.current_profile_role() in ('admin', 'colaborador'))
    )
  );

drop policy if exists faturas_select_tenant on public.faturas;
create policy faturas_select_tenant on public.faturas
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
    and exists (
      select 1 from public.clientes c
      where c.id = faturas.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );

drop policy if exists leituras_select_tenant on public.leituras;
create policy leituras_select_tenant on public.leituras
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
    and exists (
      select 1 from public.clientes c
      where c.id = leituras.cliente_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );

drop policy if exists comprovativos_select_tenant on public.comprovativos;
create policy comprovativos_select_tenant on public.comprovativos
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
    and exists (
      select 1
      from public.faturas f
      join public.clientes c on c.id = f.cliente_id
      where f.id = comprovativos.fatura_id
        and (
          c.profile_id = auth.uid()
          or (c.empresa_id = public.current_user_empresa_id()
              and public.current_profile_role() in ('admin', 'colaborador'))
        )
    )
  );

drop policy if exists faturas_anexadas_select_tenant
  on public.faturas_anexadas;
create policy faturas_anexadas_select_tenant on public.faturas_anexadas
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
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

drop policy if exists company_read_own_or_staff on storage.objects;
create policy company_read_own_or_staff on storage.objects
  for select to authenticated
  using (
    bucket_id in ('comprovativos', 'contadores', 'faturas')
    and public.current_user_empresa_id() is not null
    and (
      (storage.foldername(name))[1] = auth.uid()::text
      or (
        public.current_profile_role() in ('admin', 'colaborador')
        and (
          exists (
            select 1
            from public.leituras l
            join public.clientes c on c.id = l.cliente_id
            where l.foto_contador_url = storage.objects.name
              and c.empresa_id = public.current_user_empresa_id()
          )
          or exists (
            select 1
            from public.comprovativos cp
            join public.faturas f on f.id = cp.fatura_id
            join public.clientes c on c.id = f.cliente_id
            where cp.ficheiro_url = storage.objects.name
              and c.empresa_id = public.current_user_empresa_id()
          )
          or exists (
            select 1
            from public.faturas_anexadas a
            join public.clientes c on c.id = a.cliente_id
            where a.foto_fatura_url = storage.objects.name
              and c.empresa_id = public.current_user_empresa_id()
          )
        )
      )
    )
  );

drop policy if exists company_upload_own on storage.objects;
create policy company_upload_own on storage.objects
  for insert to authenticated
  with check (
    bucket_id in ('comprovativos', 'contadores', 'faturas')
    and public.current_user_empresa_id() is not null
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create or replace function public.pode_submeter_pedido_empresa()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select auth.uid() is null
    or not exists (
      select 1
      from public.profiles p
      join public.empresas e on e.id = p.empresa_id
      where p.id = auth.uid()
        and e.estado <> 'ativa'
    )
$$;

drop policy if exists company_document_upload on storage.objects;
create policy company_document_upload on storage.objects
  for insert to anon, authenticated
  with check (
    bucket_id = 'documentos'
    and (storage.foldername(name))[1] = 'adesoes'
    and public.pode_submeter_pedido_empresa()
  );

alter table public.clientes
  alter column profile_id drop not null;
alter table public.clientes
  drop constraint if exists clientes_profile_id_fkey;
alter table public.clientes
  add constraint clientes_profile_id_fkey
  foreign key (profile_id) references public.profiles(id) on delete set null;

drop policy if exists solicitacoes_eliminacao_read_tenant
  on public.solicitacoes_eliminacao;
create policy solicitacoes_eliminacao_read_tenant
  on public.solicitacoes_eliminacao
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
    and (
      solicitado_por = auth.uid()
      or public.is_empresa_admin(empresa_id)
    )
  );

drop policy if exists pedidos_alteracao_read_tenant
  on public.pedidos_alteracao;
create policy pedidos_alteracao_read_tenant
  on public.pedidos_alteracao
  for select to authenticated
  using (
    public.current_user_empresa_id() is not null
    and (
      solicitado_por = auth.uid()
      or public.is_empresa_admin(empresa_id)
    )
  );

create or replace function public.impedir_pedido_por_empresa_bloqueada()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_table_name = 'solicitacoes_adesao'
     and exists (
       select 1 from public.empresas e
       where e.id = new.empresa_id
         and e.estado <> 'ativa'
     ) then
    raise exception 'Esta empresa está bloqueada e não aceita novos pedidos.';
  end if;

  if auth.uid() is not null and exists (
    select 1
    from public.profiles p
    join public.empresas e on e.id = p.empresa_id
    where p.id = auth.uid()
      and e.estado <> 'ativa'
  ) then
    raise exception 'A empresa desta conta está bloqueada.';
  end if;

  return new;
end;
$$;

drop trigger if exists impedir_adesao_empresa_bloqueada
  on public.solicitacoes_adesao;
create trigger impedir_adesao_empresa_bloqueada
  before insert on public.solicitacoes_adesao
  for each row execute function public.impedir_pedido_por_empresa_bloqueada();

drop trigger if exists impedir_criacao_empresa_bloqueada
  on public.solicitacoes_empresa;
create trigger impedir_criacao_empresa_bloqueada
  before insert on public.solicitacoes_empresa
  for each row execute function public.impedir_pedido_por_empresa_bloqueada();
revoke all on function public.impedir_pedido_por_empresa_bloqueada()
  from public, anon, authenticated;

create or replace function public.solicitar_eliminacao_empresa()
returns timestamptz
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa_id uuid := public.current_user_empresa_id();
  v_empresa_nome text;
  v_elimina_em timestamptz;
begin
  if auth.uid() is null or v_empresa_id is null
     or not public.is_empresa_admin(v_empresa_id) then
    raise exception 'Apenas um administrador de empresa ativa pode solicitar a eliminação.';
  end if;

  select nome into v_empresa_nome
  from public.empresas
  where id = v_empresa_id and estado = 'ativa'
  for update;

  if not found then
    raise exception 'A empresa não está ativa.';
  end if;

  insert into public.solicitacoes_eliminacao_empresa (
    empresa_id, empresa_nome, solicitado_por
  ) values (v_empresa_id, v_empresa_nome, auth.uid())
  returning elimina_em into v_elimina_em;

  update public.empresas
  set estado = 'eliminacao_pendente'
  where id = v_empresa_id;

  return v_elimina_em;
end;
$$;

create or replace function public.obter_estado_empresa_atual()
returns jsonb
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    (
      select jsonb_build_object(
        'estado', case
          when p.role = 'arquivada' then 'arquivada'
          else coalesce(e.estado, 'sem_empresa')
        end,
        'empresa', e.nome
      )
      from public.profiles p
      left join public.empresas e on e.id = p.empresa_id
      where p.id = auth.uid()
      limit 1
    ),
    jsonb_build_object('estado', 'sem_empresa')
  )
$$;

create or replace function public.reverter_eliminacao_empresa(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_empresa_id uuid;
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode reverter uma eliminação.';
  end if;

  select empresa_id into v_empresa_id
  from public.solicitacoes_eliminacao_empresa
  where id = p_id
    and estado = 'pendente'
    and elimina_em > now()
  for update;

  if not found then
    raise exception 'O prazo de reversão terminou ou o pedido já foi processado.';
  end if;

  update public.empresas
  set estado = 'ativa'
  where id = v_empresa_id
    and estado = 'eliminacao_pendente';

  if not found then
    raise exception 'A empresa não está em eliminação pendente.';
  end if;

  update public.solicitacoes_eliminacao_empresa
  set estado = 'revertida',
      decidido_por = auth.uid(),
      decidido_em = now()
  where id = p_id;
end;
$$;

create or replace function public.obter_documentos_empresa_para_eliminar(
  p_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public, storage, pg_temp
as $$
declare
  v_empresa_id uuid;
  v_documentos jsonb;
begin
  if not public.is_programador() then
    raise exception 'Acesso reservado ao programador.';
  end if;

  select empresa_id into v_empresa_id
  from public.solicitacoes_eliminacao_empresa
  where id = p_id
    and estado = 'pendente'
    and elimina_em <= now();

  if not found then
    raise exception 'A empresa só pode ser arquivada após os 30 dias.';
  end if;

  select coalesce(jsonb_agg(q.name), '[]'::jsonb)
  into v_documentos
  from (
    select distinct o.name
    from storage.objects o
    where o.bucket_id = 'documentos'
      and (
        exists (
          select 1 from public.solicitacoes_adesao s
          where s.empresa_id = v_empresa_id
            and s.documento_url = o.name
        )
        or exists (
          select 1 from public.solicitacoes_empresa s
          where s.empresa_id = v_empresa_id
            and s.documento_url = o.name
        )
      )
      and not exists (
        select 1 from public.solicitacoes_adesao s
        where s.empresa_id is distinct from v_empresa_id
          and s.documento_url = o.name
        union all
        select 1 from public.solicitacoes_empresa s
        where s.empresa_id is distinct from v_empresa_id
          and s.documento_url = o.name
      )
  ) q;

  return v_documentos;
end;
$$;

create or replace function public.finalizar_eliminacao_empresa(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, auth, extensions, storage, pg_temp
as $$
declare
  v_empresa_id uuid;
  v_user_ids uuid[];
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode confirmar a eliminação definitiva.';
  end if;

  select empresa_id into v_empresa_id
  from public.solicitacoes_eliminacao_empresa
  where id = p_id
    and estado = 'pendente'
    and elimina_em <= now()
  for update;

  if not found then
    raise exception 'O prazo de 30 dias ainda não terminou ou o pedido já foi processado.';
  end if;

  if exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'documentos'
      and (
        exists (
          select 1 from public.solicitacoes_adesao s
          where s.empresa_id = v_empresa_id
            and s.documento_url = o.name
        )
        or exists (
          select 1 from public.solicitacoes_empresa s
          where s.empresa_id = v_empresa_id
            and s.documento_url = o.name
        )
      )
      and not exists (
        select 1 from public.solicitacoes_adesao s
        where s.empresa_id is distinct from v_empresa_id
          and s.documento_url = o.name
        union all
        select 1 from public.solicitacoes_empresa s
        where s.empresa_id is distinct from v_empresa_id
          and s.documento_url = o.name
      )
  ) then
    raise exception 'Remova primeiro os documentos de adesão pelo Storage e tente novamente.';
  end if;

  update public.clientes
  set profile_id = null,
      codigo_cliente = 'ARQ-' || replace(id::text, '-', ''),
      nome = 'Cliente arquivado',
      email = null,
      endereco = null,
      latitude = null,
      longitude = null,
      ativo = false
  where empresa_id = v_empresa_id;

  select coalesce(array_agg(id), '{}'::uuid[])
  into v_user_ids
  from public.profiles
  where empresa_id = v_empresa_id;

  delete from public.solicitacoes_eliminacao
  where empresa_id = v_empresa_id;
  delete from public.pedidos_alteracao
  where empresa_id = v_empresa_id;
  delete from public.lixeira
  where empresa_id = v_empresa_id;
  delete from public.solicitacoes_adesao
  where empresa_id = v_empresa_id;
  delete from public.solicitacoes_empresa
  where empresa_id = v_empresa_id;

  update public.profiles
  set nome = 'Conta arquivada',
      telefone = null,
      email = 'arquivada+' || replace(id::text, '-', '') || '@invalid.local',
      role = 'arquivada',
      empresa_id = null
  where id = any(v_user_ids);

  delete from auth.identities
  where user_id = any(v_user_ids);

  update auth.users u
  set email = 'arquivada+' || replace(u.id::text, '-', '') || '@invalid.local',
      encrypted_password = extensions.crypt(
        encode(extensions.gen_random_bytes(32), 'hex'),
        extensions.gen_salt('bf')
      ),
      raw_user_meta_data = '{}'::jsonb,
      raw_app_meta_data = '{"provider":"email","providers":["email"],"role":"arquivada"}'::jsonb,
      email_confirmed_at = null,
      confirmation_token = '',
      recovery_token = '',
      email_change_token_new = '',
      email_change = '',
      email_change_token_current = '',
      phone_change = '',
      phone_change_token = '',
      phone = null,
      phone_confirmed_at = null,
      reauthentication_token = '',
      banned_until = now() + interval '100 years',
      updated_at = now()
  where u.id = any(v_user_ids);

  update public.empresas
  set estado = 'arquivada'
  where id = v_empresa_id
    and estado = 'eliminacao_pendente';

  if not found then
    raise exception 'A empresa deixou de estar em eliminação pendente.';
  end if;

  update public.solicitacoes_eliminacao_empresa
  set estado = 'finalizada',
      decidido_por = auth.uid(),
      decidido_em = now()
  where id = p_id;
end;
$$;

create or replace function public.pode_eliminar_documento_empresa(
  p_name text
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.is_programador()
    and exists (
      select 1
      from public.solicitacoes_eliminacao_empresa r
      where r.estado = 'pendente'
        and r.elimina_em <= now()
        and (
          exists (
            select 1
            from public.solicitacoes_adesao s
            where s.empresa_id = r.empresa_id
              and s.documento_url = p_name
          )
          or exists (
            select 1
            from public.solicitacoes_empresa s
            where s.empresa_id = r.empresa_id
              and s.documento_url = p_name
          )
        )
        and not exists (
          select 1
          from public.solicitacoes_adesao s
          where s.empresa_id is distinct from r.empresa_id
            and s.documento_url = p_name
          union all
          select 1
          from public.solicitacoes_empresa s
          where s.empresa_id is distinct from r.empresa_id
            and s.documento_url = p_name
        )
    )
$$;

drop policy if exists company_document_delete_after_retention
  on storage.objects;
create policy company_document_delete_after_retention
  on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'documentos'
    and public.pode_eliminar_documento_empresa(name)
  );

revoke all on function public.pode_eliminar_documento_empresa(text)
  from public, anon;
revoke all on function public.pode_submeter_pedido_empresa()
  from public;
grant execute on function public.pode_eliminar_documento_empresa(text)
  to authenticated;
grant execute on function public.pode_submeter_pedido_empresa()
  to anon, authenticated;

revoke all on function public.solicitar_eliminacao_empresa()
  from public, anon;
revoke all on function public.obter_estado_empresa_atual()
  from public, anon;
revoke all on function public.reverter_eliminacao_empresa(uuid)
  from public, anon;
revoke all on function public.obter_documentos_empresa_para_eliminar(uuid)
  from public, anon;
revoke all on function public.finalizar_eliminacao_empresa(uuid)
  from public, anon;
grant execute on function public.solicitar_eliminacao_empresa()
  to authenticated;
grant execute on function public.obter_estado_empresa_atual()
  to authenticated;
grant execute on function public.reverter_eliminacao_empresa(uuid)
  to authenticated;
grant execute on function public.obter_documentos_empresa_para_eliminar(uuid)
  to authenticated;
grant execute on function public.finalizar_eliminacao_empresa(uuid)
  to authenticated;
