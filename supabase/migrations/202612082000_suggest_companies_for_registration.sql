create or replace function public.sugerir_empresas_registo(p_prefixo text)
returns table (nome text)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select e.nome
  from public.empresas e
  where char_length(btrim(coalesce(p_prefixo, ''))) >= 2
    and lower(left(btrim(e.nome), char_length(btrim(p_prefixo)))) =
        lower(btrim(p_prefixo))
  order by lower(e.nome)
  limit 8;
$$;

revoke all on function public.sugerir_empresas_registo(text)
  from public, anon, authenticated;
grant execute on function public.sugerir_empresas_registo(text)
  to anon, authenticated;

comment on function public.sugerir_empresas_registo(text) is
  'Sugere apenas nomes de empresas pelo prefixo para o formulário público de adesão.';
