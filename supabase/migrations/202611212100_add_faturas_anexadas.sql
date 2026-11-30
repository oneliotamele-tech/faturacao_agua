insert into storage.buckets (id, name, public)
values ('faturas', 'faturas', false)
on conflict (id) do nothing;

create table if not exists public.faturas_anexadas (
  id uuid primary key default extensions.uuid_generate_v4(),
  cliente_id uuid not null references public.clientes(id) on delete cascade,
  numero_fatura text not null,
  valor numeric not null check (valor > 0),
  data_vencimento date not null,
  foto_fatura_url text not null,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'aprovada', 'rejeitada')),
  created_at timestamptz not null default now()
);

alter table public.faturas_anexadas enable row level security;

drop policy if exists faturas_anexadas_select_own on public.faturas_anexadas;
create policy faturas_anexadas_select_own
on public.faturas_anexadas
for select
to authenticated
using (
  exists (
    select 1
    from public.clientes c
    where c.id = faturas_anexadas.cliente_id
      and c.profile_id = auth.uid()
  )
);

drop policy if exists faturas_anexadas_insert_own on public.faturas_anexadas;
create policy faturas_anexadas_insert_own
on public.faturas_anexadas
for insert
to authenticated
with check (
  exists (
    select 1
    from public.clientes c
    where c.id = faturas_anexadas.cliente_id
      and c.profile_id = auth.uid()
  )
  and estado = 'pendente'
);

drop policy if exists faturas_anexadas_select_staff on public.faturas_anexadas;
create policy faturas_anexadas_select_staff
on public.faturas_anexadas
for select
to authenticated
using (public.current_profile_role() in ('admin', 'colaborador'));

drop policy if exists faturas_anexadas_update_admin on public.faturas_anexadas;
create policy faturas_anexadas_update_admin
on public.faturas_anexadas
for update
to authenticated
using (public.current_profile_role() = 'admin')
with check (public.current_profile_role() = 'admin');

drop policy if exists faturas_storage_select_own on storage.objects;
create policy faturas_storage_select_own
on storage.objects
for select
to authenticated
using (
  bucket_id = 'faturas'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists faturas_storage_insert_own on storage.objects;
create policy faturas_storage_insert_own
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'faturas'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists faturas_anexadas_insert_staff on public.faturas_anexadas;
create policy faturas_anexadas_insert_staff
on public.faturas_anexadas
for insert
to authenticated
with check (
  public.current_profile_role() in ('admin', 'colaborador')
  and estado = 'pendente'
);

drop policy if exists faturas_storage_insert_staff on storage.objects;
create policy faturas_storage_insert_staff
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'faturas'
  and public.current_profile_role() in ('admin', 'colaborador')
);

drop policy if exists faturas_storage_select_staff on storage.objects;
create policy faturas_storage_select_staff
on storage.objects
for select
to authenticated
using (
  bucket_id = 'faturas'
  and public.current_profile_role() in ('admin', 'colaborador')
);
