# Inventário do backend — Fase 0

> Documento criado a 30/11/2026. Objetivo: registar o que **está confirmado** no
> projeto Supabase e o que **ainda falta** para ter um baseline reproduzível.
> Nada neste documento altera a base de dados.

## 1. Identificação do projeto

| Item | Valor | Como foi obtido |
| --- | --- | --- |
| Nome | `Faturacao_agua` | `supabase/.temp/linked-project.json` |
| Project ref | `hrrfiduoaupeijqiwpux` | `supabase/.temp/project-ref` |
| URL | `https://hrrfiduoaupeijqiwpux.supabase.co` | `lib/main.dart` |
| Postgres | `17.11.0.019` | `supabase/.temp/postgres-version` |
| Organização | `giwwhaxtdeftjbfcwkpu` | `supabase/.temp/linked-project.json` |
| CLI Supabase | 3.2.0 (npm, via Node 24.16.0) | `node .../supabase.js --version` |
| Git | 2.54.0 (identidade global já configurada) | `git --version` |

Estado do repositório local (atualizado a 30/11/2026):

- Repositório Git criado em `main`; commits relevantes: `9eac411`
  (`config.toml`, `.gitignore`, este inventário) e o commit do baseline.
- `.gitignore` atualizado com `supabase/.temp/`, `supabase/schemas/` (snapshot
  declarativo gerado) e artefactos de diagnóstico.
- `supabase/config.toml` criado com `supabase init` (Postgres 17, alinhado com o remoto).
- `supabase/seed.sql` existe mas está intencionalmente vazio (sem dados pessoais).
- **Não existe** `.env` versionável. O login do CLI foi concluído a 30/11/2026 e o
  token ficou no Windows Credential Manager (`Supabase CLI:supabase`); não o
  versionar nem imprimir.
- O shim `supabase.ps1` do npm continua quebrado; usar `supabase.cmd` ou
  `npx --no-install supabase ...`.
- **Docker não está instalado** nesta máquina. `supabase db dump` falha com
  `docker: command not found`; `supabase start`/`db reset` também não correm aqui.
- `supabase db pull --remote --declarative` **funciona sem Docker** (motor
  `pg-delta` nativo) e foi a via usada para obter o schema real.
- Existe pasta `test/` com testes Flutter; CI ainda não está configurado.

## 2. Verificações realizadas (só leitura)

| Verificação | Resultado | Interpretação |
| --- | --- | --- |
| `GET /auth/v1/settings` com anon key | `200` | Chave válida; email e Google ativos; `mailer_autoconfirm=true`; signup aberto |
| `GET /rest/v1/profiles?select=id&limit=1` | `200` + `[]` | RLS ativo: `anon` não vê linhas |
| `GET /rest/v1/` (OpenAPI) | `401` | Só `service_role` pode ler a raiz OpenAPI |
| Probes `?select=...&limit=0` | `200`/`400` | `200` = tabela/colunas existem; `400` = coluna inexistente |

Conclusão: **a app consegue autenticar e falar com o PostgREST** com a chave atual
(as chaves “anon” legadas continuam aceites neste projeto).

## 3. Tabelas e colunas (confirmado no catálogo)

O DDL completo está em `supabase/migrations/202611210000_baseline.sql`.
Validação automática contra o remoto: **8 tabelas, 67 colunas, 7 funções,
4 índices e 45 policies** coincidem, sem faltas nem extras.

### `profiles`

- `id` uuid PK, FK `auth.users(id)` `on delete cascade`
- `nome` text not null; `telefone` text; `email` text
- `role` text not null default `client`, check
  `admin|client|colaborador|programador|pendente|arquivada`
- `created_at` timestamptz not null default `now()`
- `pausado` boolean not null default `false`, `pausado_em` timestamptz,
  `pausado_por` → `profiles(id)` `on delete set null` (migração
  `202612131200`). Uma conta pausada não inicia sessão, não obtém
  `current_user_empresa_id()`/`current_profile_role()` e é bloqueada pelos
  triggers de escrita mesmo com um token antigo.
- RLS: próprio (`select`/`update`), staff (`select`), admin (`update`).
  O update do próprio não pode alterar `role`.

### `clientes`

- `id` uuid PK default `extensions.uuid_generate_v4()`
- `profile_id` uuid not null, unique, FK `profiles(id)` `on delete cascade`
- `codigo_cliente` text not null, unique
- `endereco`, `latitude`, `longitude`, `ativo` (default true), `created_at`,
  `nome`, `email`
- **Não tem** `telefone`; o telefone vive em `profiles.telefone`.
- RLS: cliente vê o próprio; admin tudo; colaborador vê todos.

### `solicitacoes_adesao`

- `id`, `nome`, `email`, `telefone`, `endereco`, `latitude`, `longitude`,
  `documento_url`, `tipo_conta`, `estado`, `created_at`
