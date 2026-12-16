/// Visão única das faturas de um cliente.
///
/// Existem duas origens de faturas na base de dados:
///
/// * `public.faturas` — faturas criadas pela leitura do contador (RPC
///   `registar_leitura_e_fatura`). O `estado` reflete o pagamento (`pendente`,
///   `aguardando_confirmacao`, `pago`, `rejeitado`) e `aprovacao_estado`
///   distingue as leituras de colaboradores que aguardam decisão do
///   administrador (`pendente`) das que já estão aprovadas (`aprovada`) ou
///   foram rejeitadas (`rejeitada`). Leituras do administrador e do próprio
///   cliente entram logo como aprovadas.
/// * `public.faturas_anexadas` — faturas que o cliente (ou um colaborador)
///   fotografa/anexa e que ficam **pendentes** até o administrador aprovar ou
///   rejeitar (`pendente`, `aprovada`, `rejeitada`).
///
/// A página de gestão do cliente só lia `faturas_anexadas`, por isso uma
/// fatura criada a partir da leitura só aparecia no painel do administrador
/// (Pagamentos → Faturas). Este módulo junta as duas origens num único modelo,
/// usado pela gestão do cliente, pelo painel do administrador e pelo painel do
/// cliente, para a informação ser igual em todos os dashboards.
///
/// A lógica de agrupamento/rotulagem é pura para poder ser testada em
/// `test/faturas_cliente_test.dart`.
library;

import 'package:supabase_flutter/supabase_flutter.dart';

/// De onde veio a fatura.
enum OrigemFatura {
  /// Gerada pelo sistema a partir da leitura do contador (`public.faturas`).
  sistema,

  /// Anexada (fotografada) e à espera de decisão (`public.faturas_anexadas`).
  anexada,
}

/// Separação usada nas páginas de gestão do cliente.
enum GrupoFatura { pendente, aprovada, rejeitada }

/// Fatura de um cliente, independentemente da tabela de origem.
class FaturaCliente {
  const FaturaCliente({
    required this.id,
    required this.origem,
    required this.estado,
    required this.numero,
    required this.valor,
    this.consumo,
    this.dataReferencia,
    this.vencimento,
    this.fotoCaminho,
    this.fotoContadorCaminho,
    this.clienteNome,
    this.clienteEmail,
    this.clienteCodigo,
    this.aprovacaoEstado = 'aprovada',
  });

  /// Constrói a partir de uma linha de `public.faturas`.
  factory FaturaCliente.doSistema(Map<String, dynamic> linha) {
    final cliente = _dadosCliente(linha['clientes']);
    return FaturaCliente(
      id: _texto(linha['id']),
      origem: OrigemFatura.sistema,
      estado: _estado(linha['estado']),
      aprovacaoEstado: _normalizarAprovacao(linha['aprovacao_estado']),
      numero: _texto(linha['numero_fatura']),
      valor: _numero(linha['valor']) ?? 0,
      consumo: _numero(linha['consumo']),
      dataReferencia: _data(linha['data_emissao']),
      vencimento: _data(linha['data_vencimento']),
      fotoContadorCaminho: _fotoContador(linha),
      clienteNome: _textoNulo(cliente?['nome']),
      clienteEmail: _textoNulo(cliente?['email']),
      clienteCodigo: _textoNulo(cliente?['codigo_cliente']),
    );
  }

  /// Constrói a partir de uma linha de `public.faturas_anexadas`.
  factory FaturaCliente.deAnexada(Map<String, dynamic> linha) {
    final cliente = _dadosCliente(linha['clientes']);
    return FaturaCliente(
      id: _texto(linha['id']),
      origem: OrigemFatura.anexada,
      estado: _estado(linha['estado']),
      numero: _texto(linha['numero_fatura']),
      valor: _numero(linha['valor']) ?? 0,
      dataReferencia: _data(linha['created_at']),
      vencimento: _data(linha['data_vencimento']),
      fotoCaminho: _texto(linha['foto_fatura_url']),
      clienteNome: _textoNulo(cliente?['nome']),
      clienteEmail: _textoNulo(cliente?['email']),
      clienteCodigo: _textoNulo(cliente?['codigo_cliente']),
    );
  }

  final String id;
  final OrigemFatura origem;

  /// Estado original da tabela de origem.
  final String estado;

  /// Estado de aprovação da fatura gerada pela leitura (`pendente`,
  /// `aprovada` ou `rejeitada`). Faturas antigas contam como aprovadas.
  final String aprovacaoEstado;
  final String numero;
  final double valor;
  final double? consumo;
  final DateTime? dataReferencia;
  final DateTime? vencimento;

  /// Caminho no bucket `faturas` (só faturas anexadas).
  final String? fotoCaminho;

