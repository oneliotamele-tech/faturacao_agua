import 'package:shared_preferences/shared_preferences.dart';

/// Histórico local dos emails usados com sucesso no ecrã de login.
///
/// O objetivo é poupar tempo a quem usa sempre a mesma conta (ou alterna entre
/// algumas contas no mesmo dispositivo). Só guardamos o email — nunca a
/// password nem tokens — e o histórico fica limitado às entradas mais recentes.
const String _chaveEmailsLogin = 'auth.emails_login_guardados';

/// Quantos emails diferentes são mantidos no histórico.
const int maxEmailsLoginGuardados = 5;

/// Devolve os emails guardados, do mais recente para o mais antigo.
Future<List<String>> emailsLoginGuardados() async {
  final prefs = await SharedPreferences.getInstance();
  return _ler(prefs);
}

/// Guarda [email] como o último email usado com sucesso.
///
/// O valor é normalizado (sem espaços e em minúsculas), movido para o início da
/// lista e duplicado removido. O histórico nunca ultrapassa
/// [maxEmailsLoginGuardados] entradas.
Future<void> guardarEmailLogin(String email) async {
  final normalizado = email.trim().toLowerCase();
  if (normalizado.isEmpty) return;

  final prefs = await SharedPreferences.getInstance();
  final atuais = _ler(prefs)
    ..removeWhere((guardado) => guardado.toLowerCase() == normalizado);
  final atualizados = <String>[
    normalizado,
    ...atuais,
  ].take(maxEmailsLoginGuardados).toList();
  await prefs.setStringList(_chaveEmailsLogin, atualizados);
}

/// Devolve o email guardado que completa o texto que está a ser escrito.
///
/// É usado para preencher o campo de email enquanto o utilizador escreve
/// (ex.: `jo` → `joao@exemplo.mz`), em vez de mostrar uma lista de histórico.
/// Devolve `null` quando não há correspondência ou quando [texto] já é um dos
/// emails guardados, para nunca reescrever o que o utilizador já completou.
String? emailAutocompletado(String texto, List<String> guardados) {
  final prefixo = texto.toLowerCase();
  if (prefixo.trim().isEmpty) return null;

  for (final email in guardados) {
    final limpo = email.trim();
    if (limpo.isEmpty) continue;
    final normalizado = limpo.toLowerCase();
    if (normalizado == prefixo) continue;
    if (normalizado.startsWith(prefixo)) return limpo;
  }
  return null;
}

List<String> _ler(SharedPreferences prefs) {
  final lista = prefs.getStringList(_chaveEmailsLogin) ?? const <String>[];
  final unicos = <String>[];
  for (final email in lista) {
    final limpo = email.trim();
    if (limpo.isEmpty) continue;
    if (unicos.any(
      (guardado) => guardado.toLowerCase() == limpo.toLowerCase(),
    )) {
      continue;
    }
    unicos.add(limpo);
  }
  return unicos.take(maxEmailsLoginGuardados).toList();
}