- `tipo_conta`: `client` | `colaborador`
- `estado`: `pendente` | `aprovado` | `rejeitado`
- RLS: leitura/update/delete só admin; o administrador insere pela política
  `solicitacoes_adesao_insert_admin_tenant`; desde `202612131300` o colaborador
  pode inserir pedidos `pendente` de `tipo_conta='client'` da própria empresa
  (`solicitacoes_adesao_insert_colaborador_tenant`). A adesão pública continua a
  passar pela RPC `submeter_solicitacao_empresa_ou_adesao`.

### `faturas`

- `id`, `cliente_id`, `numero_fatura` (unique), `valor`, `consumo`,
  `tarifa_aplicada`, `estado`, `data_emissao`, `data_vencimento`, `leitura_id`
  (unique), `aprovacao_estado`, `aprovacao_decidida_por`,
  `aprovacao_decidida_em`
- `estado`: `pendente`, `aguardando_confirmacao`, `pago`, `rejeitado`
- `aprovacao_estado`: `pendente`, `aprovada`, `rejeitada` (migração
  `202612131300`; default `aprovada`). As leituras de colaboradores entram como
  `pendente`; as do administrador e do próprio cliente entram como `aprovada`.
  `decidida_por` → `profiles(id)` `on delete set null`.
- **Não tem** `data_pagamento` → relatórios agrupam por `data_emissao`.
- RLS: cliente vê/apaga as suas, mas só faturas `aprovacao_estado='aprovada'`;
  colaborador vê/insere; admin vê/atualiza/apaga. A decisão de aprovação usa a
  RPC `decidir_aprovacao_fatura` e fica registada com autor e data.

### `leituras`

- `id`, `cliente_id`, `leitura_anterior`, `leitura_actual`,
  `consumo` (coluna gerada `leitura_actual - leitura_anterior`),
  `foto_contador_url`, `ocr_raw_value`, `corrigido_manual`, `data_leitura`
- **Tem** `ocr_raw_value` (não `ocr_raw`) e **não tem** `created_at`.
  A RPC `registar_leitura_e_fatura` grava `p_ocr_raw` nessa coluna.
- RLS: cliente vê/apaga as suas; colaborador vê/insere; admin vê/apaga.

### `comprovativos`

- `id`, `fatura_id`, `ficheiro_url`, `estado`, `motivo_rejeicao`,
  `validado_por`, `data_validacao`, `data_upload`
- **Tem** `motivo_rejeicao` (não `motivo`) e **não tem** `created_at`.
  A RPC `validar_comprovativo` grava `p_motivo` nessa coluna.
- `validado_por` → `profiles(id)`; `estado`: `pendente|aprovado|rejeitado`.

### `faturas_anexadas`

- `id`, `cliente_id` (FK `clientes` `on delete cascade`), `numero_fatura`,
  `valor` (> 0), `data_vencimento`, `foto_fatura_url`, `estado`
  (`pendente|aprovada|rejeitada`), `created_at`
- RLS: cliente vê/insere as suas (só `pendente`); staff vê/insere; admin atualiza.

### `tarifas`

- `id`, `nome`, `preco_por_m3` (>= 0), `valor_minimo` (>= 0, default 365,00),
  `ativo`, `vigente_desde`, `empresa_id` (not null)
- A fatura é `max(consumo × preco_por_m3, valor_minimo)` (migração
  `202612111100`).
- RLS: leitura só da empresa da conta (programador vê todas); escrita só pelo
  admin da própria empresa, via `definir_tarifa_ativa`.

### `pedidos_alteracao` (migração `202612021000`)

- `id` uuid PK, `entidade` (`clientes` | `profiles`), `tipo`
  (`editar` | `eliminar`), `registo_id` uuid (sem FK: a linha pode já não
  existir quando o pedido é de eliminação)
- `referencia` text (código/nome legível para a lista), `dados_antigos` jsonb,
  `dados_novos` jsonb not null default `{}`
- `estado`: `pendente` | `aprovado` | `rejeitado` | `aplicado`
  (as alterações feitas pelo próprio admin entram já como `aplicado`)
- `motivo_solicitacao`, `solicitado_por` → `profiles(id)` `on delete cascade`,
  `solicitante_nome`, `solicitante_email`, `solicitante_role`
- `decidido_por` → `profiles(id)` `on delete set null`, `decidido_em`,
  `motivo_decisao`, `created_at`
- Índices: `(estado, created_at desc)`, `(solicitado_por, created_at desc)`,
  `(entidade, registo_id, estado)` (migração `202612131100`)
- RLS: o autor vê os seus pedidos; admin vê todos; o cliente vê pedidos
  pendentes de correção da leitura inicial do próprio registo, mesmo quando o
  autor é um colaborador (policy `pedido_alteracao_select_cliente_leitura_inicial`).
  **Escrita só por RPC** (`grant select`, sem `insert/update/delete` para
  `authenticated`).

