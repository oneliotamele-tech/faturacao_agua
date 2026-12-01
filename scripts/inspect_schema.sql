-- Inspeção read-only do esquema Supabase (Fase 0).
-- Executar no SQL Editor do dashboard e exportar os resultados.
-- Não altera dados nem estruturas.
--
-- NOTA: executar cada bloco numerado em separado; o SQL Editor devolve apenas
-- o resultado do último SELECT de cada execução.

-- 0. Versão do servidor
select version();

-- 1. Tabelas e colunas do schema public
select
  c.table_name,
  c.ordinal_position,
  c.column_name,
  c.data_type,
  c.udt_name,
  c.is_nullable,
  c.column_default,
  c.character_maximum_length,
  c.numeric_precision,
  c.numeric_scale
from information_schema.columns c
where c.table_schema = 'public'
order by c.table_name, c.ordinal_position;

-- 2. Constraints (PK, FK, UNIQUE, CHECK)
select
  n.nspname as schema_name,
  t.relname as table_name,
  con.conname as constraint_name,
  con.contype as constraint_type,
  pg_get_constraintdef(con.oid) as definition
from pg_constraint con
join pg_class t on t.oid = con.conrelid
join pg_namespace n on n.oid = t.relnamespace
where n.nspname = 'public'
order by t.relname, con.contype, con.conname;

-- 3. Índices
select schemaname, tablename, indexname, indexdef
from pg_indexes
where schemaname = 'public'
order by tablename, indexname;

-- 4. Políticas RLS (public e storage)
select
  schemaname,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual,
  with_check
from pg_policies
where schemaname in ('public', 'storage')
order by schemaname, tablename, policyname;

-- 5. Funções do schema public (definição completa)
select
  n.nspname as schema_name,
  p.proname as function_name,
  pg_get_function_identity_arguments(p.oid) as arguments,
  pg_get_function_result(p.oid) as return_type,
  p.prosecdef as security_definer,
  p.proconfig as function_config,
  pg_get_functiondef(p.oid) as definition
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
order by p.proname;

-- 6. Triggers (exclui os internos)
select
  n.nspname as schema_name,
  t.relname as table_name,
  tg.tgname as trigger_name,
  pg_get_triggerdef(tg.oid) as definition
from pg_trigger tg
join pg_class t on t.oid = tg.tgrelid
join pg_namespace n on n.oid = t.relnamespace
where not tg.tgisinternal
  and n.nspname = 'public'
order by t.relname, tg.tgname;

-- 7. Buckets de Storage
select id, name, public, file_size_limit, allowed_mime_types, created_at
from storage.buckets
order by id;

-- 8. Grants relevantes em tabelas
select table_schema, table_name, grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and grantee in ('anon', 'authenticated', 'service_role')
order by table_name, grantee, privilege_type;

-- 9. Contagens (sem expor dados pessoais)
select 'profiles' as table_name, count(*) as total from public.profiles
union all
select 'clientes', count(*) from public.clientes
union all
select 'solicitacoes_adesao', count(*) from public.solicitacoes_adesao
union all
select 'faturas', count(*) from public.faturas
union all
select 'leituras', count(*) from public.leituras
union all
select 'comprovativos', count(*) from public.comprovativos
union all
select 'faturas_anexadas', count(*) from public.faturas_anexadas;
