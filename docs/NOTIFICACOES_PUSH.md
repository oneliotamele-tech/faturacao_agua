# Notificações (sino, push e lembretes)

Sistema de notificações da Faturação de Água: caixa de entrada dentro da app
(o "sino"), envio push por Firebase Cloud Messaging (FCM) e lembretes de
pagamento gerados por um Cloudflare Worker com cron.

## 1. Visão geral

```
Eventos na base de dados (triggers)         Cloudflare Worker (cron */5 min)
───────────────────────────────────         ─────────────────────────────────
fatura emitida / aprovada / rejeitada   ──►  gera lembretes_pagamento (dedupe semanal)
comprovativo submetido / pago / rejeitado    lê notificacoes.push_estado = 'pendente'
fatura anexada aprovada / rejeitada          confirma preferências + tokens
pedido de alteração / adesão / eliminação    envia FCM HTTP v1 (Android/iOS)
                                                   │
                                                   ▼
                                      telemóvel: banner do sistema
                                      app aberta: SnackBar + lista no sino
```

Tudo passa pela tabela `public.notificacoes` — o sino funciona mesmo sem push
(sem permissão, sem Firebase ou com o Worker parado).

## 2. Migração `202612181000_notificacoes_push.sql`

### Tabelas

| Tabela | Conteúdo | RLS |
| --- | --- | --- |
| `dispositivos_tokens` | token FCM por dispositivo/conta (`profile_id`, `token` único, `plataforma`, `atualizado_em`) | o utilizador só vê/insere/atualiza/apaga os seus |
| `notificacoes` | caixa de entrada: `destinatario_id`, `empresa_id`, `tipo`, `titulo`, `mensagem`, `fatura_id`, `acao_url`, `lida`, `lida_em`, `push_estado`, `push_enviado_em`, `push_erro`, `dedupe_key` | só o destinatário lê e apaga; o update está limitado às colunas `lida` e `lida_em`; não há insert para `authenticated` |
| `preferencias_notificacao` | `receber_todas`, `categorias` (mapa categoria → booleano), `silenciadas` (mapa tipo → data limite) | só o próprio; uma linha é criada automaticamente para cada perfil novo (trigger em `profiles`) e as contas existentes foram preenchidas na migração |

`push_estado`: `pendente` → `enviado` (pelo menos um dispositivo recebeu) /
`ignorado` (preferência desligada ou sem dispositivo) / `erro` (todas as
tentativas falharam; ver `push_erro`).

### Funções

- `categoria_notificacao(tipo)` — mapa tipo → categoria (`faturas`, `pagamentos`,
  `pedidos`, `conta`, `geral`). O mesmo mapa existe em `lib/notificacoes.dart`
  e em `worker_notificacoes/src/index.js`.
- `criar_notificacao(destinatario, tipo, titulo, mensagem, fatura?, acao?,
  empresa?, dedupe?)` — `security definer`; devolve `null` se a conta desligou
  as notificações, desligou a categoria, silenciou o tipo ou já existe um aviso
  com a mesma `dedupe_key`. Executável apenas por `service_role` (e pelas
  funções internas).
- `notificar_admins_empresa(...)` — percorre os administradores ativos da
  empresa e chama `criar_notificacao`.
- `guardar_token_dispositivo(p_token, p_plataforma)` — RPC do utilizador
  autenticado; valida o token (20–4096 caracteres), transfere o token de outra
  conta se o mesmo telemóvel mudar de utilizador e faz upsert.
- `remover_token_dispositivo(p_token)` — usada no logout.

### Triggers (eventos)

| Tabela | Evento | Notificação |
| --- | --- | --- |
| `faturas` | insert | cliente: `fatura_emitida`; ou admins: `fatura_pendente_aprovacao` (quando `aprovacao_estado='pendente'`) |
| `faturas` | update de `aprovacao_estado` / `estado` | cliente: `fatura_aprovada`, `fatura_rejeitada`, `pagamento_confirmado`, `pagamento_rejeitado` |
| `comprovativos` | insert | admins: `pagamento_recebido` |
| `faturas_anexadas` | insert / update de `estado` | admins: `fatura_anexada_pendente`; cliente: `fatura_anexada_aprovada` / `fatura_anexada_rejeitada` |
| `pedidos_alteracao` | insert / update de `estado` | admins: `pedido_alteracao`; solicitante: `pedido_aprovado` / `pedido_rejeitado` |
| `solicitacoes_adesao` | insert | admins da empresa: `pedido_adesao` |
| `solicitacoes_eliminacao` | insert / update de `estado` | admins: `pedido_eliminacao`; solicitante: `eliminacao_aprovada` / `eliminacao_rejeitada` |

Os triggers são `security definer` com `search_path` fixo, nunca notificam o
próprio autor da ação e ignoram linhas inseridas pelo próprio administrador
quando aplicável. Todos os erros de negócio continuam a prevalecer: as funções
só inserem na tabela de notificações.

## 3. Aplicação Flutter

### Arranque (`lib/main.dart`)

1. `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)` é
   chamado **antes** do `Supabase.initialize`. Em plataformas sem configuração
   (Windows/Linux) o erro é apanhado e a app arranca na mesma.
2. `FirebaseMessaging.onBackgroundMessage(notificacoesBackgroundHandler)` fica
   registado para mensagens recebidas com a app fechada.

