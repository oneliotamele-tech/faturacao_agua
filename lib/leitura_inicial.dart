/// Leitura do contador na fatura anterior, em metros cúbicos.
///
/// É usada como ponto de partida da primeira fatura de um cliente novo. O
/// cliente e o colaborador podem pedir uma correção, que o administrador tem de
/// aprovar; o administrador pode alterar diretamente. A base de dados aplica
/// esta regra na migração `202612131000_alteracao_leitura_inicial`.
///
/// Lógica pura (sem Flutter) para poder ser testada em
/// `test/leitura_inicial_test.dart`.
library;

/// Converte um valor vindo da base de dados (numérico ou texto) em leitura.
///
/// Devolve `null` para valores ausentes, inválidos ou negativos.
double? lerLeituraInicial(dynamic valor) {
  if (valor == null) return null;
  if (valor is num) {
    final numero = valor.toDouble();
    return numero.isFinite && numero >= 0 ? numero : null;
  }
  return interpretarLeituraInicial(valor.toString());
}

/// Texto editável de uma leitura (sem a unidade), com vírgula decimal.
///
/// Ex.: `120` → `120`, `120.5` → `120,5`, `null` → vazio.
String formatarLeituraInicial(double? valor) {
  if (valor == null || !valor.isFinite) return '';
  var texto = valor.toStringAsFixed(2);
  if (texto.endsWith('00')) {
    texto = texto.substring(0, texto.length - 3);
  } else if (texto.endsWith('0')) {
    texto = texto.substring(0, texto.length - 1);
  }
  return texto.replaceAll('.', ',');
}

/// Converte o texto escrito pelo utilizador numa leitura em m³.
///
/// Devolve `null` quando o campo está vazio ou quando o valor não é um número
/// válido (aceita vírgula decimal, como nos restantes campos de água).
double? interpretarLeituraInicial(String? texto) {
  final limpo = (texto ?? '').trim().replaceAll(' ', '').replaceAll(',', '.');
  if (limpo.isEmpty) return null;
  final valor = double.tryParse(limpo);
  if (valor == null || !valor.isFinite || valor < 0) return null;
  return valor;
}

/// Valida o campo da leitura inicial.
///
/// [obrigatoria] é usado no ecrã da primeira fatura, onde não é possível
/// continuar sem indicar a leitura da fatura anterior.
String? validarLeituraInicial(String? texto, {bool obrigatoria = false}) {
  final limpo = (texto ?? '').trim();
  if (limpo.isEmpty) {
    return obrigatoria ? 'Indique a leitura da fatura anterior (m³).' : null;
  }
  if (interpretarLeituraInicial(limpo) == null) {
    return 'Introduza um valor válido em m³ (ex.: 120 ou 120,5).';
  }
  return null;
}