### `lixeira` (migração `202612021000`)

- `id` uuid PK, `entidade` (`profiles`, `clientes`, `faturas`, `leituras`,
  `faturas_anexadas`, `comprovativos`, `solicitacoes_adesao`), `registo_id`
- `referencia`, `dados` jsonb (`{"registo": {...}, "clientes": {...},
  "leituras": [...]}` — cópia integral, incluindo dependentes apagados em
  cascata), `motivo`
- `eliminado_por` / `eliminado_por_nome` / `eliminado_em`,
  `expira_em` default `now() + interval '30 days'`
- `estado`: `na_lixeira` | `restaurado` | `eliminado_definitivo`,
  `restaurado_em`, `restaurado_por`
- Índices: `(estado, eliminado_em desc)`, `(entidade, registo_id)`
- RLS: só admin lê; escrita exclusivamente por RPC (`grant select`).
- Desde `202612131200`, passar para `eliminado_definitivo` remove também a conta
  de `auth.users` quando já não existe perfil ativo. Enquanto está `na_lixeira`,
  a conta de autenticação permanece para permitir o restauro; o email só fica
  disponível para uma nova conta depois da eliminação definitiva.

## 4. Relações (inferidas do código e dos embeds PostgREST)

- `profiles.id` → `auth.users.id` (`on delete cascade`)
- `clientes.profile_id` → `profiles.id` (1—1, `on delete cascade`)
- `leituras.cliente_id` → `clientes.id` (`on delete cascade`)
- `faturas.cliente_id` → `clientes.id`
- `faturas.leitura_id` → `leituras.id` (unique)
- `comprovativos.fatura_id` → `faturas.id` (`on delete cascade`)
- `comprovativos.validado_por` → `profiles.id`
- `faturas_anexadas.cliente_id` → `clientes.id` (`on delete cascade`)

Embeds usados: `faturas(*, leituras(foto_contador_url))`,
`clientes(*, profiles(id, nome, telefone, email, pausado))`,
`comprovativos(..., faturas(numero_fatura, valor, consumo, leitura_id, clientes(...)))`.

## 5. Buckets e políticas de Storage

Configuração confirmada por leitura da tabela `storage.buckets` (todos privados):

| Bucket | Público | Limite | MIME permitidos | Uso no código |
| --- | --- | --- | --- | --- |
| `comprovativos` | não | sem limite | `image/jpeg`, `image/png` | Comprovativos de pagamento |
| `contadores` | não | sem limite | `image/jpeg`, `image/png` | Fotos do contador |
| `documentos` | não | sem limite | todos | Documentos do pedido de adesão |
| `faturas` | não | sem limite | todos | Faturas externas anexadas |

As 10 políticas de `storage.objects` estão no baseline:

- `comprovativos` e `contadores`: `insert`/`select` na pasta `<auth.uid()>`;
  admin pode `select` tudo.
- `faturas`: cliente `insert`/`select` na sua pasta; staff `insert`/`select`
  em qualquer caminho. **Não há** políticas de `update`/`delete`.
- `documentos`: `insert` público (`to public`, qualquer caminho) e `select`
  apenas para admin. **Não há** política de `update`/`delete`.

Caminhos usados:

- `comprovativos/<auth.uid()>/<timestamp>.<ext>`
- `contadores/<auth.uid()>/<uuid>.<ext>`
- `faturas/<auth.uid()>/<uuid>.<ext>`
- `documentos/<uuid>.<ext>` — **sem pasta de utilizador**.

Risco principal: `documentos` permite `insert` anónimo em qualquer caminho
(abuso de armazenamento/spam), embora a leitura esteja restrita a admin. Como
não existe política de `update`, um `upsert` que tente substituir um objeto
existente tende a falhar; não foi observada uma via RLS de overwrite direto.

## 6. Migrações históricas (antes do baseline)

Estas quatro migrações foram aplicadas manualmente no SQL Editor (não há
histórico `supabase_migrations` no remoto). O schema final está no baseline §8;
as entradas abaixo servem para contexto histórico.

### `202611211921_fix_profiles_rls.sql`

- `public.current_profile_role()` — `security definer`, `search_path=public`,
  `revoke` de `PUBLIC`, `grant execute` a `anon`, `authenticated` e `service_role`.
- Políticas em `profiles`: `select` próprio, `select` staff
  (`admin`/`colaborador`), `update` próprio sem alterar `role`, `update` admin.

### `202611212100_add_faturas_anexadas.sql`

- Cria bucket privado `faturas`.
- Cria `faturas_anexadas` + RLS: cliente vê/insere as suas (só `pendente`),
  staff vê todas, staff insere, admin atualiza.
