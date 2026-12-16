-- Hierarchical profile changes, programmer account lifecycle, and audit history.

alter table public.pedidos_alteracao
  drop constraint if exists pedidos_alteracao_entidade_check;
alter table public.pedidos_alteracao
  add constraint pedidos_alteracao_entidade_check
  check (entidade in ('clientes', 'profiles', 'empresas'));
alter table public.pedidos_alteracao
  add column if not exists empresa_id uuid references public.empresas(id)
    on delete set null;

update public.pedidos_alteracao pa
set empresa_id = coalesce(
  (select p.empresa_id from public.profiles p where p.id = pa.registo_id),
  (select c.empresa_id from public.clientes c where c.id = pa.registo_id),
  (select e.id from public.empresas e where e.id = pa.registo_id)
)
where pa.empresa_id is null;

create table if not exists public.solicitacoes_eliminacao_conta (
  id uuid primary key default extensions.uuid_generate_v4(),
  profile_id uuid references public.profiles(id) on delete set null,
  nome_conta text not null,
  email_conta text,
  role_conta text not null,
  empresa_id uuid references public.empresas(id) on delete set null,
  solicitado_por uuid,
  solicitante_nome text,
  solicitante_email text,
  solicitado_em timestamptz not null default now(),
  elimina_em timestamptz not null default now() + interval '30 days',
  ban_anterior_ate timestamptz,
  estado text not null default 'pendente'
    check (estado in ('pendente', 'revertida', 'arquivada')),
  decidido_por uuid,
  decidido_por_nome text,
  decidido_em timestamptz
);

create unique index if not exists solicitacoes_eliminacao_conta_pendente_idx
  on public.solicitacoes_eliminacao_conta (profile_id)
  where estado = 'pendente';
create index if not exists solicitacoes_eliminacao_conta_estado_idx
  on public.solicitacoes_eliminacao_conta (estado, elimina_em);

alter table public.solicitacoes_eliminacao_conta enable row level security;
revoke all on public.solicitacoes_eliminacao_conta from anon, authenticated;
grant select on public.solicitacoes_eliminacao_conta to authenticated;
drop policy if exists solicitacoes_eliminacao_conta_programador
  on public.solicitacoes_eliminacao_conta;
create policy solicitacoes_eliminacao_conta_programador
  on public.solicitacoes_eliminacao_conta
  for select to authenticated
  using (public.is_programador());

create table if not exists public.historico_atividade (
  id bigint generated always as identity primary key,
  tabela text not null,
  acao text not null,
  registo_id text,
  referencia text,
  utilizador_id uuid,
  utilizador_nome text,
  utilizador_email text,
  utilizador_perfil text,
  campos_alterados jsonb not null default '[]'::jsonb,
  ocorrido_em timestamptz not null default now()
);

create index if not exists historico_atividade_ocorrido_idx
  on public.historico_atividade (ocorrido_em desc);
create index if not exists historico_atividade_utilizador_idx
  on public.historico_atividade (utilizador_id, ocorrido_em desc);

alter table public.historico_atividade enable row level security;
revoke all on public.historico_atividade from anon, authenticated;
grant select on public.historico_atividade to authenticated;
drop policy if exists historico_atividade_programador
  on public.historico_atividade;
create policy historico_atividade_programador
  on public.historico_atividade
  for select to authenticated
  using (public.is_programador());

