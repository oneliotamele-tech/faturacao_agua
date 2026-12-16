final _minuscula = RegExp(r'\p{Ll}', unicode: true);
final _maiuscula = RegExp(r'\p{Lu}', unicode: true);
final _numero = RegExp(r'\p{N}', unicode: true);
final _simbolo = RegExp(r'[\p{P}\p{S}]', unicode: true);

String? validarNovaPassword(String password) {
  if (password.length < 6) {
    return 'A password deve ter pelo menos 6 caracteres.';
  }
  if (!_minuscula.hasMatch(password) ||
      !_maiuscula.hasMatch(password) ||
      !_numero.hasMatch(password) ||
      !_simbolo.hasMatch(password)) {
    return 'Inclua letras maiúsculas e minúsculas, um número e um símbolo.';
  }
  return null;
}

String? validarConfirmacaoNovaPassword(String password, String confirmation) {
  if (confirmation.isEmpty) return 'Confirme a nova password.';
  if (password != confirmation) return 'As passwords não coincidem.';
  return null;
}