- Storage `faturas`: `select`/`insert` na pasta do próprio; staff pode
  inserir/ver qualquer caminho do bucket.

### `202611212159_clientes_nome_email.sql`

- Adiciona `clientes.nome` e `clientes.email` e faz um backfill genérico.
- Versão antiga de `aprovar_cliente` com senha fixa (substituída pela versão
  segura). A função e os updates com um email pessoal foram **removidos** desta
  migração a 30/11/2026; o commit histórico anterior ainda os contém.

### `202611221905_secure_account_approval.sql`

- `public.aprovar_cliente_seguro(uuid)` — `security definer`,
  `search_path=public, auth, extensions`, senha aleatória de 32 bytes,
  reutiliza utilizador existente, cria/atualiza `profiles` e `clientes`,
  marca pedido como `aprovado`, devolve o email.
- `revoke all ... from public, anon`; `grant execute ... to authenticated`.
- Remove `public.aprovar_cliente(uuid)`.

### `202612011000_criar_utilizador_staff.sql`

- `public.criar_utilizador_staff(p_nome, p_email, p_telefone, p_role)` —
  `security definer`, `search_path=public, auth, extensions`, exige
  `public.is_admin()`, aceita apenas `admin`/`colaborador`, reutiliza utilizador
  existente, cria/atualiza `profiles` e devolve o email (para o admin enviar o
  pedido de definição de senha).
- `revoke all ... from public, anon`; `grant execute ... to authenticated, service_role`.
- Sem esta migração, o botão *Novo Administrador* do dashboard devolve uma
  mensagem explícita a pedir a migração; *Novo Colaborador* continua a funcionar
  pelo fluxo de `solicitacoes_adesao` + `aprovar_cliente_seguro`.

### `202612021000_pedidos_alteracao_e_lixeira.sql`

- Cria `public.pedidos_alteracao` e `public.lixeira` (ver §3) com RLS de leitura
  apenas; a escrita passa sempre por RPC.
- Cria `pedir_alteracao_registo`, `decidir_pedido_alteracao`,
  `aplicar_alteracao_registo`, `enviar_para_lixeira`, `restaurar_da_lixeira`,
  `eliminar_da_lixeira`, `limpar_lixeira_expirada` e o trigger
  `registar_decisao_adesao` (ver §7.1).
- Substitui `decidir_eliminacao_registo` para enviar para a lixeira em vez de
  apagar. Idempotente (`if not exists`, `create or replace`, `drop policy if
  exists`).
- Sem esta migração a app continua a funcionar, mas o painel **Pedidos** e a
  **Lixeira** mostram "Funcionalidade ainda não disponível…".

## 7. Funções agora incluídas no baseline

Todas usam `security definer`; o `search_path` está fixado. As assinaturas abaixo
são as reais no catálogo (`pg_get_function_identity_arguments`).

| Função | Assinatura | `search_path` | `execute` | Onde é chamada |
| --- | --- | --- | --- | --- |
| `aprovar_cliente_seguro` | `(p_solicitacao_id uuid)` | `public, auth, extensions` | `authenticated`, `service_role` | Admin / aprovação |
| `criar_utilizador_staff` | `(p_nome text, p_email text, p_telefone text, p_role text)` | `public, auth, extensions` | `authenticated`, `service_role` | `admin_page.dart` (novo admin/colaborador) |
| `alterar_pausa_conta` | `(uuid, boolean)` → boolean | `public, auth` | `authenticated` | `admin_page.dart` (pausa de clientes/colaboradores) |
| `decidir_aprovacao_fatura` | `(uuid, boolean)` | `public` | `authenticated` | `gestao_cliente_colaborador_page.dart`, `admin_page.dart` |
| `conta_autenticada_ativa` | `()` → boolean | `public` | `authenticated` | RLS/RPCs |
| `conta_autenticada_pausada` | `()` → boolean | `public` | `authenticated` | Trigger de escrita |
| `eliminar_conta_autenticada_do_registo` | `(text, uuid, jsonb)` | `public, auth` | interno | `eliminar_da_lixeira`, `limpar_lixeira_expirada` |
| `current_profile_role` | `()` → text | `public` | `anon`, `authenticated`, `service_role` | Policies |
| `handle_new_user` | `()` → trigger | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | Trigger `auth.users` |
| `is_admin` | `()` → boolean | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | Policies/RPCs |
| `registar_leitura_e_fatura` | `(uuid, numeric, text, text, boolean, numeric)` | `public, storage` | `authenticated`, `service_role` | `captura_contador_page.dart` |
| `calcular_valor_fatura` | `(numeric, numeric, numeric)` → numeric | — (imutável) | `PUBLIC`, `anon`, `authenticated`, `service_role` | `registar_leitura_e_fatura` |
| `obter_tarifa_ativa` | `()` → jsonb | `public` | `authenticated`, `service_role` | `tarifa_agua.dart` (**Cálculo da fatura** e separador **Tarifas**) |
| `definir_tarifa_ativa` | `(numeric, numeric, text)` → uuid | `public` | `authenticated`, `service_role` | `tarifa_agua.dart` / `admin_page.dart` (**Alterar tarifa**) |
| `submeter_comprovativo` | `(uuid, text)` | `public` | `authenticated`, `service_role` | `upload_comprovativo_page.dart` (só depois de a fatura estar aprovada) |
| `validar_comprovativo` | `(uuid, boolean, text)` | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | `admin_page.dart` |