create or replace function public.registar_evento_sessao(p_acao text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_nome text;
  v_email text;
  v_role text;
begin
  if auth.uid() is null
     or p_acao not in ('login', 'logout', 'password_change') then
    raise exception 'Evento de sessão inválido.';
  end if;

  select nome, email, role
  into v_nome, v_email, v_role
  from public.profiles
  where id = auth.uid();

  insert into public.historico_atividade (
    tabela, acao, registo_id, referencia, utilizador_id,
    utilizador_nome, utilizador_email, utilizador_perfil
  ) values (
    'auth',
    p_acao,
    auth.uid()::text,
    v_nome,
    auth.uid(),
    coalesce(v_nome, 'Utilizador'),
    v_email,
    coalesce(v_role, auth.jwt() ->> 'role', 'utilizador')
  );
end;
$$;

revoke all on function public.registar_evento_sessao(text)
  from public, anon;
grant execute on function public.registar_evento_sessao(text)
  to authenticated;

create or replace function public.registar_atividade_tabela()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old jsonb := '{}'::jsonb;
  v_new jsonb := '{}'::jsonb;
  v_row jsonb;
  v_actor uuid := auth.uid();
  v_actor_name text;
  v_actor_email text;
  v_actor_role text;
  v_reference text;
  v_changed jsonb := '[]'::jsonb;
begin
  if tg_op in ('UPDATE', 'DELETE') then
    v_old := to_jsonb(old);
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    v_new := to_jsonb(new);
  end if;
  v_row := case when tg_op = 'DELETE' then v_old else v_new end;

  if v_actor is not null then
    select nome, email, role
    into v_actor_name, v_actor_email, v_actor_role
    from public.profiles
    where id = v_actor;
  end if;

  if tg_op = 'UPDATE' then
    select coalesce(jsonb_agg(n.key order by n.key), '[]'::jsonb)
    into v_changed
    from jsonb_each(v_new) n
    where v_old -> n.key is distinct from n.value;
  end if;

  v_reference := coalesce(
    nullif(v_row ->> 'nome', ''),
    nullif(v_row ->> 'nome_conta', ''),
    nullif(v_row ->> 'numero_fatura', ''),
    nullif(v_row ->> 'empresa_nome', ''),
    nullif(v_row ->> 'nome_empresa', ''),
    nullif(v_row ->> 'referencia', ''),
    nullif(v_row ->> 'email', '')
  );

  insert into public.historico_atividade (
    tabela, acao, registo_id, referencia, utilizador_id,
    utilizador_nome, utilizador_email, utilizador_perfil, campos_alterados
  ) values (
    tg_table_name,
    lower(tg_op),
    v_row ->> 'id',
    v_reference,
    v_actor,
    coalesce(v_actor_name, v_row ->> 'solicitante_nome', v_row ->> 'nome', 'Sistema'),
    coalesce(v_actor_email, v_row ->> 'email'),
    coalesce(v_actor_role, v_row ->> 'tipo_conta', auth.jwt() ->> 'role', 'sistema'),
    v_changed
  );

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

revoke all on function public.registar_atividade_tabela()
  from public, anon, authenticated;

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'empresas',
    'profiles',
    'clientes',
    'solicitacoes_empresa',
    'solicitacoes_adesao',
    'solicitacoes_eliminacao',
    'solicitacoes_eliminacao_empresa',
    'solicitacoes_eliminacao_conta',
    'pedidos_alteracao',
    'lixeira',
    'tarifas',
    'faturas',
    'leituras',
    'comprovativos',
    'faturas_anexadas',
    'atividade_colaboradores'
  ] loop
    if to_regclass('public.' || v_table) is not null then
      execute format(
        'drop trigger if exists registar_atividade on public.%I',
        v_table
      );
      execute format(
        'create trigger registar_atividade after insert or update or delete '
        'on public.%I for each row execute function '
        'public.registar_atividade_tabela()',
        v_table
      );
    end if;
  end loop;
end;
$$;

create or replace function public.perfil_com_eliminacao_bloqueada(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.solicitacoes_eliminacao_conta d
    where d.profile_id = p_uid
      and d.estado in ('pendente', 'arquivada')
  )
$$;

revoke all on function public.perfil_com_eliminacao_bloqueada(uuid)
  from public, anon;
grant execute on function public.perfil_com_eliminacao_bloqueada(uuid)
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
    and not public.perfil_com_eliminacao_bloqueada(p.id)
    and (p.role = 'programador' or e.estado = 'ativa')
  limit 1
$$;

create or replace function public.is_programador()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.current_profile_role() = 'programador'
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
      and e.estado = 'ativa'
      and not public.perfil_com_eliminacao_bloqueada(p.id)
  )
$$;

