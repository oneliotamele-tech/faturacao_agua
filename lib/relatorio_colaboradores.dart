/// Relatório de atividade da equipa (colaboradores e administradores).
///
/// Lógica pura (sem Flutter nem Supabase) para poder ser testada em
/// `test/relatorio_colaboradores_test.dart`, à semelhança de
/// `relatorio_resumo.dart`.
///
/// A base de dados registava apenas o autor de algumas ações. A migração
/// `202612031000_atividade_colaboradores.sql` acrescenta
/// `leituras.registado_por` e `faturas_anexadas.registado_por` (preenchidos
/// automaticamente com `auth.uid()`), além dos autores já existentes:
/// `comprovativos.validado_por`, `solicitacoes_eliminacao.decidido_por` e
/// `pedidos_alteracao.solicitado_por/decidido_por`.
///
/// Como a leitura e a fatura são criadas no mesmo registo, o número de
/// faturas é atribuído através de `faturas.leitura_id` e conta como a mesma
/// ação da leitura.
library;

/// Tipos de ação que identificam o autor na base de dados.
enum TipoAcaoEquipa {
  leitura('Leitura registada'),
  fatura('Fatura emitida'),
  anexo('Fatura anexada'),
  aprovacao('Comprovativo aprovado'),
  rejeicao('Comprovativo rejeitado'),
  pedidoSubmetido('Pedido submetido'),
  pedidoDecidido('Pedido decidido');

  const TipoAcaoEquipa(this.rotulo);

  final String rotulo;
}

/// Ação individual de um membro da equipa, com cliente, valor e detalhe.
class AcaoEquipa {
  const AcaoEquipa({
    required this.tipo,
    required this.data,
    this.clienteId = '',
    this.clienteNome = '',
    this.clienteCodigo = '',
    this.valor = 0,
    this.detalhe = '',
  });

  final TipoAcaoEquipa tipo;
  final DateTime data;
  final String clienteId;
  final String clienteNome;
  final String clienteCodigo;
  final double valor;
  final String detalhe;

  /// Nome do cliente com o código entre parênteses, quando existe.
  String get cliente {
    final nome = clienteNome.trim().isEmpty ? 'Cliente' : clienteNome.trim();
    final codigo = clienteCodigo.trim();
    return codigo.isEmpty ? nome : '$nome ($codigo)';
  }
}

/// Cliente atendido por um membro da equipa, com o número de ações.
class ClienteAtendido {
  const ClienteAtendido({
    required this.id,
    required this.nome,
    required this.codigo,
    required this.acoes,
    this.ultimaAcao,
  });

  final String id;
  final String nome;
  final String codigo;
  final int acoes;
  final DateTime? ultimaAcao;

  String get identificacao {
    final nome = this.nome.trim().isEmpty ? 'Cliente' : this.nome.trim();
    final codigo = this.codigo.trim();
    return codigo.isEmpty ? nome : '$nome ($codigo)';
  }
}

/// Dia com atividade da equipa, com o total de ações e quem trabalhou.
class DiaAtividadeEquipa {
  const DiaAtividadeEquipa({
    required this.dia,
    required this.acoes,
    this.colaboradores = const [],
  });

  final DateTime dia;

  /// Total de ações da equipa neste dia.
  final int acoes;

  /// Nomes dos membros com pelo menos uma ação neste dia.
  final List<String> colaboradores;

  String get colaboradoresTexto => colaboradores.join(', ');
}

/// Cliente atendido pela equipa, agregado de todos os colaboradores.
class ClienteEquipa {
  const ClienteEquipa({
    required this.id,
    required this.nome,
    required this.codigo,
    required this.acoes,
    this.colaboradores = const [],
    this.ultimaAcao,
  });

  final String id;
  final String nome;
  final String codigo;
  final int acoes;

  /// Nomes dos membros que atenderam este cliente.
  final List<String> colaboradores;

  final DateTime? ultimaAcao;

  String get identificacao {
    final nomeLimpo = nome.trim().isEmpty ? 'Cliente' : nome.trim();
    final codigoLimpo = codigo.trim();
    return codigoLimpo.isEmpty ? nomeLimpo : '$nomeLimpo ($codigoLimpo)';
  }

