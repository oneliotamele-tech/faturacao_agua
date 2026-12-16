/// Indicadores do painel de relatórios do administrador.
///
/// É lógica pura (sem Flutter nem Supabase) para poder ser testada em
/// `test/relatorio_resumo_test.dart`, à semelhança de `pedidos_e_lixeira.dart`.
library;

/// Texto legível para o estado de uma fatura.
String rotuloEstadoFatura(dynamic estado) {
  final valor = (estado ?? '').toString().trim().toLowerCase();
  return switch (valor) {
    '' => 'Sem estado',
    'pago' => 'Paga',
    'pendente' => 'Pendente',
    'aguardando_confirmacao' => 'Aguarda confirmação',
    'rejeitado' || 'rejeitada' => 'Rejeitada',
    _ => valor[0].toUpperCase() + valor.substring(1),
  };
}

/// Texto legível para o estado de um comprovativo.
String rotuloEstadoComprovativo(dynamic estado) {
  final valor = (estado ?? '').toString().trim().toLowerCase();
  return switch (valor) {
    '' => 'Sem estado',
    'aprovado' || 'aprovada' => 'Aprovado',
    'pendente' => 'Pendente',
    'rejeitado' || 'rejeitada' => 'Rejeitado',
    _ => valor[0].toUpperCase() + valor.substring(1),
  };
}

/// Quantidade e valor das faturas de um determinado estado.
class LinhaEstadoFatura {
  const LinhaEstadoFatura({
    required this.estado,
    required this.quantidade,
    required this.valor,
  });

  final String estado;
  final int quantidade;
  final double valor;

  String get rotulo => rotuloEstadoFatura(estado);

  double percentagemDoValor(double total) => total <= 0 ? 0 : valor / total;

  double percentagemDaQuantidade(int total) =>
      total <= 0 ? 0 : quantidade / total;
}

/// Cliente com faturas vencidas e por pagar.
class DevedorRelatorio {
  const DevedorRelatorio({
    required this.clienteId,
    required this.nome,
    required this.codigo,
    required this.valorVencido,
    required this.faturasVencidas,
    required this.diasAtraso,
  });

  final String clienteId;
  final String nome;
  final String codigo;
  final double valorVencido;
  final int faturasVencidas;
  final int diasAtraso;

  String get identificacao => codigo.trim().isEmpty ? nome : '$nome ($codigo)';
}

/// Variação percentual entre dois períodos, em texto (ex.: `+12,5%`).
String formatarVariacao(double actual, double anterior) {
  if (anterior <= 0) return actual <= 0 ? '—' : 'novo';
  final variacao = (actual - anterior) / anterior * 100;
  if (variacao.abs() < 0.05) return '0%';
  final sinal = variacao > 0 ? '+' : '-';
  return '$sinal${variacao.abs().toStringAsFixed(1).replaceAll('.', ',')}%';
}

/// Fatura individual apresentada nos detalhes de um indicador.
///
/// `diasAtraso` é o número de dias desde o vencimento (0 quando a fatura está
/// paga ou ainda não venceu); só é usado para explicar o valor em atraso.
class FaturaRelatorio {
  const FaturaRelatorio({
    required this.id,
    required this.clienteId,
    required this.clienteNome,
    required this.codigo,
    required this.numero,
    required this.estado,
    required this.valor,
    required this.consumo,
    this.emissao,
    this.vencimento,
    this.diasAtraso = 0,
  });

  final String id;
  final String clienteId;
  final String clienteNome;
  final String codigo;
  final String numero;
  final String estado;
  final double valor;
  final double consumo;
  final DateTime? emissao;
  final DateTime? vencimento;
  final int diasAtraso;

  String get rotuloEstado => rotuloEstadoFatura(estado);

  bool get paga => estado == 'pago';

  bool get emAtraso => diasAtraso > 0;

  String get identificacaoCliente =>
      codigo.trim().isEmpty ? clienteNome : '$clienteNome ($codigo)';
}

/// Fatura anexada (documento enviado fora do sistema) dos detalhes.
class AnexoRelatorio {
  const AnexoRelatorio({
    required this.id,
    required this.clienteNome,
    required this.codigo,
    required this.numero,
    required this.valor,
    this.data,
  });

