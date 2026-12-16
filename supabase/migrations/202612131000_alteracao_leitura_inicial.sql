-- ============================================================================
-- Correção da leitura inicial do cliente (m³ da fatura anterior).
--
-- Regras:
--  * o valor continua a ser indicado, sem aprovação, na criação da conta e na
--    primeira leitura (quando ainda não existe nenhum valor conhecido);
--  * depois de estar definido, o cliente e o colaborador só o podem alterar
--    através de um pedido de alteração, que o administrador aprova ou rejeita;
--  * o administrador pode alterar diretamente, sem pedir autorização;
--  * a alteração não recalcula faturas já emitidas (o histórico financeiro
--    mantém-se intacto).
--
-- Reutiliza `pedidos_alteracao` / `pedir_alteracao_registo` (migração
-- 202612021000) em vez de criar um fluxo novo.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

-- 1. Trigger: só o administrador (ou service_role) corrige um valor já fixado
create or replace function public.proteger_leitura_inicial_cliente()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_admin boolean;
  v_service boolean;
begin
  -- Caminho rápido: a maioria dos updates de clientes não mexe na leitura e
  -- não deve pagar a consulta ao perfil.
  if new.leitura_inicial is not distinct from old.leitura_inicial then
    return new;
  end if;

  -- O administrador (e o programador, que está acima dele) pode corrigir o
  -- valor em qualquer momento. O service_role é usado por manutenção/migrações
  -- e não tem um utilizador autenticado.
  v_admin := public.is_admin() or public.is_programador();
  v_service := coalesce(auth.role(), '') = 'service_role'
    or session_user in ('postgres', 'supabase_admin');
  if v_admin or v_service then
    return new;
  end if;

  if old.leitura_inicial is not null then
    raise exception
      'A leitura da fatura anterior (%) já foi registada. Peça a alteração ao administrador.',
      old.leitura_inicial;
  end if;

  if exists (
    select 1
    from public.leituras
    where cliente_id = new.id
  ) then
    raise exception
      'A leitura da fatura anterior só pode ser indicada antes da primeira fatura. Peça a alteração ao administrador.';
  end if;

  return new;
end;
$$;

drop trigger if exists clientes_proteger_leitura_inicial on public.clientes;
create trigger clientes_proteger_leitura_inicial
  before update on public.clientes
  for each row
  execute function public.proteger_leitura_inicial_cliente();

comment on column public.clientes.leitura_inicial is
  'Leitura do contador (m³) na fatura anterior. Pode ser corrigida pelo administrador; cliente/colaborador pedem aprovação. Não recalcula faturas já emitidas.';

-- 2. Aplicar a alteração (inclui a leitura inicial) --------------------------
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
  v_leitura_inicial numeric;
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

  if p_dados ? 'leitura_inicial' then
    if p_entidade <> 'clientes' then
      raise exception 'A leitura inicial só existe em clientes.';
    end if;
    if (p_dados ->> 'leitura_inicial') is null
       or (p_dados ->> 'leitura_inicial') !~ '^[0-9]+([.,][0-9]+)?$' then
      raise exception 'Leitura da fatura anterior inválida.';
    end if;
    v_leitura_inicial := round(
      replace(p_dados ->> 'leitura_inicial', ',', '.')::numeric,
      2
    );
    if v_leitura_inicial < 0 then
      raise exception 'A leitura da fatura anterior não pode ser negativa.';
    end if;
  end if;

  if p_entidade = 'clientes' then
    update public.clientes
    set nome = coalesce(nullif(trim(p_dados ->> 'nome'), ''), nome),
        email = coalesce(nullif(trim(p_dados ->> 'email'), ''), email),
        endereco = coalesce(nullif(trim(p_dados ->> 'endereco'), ''), endereco),
        leitura_inicial = case
          when p_dados ? 'leitura_inicial' then v_leitura_inicial
          else leitura_inicial
        end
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


-- 3. Criar o pedido (cliente/colaborador) ou aplicar já (administrador) -----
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

  if p_dados_novos ? 'leitura_inicial' then
    if p_entidade <> 'clientes' then
      raise exception 'A leitura inicial só existe em clientes.';
    end if;
    if (p_dados_novos ->> 'leitura_inicial') is null
       or (p_dados_novos ->> 'leitura_inicial') !~ '^[0-9]+([.,][0-9]+)?$' then
      raise exception 'Leitura da fatura anterior inválida.';
    end if;
    if round(
         replace(p_dados_novos ->> 'leitura_inicial', ',', '.')::numeric,
         2
       ) < 0 then
      raise exception 'A leitura da fatura anterior não pode ser negativa.';
    end if;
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
      'telefone', p.telefone,
      'leitura_inicial', v_cliente.leitura_inicial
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

  -- Evita acumular pedidos de leitura inicial para o mesmo cliente. O
  -- administrador pode sempre aplicar diretamente, pelo que a verificação só
  -- se aplica aos pedidos que ficam pendentes.
  if not v_aplicar
     and p_entidade = 'clientes'
     and p_dados_novos ? 'leitura_inicial'
     and exists (
       select 1
       from public.pedidos_alteracao
       where entidade = 'clientes'
         and registo_id = p_registo_id
         and estado = 'pendente'
         and dados_novos ? 'leitura_inicial'
     ) then
    raise exception
      'Já existe um pedido de alteração da leitura inicial pendente para este cliente.';
  end if;

  if v_aplicar then
    -- Uma alteração direta do administrador substitui qualquer pedido
    -- pendente para a leitura inicial, para não ficar um pedido obsoleto.
    if p_entidade = 'clientes' and p_dados_novos ? 'leitura_inicial' then
      update public.pedidos_alteracao
      set estado = 'rejeitado',
          decidido_por = v_uid,
          decidido_em = now(),
          motivo_decisao = 'Substituído por uma alteração direta do administrador.'
      where entidade = 'clientes'
        and registo_id = p_registo_id
        and estado = 'pendente'
        and dados_novos ? 'leitura_inicial';
    end if;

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


-- 4. Aprovação do pedido: recusar se o valor já mudou entretanto ------------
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
  v_leitura_atual numeric;
  v_leitura_antiga numeric;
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

  -- Se entretanto o administrador corrigiu a leitura diretamente, este pedido
  -- antigo já não representa o estado atual: não deve sobrescrever a correção.
  if p_aprovado
     and v_pedido.entidade = 'clientes'
     and (v_pedido.dados_novos ? 'leitura_inicial') then
    select leitura_inicial
    into v_leitura_atual
    from public.clientes
    where id = v_pedido.registo_id
    for update;
    if not found then
      raise exception 'Cliente não encontrado.';
    end if;

    if v_pedido.dados_antigos ? 'leitura_inicial'
       and nullif(v_pedido.dados_antigos ->> 'leitura_inicial', '') is not null then
      v_leitura_antiga := round(
        replace(v_pedido.dados_antigos ->> 'leitura_inicial', ',', '.')::numeric,
        2
      );
    else
      v_leitura_antiga := null;
    end if;

    if v_leitura_atual is distinct from v_leitura_antiga then
      raise exception
        'A leitura inicial deste cliente já foi alterada (valor atual: %). Rejeite este pedido e peça uma nova alteração.',
        coalesce(v_leitura_atual::text, 'por indicar');
    end if;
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

-- 5. Permissões (mantêm o padrão de 202612061300) ---------------------------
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