  String get colaboradoresTexto => colaboradores.join(', ');
}

/// Fatura emitida no período, com o autor (membro da equipa) identificado.
class FaturaEquipa {
  const FaturaEquipa({
    required this.colaboradorId,
    required this.colaboradorNome,
    required this.data,
    required this.numero,
    required this.valor,
    this.cliente = '',
    this.consumo = 0,
  });

  final String colaboradorId;
  final String colaboradorNome;

  /// Data de emissão da fatura.
  final DateTime data;

  final String numero;
  final double valor;

  /// Cliente com o código entre parênteses, quando existe.
  final String cliente;

  final double consumo;
}

/// Comprovativo validado (aprovado ou rejeitado) por um membro da equipa.
class ValidacaoEquipa {
  const ValidacaoEquipa({
    required this.colaboradorId,
    required this.colaboradorNome,
    required this.data,
    required this.aprovado,
    required this.valor,
    this.numeroFatura = '',
    this.cliente = '',
  });

  final String colaboradorId;
  final String colaboradorNome;

  /// Data da validação (`data_validacao`).
  final DateTime data;

  final bool aprovado;

  /// Valor da fatura associada ao comprovativo.
  final double valor;

  final String numeroFatura;

  /// Cliente com o código entre parênteses, quando existe.
  final String cliente;

  String get rotuloEstado => aprovado ? 'Aprovado' : 'Rejeitado';
}

/// Indicadores de atividade de um membro da equipa num período.
///
/// `totalAcoes` não soma as faturas às leituras, porque a leitura gera a
/// fatura no mesmo registo; `faturas` serve para mostrar o valor faturado.
class ResumoColaborador {
  const ResumoColaborador({
    required this.id,
    required this.nome,
    required this.perfil,
    this.leituras = 0,
    this.faturas = 0,
    this.anexos = 0,
    this.aprovacoes = 0,
    this.rejeicoes = 0,
    this.pedidosSubmetidos = 0,
    this.pedidosDecididos = 0,
    this.valorFaturado = 0,
    this.consumoRegistado = 0,
    this.valorAnexos = 0,
    this.valorValidado = 0,
    this.dias = const [],
    this.clientes = const [],
    this.ultimasAcoes = const [],
    this.primeiraAtividade,
    this.ultimaAtividade,
  });

  final String id;
  final String nome;

  /// `colaborador` ou `admin`.
  final String perfil;

  /// Leituras registadas no período (equivale às faturas geradas).
  final int leituras;
  final int faturas;
  final int anexos;
  final int aprovacoes;
  final int rejeicoes;
  final int pedidosSubmetidos;
  final int pedidosDecididos;

  final double valorFaturado;
  final double consumoRegistado;
  final double valorAnexos;
  final double valorValidado;

  /// Dias com pelo menos uma ação, ordenados do mais antigo.
  final List<DateTime> dias;

  /// Clientes atendidos, do maior número de ações para o menor.
  final List<ClienteAtendido> clientes;

  /// Ações mais recentes do período (ordem decrescente de data).
  final List<AcaoEquipa> ultimasAcoes;

  final DateTime? primeiraAtividade;
  final DateTime? ultimaAtividade;

  int get validacoes => aprovacoes + rejeicoes;

  int get pedidos => pedidosSubmetidos + pedidosDecididos;

  /// Leituras + anexos + validações + pedidos (faturas não contam em dobro).
  int get totalAcoes => leituras + anexos + validacoes + pedidos;

  int get diasAtividade => dias.length;

  int get clientesAtendidos => clientes.length;

  bool get semAtividade => totalAcoes == 0;

  /// Média de ações por dia com atividade.
  double get mediaAcoesPorDia => dias.isEmpty ? 0 : totalAcoes / dias.length;

  /// Resumo curto das ações, ex.: `12 leitura(s) · 3 validação(ões)`.
  String get resumoAcoes {
    final partes = <String>[];
    if (leituras > 0) partes.add('$leituras leitura(s)');
    if (anexos > 0) partes.add('$anexos anexo(s)');
    if (validacoes > 0) partes.add('$validacoes validação(ões)');
    if (pedidos > 0) partes.add('$pedidos pedido(s)');
    return partes.isEmpty ? 'Sem atividade' : partes.join(' · ');
  }
}

