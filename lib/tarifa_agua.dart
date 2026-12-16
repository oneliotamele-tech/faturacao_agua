/// Regras de cálculo da fatura da água.
///
/// É lógica pura (sem Flutter) para poder ser testada em
/// `test/tarifa_agua_test.dart`, à semelhança de `relatorio_resumo.dart`.
///
/// Regras do operador (migração `202612111100_tarifa_minimo_e_calculo_leitura`):
/// * 1 m³ custa o preço da tarifa ativa da empresa (padrão 65,00 MZN);
/// * a fatura nunca fica abaixo do valor mínimo (padrão 365,00 MZN);
/// * exemplo: leitura anterior 10 e leitura atual 25 → consumo 15 m³
///   → 15 × 65,00 = 975,00 MZN. Com 2 m³ seriam 130,00 MZN, pelo que a fatura
///   fica nos 365,00 MZN.
///
/// O servidor aplica a mesma regra na RPC `registar_leitura_e_fatura`; os
/// valores calculados aqui servem para mostrar o custo antes de confirmar.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

/// Preço por metro cúbico usado quando a empresa ainda não tem tarifa.
const double precoMetroCubicoPadrao = 65;

/// Valor mínimo de uma fatura, em MZN.
const double valorMinimoFaturaPadrao = 365;

/// Arredonda um valor em MZN para os cêntimos usados nas faturas.
double arredondarMzn(double valor) => (valor * 100).roundToDouble() / 100;

/// Texto em meticais, com vírgula decimal (ex.: `975,00 MZN`).
String formatarMzn(double valor) =>
    '${valor.toStringAsFixed(2).replaceAll('.', ',')} MZN';

/// Texto de uma leitura ou consumo em metros cúbicos (`15 m³`, `12,5 m³`).
String formatarMetrosCubicos(double valor) {
  var texto = valor.toStringAsFixed(2);
  if (texto.endsWith('00')) {
    texto = texto.substring(0, texto.length - 3);
  } else if (texto.endsWith('0')) {
    texto = texto.substring(0, texto.length - 1);
  }
  return '${texto.replaceAll('.', ',')} m³';
}

/// Tarifa da água de uma empresa.
class TarifaAgua {
  const TarifaAgua({
    this.id,
    this.nome = 'Tarifa padrão',
    this.precoPorM3 = precoMetroCubicoPadrao,
    this.valorMinimo = valorMinimoFaturaPadrao,
    this.vigenteDesde,
    this.configurada = false,
  });

  /// Valores usados quando a empresa ainda não definiu a sua tarifa.
  static const padrao = TarifaAgua();

  final String? id;
  final String nome;
  final double precoPorM3;
  final double valorMinimo;
  final DateTime? vigenteDesde;

  /// Falso quando ainda não existe tarifa registada para a empresa.
  final bool configurada;

  /// Constrói a tarifa a partir da resposta de `obter_tarifa_ativa` (jsonb) ou
  /// de uma linha de `tarifas`.
  factory TarifaAgua.deResposta(Map<String, dynamic> dados) {
    final vigente = DateTime.tryParse(
      (dados['vigente_desde'] ?? '').toString(),
    );
    return TarifaAgua(
      id: dados['id']?.toString(),
      nome: _textoOuPadrao(dados['nome'], 'Tarifa padrão'),
      precoPorM3: _numeroOuPadrao(
        dados['preco_por_m3'],
        precoMetroCubicoPadrao,
      ),
      valorMinimo: _numeroOuPadrao(
        dados['valor_minimo'],
        valorMinimoFaturaPadrao,
      ),
      vigenteDesde: vigente?.toLocal(),
      configurada: dados['configurada'] == true,
    );
  }

  /// Cópia com alguns valores substituídos (usada na compatibilidade).
  TarifaAgua com({
    double? precoPorM3,
    double? valorMinimo,
    String? nome,
    bool? configurada,
  }) {
    return TarifaAgua(
      id: id,
      nome: nome ?? this.nome,
      precoPorM3: precoPorM3 ?? this.precoPorM3,
      valorMinimo: valorMinimo ?? this.valorMinimo,
      vigenteDesde: vigenteDesde,
      configurada: configurada ?? this.configurada,
    );
  }

  String get precoFormatado => formatarMzn(precoPorM3);

  String get minimoFormatado => formatarMzn(valorMinimo);
}

String _textoOuPadrao(dynamic valor, String padrao) {
  final texto = (valor ?? '').toString().trim();
  return texto.isEmpty ? padrao : texto;
}

double _numeroOuPadrao(dynamic valor, double padrao) {
  if (valor is num) return valor.toDouble();
  final texto = (valor ?? '').toString().replaceAll(',', '.').trim();
  return double.tryParse(texto) ?? padrao;
}

/// Resultado do cálculo de uma leitura.
class CalculoLeitura {
  const CalculoLeitura({
    required this.leituraAnterior,
    required this.leituraAtual,
    required this.consumo,
    required this.tarifa,
    required this.valorConsumo,
    required this.valorFatura,
  });