`registar_leitura_e_fatura` grava `p_ocr_raw` em `leituras.ocr_raw_value` e
`validar_comprovativo` grava `p_motivo` em `comprovativos.motivo_rejeicao`.
Estes valores **não** são perdidos.

Desde a migração `202612111100`, `registar_leitura_e_fatura` grava em
`faturas.valor` o resultado de `calcular_valor_fatura(consumo, preco_por_m3,
valor_minimo)` — ou seja, `max(consumo × preço por m³, valor mínimo)` — e cria a
tarifa padrão (65,00 MZN/m³, mínimo 365,00 MZN) quando a empresa ainda não tem
nenhuma.

A migração `202612121000_leitura_inicial_cliente` acrescenta
`clientes.leitura_inicial` e `solicitacoes_adesao.leitura_inicial`. A partir
dela, `registar_leitura_e_fatura` aceita `p_leitura_inicial`: na primeira leitura
do cliente usa esse valor como leitura anterior (e guarda-o), recusando o registo
quando não existe nenhum valor conhecido. Um trigger
(`clientes_proteger_leitura_inicial`) impede alterar a leitura inicial depois de
estar definida ou depois de existir alguma leitura — exceto para o
administrador, regra acrescentada pela migração seguinte. `aprovar_cliente_seguro`
e `submeter_solicitacao_empresa_ou_adesao` foram recriadas para transportar o
valor desde o pedido de adesão até ao cliente.

A migração `202612131000_alteracao_leitura_inicial` mantém essas regras para
clientes e colaboradores, mas permite ao administrador corrigir o valor a
qualquer momento. O cliente/colaborador cria um pedido em
`pedidos_alteracao` com `dados_novos = {"leitura_inicial": ...}`; o
administrador aprova no painel **Pedidos** (ou altera diretamente no formulário
de edição do cliente, caso em que o pedido fica `aplicado`). A aprovação recusa
um pedido cuja leitura já tenha sido alterada entretanto. A correção não
recalcula faturas já emitidas.

A migração `202612131100_cliente_ve_pedido_leitura_inicial` acrescenta a policy
`pedido_alteracao_select_cliente_leitura_inicial` e o índice
`pedidos_alteracao_registo_idx`. Antes, `pedidos_alteracao_read_tenant` só
deixava ver os pedidos do próprio autor, pelo que o cliente não via o estado
pendente quando o pedido era enviado por um colaborador. A nova policy permite
ler apenas pedidos `pendente`, de `clientes`, do tipo `editar`, com
`leitura_inicial` em `dados_novos`, cujo `registo_id` pertence ao cliente
autenticado (`clientes.profile_id = auth.uid()`). O painel do cliente consulta
por `registo_id`, não por `solicitado_por`. Validado no remoto com dois pedidos
temporários na mesma transação (rollback): o cliente via **1** pedido (o seu) e
**0** pedidos de outro cliente.

A migração `202612131200_pausa_contas_correcoes_lixeira` acrescenta
`profiles.pausado`, `pausado_em` e `pausado_por`. A RPC
`alterar_pausa_conta(p_profile_id, p_pausado)` só aceita o administrador da
empresa e apenas clientes/colaboradores; ao pausar, remove `auth.sessions` e
define `auth.users.banned_until`, impedindo novo login. As funções
`current_user_empresa_id`, `current_profile_role`, `is_empresa_admin` e
`is_empresa_staff` passam a devolver vazio/falso para contas pausadas. O trigger
`impedir_escrita_conta_pausada` é aplicado às tabelas operacionais para bloquear
RPCs `security definer` quando ainda existe um token antigo. O ecrã inicial
recebe `estado = conta_pausada` através de `obter_estado_empresa_atual`.

A mesma migração corrige `registar_leitura_e_fatura`: a versão de
`202612121000` só permitia administrador ou cliente dono, pelo que o colaborador
via `Sem permissão para este cliente` depois de o upload para o Storage ter
sido aceite. A nova verificação permite administrador ou colaborador da
**mesma empresa** do cliente, ou o próprio cliente, e continua a recusar outra
empresa.