/// Total do período para toda a equipa.
class RelatorioColaboradores {
  const RelatorioColaboradores({
    this.colaboradores = const [],
    this.totalAcoes = 0,
    this.diasComAtividade = 0,
    this.totalLeituras = 0,
    this.totalFaturas = 0,
    this.totalAnexos = 0,
    this.totalValidacoes = 0,
    this.totalPedidos = 0,
    this.valorFaturado = 0,
    this.consumoRegistado = 0,
    this.valorAnexos = 0,
    this.valorValidado = 0,
    this.clientesAtendidos = 0,
    this.colaboradoresComAtividade = 0,
    this.diasDetalhe = const [],
    this.clientesDetalhe = const [],
    this.faturasDetalhe = const [],
    this.validacoesDetalhe = const [],
  });

  /// Todos os membros da equipa (com e sem atividade no período).
  final List<ResumoColaborador> colaboradores;

  final int totalAcoes;
  final int diasComAtividade;
  final int totalLeituras;
  final int totalFaturas;
  final int totalAnexos;
  final int totalValidacoes;
  final int totalPedidos;
  final double valorFaturado;
  final double consumoRegistado;
  final double valorAnexos;
  final double valorValidado;
  final int clientesAtendidos;
  final int colaboradoresComAtividade;

  /// Dias com atividade, do mais recente para o mais antigo.
  final List<DiaAtividadeEquipa> diasDetalhe;

  /// Clientes atendidos pela equipa, do maior número de ações para o menor.
  final List<ClienteEquipa> clientesDetalhe;

  /// Faturas emitidas no período, da mais recente para a mais antiga.
  final List<FaturaEquipa> faturasDetalhe;

  /// Comprovativos validados no período, do mais recente para o mais antigo.
  final List<ValidacaoEquipa> validacoesDetalhe;

  bool get temDados => totalAcoes > 0;

  double get mediaAcoesPorDia =>
      diasComAtividade == 0 ? 0 : totalAcoes / diasComAtividade;

  double get mediaAcoesPorColaborador => colaboradoresComAtividade == 0
      ? 0
      : totalAcoes / colaboradoresComAtividade;

  /// Membro da equipa com mais ações (ou `null` sem atividade).
  ResumoColaborador? get maisAtivo {
    for (final colaborador in colaboradores) {
      if (!colaborador.semAtividade) return colaborador;
    }
    return null;
  }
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

String _nomeDoPerfil(Map<String, dynamic> perfil) {
  final nome = _textoDe(perfil['nome']);
  if (nome.isNotEmpty) return nome;
  final email = _textoDe(perfil['email']);
  return email.isEmpty ? 'Membro da equipa' : email;
}

String _nomeDoCliente(dynamic cliente) {
  if (cliente is! Map) return 'Cliente';
  final nome = _textoDe(cliente['nome']);
  if (nome.isNotEmpty) return nome;
  final email = _textoDe(cliente['email']);
  return email.isEmpty ? 'Cliente' : email;
}

/// Verdadeiro quando a data (só a parte do dia) está dentro do período.
bool _noPeriodo(DateTime? data, DateTime inicio, DateTime fim) {
  if (data == null) return false;
  final dia = DateTime(data.year, data.month, data.day);
  final primeiro = DateTime(inicio.year, inicio.month, inicio.day);
  final limite = DateTime(fim.year, fim.month, fim.day + 1);
  return !dia.isBefore(primeiro) && dia.isBefore(limite);
}

int _chaveDoDia(DateTime data) =>
    data.year * 10000 + data.month * 100 + data.day;

/// Formata um número com vírgula decimal e sem zeros desnecessários.
String formatarNumeroAtividade(double valor) {
  final arredondado = double.parse(valor.toStringAsFixed(2));
  if (arredondado == arredondado.roundToDouble()) {
    return arredondado.toStringAsFixed(0);
  }
  final texto = arredondado.toStringAsFixed(2).replaceAll('.', ',');
  return texto.endsWith('0') ? texto.substring(0, texto.length - 1) : texto;
}

/// Nome e código de um cliente (uso interno do cálculo).
class _Identificacao {
  const _Identificacao(this.nome, this.codigo);