### Serviço (`lib/notificacoes_service.dart`)

`NotificacoesService.inicializar()` é chamado no `HomePage` depois de
confirmar a sessão (idempotente):

- pede permissão (`requestPermission`; no Android 13+ mostra o pedido de
  `POST_NOTIFICATIONS`, permissão já declarada pelo plugin);
- obtém o token FCM e guarda-o com `guardar_token_dispositivo`;
- ouve `onTokenRefresh`, `onMessage` e `onMessageOpenedApp` (uma única vez).

O serviço expõe streams já sem tipos do Firebase
(`MensagemNotificacao`): `mensagensEmPrimeiroPlano` (SnackBar com atalho
"Ver") e `mensagensAbertas` (abre o sino). `mensagemInicial()` cobre a app
aberta a partir de uma notificação com o processo fechado.

No logout (`_logout`) e quando a sessão expira (`_voltarAoLogin`),
`encerrarSessao()` remove o token na RPC e chama `deleteToken()`, para um
telemóvel partilhado deixar de receber avisos da conta anterior.

### Interface

- **Sino**: ícone no AppBar do `HomePage` (todas as contas) com `Badge` do
  número de notificações por ler (`count()` sobre `notificacoes`). Sem a
  migração aplicada o contador fica 0 e nada rebenta.
- **`NotificacoesPage`**: lista as últimas 100 notificações; tocar marca como
  lida; "Marcar todas como lidas"; puxar para atualizar; atalho para as
  preferências; estado vazio e erro com aviso para aplicar a migração.
- **`PreferenciasNotificacaoPage`**: interruptor geral, categorias (Faturas,
  Pagamentos, Pedidos e aprovações, Conta e acesso, Outros avisos) e
  "Silenciar lembretes de pagamento" durante 7 dias; grava por `upsert` a cada
  alteração. Também acessível em **Definições → Notificações**.

### Modelos e regras puras (`lib/notificacoes.dart`)

`Notificacao`, `MensagemNotificacao` e `PreferenciasNotificacao` (com
`categoriaActiva`, `estaSilenciada`, `paraMapa`), além de
`mensagemErroNotificacoes`. Cobertos por `test/notificacoes_test.dart`.

## 4. Cloudflare Worker

Ver `worker_notificacoes/README.md` (chave de serviço do Firebase, segredos
`wrangler secret put`, deploy e teste). Resumo: cron a cada 5 minutos gera
lembretes de pagamento (uma vez por semana por fatura), envia as notificações
pendentes por FCM HTTP v1 e apaga lidas com mais de 90 dias.

## 5. Configuração Firebase já feita

- Projeto Firebase `faturacao-agua`; `lib/firebase_options.dart` e
  `android/app/google-services.json` gerados pelo FlutterFire CLI.
- `android/settings.gradle.kts` e `android/app/build.gradle.kts` com o plugin
  `com.google.gms.google-services`.
- `pubspec.yaml`: `firebase_core: ^5.3.0`, `firebase_messaging: ^17.2.0`.

Notas:

- O `firebase_messaging` 17 marca `getToken`/`onTokenRefresh`/`deleteToken`
  como obsoletos a favor do registo por FID (`register()`/`onRegistered`), mas
  esse modo está **desligado por omissão** no Android/iOS. A app continua a
  usar o token FCM clássico (com `// ignore: deprecated_member_use` e
  explicador no código), que é o aceite pelo campo `token` do FCM HTTP v1.
- **iOS**: falta configurar o certificado APNs e a capacidade *Push
  Notifications* no Xcode (não é possível a partir do Windows). Sem isso os
  tokens iOS não são gerados/entregues.
- **Android**: o ícone/canal usa o canal de recurso do FCM
  (`fcm_fallback_notification_channel`); para um canal com cor/ícone próprios
  seria preciso `flutter_local_notifications` (não adicionado).

## 6. Aplicar a migração e verificar

```powershell
npx --no-install supabase db push --remote --yes
npx --no-install supabase db push --dry-run --remote
```

Smoke test sugerido (transação com `rollback` no SQL Editor):

1. `select public.criar_notificacao('<profile_id>', 'geral', 'Teste', 'Olá!')`
   com uma conta com preferências por omissão → devolve id;
2. `insert into preferencias_notificacao ... on conflict do update set
   receber_todas = false` → a mesma chamada devolve `null`;
3. `select public.guardar_token_dispositivo('token-de-teste-com-mais-de-20-caracteres', 'android')`
   autenticado → linha em `dispositivos_tokens`;
4. `update notificacoes set lida = true` como destinatário → permitido;
   como outra conta → 0 linhas; `insert` direto em `notificacoes` como
   `authenticated` → negado.

## 7. Limitações conhecidas

- "Aprovações pendentes" são notificadas no momento em que o pedido entra
  (via trigger); não há repetição periódica enquanto não forem decididas.
- Os lembretes de pagamento só são criados para faturas com
  `aprovacao_estado = 'aprovada'` e estado `pendente`/`rejeitado`.
- Preferências desligadas impedem a criação da notificação (não aparece no
  sino nem é enviada por push); o histórico anterior mantém-se.
- Se o Worker estiver parado, as notificações continuam a ser criadas e ficam
  `pendente`; são enviadas quando voltar a correr.