A migração `202612131300_aprovacao_faturas_colaborador` acrescenta
`faturas.aprovacao_estado` (`pendente|aprovada|rejeitada`),
`aprovacao_decidida_por` e `aprovacao_decidida_em`. A RPC
`decidir_aprovacao_fatura(p_fatura_id, p_aprovada)` exige o administrador da
empresa e regista a decisão. `registar_leitura_e_fatura` passa a gravar
`aprovacao_estado='pendente'` quando quem chama é colaborador (administrador e
cliente continuam `aprovada`) e ignora leituras rejeitadas ao calcular a
leitura anterior. A policy `faturas_select_tenant` só mostra faturas aprovadas
ao cliente; `submeter_comprovativo` recusa pagamento enquanto a fatura não
estiver aprovada. A policy `solicitacoes_adesao_insert_colaborador_tenant`
permite ao colaborador sugerir clientes (`estado='pendente'`,
`tipo_conta='client'`) apenas na própria empresa. O painel do administrador
mantém as pendentes fora de `_faturas` (relatórios) e mostra-as em
**Pagamentos → Faturas (n)** e na página de gestão do cliente. Provas no remoto,
em transação com `rollback`: colaborador inseriu pedido pendente da sua empresa,
foi bloqueado ao tentar `estado='aprovado'`, a leitura ficou `pendente`, o
cliente não a viu nem conseguiu pagar, o administrador viu/aprovou e o cliente
passou a vê-la.

Por fim, `eliminar_da_lixeira` e `limpar_lixeira_expirada` chamam
`eliminar_conta_autenticada_do_registo`, que remove `auth.identities` e
`auth.users` depois de o perfil deixar de existir. A migração também limpa
utilizadores órfãos de eliminações definitivas anteriores. Provas feitas no
remoto, sempre em transação com `rollback`:

- colaborador da mesma empresa passou a autorização e falhou apenas por a foto
  de teste não existir (`A foto do contador não foi encontrada no storage`);
- administrador da empresa **Moza** viu **0** clientes da **Teste 1** e a RPC
  respondeu `Sem permissão para este cliente`;
- ao pausar um colaborador, `pausado=true`, `banned_until` preenchido,
  `current_user_empresa_id()` nulo, **0** clientes visíveis e estado inicial
  `conta_pausada`;
- com uma conta temporária, o email ficou bloqueado enquanto estava na lixeira
  e voltou a ser aceite por `criar_utilizador_staff` depois de
  `eliminar_da_lixeira`; `auth.users` e `profiles` antigos ficaram a **0**.

### 7.1 Pedidos de alteração e lixeira (`202612021000`)

Todas são `security definer` com `search_path` fixo, `revoke all ... from public,
anon` e `grant execute` a `authenticated`. Sem esta migração aplicada, as RPCs
devolvem *could not find the function* e a app mostra a mensagem
"Funcionalidade ainda não disponível…" (`mensagemErroPedido`).

| Função | Assinatura | Papel exigido | Onde é chamada |
| --- | --- | --- | --- |
| `registar_decisao_adesao` | `()` → trigger | — (trigger em `solicitacoes_adesao`) | Preenche `decidido_por`/`decidido_em` |
| `aplicar_alteracao_registo` | `(text, uuid, jsonb)` | interno (`service_role`) | Chamada por `decidir_pedido_alteracao` e `restaurar_da_lixeira` |
| `pedir_alteracao_registo` | `(p_entidade text, p_registo_id uuid, p_dados_novos jsonb, p_motivo text)` | cliente/colaborador (pedido fica `pendente`); admin (aplica já, `aplicado`). Aceita `leitura_inicial` só para `clientes` | `pedidos_e_lixeira.dart` (`pedirAlteracaoRegisto`) → `home_page` (leitura inicial), `colaborador_page`, `gestao_cliente_colaborador_page` |
| `decidir_pedido_alteracao` | `(p_pedido_id uuid, p_aprovado boolean, p_motivo text)` | admin | `decidirPedidoAlteracao` (painel Pedidos) |
| `enviar_para_lixeira` | `(p_entidade text, p_registo_id uuid, p_motivo text)` → text | admin | `enviarParaLixeira` (botões de apagar no dashboard) |
| `restaurar_da_lixeira` | `(p_lixeira_id uuid)` | admin | `restaurarDaLixeira` (painel Lixeira) |
| `eliminar_da_lixeira` | `(p_lixeira_id uuid)` | admin | `eliminarDaLixeira` (eliminação definitiva) |
| `limpar_lixeira_expirada` | `()` → integer | admin | `limparLixeiraExpirada` (marca `eliminado_definitivo` após 30 dias) |
| `decidir_eliminacao_registo` | `(uuid, boolean, text)` | admin | `_decidirEliminacao`; na versão de `202612021000` um pedido aprovado passa por `enviar_para_lixeira` em vez de `delete` |