  final String nome;
  final String codigo;

  String get identificacao => codigo.isEmpty ? nome : '$nome ($codigo)';
}

/// Cliente acumulado por um membro da equipa (uso interno do cálculo).
class _ClienteAcumulado {
  _ClienteAcumulado({
    required this.id,
    required this.nome,
    required this.codigo,
  });

  final String id;
  final String nome;
  final String codigo;
  int acoes = 0;
  DateTime? ultimaAcao;
}

/// Cliente acumulado para toda a equipa (uso interno do cálculo).
class _ClienteEquipaAcumulado {
  _ClienteEquipaAcumulado({
    required this.id,
    required this.nome,
    required this.codigo,
  });

  final String id;
  final String nome;
  final String codigo;
  int acoes = 0;
  DateTime? ultimaAcao;
  final Set<String> colaboradores = {};
}

/// Ações da equipa num dia (uso interno do cálculo).
class _DiaEquipaAcumulado {
  _DiaEquipaAcumulado(this.dia);

  final DateTime dia;
  int acoes = 0;
  final Set<String> colaboradores = {};
}

/// Acumulador de atividade de um membro da equipa (uso interno).
class _Acumulador {
  _Acumulador({required this.id, required this.nome, required this.perfil});

  final String id;
  final String nome;
  final String perfil;

  int leituras = 0;
  int faturas = 0;
  int anexos = 0;
  int aprovacoes = 0;
  int rejeicoes = 0;
  int pedidosSubmetidos = 0;
  int pedidosDecididos = 0;

  double valorFaturado = 0;
  double consumoRegistado = 0;
  double valorAnexos = 0;
  double valorValidado = 0;

  final Map<int, DateTime> dias = {};

  /// Ações por dia (chave de `_chaveDoDia`), sem o corte de `acoes`.
  final Map<int, int> acoesPorDia = {};

  final Map<String, _ClienteAcumulado> clientes = {};
  final List<AcaoEquipa> acoes = [];

  DateTime? primeiraAtividade;
  DateTime? ultimaAtividade;

  void registar(AcaoEquipa acao, {required int limiteAcoes}) {
    final dia = DateTime(acao.data.year, acao.data.month, acao.data.day);
    final chaveDia = _chaveDoDia(dia);
    dias[chaveDia] = dia;
    acoesPorDia[chaveDia] = (acoesPorDia[chaveDia] ?? 0) + 1;

    final primeira = primeiraAtividade;
    if (primeira == null || acao.data.isBefore(primeira)) {
      primeiraAtividade = acao.data;
    }
    final ultima = ultimaAtividade;
    if (ultima == null || acao.data.isAfter(ultima)) {
      ultimaAtividade = acao.data;
    }

    if (acao.clienteId.isNotEmpty || acao.clienteNome.isNotEmpty) {
      final chave = acao.clienteId.isNotEmpty
          ? acao.clienteId
          : acao.clienteNome;
      final cliente = clientes[chave] ??= _ClienteAcumulado(
        id: acao.clienteId,
        nome: acao.clienteNome,
        codigo: acao.clienteCodigo,
      );
      cliente.acoes++;
      final ultimaDoCliente = cliente.ultimaAcao;
      if (ultimaDoCliente == null || acao.data.isAfter(ultimaDoCliente)) {
        cliente.ultimaAcao = acao.data;
      }
    }

    acoes.add(acao);
    if (acoes.length > limiteAcoes * 2) {
      acoes.sort((a, b) => b.data.compareTo(a.data));
      acoes.removeRange(limiteAcoes, acoes.length);
    }
  }