  final double leituraAnterior;
  final double leituraAtual;
  final double consumo;
  final TarifaAgua tarifa;

  /// Consumo × preço por m³, sem aplicar o mínimo.
  final double valorConsumo;

  /// Valor efetivamente faturado (nunca abaixo do mínimo da tarifa).
  final double valorFatura;

  /// Verdadeiro quando foi o valor mínimo a definir a fatura.
  bool get minimoAplicado => valorFatura > valorConsumo;

  /// Quanto foi acrescentado para chegar ao valor mínimo.
  double get diferencaDoMinimo =>
      minimoAplicado ? arredondarMzn(valorFatura - valorConsumo) : 0;

  String get consumoFormatado => formatarMetrosCubicos(consumo);

  String get valorConsumoFormatado => formatarMzn(valorConsumo);

  String get valorFaturaFormatado => formatarMzn(valorFatura);
}

/// Calcula o valor da fatura de uma leitura.
///
/// Devolve `null` quando os valores não formam uma leitura válida (negativos ou
/// leitura atual inferior à anterior); use [validarLeituras] para a mensagem.
CalculoLeitura? calcularLeitura({
  required double leituraAnterior,
  required double leituraAtual,
  TarifaAgua tarifa = TarifaAgua.padrao,
}) {
  if (!leituraAnterior.isFinite || !leituraAtual.isFinite) return null;
  if (!tarifa.precoPorM3.isFinite || !tarifa.valorMinimo.isFinite) return null;
  if (leituraAnterior < 0 || leituraAtual < 0) return null;
  if (leituraAtual < leituraAnterior) return null;
  if (tarifa.precoPorM3 < 0 || tarifa.valorMinimo < 0) return null;

  final consumo = arredondarMzn(leituraAtual - leituraAnterior);
  final valorConsumo = arredondarMzn(consumo * tarifa.precoPorM3);
  final valorFatura = valorConsumo < tarifa.valorMinimo
      ? arredondarMzn(tarifa.valorMinimo)
      : valorConsumo;

  return CalculoLeitura(
    leituraAnterior: leituraAnterior,
    leituraAtual: leituraAtual,
    consumo: consumo,
    tarifa: tarifa,
    valorConsumo: valorConsumo,
    valorFatura: valorFatura,
  );
}

/// Mensagem de erro da leitura, ou `null` quando está válida.
///
/// [leituraAnterior] pode ser `null` quando ainda não foi possível lê-la da base
/// de dados; nesse caso só se valida que a leitura não é negativa.
String? validarLeituras({
  required double? leituraAnterior,
  required double? leituraAtual,
}) {
  if (leituraAtual == null) return null;
  if (!leituraAtual.isFinite || leituraAtual < 0) {
    return 'A leitura não pode ser negativa.';
  }
  if (leituraAnterior != null && leituraAtual < leituraAnterior) {
    return 'A leitura atual (${formatarMetrosCubicos(leituraAtual)}) não pode '
        'ser inferior à anterior (${formatarMetrosCubicos(leituraAnterior)}).';
  }
  return null;
}

/// Lê a tarifa ativa da empresa da conta (RPC `obter_tarifa_ativa`).
///
/// Sem a migração aplicada lê `tarifas` diretamente e assume o valor mínimo
/// padrão, para a app continuar a funcionar.
Future<TarifaAgua> obterTarifaAtiva({SupabaseClient? cliente}) async {
  final supabase = cliente ?? Supabase.instance.client;
  try {
    final resposta = await supabase.rpc('obter_tarifa_ativa');
    if (resposta is Map) {
      return TarifaAgua.deResposta(Map<String, dynamic>.from(resposta));
    }
  } on PostgrestException catch (erro) {
    if (!_funcaoEmFalta(erro)) rethrow;
  }

  final linha = await supabase
      .from('tarifas')
      .select('id, nome, preco_por_m3, vigente_desde')
      .eq('ativo', true)
      .order('vigente_desde', ascending: false)
      .limit(1)
      .maybeSingle();
  if (linha == null) return TarifaAgua.padrao;

  return TarifaAgua.deResposta(
    Map<String, dynamic>.from(linha),
  ).com(valorMinimo: valorMinimoFaturaPadrao, configurada: true);
}

/// Cria a nova tarifa ativa da empresa (RPC `definir_tarifa_ativa`).
Future<void> definirTarifaAtiva({
  required double precoPorM3,
  required double valorMinimo,
  String? nome,
  SupabaseClient? cliente,
}) async {
  final supabase = cliente ?? Supabase.instance.client;
  await supabase.rpc(
    'definir_tarifa_ativa',
    params: {
      'p_preco_por_m3': precoPorM3,
      'p_valor_minimo': valorMinimo,
      'p_nome': nome,
    },
  );
}

bool _funcaoEmFalta(PostgrestException erro) {
  final mensagem = erro.message.toLowerCase();
  return erro.code == 'PGRST202' ||
      erro.code == '42883' ||
      mensagem.contains('could not find the function') ||
      mensagem.contains('schema cache');
}