create or replace function public.atualizar_perfil_programador(
  p_nome text,
  p_email_contacto text,
  p_telefone text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode alterar diretamente o próprio perfil.';
  end if;
  if nullif(trim(p_nome), '') is null
     or nullif(trim(p_email_contacto), '') is null
     or position('@' in p_email_contacto) < 2 then
    raise exception 'Nome e email de contacto válidos são obrigatórios.';
  end if;

  update public.profiles
  set nome = trim(p_nome),
      email = trim(p_email_contacto),
      telefone = nullif(trim(coalesce(p_telefone, '')), '')
  where id = auth.uid();
  if not found then
    raise exception 'Perfil de programador não encontrado.';
  end if;
end;
$$;

revoke all on function public.is_programador() from public, anon;
revoke all on function public.is_empresa_admin(uuid) from public, anon;
revoke all on function public.is_empresa_staff(uuid) from public, anon;
grant execute on function public.is_programador() to authenticated;
grant execute on function public.is_empresa_admin(uuid) to authenticated;
grant execute on function public.is_empresa_staff(uuid) to authenticated;
revoke all on function public.atualizar_perfil_programador(text, text, text)
  from public, anon;
grant execute on function public.atualizar_perfil_programador(text, text, text)
  to authenticated;

revoke update on public.profiles, public.clientes from authenticated;
revoke update (nome, email, telefone) on public.profiles from authenticated;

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

create or replace function public.aplicar_alteracao_registo(
  p_entidade text,
  p_registo_id uuid,
  p_dados jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cliente public.clientes%rowtype;
begin
  if p_dados is null or jsonb_typeof(p_dados) <> 'object' then
    raise exception 'Alteração inválida.';
  end if;
  if p_dados ? 'nome' and nullif(trim(p_dados ->> 'nome'), '') is null then
    raise exception 'O nome não pode ficar vazio.';
  end if;
  if p_dados ? 'email'
     and (
       position('@' in trim(p_dados ->> 'email')) < 2
       or position('.' in split_part(trim(p_dados ->> 'email'), '@', 2)) < 2
     ) then
    raise exception 'Email de contacto inválido.';
  end if;

  if p_entidade = 'clientes' then
    update public.clientes
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        endereco = coalesce(nullif(trim(p_dados ->> 'endereco'), ''), endereco)
    where id = p_registo_id
    returning * into v_cliente;

    if not found then
      raise exception 'Cliente não encontrado.';
    end if;

    update public.profiles
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        telefone = coalesce(nullif(trim(p_dados ->> 'telefone'), ''), telefone)
    where id = v_cliente.profile_id;
  elsif p_entidade = 'profiles' then
    update public.profiles
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        telefone = coalesce(nullif(trim(p_dados ->> 'telefone'), ''), telefone),
        role = case
          when p_dados ->> 'role' in ('admin', 'colaborador', 'client')
            then p_dados ->> 'role'
          else role
        end
    where id = p_registo_id;

    if not found then
      raise exception 'Conta não encontrada.';
    end if;

    update public.clientes
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email)
    where profile_id = p_registo_id;
  elsif p_entidade = 'empresas' then
    update public.empresas
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome)
    where id = p_registo_id and estado = 'ativa';

    if not found then
      raise exception 'Empresa ativa não encontrada.';
    end if;
  else
    raise exception 'Entidade não suportada para alteração.';
  end if;
end;
$$;

