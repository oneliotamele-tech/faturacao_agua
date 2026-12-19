# Worker de notificações — Faturação de Água

Cloudflare Worker com **Cron Trigger** (`*/5 * * * *`) que faz o trabalho que,
sem o Cloud Functions do Firebase (pago), tem de correr fora da app:

1. **Lembretes de pagamento** — cria uma notificação `lembrete_pagamento` para
   cada fatura aprovada e por pagar que vence nos próximos 3 dias ou venceu nos
   últimos 60 dias. A RPC `criar_notificacao` respeita as preferências da conta
   e a chave `dedupe_key` (`lembrete_pagamento:<fatura>:<ano-semana>`) garante
   no máximo **um lembrete por semana** por fatura.
2. **Envio push** — lê as notificações com `push_estado = 'pendente'`, confirma
   novamente as preferências, obtém os tokens em `dispositivos_tokens` e envia
   por **FCM HTTP v1**. Tokens inválidos (`UNREGISTERED`/`INVALID_ARGUMENT`) são
   apagados. O resultado fica em `push_estado` (`enviado`/`ignorado`/`erro`),
   `push_enviado_em` e `push_erro`.
3. **Limpeza** — apaga notificações já lidas com mais de 90 dias.

O código está em `src/index.js` (JavaScript puro, sem dependências npm).

## Pré-requisitos

- A migração `supabase/migrations/202612181000_notificacoes_push.sql` aplicada
  no Supabase (tabelas `dispositivos_tokens`, `notificacoes`,
  `preferencias_notificacao`, RPCs e triggers).
- Projeto Firebase `faturacao-agua` (já configurado na app).
- Conta na Cloudflare (o plano gratuito inclui cron triggers).

## 1. Chave da conta de serviço do Firebase

1. Na consola do Firebase → ⚙️ **Definições do projeto** → **Contas de
   serviço** → **Gerar nova chave privada**. Guarde o JSON (não versionar).
2. Copie do JSON os campos `client_email` e `private_key`.
3. Em Google Cloud → **APIs e serviços** → **Biblioteca**, confirme que
   **Firebase Cloud Messaging API** (`fcm.googleapis.com`) está ativa.

## 2. Segredos na Cloudflare

Na pasta `worker_notificacoes/` (com Node instalado):

```powershell
npx wrangler login
npx wrangler secret put SUPABASE_SERVICE_ROLE_KEY
npx wrangler secret put FIREBASE_CLIENT_EMAIL
npx wrangler secret put FIREBASE_PRIVATE_KEY
```

- `SUPABASE_SERVICE_ROLE_KEY`: chave `service_role` do Supabase (Project
  Settings → API keys). **Nunca** a coloque na app nem no repositório.
- `FIREBASE_PRIVATE_KEY`: o valor completo do campo `private_key`, incluindo
  `-----BEGIN PRIVATE KEY-----` e `-----END PRIVATE KEY-----`.
- `SUPABASE_URL` e `FIREBASE_PROJECT_ID` estão em `wrangler.toml` (`[vars]`).

Para testar localmente sem publicar, crie um `worker_notificacoes/.dev.vars`
(ignorado pelo Git) com as mesmas três chaves.

## 3. Publicar

```powershell
npx wrangler deploy
```

O cron fica ativo logo após o deploy. Para acompanhar:

```powershell
npx wrangler tail
```

Cada execução escreve uma linha JSON com o resumo
(`lembretes`, `envio.pendentes/enviadas/ignoradas/erros`).

## 4. Testar

- **Sem esperar pelo cron** (local): `npx wrangler dev --test-scheduled` e,
  noutra janela:
  `curl "http://localhost:8787/__scheduled?cron=*/5+*+*+*+*"`.
- **Notificação de teste**: no SQL Editor do Supabase (role `service_role`):
  `select public.criar_notificacao('<profile_id>', 'geral', 'Teste', 'Olá!');`
  Depois aguarde a execução do cron (máx. 5 min) ou dispare o cron local.
- Confirme no telemóvel com a app instalada e notificações permitidas; o sino
  da app mostra a lista independentemente do push.

## Notas

- O payload enviado é `notification` + `data`
  (`notificacao_id`, `tipo`, `fatura_id`, `acao_url`). A app mostra um aviso
  dentro da app quando está aberta e um banner do sistema quando está em
  segundo plano.
- O `CATEGORIA_POR_TIPO` em `src/index.js` tem de ficar em sintonia com a
  função SQL `public.categoria_notificacao` e com `categoriasNotificacao` em
  `lib/notificacoes.dart`.
- Não há envio para iOS enquanto a app não tiver o certificado APNs e a
  capacidade *Push Notifications* configurada no Xcode (o Worker já envia para
  tokens iOS quando eles existirem).