`decidir_eliminacao_registo` **substitui** a versão de
`202611301200_integrity_fixes.sql`: o ramo `p_aprovado = true` deixa de apagar
definitivamente e passa a mover o registo para `public.lixeira`.

### 7.2 Login por telefone (`202612141000`) e notificações (`202612181000`)

Preparadas depois do reparo do histórico, para aplicar com
`supabase db push --remote --yes` (confirmar antes com
`supabase db push --dry-run --remote`).

- `202612141000_login_telefone_cliente.sql`: `profiles.metodo_login`,
  `password_alteracao_solicitada_em/por`, `solicitacoes_adesao.metodo_login`,
  helpers `normalizar_telefone_login`/`email_interno_telefone`, índice único
  de telefone por empresa e as RPCs `aprovar_cliente_seguro` (nova versão),
  `estado_entrada_cliente`, `definir_password_cliente` e
  `solicitar_alteracao_password_cliente`.
- `202612181000_notificacoes_push.sql`: tabelas `dispositivos_tokens`,
  `notificacoes` e `preferencias_notificacao` (RLS própria em todas), RPCs
  `guardar_token_dispositivo`, `remover_token_dispositivo`,
  `criar_notificacao`, `categoria_notificacao` e `notificar_admins_empresa`,
  mais triggers de notificação em `faturas`, `comprovativos`,
  `faturas_anexadas`, `pedidos_alteracao`, `solicitacoes_adesao` e
  `solicitacoes_eliminacao`. O schema público passa a ter **19 tabelas**.
  Guia da app, do envio FCM e do Cloudflare Worker em
  `docs/NOTIFICACOES_PUSH.md` e `worker_notificacoes/README.md`.

## 8. Baseline SQL criado

Ficheiro canónico: `supabase/migrations/202611210000_baseline.sql`.

- Versão de 12 dígitos (`202611210000`), **antes** das quatro migrações
  existentes (`202611211921` ...), para correr primeiro num projeto novo.
  As migrações antigas são idempotentes por cima do schema final.
- Contém: extensões, sequência, 8 tabelas com constraints, 7 funções,
  45 policies (35 em `public`, 10 em `storage.objects`), 4 índices, grants,
  default privileges, 4 buckets e o trigger `auth.users`.
- É idempotente: `create table/sequence/index if not exists`,
  `create or replace function/trigger`, `drop policy if exists` antes de cada
  policy e `on conflict` nos buckets.
- Validado com o parser real do PostgreSQL (`libpg_query`, 144 statements) e
  por comparação com o catálogo remoto: **8 tabelas, 67 colunas, 7 funções,
  4 índices e 45 policies**, sem diferenças.
- Assume os schemas de plataforma `auth`, `storage` e `extensions`; não
  reproduz ACLs de plataforma do schema `public`.

Adoção no projeto remoto (já tem os objetos): o remoto tinha
`supabase_migrations.schema_migrations` apenas com as **7 versões** até
`202611301200`; as restantes migrações foram aplicadas pelo SQL Editor ou com
`supabase db query --remote -f`, sem registo no histórico. Antes de reparar o
histórico foi feita uma comparação read-only: existem **56/56 funções** e
**16/16 tabelas** públicas declaradas nas migrações locais, `clientes.leitura_inicial`
é `numeric(10,2)`, `tarifas.valor_minimo` existe e os buckets têm os limites de
`202612105000` (50 MiB para imagens, 20 MiB para documentos).

Em 13/12/2026 o histórico foi alinhado com:

```powershell
npx --no-install supabase migration repair --status applied --remote `
  202612011000 202612021000 202612031000 202612061000 202612061100 `
  202612061200 202612061300 202612061400 202612061500 202612081000 `
  202612082000 202612101000 202612102000 202612103000 202612104000 `
  202612105000 202612111000 202612111100 202612121000 202612131000 `
  202612131100