  final String id;
  final String clienteNome;
  final String codigo;
  final String numero;
  final double valor;
  final DateTime? data;

  String get identificacaoCliente =>
      codigo.trim().isEmpty ? clienteNome : '$clienteNome ($codigo)';
}

/// Comprovativo de pagamento dos detalhes de um indicador.
class ComprovativoRelatorio {
  const ComprovativoRelatorio({
    required this.id,
    required this.clienteNome,
    required this.codigo,
    required this.numeroFatura,
    required this.valor,
    required this.estado,
    this.dataUpload,
  });

  final String id;
  final String clienteNome;
  final String codigo;
  final String numeroFatura;
  final double valor;
  final String estado;
  final DateTime? dataUpload;

  String get rotuloEstado => rotuloEstadoComprovativo(estado);

  String get identificacaoCliente =>
      codigo.trim().isEmpty ? clienteNome : '$clienteNome ($codigo)';
}

/// Cliente com a situação no período (fatura, comprovativo e dívida).
class ClienteRelatorio {
  const ClienteRelatorio({
    required this.id,
    required this.nome,
    required this.codigo,
    required this.ativo,
    required this.temFatura,
    required this.temComprovativo,
    this.valorFaturado = 0,
    this.valorVencido = 0,
  });

  final String id;
  final String nome;
  final String codigo;
  final bool ativo;
  final bool temFatura;
  final bool temComprovativo;
  final double valorFaturado;
  final double valorVencido;

  String get identificacao => codigo.trim().isEmpty ? nome : '$nome ($codigo)';

  bool get emDivida => valorVencido > 0;
}

/// Todos os indicadores do resumo do período escolhido.
///
/// Definições usadas no painel (o ecrã mostra-as ao utilizador):
/// * `faturado` — valor total emitido no período ("Total faturado");
/// * `pago` — valor das faturas com estado `pago`, pela data de emissão;
/// * `vencido` — valor por pagar com data de vencimento no período e já
///   ultrapassada ("Valor em atraso");
/// * `emAberto` — valor emitido no período que ainda não está pago;
/// * `valorComprovativosAprovados` — valor das faturas cujos comprovativos
///   foram aprovados no período (aproximação ao dinheiro recebido).
///
/// As listas `faturasEmitidasLista`, `faturasVencidasLista`,
/// `faturasAnexadasLista`, `comprovativosLista` e `clientesLista` alimentam os
/// detalhes que o administrador abre ao tocar em cada indicador.
class ResumoRelatorio {
  const ResumoRelatorio({
    this.faturado = 0,
    this.faturasEmitidas = 0,
    this.pago = 0,
    this.faturasPagas = 0,
    this.vencido = 0,
    this.faturasVencidas = 0,
    this.emAberto = 0,
    this.faturasEmAberto = 0,
    this.anexado = 0,
    this.anexadas = 0,
    this.consumoTotal = 0,
    this.comprovativos = 0,
    this.comprovativosAprovados = 0,
    this.comprovativosPendentes = 0,
    this.comprovativosRejeitados = 0,
    this.valorComprovativosAprovados = 0,
    this.valorComprovativosPendentes = 0,
    this.clientesComComprovativo = 0,
    this.clientesComFatura = 0,
    this.clientesEmDivida = 0,
    this.clientesRegistados = 0,
    this.clientesAtivos = 0,
    this.estados = const [],
    this.devedores = const [],
    this.faturasEmitidasLista = const [],
    this.faturasVencidasLista = const [],
    this.faturasAnexadasLista = const [],
    this.comprovativosLista = const [],
    this.clientesLista = const [],
  });

  /// Valor total emitido no período (o faturado).
  final double faturado;
  final int faturasEmitidas;

  /// Valor das faturas já pagas (pela data de emissão).
  final double pago;
  final int faturasPagas;

  /// Valor por pagar com vencimento já ultrapassado.
  final double vencido;
  final int faturasVencidas;

  /// Valor emitido no período ainda não pago.
  final double emAberto;
  final int faturasEmAberto;

  /// Faturas anexadas (fora do sistema) no período.
  final double anexado;
  final int anexadas;

  /// Consumo total faturado no período, em m³.
  final double consumoTotal;