  ResumoColaborador construir({
    required int limiteAcoes,
    required int limiteClientes,
  }) {
    final diasOrdenados = dias.values.toList()..sort((a, b) => a.compareTo(b));

    final clientesOrdenados =
        clientes.values
            .map(
              (cliente) => ClienteAtendido(
                id: cliente.id,
                nome: cliente.nome,
                codigo: cliente.codigo,
                acoes: cliente.acoes,
                ultimaAcao: cliente.ultimaAcao,
              ),
            )
            .toList()
          ..sort((a, b) {
            final porAcoes = b.acoes.compareTo(a.acoes);
            if (porAcoes != 0) return porAcoes;
            return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
          });

    final acoesOrdenadas = acoes.toList()
      ..sort((a, b) => b.data.compareTo(a.data));

    return ResumoColaborador(
      id: id,
      nome: nome,
      perfil: perfil,
      leituras: leituras,
      faturas: faturas,
      anexos: anexos,
      aprovacoes: aprovacoes,
      rejeicoes: rejeicoes,
      pedidosSubmetidos: pedidosSubmetidos,
      pedidosDecididos: pedidosDecididos,
      valorFaturado: valorFaturado,
      consumoRegistado: consumoRegistado,
      valorAnexos: valorAnexos,
      valorValidado: valorValidado,
      dias: diasOrdenados,
      clientes: limiteClientes > 0 && clientesOrdenados.length > limiteClientes
          ? clientesOrdenados.take(limiteClientes).toList()
          : clientesOrdenados,
      ultimasAcoes: limiteAcoes > 0 && acoesOrdenadas.length > limiteAcoes
          ? acoesOrdenadas.take(limiteAcoes).toList()
          : acoesOrdenadas,
      primeiraAtividade: primeiraAtividade,
      ultimaAtividade: ultimaAtividade,
    );
  }
}

/// Calcula o relatório de atividade da equipa para o período indicado.
///
/// Os autores vêm de:
/// * `leituras.registado_por` (e, pela leitura, `faturas.leitura_id`);
/// * `faturas_anexadas.registado_por`;
/// * `comprovativos.validado_por` + `data_validacao`;
/// * `solicitacoes_eliminacao` e `pedidos_alteracao`
///   (`solicitado_por`/`decidido_por`).
///
/// Registos antigos sem autor conhecido não entram nas contagens — o ecrã
/// avisa o administrador.
RelatorioColaboradores calcularRelatorioColaboradores({
  required List<Map<String, dynamic>> equipa,
  List<Map<String, dynamic>> leituras = const [],
  List<Map<String, dynamic>> faturas = const [],
  List<Map<String, dynamic>> faturasAnexadas = const [],
  List<Map<String, dynamic>> comprovativos = const [],
  List<Map<String, dynamic>> eliminacoes = const [],
  List<Map<String, dynamic>> alteracoes = const [],
  List<Map<String, dynamic>> clientes = const [],
  required DateTime inicio,
  required DateTime fim,
  bool incluirSemAtividade = true,
  int limiteAcoesPorColaborador = 40,
  int limiteClientesPorColaborador = 50,
  int limiteDetalhes = 500,
}) {
  final faturasEquipa = <FaturaEquipa>[];
  final validacoesEquipa = <ValidacaoEquipa>[];
  final acumuladores = <String, _Acumulador>{};
  for (final perfil in equipa) {
    final id = _textoDe(perfil['id']);
    if (id.isEmpty) continue;
    acumuladores[id] = _Acumulador(
      id: id,
      nome: _nomeDoPerfil(perfil),
      perfil: _textoDe(perfil['role']).toLowerCase(),
    );
  }

  final nomesClientes = <String, Map<String, String>>{};
  for (final cliente in clientes) {
    final id = _textoDe(cliente['id']);
    if (id.isEmpty) continue;
    nomesClientes[id] = {
      'nome': _nomeDoCliente(cliente),
      'codigo': _textoDe(cliente['codigo_cliente']),
    };
  }

  _Identificacao identificarCliente(dynamic embed, String clienteId) {
    var nome = '';
    var codigo = '';
    if (embed is Map) {
      nome = _textoDe(embed['nome']);
      codigo = _textoDe(embed['codigo_cliente']);
    }
    final registo = nomesClientes[clienteId];
    if (registo != null) {
      if (nome.isEmpty) nome = registo['nome'] ?? '';
      if (codigo.isEmpty) codigo = registo['codigo'] ?? '';
    }
    return _Identificacao(nome.isEmpty ? 'Cliente' : nome, codigo);
  }

  // 1. Leituras registadas (e fatura gerada a partir da leitura).
  final faturaPorLeitura = <String, Map<String, dynamic>>{};
  for (final fatura in faturas) {
    final leituraId = _textoDe(fatura['leitura_id']);
    if (leituraId.isEmpty) continue;
    faturaPorLeitura[leituraId] = fatura;
  }

  for (final leitura in leituras) {
    final autor = _textoDe(leitura['registado_por']);
    final acumulador = acumuladores[autor];
    if (acumulador == null) continue;
    final data = _dataDe(leitura['data_leitura']);
    if (!_noPeriodo(data, inicio, fim)) continue;

    final clienteId = _textoDe(leitura['cliente_id']);
    final cliente = identificarCliente(leitura['clientes'], clienteId);
    final consumo = _valorDe(leitura, 'consumo');
    final fatura = faturaPorLeitura[_textoDe(leitura['id'])];

    acumulador.leituras++;
    acumulador.consumoRegistado += consumo;
    var detalhe = 'Consumo: ${formatarNumeroAtividade(consumo)} m³';
    var valor = 0.0;
    if (fatura != null) {
      valor = _valorDe(fatura, 'valor');
      final numero = _textoDe(fatura['numero_fatura']);
      final emissao = _dataDe(fatura['data_emissao']);
      if (_noPeriodo(emissao, inicio, fim)) {
        acumulador.faturas++;
        acumulador.valorFaturado += valor;
        faturasEquipa.add(
          FaturaEquipa(
            colaboradorId: acumulador.id,
            colaboradorNome: acumulador.nome,
            data: emissao!,
            numero: numero,
            valor: valor,
            cliente: cliente.identificacao,
            consumo: consumo,
          ),
        );
      }
      if (numero.isNotEmpty) {
        detalhe = 'Fatura $numero · ${formatarNumeroAtividade(consumo)} m³';
      }
    }
    acumulador.registar(
      AcaoEquipa(
        tipo: TipoAcaoEquipa.leitura,
        data: data!,
        clienteId: clienteId,
        clienteNome: cliente.nome,
        clienteCodigo: cliente.codigo,
        valor: valor,
        detalhe: detalhe,
      ),
      limiteAcoes: limiteAcoesPorColaborador,
    );
  }
  // 2. Faturas anexadas (documentos registados no sistema).
  for (final anexada in faturasAnexadas) {
    final autor = _textoDe(anexada['registado_por']);
    final acumulador = acumuladores[autor];
    if (acumulador == null) continue;
    final data = _dataDe(anexada['created_at']);
    if (!_noPeriodo(data, inicio, fim)) continue;

    final clienteId = _textoDe(anexada['cliente_id']);
    final cliente = identificarCliente(anexada['clientes'], clienteId);
    final valor = _valorDe(anexada, 'valor');
    final numero = _textoDe(anexada['numero_fatura']);

    acumulador.anexos++;
    acumulador.valorAnexos += valor;
    acumulador.registar(
      AcaoEquipa(
        tipo: TipoAcaoEquipa.anexo,
        data: data!,
        clienteId: clienteId,
        clienteNome: cliente.nome,
        clienteCodigo: cliente.codigo,
        valor: valor,
        detalhe: numero.isEmpty ? 'Fatura anexada' : 'Fatura $numero',
      ),
      limiteAcoes: limiteAcoesPorColaborador,
    );
  }

  // 3. Comprovativos validados/rejeitados.
  for (final comprovativo in comprovativos) {
    final autor = _textoDe(comprovativo['validado_por']);
    final acumulador = acumuladores[autor];
    if (acumulador == null) continue;
    final data = _dataDe(comprovativo['data_validacao']);
    if (!_noPeriodo(data, inicio, fim)) continue;

    final fatura = comprovativo['faturas'];
    final faturaMapa = fatura is Map ? fatura : const <String, dynamic>{};
    final clienteId = _textoDe(faturaMapa['cliente_id']);
    final cliente = identificarCliente(faturaMapa['clientes'], clienteId);
    final valor = _valorGenerico(faturaMapa['valor']);
    final numero = _textoDe(faturaMapa['numero_fatura']);
    final estado = _textoDe(comprovativo['estado']).toLowerCase();
    final rejeitado = estado == 'rejeitado' || estado == 'rejeitada';

    if (rejeitado) {
      acumulador.rejeicoes++;
    } else {
      acumulador.aprovacoes++;
      acumulador.valorValidado += valor;
    }

    validacoesEquipa.add(
      ValidacaoEquipa(
        colaboradorId: acumulador.id,
        colaboradorNome: acumulador.nome,
        data: data!,
        aprovado: !rejeitado,
        valor: valor,
        numeroFatura: numero,
        cliente: cliente.identificacao,
      ),
    );

    acumulador.registar(
      AcaoEquipa(
        tipo: rejeitado ? TipoAcaoEquipa.rejeicao : TipoAcaoEquipa.aprovacao,
        data: data,
        clienteId: clienteId,
        clienteNome: cliente.nome,
        clienteCodigo: cliente.codigo,
        valor: valor,
        detalhe: numero.isEmpty
            ? 'Comprovativo'
            : 'Comprovativo da fatura $numero',
      ),
      limiteAcoes: limiteAcoesPorColaborador,
    );
  }
  // 4. Pedidos submetidos e decisões (eliminações e alterações).
  void registarPedido(
    Map<String, dynamic> pedido, {
    required bool decisao,
    required String prefixo,
  }) {
    final autor = _textoDe(pedido[decisao ? 'decidido_por' : 'solicitado_por']);
    final acumulador = acumuladores[autor];
    if (acumulador == null) return;
    final data = _dataDe(pedido[decisao ? 'decidido_em' : 'created_at']);
    if (!_noPeriodo(data, inicio, fim)) return;

    if (decisao) {
      acumulador.pedidosDecididos++;
    } else {
      acumulador.pedidosSubmetidos++;
    }

    final referencia = _textoDe(pedido['referencia']);
    final entidade = _textoDe(pedido['entidade']);
    final alvo = referencia.isNotEmpty
        ? referencia
        : (entidade.isEmpty ? 'Pedido' : entidade);

    acumulador.registar(
      AcaoEquipa(
        tipo: decisao
            ? TipoAcaoEquipa.pedidoDecidido
            : TipoAcaoEquipa.pedidoSubmetido,
        data: data!,
        detalhe: '$prefixo · $alvo',
      ),
      limiteAcoes: limiteAcoesPorColaborador,
    );
  }

  for (final pedido in eliminacoes) {
    registarPedido(pedido, decisao: false, prefixo: 'Eliminação');
    registarPedido(pedido, decisao: true, prefixo: 'Decisão');
  }
  for (final pedido in alteracoes) {
    registarPedido(pedido, decisao: false, prefixo: 'Alteração');
    registarPedido(pedido, decisao: true, prefixo: 'Decisão');
  }

  // 5. Agrega e ordena pela atividade do período.
  final resumos =
      acumuladores.values
          .map(
            (acumulador) => acumulador.construir(
              limiteAcoes: limiteAcoesPorColaborador,
              limiteClientes: limiteClientesPorColaborador,
            ),
          )
          .where((resumo) => incluirSemAtividade || !resumo.semAtividade)
          .toList()
        ..sort((a, b) {
          final porAcoes = b.totalAcoes.compareTo(a.totalAcoes);
          if (porAcoes != 0) return porAcoes;
          final porValor = b.valorFaturado.compareTo(a.valorFaturado);
          if (porValor != 0) return porValor;
          return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
        });

  final diasGlobais = <int>{};
  final clientesGlobais = <String>{};
  final diasEquipa = <int, _DiaEquipaAcumulado>{};
  final clientesEquipa = <String, _ClienteEquipaAcumulado>{};

  // Ações da equipa por dia (soma de todos os colaboradores).
  for (final acumulador in acumuladores.values) {
    for (final entrada in acumulador.acoesPorDia.entries) {
      final dia = acumulador.dias[entrada.key];
      if (dia == null) continue;
      final agregado = diasEquipa[entrada.key] ??= _DiaEquipaAcumulado(dia);
      agregado.acoes += entrada.value;
      agregado.colaboradores.add(acumulador.nome);
    }
  }

  var totalAcoes = 0;
  var totalLeituras = 0;
  var totalFaturas = 0;
  var totalAnexos = 0;
  var totalValidacoes = 0;
  var totalPedidos = 0;
  var valorFaturado = 0.0;
  var consumoRegistado = 0.0;
  var valorAnexos = 0.0;
  var valorValidado = 0.0;
  var comAtividade = 0;

  for (final resumo in resumos) {
    totalAcoes += resumo.totalAcoes;
    totalLeituras += resumo.leituras;
    totalFaturas += resumo.faturas;
    totalAnexos += resumo.anexos;
    totalValidacoes += resumo.validacoes;
    totalPedidos += resumo.pedidos;
    valorFaturado += resumo.valorFaturado;
    consumoRegistado += resumo.consumoRegistado;
    valorAnexos += resumo.valorAnexos;
    valorValidado += resumo.valorValidado;
    if (!resumo.semAtividade) comAtividade++;
    for (final dia in resumo.dias) {
      diasGlobais.add(_chaveDoDia(dia));
    }
  }

  // Os clientes distintos usam a lista completa do acumulador (não a lista
  // limitada mostrada no ecrã).
  for (final acumulador in acumuladores.values) {
    for (final cliente in acumulador.clientes.values) {
      final chave = cliente.id.isNotEmpty
          ? cliente.id
          : '${cliente.nome}|${cliente.codigo}';
      clientesGlobais.add(chave);
      final agregado = clientesEquipa[chave] ??= _ClienteEquipaAcumulado(
        id: cliente.id,
        nome: cliente.nome,
        codigo: cliente.codigo,
      );
      agregado.acoes += cliente.acoes;
      agregado.colaboradores.add(acumulador.nome);
      final ultimaDoCliente = cliente.ultimaAcao;
      if (ultimaDoCliente != null &&
          (agregado.ultimaAcao == null ||
              ultimaDoCliente.isAfter(agregado.ultimaAcao!))) {
        agregado.ultimaAcao = ultimaDoCliente;
      }
    }
  }

  final diasDetalhe = _limitarDetalhes(
    (diasEquipa.values.toList()..sort((a, b) => b.dia.compareTo(a.dia)))
        .map(
          (dia) => DiaAtividadeEquipa(
            dia: dia.dia,
            acoes: dia.acoes,
            colaboradores: dia.colaboradores.toList()..sort(),
          ),
        )
        .toList(),
    limiteDetalhes,
  );

  final clientesDetalhe = _limitarDetalhes(
    (clientesEquipa.values
          .map(
            (cliente) => ClienteEquipa(
              id: cliente.id,
              nome: cliente.nome,
              codigo: cliente.codigo,
              acoes: cliente.acoes,
              colaboradores: cliente.colaboradores.toList()..sort(),
              ultimaAcao: cliente.ultimaAcao,
            ),
          )
          .toList())
      ..sort((a, b) {
        final porAcoes = b.acoes.compareTo(a.acoes);
        if (porAcoes != 0) return porAcoes;
        return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
      }),
    limiteDetalhes,
  );

  final faturasDetalhe = _limitarDetalhes(
    faturasEquipa.toList()..sort((a, b) => b.data.compareTo(a.data)),
    limiteDetalhes,
  );

  final validacoesDetalhe = _limitarDetalhes(
    validacoesEquipa.toList()..sort((a, b) => b.data.compareTo(a.data)),
    limiteDetalhes,
  );

  return RelatorioColaboradores(
    colaboradores: resumos,
    totalAcoes: totalAcoes,
    diasComAtividade: diasGlobais.length,
    totalLeituras: totalLeituras,
    totalFaturas: totalFaturas,
    totalAnexos: totalAnexos,
    totalValidacoes: totalValidacoes,
    totalPedidos: totalPedidos,
    valorFaturado: valorFaturado,
    consumoRegistado: consumoRegistado,
    valorAnexos: valorAnexos,
    valorValidado: valorValidado,
    clientesAtendidos: clientesGlobais.length,
    colaboradoresComAtividade: comAtividade,
    diasDetalhe: diasDetalhe,
    clientesDetalhe: clientesDetalhe,
    faturasDetalhe: faturasDetalhe,
    validacoesDetalhe: validacoesDetalhe,
  );
}

/// Corta a lista de detalhe ao limite pedido (0 ou negativo = todos).
List<T> _limitarDetalhes<T>(List<T> lista, int limite) {
  if (limite <= 0 || lista.length <= limite) return lista;
  return lista.sublist(0, limite);
}