```

Ficaram **28 versões** registadas. As migrações `202612131200` e
`202612131300` foram depois aplicadas com `supabase db push --remote --yes`,
passando o histórico para **30 versões**. Isto altera apenas metadados de
migração; não altera tabelas. A verificação
`supabase db push --dry-run --remote` responde **“Remote database is up to date”**.
Para uma migração pontual continua a ser seguro usar
`supabase db query --remote --yes -f <ficheiro>`.

O `supabase db reset` local continua a exigir Docker (`supabase start`), que não
está instalado nesta máquina; por isso o reset não foi executado aqui.

### Lacunas restantes

- [x] Histórico de migrações remoto (`supabase_migrations`) reparado em
  13/12/2026 e atualizado para **30 versões** com `202612131200` e
  `202612131300`; `db push --dry-run --remote` sem pendências.
- [ ] Docker/local stack por instalar; `supabase db reset` não validado localmente.
- [x] Testes automatizados Flutter: `flutter test --reporter compact` passou
  **134 testes** e `flutter analyze --no-pub` não reportou problemas.
- [ ] CI ainda não configurado.
- [ ] Sem fixtures/seed de demonstração (o `seed.sql` está vazio de propósito).
- [ ] `schema.sql` (dump) não é usado: `db dump` exige Docker.

## 9. Riscos identificados

- **`documentos` aceita upload anónimo em qualquer caminho**: a policy
  `qualquer_um_pode_upload_documento` é `to public` e só verifica `bucket_id`.
  Isto permite spam/abuso de armazenamento. A leitura continua restrita a admin,
  e não existe policy de `update`, mas o upload deve ser limitado na Fase 1.
- **`solicitacoes_adesao`**: o insert direto anónimo foi substituído pela RPC
  pública; o administrador tem a política de inserção da empresa e, desde
  `202612131300`, o colaborador só pode inserir pedidos `pendente` de
  `tipo_conta='client'` na própria empresa. Confirmar sempre que uma migração
  futura não volte a abrir `with check (true)`.
- **Clientes podem apagar faturas e leituras próprias** (`clientes_apagam_...`):
  é uma decisão de negócio perigosa para registos de faturação; confirmar se é
  intencional ou remover essas policies.
- **Grants amplos para `anon`/`authenticated`** em todas as tabelas: a proteção
  depende inteiramente de RLS. Qualquer policy em falta/errada expõe dados;
  considerar `auto_expose_new_tables = false` e grants mínimos na Fase 1.
- **`_apagarRegisto(tabela, id)`** no admin aceita qualquer tabela/ID vindo do UI;
  a proteção depende inteiramente de RLS/grants.
- **Chave anon hardcoded** em `main.dart` — é pública por desenho, mas dificulta
  rotação e configuração por ambiente.
- **Chaves legadas**: o Supabase está a migrar para *publishable/secret keys*;
  planear a migração para não quebrar a app.
- **Sem `data_pagamento`**: relatórios de receita são aproximados (o próprio UI
  avisa que agrupa por `data_emissao`).
- **Histórico de migrações remoto**: reparado em 13/12/2026 e atualmente com
  **30 versões**. O CLI já distingue o que está aplicado; confirmar sempre com
  `supabase db push --dry-run --remote` antes de aplicar migrações novas.
- **Histórico Git antigo contém PII/segredo**: a versão anterior de
  `202611212159_clientes_nome_email.sql` tinha um email pessoal e uma password
  fixa. Foram removidos do HEAD, mas continuam nos commits antigos. Antes de
  publicar/partilhar o repositório, reescrever o histórico (`git filter-repo`)
  e considerar o email/password como comprometidos.

## 10. Como reproduzir/atualizar o snapshot

Comandos usados (CLI 3.2.0, sem Docker):

```powershell
# 1. autenticar (browser; o token fica no Credential Manager)
npx --no-install supabase login

# 2. ligar o projeto (pooler IPv4; cria supabase/.temp, ignorado pelo Git)
npx --no-install supabase link --project-ref hrrfiduoaupeijqiwpux

# 3. snapshot declarativo (não altera o histórico remoto)
npx --no-install supabase db pull --remote --declarative

# 4. ver o que o CLI pensa que está aplicado
npx --no-install supabase migration list --remote
```

Notas:

- `db dump --linked` **exige Docker** e falhou nesta máquina
  (`docker: command not found`). Não é necessário para o baseline.
- `db pull --remote --declarative` escreve `supabase/schemas/`; essa pasta está
  ignorada no Git. A fonte canónica é a migração baseline.
- Sem a password da BD, usar o SQL Editor (`scripts/inspect_schema.sql`) ou a
  Management API com o token do CLI; nunca versionar dados pessoais.
- `supabase db diff` não foi executado porque o modo migration precisa da stack
  local (Docker). A validação foi feita com o parser `libpg_query` e por
  comparação direta com o catálogo remoto.
- Se o snapshot for regenerado, comparar com o baseline antes de o substituir;
  não aplicar `supabase/schemas/` diretamente (é formato do pg-delta).

## 11. Próximos passos

- [x] Inventário do código e das migrações.
- [x] Repositório Git + commit inicial.
- [x] Script de inspeção read-only.
- [x] Criar `supabase/config.toml` com o CLI 3.2.0.
- [x] Obter o schema real via `db pull --declarative` (sem Docker).
- [x] Gerar a migração de baseline e validá-la contra o catálogo remoto.
- [x] Registar buckets, funções e políticas de Storage.
- [ ] Fase 1: revisão de RLS/Storage e configuração de chaves por ambiente.
- [ ] Instalar Docker para validar `supabase db reset` localmente.
- [ ] Congelar `flutter analyze` como referência (Fase 2).
