-- Corrige políticas RLS recursivas na tabela profiles.
-- Execute esta migração no Supabase SQL Editor.

create or replace function public.current_profile_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role
  from public.profiles
  where id = auth.uid()
  limit 1;
$$;

revoke all on function public.current_profile_role() from public;
grant execute on function public.current_profile_role() to authenticated;

do $$
declare
  policy_record record;
begin
  for policy_record in
    select policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = 'profiles'
  loop
    execute format(
      'drop policy %I on public.profiles',
      policy_record.policyname
    );
  end loop;
end $$;

alter table public.profiles enable row level security;

create policy profiles_select_own
on public.profiles
for select
to authenticated
using (id = auth.uid());

create policy profiles_select_staff
on public.profiles
for select
to authenticated
using (
  public.current_profile_role() in ('admin', 'colaborador')
);

create policy profiles_update_own
on public.profiles
for update
to authenticated
using (id = auth.uid())
with check (
  id = auth.uid()
  and role is not distinct from public.current_profile_role()
);

create policy profiles_update_admin
on public.profiles
for update
to authenticated
using (public.current_profile_role() = 'admin')
with check (public.current_profile_role() = 'admin');