  /// Caminho no bucket `contadores` da fotografia que originou a leitura.
  ///
  /// Vem da relação `leituras(foto_contador_url)` e existe para faturas do
  /// sistema em qualquer estado de aprovação/pagamento.
  final String? fotoContadorCaminho;

  /// Dados do cliente associados à fatura, quando a consulta os inclui.
  final String? clienteNome;
  final String? clienteEmail;
  final String? clienteCodigo;

  GrupoFatura get grupo => grupoFatura(
    origem: origem,
    estado: estado,
    aprovacaoEstado: aprovacaoEstado,
  );

  String get estadoRotulo => rotuloEstadoFaturaCliente(
    origem: origem,
    estado: estado,
    aprovacaoEstado: aprovacaoEstado,
  );

  String get origemRotulo => origem == OrigemFatura.sistema
      ? 'Gerada pela leitura do contador'
      : 'Anexada pelo cliente';

  /// Verdadeiro para faturas que ainda aguardam decisão do administrador,
  /// tanto anexadas como leituras registadas por um colaborador.
  bool get precisaAprovacao => grupo == GrupoFatura.pendente;

  /// Verdadeiro quando existe imagem da fatura para consultar.
  bool get temFoto => (fotoCaminho ?? '').trim().isNotEmpty;

  /// Verdadeiro quando existe fotografia do contador para consultar.
  bool get temFotoContador => (fotoContadorCaminho ?? '').trim().isNotEmpty;

  /// Verdadeiro para faturas do sistema já aprovadas que podem ser pagas.
  bool get podeSerPaga =>
      origem == OrigemFatura.sistema &&
      aprovacaoEstado == 'aprovada' &&
      (estado == 'pendente' || estado == 'rejeitado');
}

/// Grupo em que a fatura aparece nos separadores Pendentes/Aprovadas/Rejeitadas.
///
/// As faturas do sistema seguem `aprovacaoEstado` (leituras de colaboradores
/// ficam pendentes) e, depois de aprovadas, o estado de pagamento distingue as
/// rejeitadas. As anexadas seguem o estado da decisão do administrador.
GrupoFatura grupoFatura({
  required OrigemFatura origem,
  required String estado,
  String aprovacaoEstado = 'aprovada',
}) {
  final normalizado = _normalizarEstado(estado);

  if (origem == OrigemFatura.sistema) {
    final aprovacao = _normalizarAprovacao(aprovacaoEstado);
    if (aprovacao == 'pendente') return GrupoFatura.pendente;
    if (aprovacao == 'rejeitada') return GrupoFatura.rejeitada;
    return normalizado == 'rejeitado' || normalizado == 'rejeitada'
        ? GrupoFatura.rejeitada
        : GrupoFatura.aprovada;
  }

  return switch (normalizado) {
    'aprovada' || 'aprovado' => GrupoFatura.aprovada,
    'rejeitada' || 'rejeitado' => GrupoFatura.rejeitada,
    _ => GrupoFatura.pendente,
  };
}

/// Texto legível do estado, conforme a origem da fatura.
///
/// Nota: `relatorio_resumo.dart` já exporta `rotuloEstadoFatura` para as
/// faturas do sistema nos relatórios; esta variante mantém o nome distinto
/// para poder ser importada nas mesmas páginas sem conflito.
String rotuloEstadoFaturaCliente({
  required OrigemFatura origem,
  required String estado,
  String aprovacaoEstado = 'aprovada',
}) {
  final normalizado = _normalizarEstado(estado);

  if (origem == OrigemFatura.sistema) {
    final aprovacao = _normalizarAprovacao(aprovacaoEstado);
    if (aprovacao == 'pendente') return 'Pendente de aprovação';
    if (aprovacao == 'rejeitada') return 'Rejeitada';
    return switch (normalizado) {
      'pago' || 'paga' => 'Pago',
      'aguardando_confirmacao' => 'Aguarda confirmação do pagamento',
      'rejeitado' || 'rejeitada' => 'Pagamento rejeitado',
      '' || 'pendente' => 'Aguarda pagamento',
      _ => estado.trim(),
    };
  }

  return switch (normalizado) {
    'aprovada' || 'aprovado' => 'Aprovada',
    'rejeitada' || 'rejeitado' => 'Rejeitada',
    '' || 'pendente' => 'Pendente de aprovação',
    _ => estado.trim(),
  };
}

/// Quantas faturas de [faturas] estão no grupo indicado.
int contarFaturasPorGrupo(List<FaturaCliente> faturas, GrupoFatura grupo) =>
    faturas.where((fatura) => fatura.grupo == grupo).length;