create or replace function public.pedir_alteracao_registo(
  p_entidade text,
  p_registo_id uuid,
  p_dados_novos jsonb,
  p_motivo text default null
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_nome text;
  v_email text;
  v_user_empresa uuid;
  v_target_empresa uuid;
  v_target_role text;
  v_cliente public.clientes%rowtype;
  v_antigos jsonb;
  v_referencia text;
  v_aplicar boolean := false;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sessão inválida. Entre novamente.';
  end if;
  if p_dados_novos is null
     or jsonb_typeof(p_dados_novos) <> 'object'
     or p_dados_novos = '{}'::jsonb then
    raise exception 'Nenhuma alteração indicada.';
  end if;
  if p_dados_novos ? 'nome'
     and nullif(trim(p_dados_novos ->> 'nome'), '') is null then
    raise exception 'O nome não pode ficar vazio.';
  end if;
  if p_dados_novos ? 'email'
     and (
       position('@' in trim(p_dados_novos ->> 'email')) < 2
       or position('.' in split_part(trim(p_dados_novos ->> 'email'), '@', 2)) < 2
     ) then
    raise exception 'Email de contacto inválido.';
  end if;

  select role, nome, email, empresa_id
  into v_role, v_nome, v_email, v_user_empresa
  from public.profiles
  where id = v_uid;
  if v_role is null then
    raise exception 'Perfil não encontrado.';
  end if;

  if p_entidade = 'clientes' then
    select * into v_cliente
    from public.clientes
    where id = p_registo_id;
    if not found then
      raise exception 'Cliente não encontrado.';
    end if;
    v_target_empresa := v_cliente.empresa_id;
    if v_role not in ('admin', 'colaborador')
       and v_cliente.profile_id <> v_uid then
      raise exception 'Só pode pedir alterações aos seus próprios dados.';
    end if;
    if v_role in ('admin', 'colaborador')
       and v_target_empresa is distinct from v_user_empresa then
      raise exception 'Não pode alterar dados de outra empresa.';
    end if;

    select jsonb_build_object(
      'nome', v_cliente.nome,
      'email', v_cliente.email,
      'endereco', v_cliente.endereco,
      'telefone', p.telefone
    )
    into v_antigos
    from public.profiles p
    where p.id = v_cliente.profile_id;
    v_referencia := coalesce(
      nullif(trim(v_cliente.nome), ''),
      nullif(trim(v_cliente.email), ''),
      'Cliente ' || coalesce(v_cliente.codigo_cliente, '')
    );
    v_aplicar := v_role = 'admin'
      and v_cliente.profile_id is distinct from v_uid;

  elsif p_entidade = 'profiles' then
    select role, empresa_id,
      jsonb_build_object(
        'nome', nome, 'email', email, 'telefone', telefone, 'role', role
      ),
      coalesce(nullif(trim(nome), ''), email)
    into v_target_role, v_target_empresa, v_antigos, v_referencia
    from public.profiles
    where id = p_registo_id;
    if v_antigos is null then
      raise exception 'Conta não encontrada.';
    end if;
    if p_registo_id <> v_uid then
      if v_role <> 'admin' or v_target_empresa is distinct from v_user_empresa then
        raise exception 'Só pode pedir alterações à sua conta.';
      end if;
      if v_target_role not in ('client', 'colaborador') then
        raise exception 'Alterações a administradores exigem o programador.';
      end if;
      v_aplicar := not coalesce(p_dados_novos ->> 'role' = 'admin', false);
    elsif v_role = 'programador' then
      if p_dados_novos ? 'role'
         and p_dados_novos ->> 'role' <> 'programador' then
        raise exception 'O perfil de programador não pode ser alterado por esta opção.';
      end if;
      v_aplicar := true;
    elsif v_role not in ('admin', 'client', 'colaborador') then
      raise exception 'Este perfil não pode pedir alterações.';
    elsif p_dados_novos ? 'role' then
      raise exception 'Só um administrador ou programador pode alterar o perfil da conta.';
    end if;

  elsif p_entidade = 'empresas' then
    if v_role <> 'admin' or p_registo_id is distinct from v_user_empresa then
      raise exception 'Apenas o administrador pode pedir alteração da sua empresa.';
    end if;
    select jsonb_build_object('nome', nome), nome
    into v_antigos, v_referencia
    from public.empresas
    where id = p_registo_id and estado = 'ativa';
    if v_antigos is null then
      raise exception 'Empresa ativa não encontrada.';
    end if;
    v_target_empresa := p_registo_id;
  else
    raise exception 'Entidade não suportada para alteração.';
  end if;

  if v_aplicar then
    perform public.aplicar_alteracao_registo(
      p_entidade, p_registo_id, p_dados_novos
    );
  end if;

  insert into public.pedidos_alteracao (
    entidade, tipo, registo_id, referencia, dados_antigos, dados_novos,
    estado, motivo_solicitacao, solicitado_por, solicitante_nome,
    solicitante_email, solicitante_role, decidido_por, decidido_em,
    empresa_id
  ) values (
    p_entidade, 'editar', p_registo_id, v_referencia, v_antigos,
    p_dados_novos,
    case when v_aplicar then 'aplicado' else 'pendente' end,
    nullif(left(coalesce(trim(p_motivo), ''), 500), ''),
    v_uid, v_nome, v_email, v_role,
    case when v_aplicar then v_uid else null end,
    case when v_aplicar then now() else null end,
    v_target_empresa
  )
  returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.decidir_pedido_alteracao(
  p_pedido_id uuid,
  p_aprovado boolean,
  p_motivo text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_pedido public.pedidos_alteracao%rowtype;
  v_uid uuid := auth.uid();
  v_role text := public.current_profile_role();
begin
  if v_role not in ('admin', 'programador') then
    raise exception 'Apenas o administrador ou programador podem decidir pedidos.';
  end if;
  if p_aprovado is null then
    raise exception 'Decisão inválida.';
  end if;

  select * into v_pedido
  from public.pedidos_alteracao
  where id = p_pedido_id
  for update;
  if not found then
    raise exception 'Pedido de alteração não encontrado.';
  end if;
  if v_pedido.estado <> 'pendente' then
    raise exception 'Este pedido já foi processado.';
  end if;

  if v_role = 'admin' then
    if v_pedido.solicitante_role not in ('client', 'colaborador')
       or v_pedido.empresa_id is distinct from public.current_user_empresa_id() then
      raise exception 'Este pedido exige aprovação do programador.';
    end if;
  elsif v_pedido.solicitante_role <> 'admin' then
    raise exception 'O programador só decide pedidos iniciados por administradores.';
  end if;

  if p_aprovado then
    perform public.aplicar_alteracao_registo(
      v_pedido.entidade,
      v_pedido.registo_id,
      coalesce(v_pedido.dados_novos, '{}'::jsonb)
    );
  end if;

  update public.pedidos_alteracao
  set estado = case when p_aprovado then 'aprovado' else 'rejeitado' end,
      decidido_por = v_uid,
      decidido_em = now(),
      motivo_decisao = nullif(left(coalesce(trim(p_motivo), ''), 500), '')
  where id = p_pedido_id;
end;
$$;

drop policy if exists pedido_alteracao_select_admin
  on public.pedidos_alteracao;
create policy pedido_alteracao_select_admin
  on public.pedidos_alteracao
  for select to authenticated
  using (
    public.is_admin()
    and solicitante_role in ('client', 'colaborador')
    and empresa_id = public.current_user_empresa_id()
  );
drop policy if exists pedido_alteracao_select_programador
  on public.pedidos_alteracao;
create policy pedido_alteracao_select_programador
  on public.pedidos_alteracao
  for select to authenticated
  using (public.is_programador());

drop policy if exists profiles_select_programador on public.profiles;
create policy profiles_select_programador
  on public.profiles
  for select to authenticated
  using (public.is_programador());

create or replace function public.impedir_eliminacao_admin_por_empresa()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if exists (
    select 1
    from public.solicitacoes_eliminacao_conta d
    where d.profile_id = old.id
      and d.estado in ('pendente', 'arquivada')
  ) then
    raise exception 'A conta está num processo de eliminação ou já foi arquivada.';
  end if;
  if old.role = 'admin' and not public.is_programador() then
    raise exception 'A eliminação de contas de administrador exige o programador.';
  end if;
  return old;
end;
$$;

drop trigger if exists impedir_eliminacao_admin_por_empresa
  on public.profiles;
create trigger impedir_eliminacao_admin_por_empresa
  before delete on public.profiles
  for each row
  execute function public.impedir_eliminacao_admin_por_empresa();
revoke all on function public.impedir_eliminacao_admin_por_empresa()
  from public, anon, authenticated;

create or replace function public.solicitar_eliminacao_conta(p_profile_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_actor_name text;
  v_actor_email text;
  v_target public.profiles%rowtype;
  v_ban_anterior timestamptz;
  v_id uuid;
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode solicitar a eliminação de contas.';
  end if;
  if p_profile_id is null or p_profile_id = v_uid then
    raise exception 'Não pode solicitar a eliminação da própria conta.';
  end if;

  select * into v_target
  from public.profiles
  where id = p_profile_id
  for update;
  if not found
     or v_target.role in ('pendente', 'arquivada')
     or public.perfil_com_eliminacao_bloqueada(v_target.id) then
    raise exception 'Conta ativa não encontrada.';
  end if;
  if v_target.role = 'programador'
     and (
       select count(*) from public.profiles p
       where p.role = 'programador'
         and not public.perfil_com_eliminacao_bloqueada(p.id)
     ) <= 1 then
    raise exception 'Não é possível bloquear o último programador ativo.';
  end if;

  select nome, email into v_actor_name, v_actor_email
  from public.profiles where id = v_uid;
  select banned_until into v_ban_anterior
  from auth.users where id = p_profile_id;

  insert into public.solicitacoes_eliminacao_conta (
    profile_id, nome_conta, email_conta, role_conta, empresa_id,
    solicitado_por, solicitante_nome, solicitante_email, ban_anterior_ate
  ) values (
    v_target.id, v_target.nome, v_target.email, v_target.role,
    v_target.empresa_id, v_uid, v_actor_name, v_actor_email, v_ban_anterior
  )
  returning id into v_id;

  update auth.users
  set banned_until = now() + interval '30 days'
  where id = p_profile_id;

  return v_id;
end;
$$;

create or replace function public.reverter_eliminacao_conta(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_request public.solicitacoes_eliminacao_conta%rowtype;
  v_actor_name text;
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode reverter uma eliminação.';
  end if;
  select * into v_request
  from public.solicitacoes_eliminacao_conta
  where id = p_id and estado = 'pendente' and elimina_em > now()
  for update;
  if not found then
    raise exception 'O prazo de reversão terminou ou o pedido já foi processado.';
  end if;

  select nome into v_actor_name
  from public.profiles where id = auth.uid();
  update public.solicitacoes_eliminacao_conta
  set estado = 'revertida',
      decidido_por = auth.uid(),
      decidido_por_nome = v_actor_name,
      decidido_em = now()
  where id = p_id;
  update auth.users
  set banned_until = v_request.ban_anterior_ate
  where id = v_request.profile_id;
end;
$$;

create or replace function public.finalizar_eliminacao_conta(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_request public.solicitacoes_eliminacao_conta%rowtype;
  v_actor_name text;
  v_email text;
begin
  if not public.is_programador() then
    raise exception 'Apenas o programador pode finalizar uma eliminação.';
  end if;
  select * into v_request
  from public.solicitacoes_eliminacao_conta
  where id = p_id and estado = 'pendente' and elimina_em <= now()
  for update;
  if not found then
    raise exception 'É necessário aguardar 30 dias antes do arquivo definitivo.';
  end if;

  select nome into v_actor_name
  from public.profiles where id = auth.uid();
  v_email := 'arquivada+' || replace(v_request.profile_id::text, '-', '')
    || '@invalid.local';

  update public.profiles
  set nome = 'Conta arquivada',
      email = v_email,
      telefone = null
  where id = v_request.profile_id;
  update public.clientes
  set nome = 'Conta arquivada',
      email = v_email,
      endereco = ''
  where profile_id = v_request.profile_id;
  update auth.users
  set email = v_email,
      phone = null,
      banned_until = '9999-12-31 23:59:59+00'::timestamptz,
      raw_user_meta_data = '{}'::jsonb
  where id = v_request.profile_id;
  delete from auth.identities where user_id = v_request.profile_id;

  update public.solicitacoes_eliminacao_conta
  set estado = 'arquivada',
      decidido_por = auth.uid(),
      decidido_por_nome = v_actor_name,
      decidido_em = now()
  where id = p_id;
end;
$$;

revoke all on function public.solicitar_eliminacao_conta(uuid)
  from public, anon;
revoke all on function public.reverter_eliminacao_conta(uuid)
  from public, anon;
revoke all on function public.finalizar_eliminacao_conta(uuid)
  from public, anon;
grant execute on function public.solicitar_eliminacao_conta(uuid)
  to authenticated;
grant execute on function public.reverter_eliminacao_conta(uuid)
  to authenticated;
grant execute on function public.finalizar_eliminacao_conta(uuid)
  to authenticated;

revoke all on function public.aplicar_alteracao_registo(text, uuid, jsonb)
  from public, anon, authenticated;
revoke all on function public.pedir_alteracao_registo(text, uuid, jsonb, text)
  from public, anon;
revoke all on function public.decidir_pedido_alteracao(uuid, boolean, text)
  from public, anon;
grant execute on function public.pedir_alteracao_registo(text, uuid, jsonb, text)
  to authenticated;
grant execute on function public.decidir_pedido_alteracao(uuid, boolean, text)
  to authenticated;
grant execute on function public.obter_estado_empresa_atual()
  to authenticated;