  final int comprovativos;
  final int comprovativosAprovados;
  final int comprovativosPendentes;
  final int comprovativosRejeitados;
  final double valorComprovativosAprovados;
  final double valorComprovativosPendentes;

  /// Clientes distintos que enviaram pelo menos um comprovativo no período.
  final int clientesComComprovativo;

  /// Clientes distintos com fatura emitida no período.
  final int clientesComFatura;

  /// Clientes distintos com pelo menos uma fatura vencida por pagar.
  final int clientesEmDivida;

  final int clientesRegistados;
  final int clientesAtivos;

  /// Quantidade e valor por estado de fatura, ordenado do maior valor.
  final List<LinhaEstadoFatura> estados;

  /// Clientes com dívida vencida, do maior valor para o menor.
  final List<DevedorRelatorio> devedores;

  /// Faturas emitidas no período, das mais recentes para as mais antigas.
  ///
  /// Usada nos detalhes de "Total faturado", "Total pago", "Saldo em aberto",
  /// "Taxa de cobrança", "Valor médio por fatura" e "Consumo faturado".
  final List<FaturaRelatorio> faturasEmitidasLista;

  /// Faturas por pagar com vencimento no período já ultrapassado, das mais
  /// atrasadas para as mais recentes.
  final List<FaturaRelatorio> faturasVencidasLista;

  /// Faturas anexadas no período, das mais recentes para as mais antigas.
  final List<AnexoRelatorio> faturasAnexadasLista;

  /// Comprovativos recebidos no período, dos mais recentes para os mais
  /// antigos.
  final List<ComprovativoRelatorio> comprovativosLista;

  /// Clientes registados com a respetiva situação no período, por nome.
  final List<ClienteRelatorio> clientesLista;

  /// Percentagem do valor faturado que já está paga (0 a 1).
  double get taxaCobranca =>
      faturado <= 0 ? 0 : (pago / faturado).clamp(0.0, 1.0);

  /// Valor médio por fatura emitida.
  double get ticketMedio =>
      faturasEmitidas == 0 ? 0 : faturado / faturasEmitidas;

  /// Consumo médio por fatura emitida, em m³.
  double get consumoMedio =>
      faturasEmitidas == 0 ? 0 : consumoTotal / faturasEmitidas;

  /// Comprovativos enviados e ainda sem decisão do administrador.
  int get comprovativosPorValidar => comprovativosPendentes;

  /// Clientes registados que não tiveram fatura no período.
  int get clientesSemFatura => clientesRegistados > clientesComFatura
      ? clientesRegistados - clientesComFatura
      : 0;

  /// Clientes registados sem qualquer dívida vencida.
  int get clientesSemDivida => clientesEmDivida >= clientesRegistados
      ? 0
      : clientesRegistados - clientesEmDivida;

  bool get vazio => faturasEmitidas == 0 && anexadas == 0 && comprovativos == 0;
}

/// Converte um valor (numérico ou texto vindo do PostgREST) em [double].
double _valorGenerico(dynamic valor) {
  if (valor is num) return valor.toDouble();
  final texto = valor?.toString().replaceAll(',', '.') ?? '';
  return double.tryParse(texto) ?? 0;
}

double _valorDe(Map<String, dynamic> linha, String chave) =>
    _valorGenerico(linha[chave]);

DateTime? _dataDe(dynamic valor) {
  if (valor == null) return null;
  if (valor is DateTime) return valor.toLocal();
  return DateTime.tryParse(valor.toString())?.toLocal();
}

String _textoDe(dynamic valor) => (valor ?? '').toString().trim();

String _nomeDoCliente(dynamic cliente) {
  if (cliente is! Map) return 'Cliente';
  final nome = _textoDe(cliente['nome']);
  if (nome.isNotEmpty) return nome;
  final email = _textoDe(cliente['email']);
  return email.isEmpty ? 'Cliente' : email;
}

String _codigoDoCliente(dynamic cliente) =>
    cliente is Map ? _textoDe(cliente['codigo_cliente']) : '';

/// Verdadeiro quando a data (só a parte do dia) está dentro do período.
bool _noPeriodo(DateTime? data, DateTime inicio, DateTime fim) {
  if (data == null) return false;
  final dia = DateTime(data.year, data.month, data.day);
  final primeiro = DateTime(inicio.year, inicio.month, inicio.day);
  final limite = DateTime(fim.year, fim.month, fim.day + 1);
  return !dia.isBefore(primeiro) && dia.isBefore(limite);
}