/// Copia [faturas] ordenada da mais recente para a mais antiga.
List<FaturaCliente> ordenarFaturas(List<FaturaCliente> faturas) {
  final ordenadas = List<FaturaCliente>.from(faturas);
  ordenadas.sort((a, b) {
    final dataA = a.dataReferencia;
    final dataB = b.dataReferencia;
    if (dataA == null && dataB == null) return 0;
    if (dataA == null) return 1;
    if (dataB == null) return -1;
    return dataB.compareTo(dataA);
  });
  return ordenadas;
}

/// Carrega todas as faturas de um cliente (sistema + anexadas).
///
/// A ordenação é feita na app porque as duas tabelas têm datas diferentes
/// (`data_emissao` e `created_at`). Qualquer erro de base de dados é relançado
/// para a página mostrar a mensagem ao utilizador.
Future<List<FaturaCliente>> carregarFaturasDoCliente(
  String clienteId, {
  SupabaseClient? cliente,
}) async {
  final supabase = cliente ?? Supabase.instance.client;

  List<Map<String, dynamic>> respostaSistema;
  try {
    final resposta = await supabase
        .from('faturas')
        .select(
          'id, numero_fatura, valor, consumo, estado, aprovacao_estado, '
          'data_emissao, data_vencimento, leituras(foto_contador_url), '
          'clientes(nome, email, codigo_cliente)',
        )
        .eq('cliente_id', clienteId)
        .order('data_emissao', ascending: false);
    respostaSistema = List<Map<String, dynamic>>.from(resposta);
  } on PostgrestException catch (e) {
    final mensagem = e.message.toLowerCase();
    final colunaEmFalta =
        e.code == '42703' ||
        (mensagem.contains('aprovacao_estado') &&
            (mensagem.contains('does not exist') ||
                mensagem.contains('schema cache')));
    if (!colunaEmFalta) rethrow;
    // Compatibilidade antes de a migração de aprovação ser aplicada.
    final resposta = await supabase
        .from('faturas')
        .select(
          'id, numero_fatura, valor, consumo, estado, data_emissao, '
          'data_vencimento, leituras(foto_contador_url), '
          'clientes(nome, email, codigo_cliente)',
        )
        .eq('cliente_id', clienteId)
        .order('data_emissao', ascending: false);
    respostaSistema = List<Map<String, dynamic>>.from(resposta);
  }

  final respostaAnexadas = await supabase
      .from('faturas_anexadas')
      .select(
        'id, numero_fatura, valor, estado, data_vencimento, foto_fatura_url, '
        'created_at, clientes(nome, email, codigo_cliente)',
      )
      .eq('cliente_id', clienteId)
      .order('created_at', ascending: false);

  final faturas = <FaturaCliente>[
    for (final linha in respostaSistema) FaturaCliente.doSistema(linha),
    for (final linha in List<Map<String, dynamic>>.from(respostaAnexadas))
      FaturaCliente.deAnexada(linha),
  ];

  return ordenarFaturas(faturas);
}

String _normalizarEstado(String estado) => estado.trim().toLowerCase();

String _normalizarAprovacao(dynamic valor) {
  final texto = _texto(valor).toLowerCase();
  if (texto == 'pendente') return 'pendente';
  if (texto == 'rejeitada' || texto == 'rejeitado') return 'rejeitada';
  return 'aprovada';
}

String _texto(dynamic valor) => (valor ?? '').toString().trim();

String? _textoNulo(dynamic valor) {
  final texto = _texto(valor);
  return texto.isEmpty ? null : texto;
}

Map<String, dynamic>? _dadosCliente(dynamic valor) {
  if (valor is Map) return Map<String, dynamic>.from(valor);
  if (valor is List && valor.isNotEmpty && valor.first is Map) {
    return Map<String, dynamic>.from(valor.first as Map);
  }
  return null;
}

String? _fotoContador(Map<String, dynamic> linha) {
  final leituras = linha['leituras'];
  if (leituras is Map) {
    final caminho = _textoNulo(leituras['foto_contador_url']);
    if (caminho != null) return caminho;
  } else if (leituras is List && leituras.isNotEmpty) {
    final primeira = leituras.first;
    if (primeira is Map) {
      final caminho = _textoNulo(primeira['foto_contador_url']);
      if (caminho != null) return caminho;
    }
  }
  return _textoNulo(linha['foto_contador_url']);
}

String _estado(dynamic valor) {
  final texto = _texto(valor);
  return texto.isEmpty ? 'pendente' : texto.toLowerCase();
}

double? _numero(dynamic valor) {
  if (valor is num) return valor.toDouble();
  final texto = _texto(valor).replaceAll(',', '.');
  if (texto.isEmpty) return null;
  return double.tryParse(texto);
}

DateTime? _data(dynamic valor) {
  final texto = _texto(valor);
  if (texto.isEmpty) return null;
  return DateTime.tryParse(texto);
}
