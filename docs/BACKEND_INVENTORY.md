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

Estado do repositório local:

- Repositório Git criado em `main`, commit inicial `chore: baseline do projeto`.
- `.gitignore` atualizado com `supabase/.temp/` e artefactos de diagnóstico.
- `supabase/config.toml` criado com `supabase init` (Postgres 17, alinhado com o remoto).
- **Não existe** `.env` versionável. O Windows Credential Manager tem uma entrada
  `Supabase CLI:supabase`, mas o token está inválido/expirado
  (`supabase projects list` → `Invalid access token`).
- O shim `supabase.ps1` do npm está quebrado; usar `supabase.cmd` ou
  `npx --no-install supabase ...`.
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

## 3. Tabelas e colunas

Colunas listadas abaixo devolvem `200` nos probes (existem de facto no PostgREST).
Podem existir colunas adicionais não usadas pelo código.

### `profiles`

- `id`, `nome`, `role`, `email`, `telefone`
- RLS definido em migração (ver §6).

### `clientes`

- `id`, `profile_id`, `codigo_cliente`, `endereco`, `latitude`, `longitude`, `nome`, `email`
- **Não tem** `telefone` (probe `400`). O telefone vive em `profiles.telefone`.

### `solicitacoes_adesao`

- `id`, `nome`, `email`, `telefone`, `endereco`, `latitude`, `longitude`,
  `documento_url`, `tipo_conta`, `estado`, `created_at`
- `tipo_conta`: `client` | `colaborador`
- `estado`: `pendente` | `aprovado` | `rejeitado`

### `faturas`

- `id`, `cliente_id`, `numero_fatura`, `valor`, `consumo`, `estado`,
  `data_emissao`, `data_vencimento`, `leitura_id`
- `estado` usado no código: `pendente`, `pago`, `aguardando_confirmacao`, `rejeitado`
- **Não tem** `data_pagamento` (probe `400`) → relatórios agrupam por `data_emissao`.

### `leituras`

- `id`, `cliente_id`, `leitura_anterior`, `leitura_actual`,
  `foto_contador_url`, `data_leitura`, `corrigido_manual`
- **Não tem** `ocr_raw` nem `created_at` (probes `400`), apesar de a RPC
  `registar_leitura_e_fatura` receber `p_ocr_raw`.

### `comprovativos`

- `id`, `fatura_id`, `ficheiro_url`, `estado`, `data_upload`
- **Não tem** `motivo` nem `created_at` (probes `400`), apesar de a RPC
  `validar_comprovativo` receber `p_motivo`.
- `estado` usado no código: `pendente`, `aprovado`, `rejeitado`.

### `faturas_anexadas` (DDL completo versionado)

```sql
id uuid primary key default extensions.uuid_generate_v4(),
cliente_id uuid not null references public.clientes(id) on delete cascade,
numero_fatura text not null,
valor numeric not null check (valor > 0),
data_vencimento date not null,
foto_fatura_url text not null,
estado text not null default 'pendente'
  check (estado in ('pendente', 'aprovada', 'rejeitada')),
created_at timestamptz not null default now()
```

## 4. Relações (inferidas do código e dos embeds PostgREST)

- `clientes.profile_id` → `profiles.id` (1—1)
- `faturas.cliente_id` → `clientes.id`
- `faturas.leitura_id` → `leituras.id`
- `comprovativos.fatura_id` → `faturas.id`
- `faturas_anexadas.cliente_id` → `clientes.id` (FK explícita na migração)

Embeds usados: `faturas(*, leituras(foto_contador_url))`,
`clientes(*, profiles(nome, telefone, email))`,
`comprovativos(..., faturas(numero_fatura, valor, consumo, leitura_id, clientes(...)))`.

## 5. Buckets de Storage

| Bucket | Público | Uso no código | Políticas no repo |
| --- | --- | --- | --- |
| `faturas` | não (criado na migração) | Faturas externas anexadas | Sim (§6) |
| `contadores` | **desconhecido** | Fotos do contador | **Não** |
| `comprovativos` | **desconhecido** | Comprovativos de pagamento | **Não** |
| `documentos` | **desconhecido** | Documentos do pedido de adesão | **Não** |

Caminhos usados:

- `faturas/<auth.uid()>/<uuid>.<ext>`
- `contadores/<auth.uid()>/<uuid>.<ext>`
- `comprovativos/<auth.uid()>/<timestamp>.<ext>`
- `documentos/<uuid>.<ext>` — **sem pasta de utilizador** (potencial colisão/acesso
  cruzado, depende das políticas do bucket).

## 6. Funções e políticas versionadas

### `202611211921_fix_profiles_rls.sql`

- `public.current_profile_role()` — `security definer`, `search_path=public`,
  executável apenas por `authenticated`.
- Políticas em `profiles`: `select` próprio, `select` staff
  (`admin`/`colaborador`), `update` próprio sem alterar `role`, `update` admin.

### `202611212100_add_faturas_anexadas.sql`

- Cria bucket privado `faturas`.
- Cria `faturas_anexadas` + RLS: cliente vê/insere as suas (só `pendente`),
  staff vê todas, staff insere, admin atualiza.
- Storage `faturas`: `select`/`insert` na pasta do próprio; staff pode
  inserir/ver qualquer caminho do bucket.

