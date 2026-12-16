import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Deep link registado no `AndroidManifest.xml` e no `Info.plist` do iOS.
const _deepLinkApp = 'io.supabase.faturacaoagua://login-callback/';

/// URL para onde o Supabase redireciona depois de o utilizador abrir o link do
/// email de recuperação/definição de senha.
///
/// No telemóvel usamos o esquema da app, que é tratado pelo `supabase_flutter`
/// e gera o evento passwordRecovery. Na web devolvemos `null` para o Supabase
/// usar o *Site URL* configurado no projeto (evita o erro "redirect URL not
/// allowed" quando a origem da app não está na lista de *Redirect URLs*).
///
/// Nota: o deep link tem de estar na lista de *Redirect URLs* do projeto
/// Supabase (Authentication → URL Configuration).
String? urlRedirecionamentoAuth() {
  if (kIsWeb) return null;
  return _deepLinkApp;
}

/// Pede ao Supabase o envio do email de definição de senha (código de 6 dígitos
/// + link), já com o redirecionamento correto para a app.
Future<void> enviarEmailDefinicaoSenha(String email) {
  return Supabase.instance.client.auth.resetPasswordForEmail(
    email,
    redirectTo: urlRedirecionamentoAuth(),
  );
}

/// Dados de recuperação extraídos do que o utilizador colou no diálogo.
///
/// Aceitamos três formatos, porque o email de recuperação pode trazer apenas um
/// link ou apenas um código (depende do template configurado no projeto):
/// - código de 6 dígitos (ex.: `123456`, `123 456`);
/// - `token` / `token_hash` retirados do link;
/// - link completo com `access_token` + `refresh_token` (`#type=recovery`).
class DadosRecuperacao {
  const DadosRecuperacao({
    this.token,
    this.tokenHash,
    this.accessToken,
    this.refreshToken,
    this.tipo,
  });

  final String? token;
  final String? tokenHash;
  final String? accessToken;
  final String? refreshToken;
  final OtpType? tipo;

  bool get temDados =>
      (token != null && token!.isNotEmpty) ||
      (tokenHash != null && tokenHash!.isNotEmpty) ||
      (accessToken != null && accessToken!.isNotEmpty);

  bool get temSessao =>
      accessToken != null &&
      accessToken!.isNotEmpty &&
      refreshToken != null &&
      refreshToken!.isNotEmpty;
}

/// Interpreta o texto colado pelo utilizador (código ou link do email).
///
/// Devolve `null` quando não há nada de útil no texto.
DadosRecuperacao? lerDadosRecuperacao(String entrada) {
  final texto = entrada.trim();
  if (texto.isEmpty) return null;

  if (texto.contains('://') ||
      texto.contains('token_hash=') ||
      texto.contains('access_token=')) {
    final uri = Uri.tryParse(texto);
    if (uri != null) {
      final parametros = <String, String>{
        ...uri.queryParameters,
        ..._parametrosDoFragmento(uri.fragment),
      };

      final dados = DadosRecuperacao(
        token: _limpar(parametros['token']),
        tokenHash: _limpar(parametros['token_hash']),
        accessToken: _limpar(parametros['access_token']),
        refreshToken: _limpar(parametros['refresh_token']),
        tipo: _tipoOtp(parametros['type'] ?? parametros['tipo']),
      );
      if (dados.temDados) return dados;
    }
  }

  // Código digitado à mão: removemos espaços/traços (ex.: "123 456").
  final codigo = texto.replaceAll(RegExp(r'[\s\-]'), '');
  if (codigo.isEmpty) return null;

  // Texto livre (ex.: "O seu código é 123456"): extraímos os 6 dígitos.
  final somenteDigitos = RegExp(r'\d{4,8}').firstMatch(codigo)?.group(0);
  return DadosRecuperacao(
    token: somenteDigitos ?? codigo,
    tipo: OtpType.recovery,
  );
}

/// Valida os dados de recuperação e devolve a resposta do Supabase (que, em
/// caso de sucesso, contém uma sessão temporária de recuperação).
Future<AuthResponse> verificarDadosRecuperacao({
  required String email,
  required DadosRecuperacao dados,
}) {
  final auth = Supabase.instance.client.auth;
  final tipo = dados.tipo ?? OtpType.recovery;

  if (dados.temSessao) {
    return auth.setSession(dados.refreshToken!, accessToken: dados.accessToken);
  }

  final emailLimpo = email.trim();
  if (emailLimpo.isEmpty) {
    throw const FormatException(
      'Indique o email com que pediu a recuperação da password.',
    );
  }

  final tokenHash = dados.tokenHash;
  if (tokenHash != null && tokenHash.isNotEmpty) {
    // Sem email só é aceite para recovery; nos restantes tipos o email é
    // obrigatório no pedido de verificação.
    return auth.verifyOTP(
      type: tipo,
      tokenHash: tokenHash,
      email: tipo == OtpType.recovery ? null : emailLimpo,
    );
  }

  final token = dados.token;
  if (token == null || token.isEmpty) {
    throw const FormatException(
      'Introduza o código de 6 dígitos ou cole o link completo do email.',
    );
  }

  return auth.verifyOTP(email: emailLimpo, token: token, type: tipo);
}

/// Converte os erros do Supabase em mensagens que dizem o que fazer a seguir.
String mensagemErroRecuperacao(Object erro) {
  if (erro is FormatException) return erro.message;

  if (erro is AuthException) {
    final codigo = erro.code ?? '';
    final texto = erro.message.toLowerCase();

    if (codigo == 'otp_expired' || texto.contains('expired')) {
      return 'O código expirou ou já foi utilizado. '
          'Peça um novo email ("Esqueci-me da password") e use o código do '
          'email mais recente.';
    }
    if (codigo == 'over_email_send_rate_limit' ||
        texto.contains('security purposes') ||
        texto.contains('rate limit')) {
      return 'Já foi enviado um email há pouco tempo. '
          'Espere cerca de um minuto e volte a pedir.';
    }
    if (codigo == 'user_banned' || texto.contains('banned')) {
      return 'A sua conta está pausada ou bloqueada. '
          'Contacte o administrador da empresa para reativar o acesso.';
    }
    if (texto.contains('invalid') && texto.contains('token')) {
      return 'Código inválido. Confirme que copiou o código do email mais '
          'recente; se pediu vários emails, só o último é válido.';
    }
    return erro.message;
  }

  final descricao = erro.toString().replaceFirst('Exception: ', '');
  return descricao.isEmpty
      ? 'Não foi possível validar o código. Tente novamente.'
      : descricao;
}

Map<String, String> _parametrosDoFragmento(String fragmento) {
  if (fragmento.isEmpty) return const {};
  try {
    return Uri.splitQueryString(fragmento);
  } on FormatException {
    return const {};
  }
}

String? _limpar(String? valor) {
  final limpo = valor?.trim();
  if (limpo == null || limpo.isEmpty) return null;
  return limpo;
}

OtpType? _tipoOtp(String? valor) {
  return switch (valor?.trim().toLowerCase()) {
    'recovery' => OtpType.recovery,
    'invite' => OtpType.invite,
    'signup' => OtpType.signup,
    'magiclink' => OtpType.magiclink,
    'email_change' || 'emailchange' => OtpType.emailChange,
    _ => null,
  };
}
