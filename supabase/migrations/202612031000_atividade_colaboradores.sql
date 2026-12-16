-- =============================================================================
-- Atividade da equipa: atribuição de autoria das leituras e faturas anexadas
--
-- Contexto:
--  * O relatório de colaboradores (dashboard do administrador) mostra dias
--    trabalhados, ações registadas e clientes atendidos por colaborador.
--  * A base de dados só registava o autor de comprovativos validados
--    (`comprovativos.validado_por`) e dos pedidos/decisões
--    (`solicitacoes_eliminacao`, `pedidos_alteracao`).
--  * `leituras` e `faturas_anexadas` não tinham autor, por isso era impossível
--    saber quem registou cada leitura ou fatura anexada.
--
-- O que faz:
--  1. Acrescenta `registado_por` a `public.leituras` e `public.faturas_anexadas`
--     com `default auth.uid()`, preenchido automaticamente — inclusive pela RPC
--     `registar_leitura_e_fatura`, que não indica a coluna no INSERT.
--  2. Cria índices para o relatório (colaborador + data).
--  3. É idempotente: pode ser executada mais de uma vez sem efeitos colaterais.
--
-- Limitação: os registos anteriores ficam com `registado_por` nulo (o autor
-- não pode ser inferido); o dashboard avisa o administrador nesse caso.
-- =============================================================================

alter table public.leituras
  add column if not exists registado_por uuid default auth.uid()
    references public.profiles(id) on delete set null;

alter table public.faturas_anexadas
  add column if not exists registado_por uuid default auth.uid()
    references public.profiles(id) on delete set null;

comment on column public.leituras.registado_por is
  'Perfil que registou a leitura; preenchido automaticamente com auth.uid().';
comment on column public.faturas_anexadas.registado_por is
  'Perfil que registou a fatura anexada; preenchido com auth.uid().';

create index if not exists leituras_registado_por_idx
  on public.leituras (registado_por, data_leitura desc);

create index if not exists faturas_anexadas_registado_por_idx
  on public.faturas_anexadas (registado_por, created_at desc);

-- A fatura herda o autor da leitura (faturas.leitura_id -> leituras.registado_por),
-- portanto não é necessária uma nova coluna em `public.faturas`.
