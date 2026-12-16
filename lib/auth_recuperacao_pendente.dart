import 'package:shared_preferences/shared_preferences.dart';

/// Guarda no dispositivo o pedido de recuperação de password que está a meio.
///
/// O utilizador pede o email, sai da app para ir buscar o código e, quando
/// volta, o ecrã de login pode ter sido reconstruído (o Android pode destruir a
/// atividade para libertar memória, por exemplo ao abrir a caixa de correio).
/// Sem este registo o diálogo do código desaparecia e era preciso recomeçar.
///
/// É guardado apenas o email e a hora do pedido — nunca o código nem tokens.
const String _chaveEmail = 'auth.recuperacao_email';
const String _chaveInicio = 'auth.recuperacao_inicio';

/// Tempo durante o qual o diálogo do código pode ser retomado.
///
/// Depois disto o código enviado por email já não é útil, por isso o pedido é
/// descartado e o ecrã de login volta ao estado normal.
const Duration validadeRecuperacaoPendente = Duration(minutes: 30);

/// Marca que existe um pedido de recuperação à espera do código do email.
Future<void> guardarRecuperacaoPendente(String email) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_chaveEmail, email.trim());
  await prefs.setString(_chaveInicio, DateTime.now().toIso8601String());
}

/// Devolve o email do pedido de recuperação por terminar, ou `null`.
///
/// Pedidos antigos (ou guardados sem hora válida) são limpos para não mostrar
/// um diálogo de um código que já expirou.
Future<String?> emailRecuperacaoPendente() async {
  final prefs = await SharedPreferences.getInstance();
  final email = prefs.getString(_chaveEmail)?.trim() ?? '';
  if (email.isEmpty) {
    await _limpar(prefs);
    return null;
  }

  final inicio = DateTime.tryParse(prefs.getString(_chaveInicio) ?? '');
  final expirado =
      inicio == null ||
      DateTime.now().difference(inicio) > validadeRecuperacaoPendente;
  if (expirado) {
    await _limpar(prefs);
    return null;
  }

  return email;
}

/// Esquece o pedido de recuperação (código validado, cancelado ou expirado).
Future<void> limparRecuperacaoPendente() async {
  final prefs = await SharedPreferences.getInstance();
  await _limpar(prefs);
}

Future<void> _limpar(SharedPreferences prefs) async {
  await prefs.remove(_chaveEmail);
  await prefs.remove(_chaveInicio);
}
