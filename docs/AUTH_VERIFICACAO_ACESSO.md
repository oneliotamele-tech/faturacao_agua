# Confirmação de acesso (código obrigatório)

Regra implementada: **entrar com o Google nunca dá acesso directo à app**. Depois
de escolher a conta Google, a app termina essa sessão e pede um código de 6
dígitos enviado para o email da conta. Só com o código é que o painel abre.

## Fluxo

1. Utilizador toca em **Entrar com Google** (`_signInWithGoogle`).
   - `auth.signOut(scope: SignOutScope.local)` — descarta a sessão guardada no
     dispositivo.
   - `marcarVerificacaoPendente()` — grava em `SharedPreferences` que a próxima
     sessão exige confirmação (necessário na web, onde a página é recarregada e
     o estado em memória se perde).
   - `signInWithOAuth(..., queryParams: {'prompt': 'select_account'})` — o Google
     mostra sempre o seletor de contas.
2. Chega a sessão → `_avaliarSessao()` (`lib/login_page.dart`):
   - se existe pedido pendente → `_exigirCodigoDeAcesso()`;
   - caso contrário → `_irParaPainel()` (login normal com password).
3. `_exigirCodigoDeAcesso()`:
   - `_aConfirmarAcesso = true` — bloqueia qualquer navegação para o painel;
   - termina a sessão do Google (`signOut(local)`): serve apenas para saber qual
     é o email, não dá acesso;
   - `enviarCodigoDeAcesso(email)` → `auth.signInWithOtp(email, shouldCreateUser:
     false)` — envia o código de 6 dígitos;
   - abre o diálogo **Confirmar acesso** (código, *Reenviar código*, *Cancelar*).
4. Diálogo → `verificarCodigoDeAcesso()`:
   - código digitado, `token`/`token_hash` do link ou link completo
     (`access_token` + `refresh_token`), reutilizando `lerDadosRecuperacao`;
   - `verifyOTP(email:, token:, type: OtpType.email)`;
   - sessão válida → limpa o pedido pendente e abre o painel; erro → mensagem
     traduzida (`mensagemErroRecuperacao`), sem sair do diálogo.
5. **Cancelar** → apaga o pedido pendente, garante `signOut(local)` e volta ao
   ecrã de entrada. Nada fica acessível.

Se o utilizador abrir o **link** do email em vez de digitar o código, o
`supabase_flutter` cria a sessão pelo deep link; o diálogo é fechado pelo
listener e a entrada é aceite (a posse da caixa de correio ficou provada).

## Segurança

- Nenhum painel abre sem o código: `_irParaPainel()` devolve cedo quando
  `_aConfirmarAcesso` (ou `_emRecuperacao`) está activo.
- O pedido pendente expira em 20 minutos (`validadeVerificacaoPendente`) e é
  apagado em qualquer login com password ou recuperação de senha, para não
  bloquear quem abandonou o login Google.
- `shouldCreateUser: false`: contas novas não são criadas por esta via.
- A conta Google tem de existir em `auth.users` — como só se chega aqui depois
  de um login Google bem sucedido, isso está garantido.

## Aplicar no projeto Supabase remoto

1. **Authentication → Email Templates → Magic Link**: colar
   `supabase/templates/magic_link.html`. Tem de conter `{{ .Token }}` — sem ele
   o email traz apenas o link e não o código de 6 dígitos.
   (Local: já configurado em `supabase/config.toml` em
   `[auth.email.template.magic_link]`.)
2. **Authentication → URL Configuration → Redirect URLs**: manter
   `io.supabase.faturacaoagua://login-callback/` e a origem da app web (o
   `emailRedirectTo` do link usa os mesmos valores da recuperação de senha).
3. **Authentication → Providers → Email**: `Email OTP length = 6`, expiry ≥
   3600 s. **Rate limits**: cada login Google consome 1 email — com o SMTP por
   omissão do Supabase o limite é baixo; configure *Custom SMTP* para uso real.

## Código SMS em vez de email

O Supabase só envia SMS com um provedor configurado (Twilio/Vonage/
MessageBird) em **Authentication → Providers → Phone**, e o número tem de estar
verificado no perfil do utilizador. Como o projeto não tem telefone associado às
contas, a confirmação é feita por email. Para passar a SMS: activar o provedor,
guardar `telefone` no perfil e trocar `enviarCodigoDeAcesso` por
`signInWithOtp(phone: ...)` + `verificarCodigoDeAcesso` com
`type: OtpType.sms`.

## Ficheiros

- `lib/auth_dois_passos.dart` — marca do pedido pendente, envio e verificação do
  código.
- `lib/login_page.dart` — `_avaliarSessao`, `_exigirCodigoDeAcesso`,
  `_mostrarDialogoCodigoAcesso` e bloqueio em `_irParaPainel`.
- `supabase/templates/magic_link.html`, `supabase/config.toml`.
- `test/auth_dois_passos_test.dart` — testes da marca pendente e da validação
  mínima do código.
- Ver também `docs/AUTH_RECUPERACAO_SENHA.md` (recuperação de senha).
