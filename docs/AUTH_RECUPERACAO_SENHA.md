# Recuperação / definição de senha

Fluxo usado quando o administrador cria uma conta (cliente, colaborador ou
administrador) e quando o utilizador toca em **Esqueci-me da password** no ecrã
de entrada.

## Como funciona

1. A conta é criada na base de dados (`criar_utilizador_staff` /
   `aprovar_cliente_seguro`) com uma password aleatória.
2. A app chama `resetPasswordForEmail(email, redirectTo: ...)`
   (`lib/auth_recovery.dart` → `enviarEmailDefinicaoSenha`).
3. O Supabase envia o email do template **Reset Password**.
4. O utilizador pode:
   - abrir o link do email → `supabase_flutter` trata o deep link
     (`io.supabase.faturacaoagua://login-callback/`) e emite o evento
     `AuthChangeEvent.passwordRecovery` → a app pede logo a nova password; ou
   - no ecrã de entrada, tocar em **Esqueci-me da password** e escolher
     **Já tenho o código** (usa o código do email de criação da conta, sem
     enviar outro) ou **Enviar novo email**, introduzindo depois o código de 6
     dígitos — ou colando o link completo — no diálogo.
5. Depois de gravar a nova password a sessão de recuperação é terminada e o
   utilizador entra normalmente.

### Voltar do email para a app

Se o utilizador sair da app para abrir a caixa de correio e o Android destruir a
atividade (ou recarregar a página web), o diálogo do código é retomado em vez de
recomeçar: `lib/auth_recuperacao_pendente.dart` guarda no dispositivo apenas o
email e a hora do pedido (nunca o código nem tokens) durante 30 minutos.
`LoginPage` consulta esse registo ao arrancar e sempre que a app volta a primeiro
plano (`didChangeAppLifecycleState`). O registo é apagado quando o código é
validado, quando o diálogo é cancelado ou quando expira. A app arranca sempre no
ecrã de entrada (`persistSession: false` em `lib/main.dart`): a sessão vive
apenas em memória e nunca é restaurada sem login.

## Porque o código é recusado

| Causa | Correção |
| --- | --- |
| O template de email do projeto não tem o código, só o link (`{{ .ConfirmationURL }}`) | Adicionar `{{ .Token }}` ao template **Reset Password** (ver abaixo) |
| Foi pedido um segundo email e o utilizador usou o código do primeiro | Usar sempre o código do email **mais recente**: cada pedido invalida o anterior |
| Código já usado ou expirado (1 hora por omissão) | Pedir novo email e usar o código de imediato |
| Pedidos seguidos no mesmo minuto | O Supabase limita o reenvio; esperar ~60 s (a app mostra a mensagem) |
| Link abre uma página em branco / erro de ligação | O URL de redirecionamento não está autorizado no projeto |

A app valida o que for colado no diálogo (`lib/auth_recovery.dart`):

- código de 6 dígitos (espaços e traços são ignorados, ex.: `123 456`);
- `token` ou `token_hash` retirados do link;
- link completo com `access_token` + `refresh_token`.

Os erros `otp_expired`, `over_email_send_rate_limit` e "invalid token" são
traduzidos para instruções claras ao utilizador (`mensagemErroRecuperacao`).

## Aplicar no projeto Supabase remoto

1. **Authentication → Email Templates → Reset Password**: colar o conteúdo de
   `supabase/templates/recovery.html` (é o mesmo template usado por
   `supabase start` local, configurado em `supabase/config.toml`).
   O essencial é existir `{{ .Token }}` (código) e/ou `{{ .ConfirmationURL }}`
   (link).
2. **Authentication → URL Configuration**:
   - *Site URL*: endereço da aplicação web.
   - *Redirect URLs*: adicionar
     `io.supabase.faturacaoagua://login-callback/` (Android/iOS) e a origem da
     aplicação web (ex.: `https://a-minha-app.web.app`).
3. **Authentication → Providers → Email**: confirmar `Email OTP length = 6` e
   `Email OTP expiry` ≥ 3600 s.

> `supabase config push` também envia o template, mas substitui `site_url` e
> `additional_redirect_urls` pelos valores de `supabase/config.toml`
> (localhost). Nesse caso ajuste depois esses campos no Dashboard.

## Login com Google

`_signInWithGoogle` (`lib/login_page.dart`) faz sempre, por esta ordem:

1. `auth.signOut(scope: SignOutScope.local)` — descarta a sessão guardada no
   dispositivo (ex.: o administrador que ficou com sessão iniciada);
2. `marcarVerificacaoPendente()` — grava no dispositivo que a próxima sessão
   tem de ser confirmada com um código (sobrevive ao recarregamento da página
   web, onde o estado da app se perde);
3. `auth.signInWithOAuth(OAuthProvider.google, queryParams: {'prompt': 'select_account'}, ...)`.

O parâmetro `prompt=select_account` é essencial: sem ele o Google reutiliza a
conta que já está autenticada no navegador (a do administrador, no mesmo
dispositivo) e a app entrava directo no painel sem perguntar nada. Com ele o
Google mostra sempre o seletor de contas.

Mesmo depois de escolher a conta, **a entrada nunca é concluída só com o
Google**: é sempre pedido um código de 6 dígitos enviado para o email da conta.
O fluxo completo está em `docs/AUTH_VERIFICACAO_ACESSO.md`.

Se mesmo assim entrar numa conta que não é a pretendida, verifique no
dispositivo qual a conta Google activa no navegador/Play Store, ou use
**Terminar sessão** no painel antes de trocar de utilizador.

## Ficheiros envolvidos

- `lib/auth_recovery.dart` — envio do email, leitura do código/link e
  verificação (`verifyOTP` / `setSession`), mensagens de erro.
- `lib/auth_dois_passos.dart` — código de confirmação de acesso: marca do
  pedido pendente, `signInWithOtp` e verificação do código.
- `lib/auth_recuperacao_pendente.dart` — guarda o pedido de recuperação a meio
  para o diálogo do código sobreviver a sair da app (coberto por
  `test/auth_recuperacao_pendente_test.dart`).
- `lib/login_page.dart` — diálogo "Esqueci-me da password", evento
  `passwordRecovery`, diálogo da nova password e diálogo "Confirmar acesso".
- `lib/admin_page.dart` — criação de contas e aviso ao administrador sobre como
  a pessoa deve entrar.
- `supabase/templates/recovery.html` + `supabase/config.toml` — template do
  email com o código de 6 dígitos.
- `supabase/templates/magic_link.html` — template do email do código de
  confirmação de acesso (login Google).