bool _clienteAtivo(Map<String, dynamic> cliente) {
  final ativo = cliente['ativo'];
  if (ativo == null) return true;
  return ativo == true || ativo.toString().toLowerCase() == 'true';
}

/// Dívida acumulada de um cliente (uso interno do cálculo).
class _DividaCliente {
  _DividaCliente({required this.nome, required this.codigo});

  final String nome;
  final String codigo;
  double valor = 0;
  int faturas = 0;
  DateTime? vencimentoMaisAntigo;
}

/// Calcula todos os indicadores do relatório para o período indicado.
///
/// [hoje] permite fixar a data de referência nos testes; por omissão usa a
/// data atual. [limiteDevedores] limita a lista de clientes em dívida
/// (use 0 ou um valor negativo para devolver todos). [limiteDetalhes] limita
/// as listas de detalhe dos indicadores (0 ou negativo devolve tudo).
ResumoRelatorio calcularResumoRelatorio({
  required List<Map<String, dynamic>> faturas,
  List<Map<String, dynamic>> faturasAnexadas = const [],
  List<Map<String, dynamic>> comprovativos = const [],
  List<Map<String, dynamic>> clientes = const [],
  required DateTime inicio,
  required DateTime fim,
  DateTime? hoje,
  int limiteDevedores = 5,
  int limiteDetalhes = 500,
}) {
  final referencia = hoje ?? DateTime.now();
  final hojeDia = DateTime(referencia.year, referencia.month, referencia.day);

  var faturado = 0.0;
  var pago = 0.0;
  var vencido = 0.0;
  var emAberto = 0.0;
  var consumoTotal = 0.0;
  var faturasEmitidas = 0;
  var faturasPagas = 0;
  var faturasVencidas = 0;
  var faturasEmAberto = 0;

  final clientesComFatura = <String>{};
  final clientesEmDivida = <String>{};
  final quantidadesPorEstado = <String, int>{};
  final valoresPorEstado = <String, double>{};
  final valoresPorCliente = <String, double>{};
  final dividas = <String, _DividaCliente>{};
  final emitidasDetalhe = <FaturaRelatorio>[];
  final vencidasDetalhe = <FaturaRelatorio>[];

  for (final fatura in faturas) {
    final estado = _textoDe(fatura['estado']).toLowerCase();
    final clienteId = _textoDe(fatura['cliente_id']);
    final valor = _valorDe(fatura, 'valor');
    final emissao = _dataDe(fatura['data_emissao']);
    final vencimento = _dataDe(fatura['data_vencimento']);
    final vencimentoDia = vencimento == null
        ? null
        : DateTime(vencimento.year, vencimento.month, vencimento.day);

    var diasAtraso = 0;
    if (estado != 'pago' &&
        vencimentoDia != null &&
        vencimentoDia.isBefore(hojeDia)) {
      diasAtraso = hojeDia.difference(vencimentoDia).inDays;
    }

    final detalhe = FaturaRelatorio(
      id: _textoDe(fatura['id']),
      clienteId: clienteId,
      clienteNome: _nomeDoCliente(fatura['clientes']),
      codigo: _codigoDoCliente(fatura['clientes']),
      numero: _textoDe(fatura['numero_fatura']),
      estado: estado,
      valor: valor,
      consumo: _valorDe(fatura, 'consumo'),
      emissao: emissao,
      vencimento: vencimento,
      diasAtraso: diasAtraso,
    );

    // 1. Indicadores de emissão (data de emissão dentro do período).
    if (_noPeriodo(emissao, inicio, fim)) {
      faturasEmitidas++;
      faturado += valor;
      consumoTotal += detalhe.consumo;
      quantidadesPorEstado[estado] = (quantidadesPorEstado[estado] ?? 0) + 1;
      valoresPorEstado[estado] = (valoresPorEstado[estado] ?? 0) + valor;
      emitidasDetalhe.add(detalhe);
      if (clienteId.isNotEmpty) {
        clientesComFatura.add(clienteId);
        valoresPorCliente[clienteId] =
            (valoresPorCliente[clienteId] ?? 0) + valor;
      }

      if (estado == 'pago') {
        faturasPagas++;
        pago += valor;
      } else {
        faturasEmAberto++;
        emAberto += valor;
      }
    }

    // 2. Dívida vencida (vencimento dentro do período e já ultrapassado).
    if (estado == 'pago' || vencimento == null || vencimentoDia == null) {
      continue;
    }
    if (!_noPeriodo(vencimento, inicio, fim)) continue;
    if (!vencimentoDia.isBefore(hojeDia)) continue;

    faturasVencidas++;
    vencido += valor;
    vencidasDetalhe.add(detalhe);
    if (clienteId.isNotEmpty) clientesEmDivida.add(clienteId);
    final chave = clienteId.isEmpty
        ? _nomeDoCliente(fatura['clientes'])
        : clienteId;
    final divida = dividas[chave] ??= _DividaCliente(
      nome: _nomeDoCliente(fatura['clientes']),
      codigo: _codigoDoCliente(fatura['clientes']),
    );
    divida.valor += valor;
    divida.faturas++;
    final anterior = divida.vencimentoMaisAntigo;
    if (anterior == null || vencimentoDia.isBefore(anterior)) {
      divida.vencimentoMaisAntigo = vencimentoDia;
    }
  }

  // 3. Faturas anexadas (documentos enviados, fora do sistema).
  var anexado = 0.0;
  var anexadas = 0;
  final anexosDetalhe = <AnexoRelatorio>[];
  for (final fatura in faturasAnexadas) {
    final data = _dataDe(fatura['created_at']);
    if (!_noPeriodo(data, inicio, fim)) continue;
    final valor = _valorDe(fatura, 'valor');
    anexadas++;
    anexado += valor;
    anexosDetalhe.add(
      AnexoRelatorio(
        id: _textoDe(fatura['id']),
        clienteNome: _nomeDoCliente(fatura['clientes']),
        codigo: _codigoDoCliente(fatura['clientes']),
        numero: _textoDe(fatura['numero_fatura']),
        valor: valor,
        data: data,
      ),
    );
  }

  // 4. Comprovativos de pagamento.
  var totalComprovativos = 0;
  var comprovativosAprovados = 0;
  var comprovativosPendentes = 0;
  var comprovativosRejeitados = 0;
  var valorAprovados = 0.0;
  var valorPendentes = 0.0;
  final clientesComComprovativo = <String>{};
  final comprovativosDetalhe = <ComprovativoRelatorio>[];
  for (final comp in comprovativos) {
    final dataUpload = _dataDe(comp['data_upload']);
    if (!_noPeriodo(dataUpload, inicio, fim)) continue;
    totalComprovativos++;
    final estado = _textoDe(comp['estado']).toLowerCase();
    final fatura = comp['faturas'];
    final valor = fatura is Map ? _valorGenerico(fatura['valor']) : 0.0;
    final clienteId = fatura is Map ? _textoDe(fatura['cliente_id']) : '';
    if (clienteId.isNotEmpty) clientesComComprovativo.add(clienteId);
    comprovativosDetalhe.add(
      ComprovativoRelatorio(
        id: _textoDe(comp['id']),
        clienteNome: fatura is Map
            ? _nomeDoCliente(fatura['clientes'])
            : 'Cliente',
        codigo: fatura is Map ? _codigoDoCliente(fatura['clientes']) : '',
        numeroFatura: fatura is Map ? _textoDe(fatura['numero_fatura']) : '',
        valor: valor,
        estado: estado,
        dataUpload: dataUpload,
      ),
    );
    if (estado == 'aprovado' || estado == 'aprovada') {
      comprovativosAprovados++;
      valorAprovados += valor;
    } else if (estado == 'rejeitado' || estado == 'rejeitada') {
      comprovativosRejeitados++;
    } else {
      comprovativosPendentes++;
      valorPendentes += valor;
    }
  }

  // 5. Clientes registados.
  var clientesAtivos = 0;
  for (final cliente in clientes) {
    if (_clienteAtivo(cliente)) clientesAtivos++;
  }

  // 6. Situação das faturas, ordenada pelo valor.
  final estados =
      quantidadesPorEstado.keys
          .map(
            (estado) => LinhaEstadoFatura(
              estado: estado,
              quantidade: quantidadesPorEstado[estado] ?? 0,
              valor: valoresPorEstado[estado] ?? 0,
            ),
          )
          .toList()
        ..sort((a, b) => b.valor.compareTo(a.valor));

  // 7. Clientes em dívida, do maior valor para o menor.
  final devedores =
      dividas.entries
          .map(
            (entrada) => DevedorRelatorio(
              clienteId: entrada.key,
              nome: entrada.value.nome,
              codigo: entrada.value.codigo,
              valorVencido: entrada.value.valor,
              faturasVencidas: entrada.value.faturas,
              diasAtraso: entrada.value.vencimentoMaisAntigo == null
                  ? 0
                  : hojeDia
                        .difference(entrada.value.vencimentoMaisAntigo!)
                        .inDays,
            ),
          )
          .toList()
        ..sort((a, b) => b.valorVencido.compareTo(a.valorVencido));

  // 8. Listas de detalhe dos indicadores (abertas ao tocar em cada cartão).
  final clientesDetalhe =
      clientes.map((cliente) {
          final id = _textoDe(cliente['id']);
          return ClienteRelatorio(
            id: id,
            nome: _nomeDoCliente(cliente),
            codigo: _codigoDoCliente(cliente),
            ativo: _clienteAtivo(cliente),
            temFatura: clientesComFatura.contains(id),
            temComprovativo: clientesComComprovativo.contains(id),
            valorFaturado: valoresPorCliente[id] ?? 0,
            valorVencido: dividas[id]?.valor ?? 0,
          );
        }).toList()
        ..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));

  emitidasDetalhe.sort((a, b) => _compararDatas(b.emissao, a.emissao));
  vencidasDetalhe.sort((a, b) {
    final porAtraso = b.diasAtraso.compareTo(a.diasAtraso);
    return porAtraso != 0 ? porAtraso : b.valor.compareTo(a.valor);
  });
  anexosDetalhe.sort((a, b) => _compararDatas(b.data, a.data));
  comprovativosDetalhe.sort(
    (a, b) => _compararDatas(b.dataUpload, a.dataUpload),
  );

  return ResumoRelatorio(
    faturado: faturado,
    faturasEmitidas: faturasEmitidas,
    pago: pago,
    faturasPagas: faturasPagas,
    vencido: vencido,
    faturasVencidas: faturasVencidas,
    emAberto: emAberto,
    faturasEmAberto: faturasEmAberto,
    anexado: anexado,
    anexadas: anexadas,
    consumoTotal: consumoTotal,
    comprovativos: totalComprovativos,
    comprovativosAprovados: comprovativosAprovados,
    comprovativosPendentes: comprovativosPendentes,
    comprovativosRejeitados: comprovativosRejeitados,
    valorComprovativosAprovados: valorAprovados,
    valorComprovativosPendentes: valorPendentes,
    clientesComComprovativo: clientesComComprovativo.length,
    clientesComFatura: clientesComFatura.length,
    clientesEmDivida: clientesEmDivida.length,
    clientesRegistados: clientes.length,
    clientesAtivos: clientesAtivos,
    estados: estados,
    devedores: limiteDevedores > 0 && devedores.length > limiteDevedores
        ? devedores.take(limiteDevedores).toList()
        : devedores,
    faturasEmitidasLista: _limitarDetalhes(emitidasDetalhe, limiteDetalhes),
    faturasVencidasLista: _limitarDetalhes(vencidasDetalhe, limiteDetalhes),
    faturasAnexadasLista: _limitarDetalhes(anexosDetalhe, limiteDetalhes),
    comprovativosLista: _limitarDetalhes(comprovativosDetalhe, limiteDetalhes),
    clientesLista: _limitarDetalhes(clientesDetalhe, limiteDetalhes),
  );
}

/// Compara duas datas opcionais, deixando as nulas no fim.
int _compararDatas(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

/// Aplica o limite das listas de detalhe (0 ou negativo devolve tudo).
List<T> _limitarDetalhes<T>(List<T> lista, int limite) =>
    limite > 0 && lista.length > limite ? lista.take(limite).toList() : lista;