### `202611212159_clientes_nome_email.sql`

- Adiciona `clientes.nome` e `clientes.email`.
- Versão antiga de `aprovar_cliente` com **senha fixa `123456`** (substituída).

### `202611221905_secure_account_approval.sql`

- `public.aprovar_cliente_seguro(uuid)` — `security definer`,
  `search_path=public, auth, extensions`, senha aleatória de 32 bytes,
  reutiliza utilizador existente, cria/atualiza `profiles` e `clientes`,
  marca pedido como `aprovado`, devolve o email.
- `revoke all ... from public, anon`; `grant execute ... to authenticated`.
- Remove `public.aprovar_cliente(uuid)`.

## 7. Funções referidas mas **não versionadas**

| Função | Assinatura usada no código | Onde é chamada |
| --- | --- | --- |
| `public.is_admin()` | `()` → boolean | Migrações (`aprovar_cliente*`) |
| `public.registar_leitura_e_fatura(...)` | `p_cliente_id uuid, p_leitura_actual numeric, p_foto_url text, p_ocr_raw text, p_corrigido_manual bool` | `captura_contador_page.dart` |
| `public.submeter_comprovativo(...)` | `p_fatura_id uuid, p_ficheiro_url text` | `upload_comprovativo_page.dart` |
| `public.validar_comprovativo(...)` | `p_comprovativo_id uuid, p_aprovado bool, p_motivo text` | `admin_page.dart` |

## 8. Lacunas para um baseline reproduzível

1. **DDL base em falta**: `profiles`, `clientes`, `solicitacoes_adesao`,
   `faturas`, `leituras`, `comprovativos` não têm `create table` versionado.
2. **RLS em falta** para essas tabelas (só `profiles` e `faturas_anexadas` estão
   no repo), incluindo políticas de `insert` em `solicitacoes_adesao` para
   utilizadores anónimos (registo público).
3. **Storage em falta**: buckets `documentos`, `contadores`, `comprovativos`
   e respetivas políticas.
4. **Funções em falta**: as 4 RPCs da tabela §7.
5. **`supabase/config.toml` ausente** — sem ambiente local reproduzível.
6. **Sem seeds** de dados de demonstração.
7. **Sem testes** nem CI.

## 9. Riscos identificados

- **`p_ocr_raw` não é persistido** (não existe coluna correspondente em
  `leituras`); ou a função grava noutro sítio não detetado, ou o valor é perdido.
- **`p_motivo` não tem coluna** em `comprovativos`; rejeições podem não guardar
  justificação.
- **`documentos` sem pasta por utilizador**: qualquer utilizador autenticado pode,
  em princípio, sobrescrever o ficheiro de outro se as políticas forem amplas.
  Confirmar políticas antes de abrir registo público.
- **`_apagarRegisto(tabela, id)`** no admin aceita qualquer tabela/ID vindo do UI;
  a proteção depende inteiramente de RLS/grants.
- **Chave anon hardcoded** em `main.dart` — é pública por desenho, mas dificulta
  rotação e configuração por ambiente.
- **Chaves legadas**: o Supabase está a migrar para *publishable/secret keys*;
  planear a migração para não quebrar a app.
- **Sem `data_pagamento`**: relatórios de receita são aproximados (o próprio UI
  avisa que agrupa por `data_emissao`).

## 10. Como completar o baseline (requer credenciais)

Opção A — CLI (recomendada):

O CLI 3.2.0 é um binário nativo (não usa Docker). O `link` é obrigatório para
obter a ligação IPv4 via pooler; sem ele o `db dump` falha com
`IPv6 is not supported on your current network`.

```powershell
# 1. autenticar (abre o browser e pede a password da BD no link)
npx --no-install supabase login

# 2. ligar o projeto (cria/atualiza supabase/.temp, já ignorado pelo Git)
npx --no-install supabase link --project-ref hrrfiduoaupeijqiwpux

# 3. exportar apenas o esquema (sem dados pessoais)
npx --no-install supabase db dump --linked -f supabase/schema.sql

# 4. comparar migrações locais com o remoto
npx --no-install supabase migration list
```

> Se o `npx` não estiver disponível, usar
> `supabase.cmd ...` (o `supabase.ps1` está quebrado) ou
> `node "C:\Users\Dell\AppData\Roaming\npm\node_modules\supabase\dist\supabase.js" ...`.

Opção B — SQL Editor (sem partilhar password):

1. Abrir `scripts/inspect_schema.sql` no SQL Editor do dashboard.
2. Exportar os resultados (CSV/JSON) e fornecê-los.
3. Com esses resultados gero as migrações de baseline.

> Não versionar dumps de **dados** com informação pessoal. O baseline deve ser
> apenas esquema + políticas + funções.

## 11. Próximos passos da Fase 0

- [x] Inventário do código e das migrações.
- [x] Repositório Git + commit inicial.
- [x] Script de inspeção read-only.
- [x] Criar `supabase/config.toml` com o CLI 3.2.0.
- [ ] Obter o DDL real (`schema.sql`) via Opção A ou B.
- [ ] Gerar migração de baseline e confirmar com `supabase db diff`.
- [ ] Congelar `flutter analyze` como referência (Fase 2).
