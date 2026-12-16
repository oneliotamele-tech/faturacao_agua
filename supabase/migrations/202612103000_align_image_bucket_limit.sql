-- Align Supabase Storage bucket limits with the package limit enforced by
-- validar_limite_storage_pacote (10 MiB per operational image).
update storage.buckets
set file_size_limit = 10485760
where id in ('faturas', 'contadores', 'comprovativos');
