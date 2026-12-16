import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_recovery.dart';

/// Chave onde fica registado que existe uma sessão à espera de confirmação.
///
/// É guardada no dispositivo (e não apenas em memória) porque no login Google
/// a página é recarregada/reaplicada antes de a sessão chegar: sem este
/// registo o utilizador entraria directo no painel.
const String _chavePendente = 'auth.verificacao_pendente';

/// Tempo máximo que um pedido de confirmação fica válido.
const Duration validadeVerificacaoPendente = Duration(minutes: 20);

/// Marca que a próxima sessão criada (tipicamente pelo login Google) só pode
/// ser usada depois de o utilizador confirmar um código enviado por email.
Future<void> marcarVerificacaoPendente() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_chavePendente, DateTime.now().toIso8601String());
}

/// Indica se existe um login à espera do código de confirmação.
///
/// Pedidos com mais de [validadeVerificacaoPendente] são descartados para não
/// bloquear logins futuros com password.
Future<bool> existeVerificacaoPendente() async {
  final prefs = await SharedPreferences.getInstance();
  final valor = prefs.getString(_chavePendente);
  if (valor == null) return false;

  final inicio = DateTime.tryParse(valor);
  final expirado =
      inicio == null ||
      DateTime.now().difference(inicio) > validadeVerificacaoPendente;
  if (expirado) {
    await prefs.remove(_chavePendente);
    return false;
  }
  return true;
}

/// Esquece o pedido de confirmação (após verificação, cancelamento ou login
/// com password).
Future<void> limparVerificacaoPendente() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_chavePendente);
}

/// Envia um código de 6 dígitos para [email] (`signInWithOtp`).
///
/// Usa o template **Magic Link** do projeto, que tem de conter `{{ .Token }}`
/// para o email mostrar o código (ver `supabase/templates/magic_link.html`).
/// `shouldCreateUser: false` impede a criação de contas novas por esta via: o
/// utilizador já foi autenticado pelo Google.
Future<void> enviarCodigoDeAcesso(String email) {
  return Supabase.instance.client.auth.signInWithOtp(
    email: email.trim(),
    shouldCreateUser: false,
    emailRedirectTo: urlRedirecionamentoAuth(),
  );
}

/// Confirma o código (ou o link colado) e devolve a sessão autenticada.
///
/// Aceita o código digitado à mão, o `token_hash`/`token` do link e o link
/// completo com `access_token` + `refresh_token`, reutilizando a mesma
/// normalização usada na recuperação de password.
Future<AuthResponse> verificarCodigoDeAcesso({
  required String email,
  required String texto,
}) {
  final dados = lerDadosRecuperacao(texto);
  if (dados == null || !dados.temDados) {
    throw const FormatException(
      'Introduza o código de 6 dígitos que recebeu por email.',
    );
  }

  final auth = Supabase.instance.client.auth;
  final emailLimpo = email.trim();
  // Quando o utilizador cola o link do email sabemos o tipo real; para um
  // código digitado à mão o tipo correto é `email` (o `lerDadosRecuperacao`
  // devolve `recovery` porque é partilhado com a recuperação de password).
  final tipo = dados.tipo == OtpType.magiclink
      ? OtpType.magiclink
      : OtpType.email;

  if (dados.temSessao) {
    return auth.setSession(dados.refreshToken!, accessToken: dados.accessToken);
  }

  final tokenHash = dados.tokenHash;
  if (tokenHash != null && tokenHash.isNotEmpty) {
    return auth.verifyOTP(type: tipo, tokenHash: tokenHash, email: emailLimpo);
  }

  final token = dados.token;
  if (token == null || token.isEmpty) {
    throw const FormatException(
      'Introduza o código de 6 dígitos que recebeu por email.',
    );
  }

  return auth.verifyOTP(email: emailLimpo, token: token, type: tipo);
}
