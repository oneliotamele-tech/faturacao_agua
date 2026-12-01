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
- **Não existe** pasta `test/` nem CI.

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
- `role` text not null default `client`, check `admin|client|colaborador`
- `created_at` timestamptz not null default `now()`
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
- RLS: `insert` público (`with check (true)`), leitura/update/delete só admin.

### `faturas`

- `id`, `cliente_id`, `numero_fatura` (unique), `valor`, `consumo`,
  `tarifa_aplicada`, `estado`, `data_emissao`, `data_vencimento`, `leitura_id`
  (unique)
- `estado`: `pendente`, `aguardando_confirmacao`, `pago`, `rejeitado`
- **Não tem** `data_pagamento` → relatórios agrupam por `data_emissao`.
- RLS: cliente vê/apaga as suas; colaborador vê/insere; admin vê/atualiza/apaga.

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

- `id`, `nome`, `preco_por_m3` (>= 0), `ativo`, `vigente_desde`
- RLS: leitura pública; escrita só admin.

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
`clientes(*, profiles(nome, telefone, email))`,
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

## 7. Funções agora incluídas no baseline

Todas usam `security definer`; o `search_path` está fixado. As assinaturas abaixo
são as reais no catálogo (`pg_get_function_identity_arguments`).

| Função | Assinatura | `search_path` | `execute` | Onde é chamada |
| --- | --- | --- | --- | --- |
| `aprovar_cliente_seguro` | `(p_solicitacao_id uuid)` | `public, auth, extensions` | `authenticated`, `service_role` | Admin / aprovação |
| `current_profile_role` | `()` → text | `public` | `anon`, `authenticated`, `service_role` | Policies |
| `handle_new_user` | `()` → trigger | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | Trigger `auth.users` |
| `is_admin` | `()` → boolean | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | Policies/RPCs |
| `registar_leitura_e_fatura` | `(uuid, numeric, text, text, boolean)` | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | `captura_contador_page.dart` |
| `submeter_comprovativo` | `(uuid, text)` | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | `upload_comprovativo_page.dart` |
| `validar_comprovativo` | `(uuid, boolean, text)` | `public` | `PUBLIC`, `anon`, `authenticated`, `service_role` | `admin_page.dart` |

`registar_leitura_e_fatura` grava `p_ocr_raw` em `leituras.ocr_raw_value` e
`validar_comprovativo` grava `p_motivo` em `comprovativos.motivo_rejeicao`.
Estes valores **não** são perdidos.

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

Adoção no projeto remoto (já tem os objetos): **não executar `db push` sem
rever**. O remoto não tem `supabase_migrations.schema_migrations`; as quatro
migrações antigas foram aplicadas pelo SQL Editor. O caminho seguro é marcar as
versões como aplicadas depois de rever o baseline:

```powershell
npx --no-install supabase migration repair --status applied --remote `
  202611210000 202611211921 202611212100 202611212159 202611221905
```

Isto altera apenas metadados de migração; não altera tabelas. Não foi executado
nesta fase. `supabase db push` também não é seguro enquanto o histórico remoto
não existir: o papel `postgres` não é membro de `supabase_storage_admin`, pelo
que a criação de policies em `storage.objects` pode falhar.

O `supabase db reset` local continua a exigir Docker (`supabase start`), que não
está instalado nesta máquina; por isso o reset não foi executado aqui.

### Lacunas restantes

- [ ] Histórico de migrações remoto (`supabase_migrations`) ainda não existe.
- [ ] Docker/local stack por instalar; `supabase db reset` não validado localmente.
- [ ] Sem testes automatizados nem CI.
- [ ] Sem fixtures/seed de demonstração (o `seed.sql` está vazio de propósito).
- [ ] `schema.sql` (dump) não é usado: `db dump` exige Docker.

## 9. Riscos identificados

- **`documentos` aceita upload anónimo em qualquer caminho**: a policy
  `qualquer_um_pode_upload_documento` é `to public` e só verifica `bucket_id`.
  Isto permite spam/abuso de armazenamento. A leitura continua restrita a admin,
  e não existe policy de `update`, mas o upload deve ser limitado na Fase 1.
- **`solicitacoes_adesao` aceita insert anónimo sem validação de campos**
  (`with check (true)`): é possível inserir `estado='aprovado'` ou
  `tipo_conta='colaborador'` diretamente. A aprovação é manual, mas o admin pode
  ser induzido em erro; validar no servidor.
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
- **Sem histórico de migrações remoto**: o CLI não consegue distinguir o que já
  foi aplicado; ver §8 antes de qualquer `db push`.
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
