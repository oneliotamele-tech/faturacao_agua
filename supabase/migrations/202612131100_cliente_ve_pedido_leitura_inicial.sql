-- ============================================================================
-- O cliente vê o pedido pendente de correção da leitura inicial.
--
-- A policy `pedidos_alteracao_read_tenant` (migração 202612061200) só permite
-- ler os pedidos do próprio autor (`solicitado_por = auth.uid()`) ou os pedidos
-- da empresa para administradores. Quando o colaborador pedia a correção da
-- leitura inicial de um cliente, o painel desse cliente não mostrava o estado
-- "Pendente", apesar de o servidor já bloquear pedidos duplicados.
--
-- Esta migração acrescenta uma policy permissiva (as policies são combinadas
-- com OR) que deixa o cliente ler apenas os pedidos de alteração da leitura
-- inicial do seu próprio registo em `clientes`. Não expõe pedidos de outros
-- clientes nem pedidos do mesmo cliente que não sejam de leitura inicial.
--
-- É idempotente: pode ser executada mais do que uma vez.
-- ============================================================================

create index if not exists pedidos_alteracao_registo_idx
  on public.pedidos_alteracao (entidade, registo_id, estado);

drop policy if exists pedido_alteracao_select_cliente_leitura_inicial
  on public.pedidos_alteracao;

create policy pedido_alteracao_select_cliente_leitura_inicial
  on public.pedidos_alteracao
  for select
  to authenticated
  using (
    entidade = 'clientes'
    and tipo = 'editar'
    and estado = 'pendente'
    and dados_novos ? 'leitura_inicial'
    and exists (
      select 1
      from public.clientes c
      where c.id = pedidos_alteracao.registo_id
        and c.profile_id = auth.uid()
    )
  );

comment on policy pedido_alteracao_select_cliente_leitura_inicial
  on public.pedidos_alteracao is
  'Permite ao cliente ver pedidos pendentes de correção da leitura inicial do seu próprio registo, mesmo quando foram criados por um colaborador.';
