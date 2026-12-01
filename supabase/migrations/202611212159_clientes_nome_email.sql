alter table public.clientes
  add column if not exists nome text,
  add column if not exists email text;

update public.clientes c
set
  nome = coalesce(p.nome, c.nome, 'Cliente sem nome'),
  email = coalesce(p.email, u.email, c.email)
from public.profiles p
left join auth.users u on u.id = p.id
where c.profile_id = p.id;

-- Nota (30/11/2026): esta migração histórica foi sanitizada.
-- Foram removidos os updates com um email pessoal e a função
-- public.aprovar_cliente(uuid), que usava uma password fixa.
-- A função segura é criada em 202611221905_secure_account_approval.sql.
-- O schema final e o comportamento da aplicação não mudam.
