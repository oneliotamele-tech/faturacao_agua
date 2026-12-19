import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'leitura_inicial.dart';

/// Período durante o qual um registo apagado pode ser restaurado.
const Duration validadeLixeira = Duration(days: 30);

/// Categorias de pedidos apresentadas no dashboard do administrador.
enum CategoriaPedido {
  adesao('Adesão', 'Adesões'),
  edicao('Edição', 'Edições'),
  eliminacao('Eliminação', 'Eliminações');

  const CategoriaPedido(this.rotulo, this.rotuloPlural);

  final String rotulo;
  final String rotuloPlural;
}

/// Converte texto ISO (vindo do Postgres) em [DateTime] local.
DateTime? lerDataHora(dynamic valor) {
  if (valor == null) return null;
  final data = DateTime.tryParse(valor.toString());
  return data?.toLocal();
}

String formatarDataHora(dynamic valor) {
  final data = valor is DateTime ? valor : lerDataHora(valor);
  if (data == null) return '—';
  return DateFormat('dd/MM/yyyy HH:mm').format(data.toLocal());
}

String rotuloPerfil(dynamic role) {
  return switch ((role ?? '').toString().trim().toLowerCase()) {
    'admin' => 'Administrador',
    'colaborador' => 'Colaborador',
    'client' => 'Cliente',
    'programador' => 'Programador',
    'pendente' => 'Pendente',
    'arquivada' => 'Arquivada',
    _ => 'Desconhecido',
  };
}

String rotuloEntidade(String entidade) {
  return switch (entidade.trim().toLowerCase()) {
    'clientes' => 'Cliente',
    'profiles' => 'Conta',
    'faturas' => 'Fatura',
    'leituras' => 'Leitura',
    'faturas_anexadas' => 'Fatura anexada',
    'comprovativos' => 'Comprovativo',
    'solicitacoes_adesao' => 'Pedido de adesão',
    'empresas' => 'Empresa',
    _ => entidade,
  };
}

String rotuloEstadoPedido(dynamic estado) {
  final valor = (estado ?? '').toString().trim().toLowerCase();
  return switch (valor) {
    'pendente' => 'Pendente',
    'aprovado' || 'aprovada' || 'aplicado' => 'Aprovado',
    'rejeitado' || 'rejeitada' => 'Rejeitado',
    'na_lixeira' => 'Na lixeira',
    'restaurado' => 'Restaurado',
    'eliminado_definitivo' => 'Eliminado definitivamente',
    '' => '—',
    _ => estado.toString(),
  };
}

/// Dias que faltam até o registo sair da lixeira (0 = já expirou).
int diasRestantesNaLixeira(dynamic expiraEm, {DateTime? agora}) {
  final expira = lerDataHora(expiraEm);
  if (expira == null) return 0;

  final diferenca = expira.difference((agora ?? DateTime.now()).toLocal());
  if (diferenca.inSeconds <= 0) return 0;
  return diferenca.inDays;
}

bool lixeiraExpirada(dynamic expiraEm, {DateTime? agora}) {
  final expira = lerDataHora(expiraEm);
  if (expira == null) return true;
  return diasRestantesNaLixeira(expiraEm, agora: agora) <= 0;
}

String validadeLixeiraTexto(dynamic expiraEm, {DateTime? agora}) {
  if (lerDataHora(expiraEm) == null) return '—';
  final dias = diasRestantesNaLixeira(expiraEm, agora: agora);
  if (dias <= 0) return 'Prazo terminado';
  if (dias == 1) return 'Expira amanhã';
  return 'Expira em $dias dias';
}

/// Compara os dados antigos com os novos e devolve as diferenças legíveis.
List<MapEntry<String, String>> compararAlteracoes(
  Map<String, dynamic>? antigos,
  Map<String, dynamic>? novos,
) {
  if (novos == null || novos.isEmpty) return const [];

  const etiquetas = {
    'nome': 'Nome',
    'email': 'Email',
    'telefone': 'Telefone',
    'endereco': 'Endereço',
    'role': 'Perfil',
    'leitura_inicial': 'Leitura inicial (m³)',
  };

  final diferencas = <MapEntry<String, String>>[];
  for (final entrada in etiquetas.entries) {
    final novo = (novos[entrada.key] ?? '').toString().trim();
    if (novo.isEmpty) continue;

    final valorAntigo = _valorLegivel(entrada.key, antigos?[entrada.key]);
    final valorNovo = _valorLegivel(entrada.key, novos[entrada.key]);

    if (valorAntigo == valorNovo) continue;
    diferencas.add(MapEntry(entrada.value, '$valorAntigo → $valorNovo'));
  }
  return diferencas;
}

String _valorLegivel(String chave, dynamic valor) {
  if (chave == 'leitura_inicial') {
    final numero = lerLeituraInicial(valor);
    return numero == null ? '—' : formatarLeituraInicial(numero);
  }

  final texto = (valor ?? '').toString().trim();
  if (chave == 'role') return rotuloPerfil(texto);
  return texto.isEmpty ? '—' : texto;
}

/// Pedido normalizado (adesão, edição ou eliminação) para o painel de pedidos.
///
/// Reúne num só formato as três tabelas de pedidos, com quem iniciou e quem
/// concluiu a ação, e as respetivas horas.
class PedidoConsolidado {
  const PedidoConsolidado({
    required this.categoria,
    required this.id,
    required this.entidade,
    required this.referencia,
    required this.tipoAcao,
    required this.estado,
    required this.perfilSolicitante,
    required this.nomeSolicitante,
    required this.emailSolicitante,
    this.iniciadoEm,
    this.concluidoEm,
    this.nomeDecisor,
    this.motivoSolicitacao,
    this.motivoDecisao,
    this.detalhes = const {},
  });

  final CategoriaPedido categoria;
  final String id;

  /// Tabela de origem (`solicitacoes_adesao`, `pedidos_alteracao`, ...).
  final String entidade;

  /// Identificação legível do registo/pedido.
  final String referencia;

  /// Ex.: `Adesão de colaborador`, `Edição de cliente`, `Eliminação de fatura`.
  final String tipoAcao;
  final String estado;
  final String perfilSolicitante;
  final String nomeSolicitante;
  final String emailSolicitante;
  final DateTime? iniciadoEm;
  final DateTime? concluidoEm;
  final String? nomeDecisor;
  final String? motivoSolicitacao;
  final String? motivoDecisao;

  /// Linha original, usada no diálogo de detalhes.
  final Map<String, dynamic> detalhes;

  bool get pendente => estado.trim().toLowerCase() == 'pendente';

  String get iniciadoTexto => formatarDataHora(iniciadoEm);

  String get concluidoTexto =>
      concluidoEm == null ? 'Por decidir' : formatarDataHora(concluidoEm);

  String get quemTerminou {
    final nome = nomeDecisor?.trim() ?? '';
    if (concluidoEm == null) return 'Por decidir';
    return nome.isEmpty ? 'Administrador' : nome;
  }

  /// Diferenças propostas por um pedido de alteração.
  List<MapEntry<String, String>> get alteracoesPropostas {
    if (categoria != CategoriaPedido.edicao) return const [];
    return compararAlteracoes(
      _comoMapa(detalhes['dados_antigos']),
      _comoMapa(detalhes['dados_novos']),
    );
  }

  factory PedidoConsolidado.deAdesao(
    Map<String, dynamic> linha, {
    Map<String, String> nomesPorId = const {},
  }) {
    final tipoConta = (linha['tipo_conta'] ?? 'client').toString();
    final metodoLogin = (linha['metodo_login'] ?? 'email').toString();
    final decisorId = linha['decidido_por']?.toString();
    final entrada = metodoLogin == 'telefone' ? ' · entrada por telefone' : '';

    return PedidoConsolidado(
      categoria: CategoriaPedido.adesao,
      id: (linha['id'] ?? '').toString(),
      entidade: 'solicitacoes_adesao',
      referencia: (linha['nome'] ?? linha['email'] ?? 'Adesão').toString(),
      tipoAcao: 'Adesão de ${rotuloPerfil(tipoConta).toLowerCase()}$entrada',
      estado: (linha['estado'] ?? 'pendente').toString(),
      perfilSolicitante: rotuloPerfil(tipoConta),
      nomeSolicitante: (linha['nome'] ?? '').toString(),
      emailSolicitante: (linha['email'] ?? '').toString(),
      iniciadoEm: lerDataHora(linha['created_at']),
      concluidoEm: lerDataHora(linha['decidido_em']),
      nomeDecisor: decisorId == null ? null : nomesPorId[decisorId],
      detalhes: linha,
    );
  }

  factory PedidoConsolidado.deEdicao(
    Map<String, dynamic> linha, {
    Map<String, String> nomesPorId = const {},
  }) {
    final entidade = (linha['entidade'] ?? 'clientes').toString();
    final decisorId = linha['decidido_por']?.toString();

    return PedidoConsolidado(
      categoria: CategoriaPedido.edicao,
      id: (linha['id'] ?? '').toString(),
      entidade: 'pedidos_alteracao',
      referencia: (linha['referencia'] ?? rotuloEntidade(entidade)).toString(),
      tipoAcao: 'Edição de ${rotuloEntidade(entidade).toLowerCase()}',
      estado: (linha['estado'] ?? 'pendente').toString(),
      perfilSolicitante: rotuloPerfil(linha['solicitante_role']),
      nomeSolicitante: (linha['solicitante_nome'] ?? '').toString(),
      emailSolicitante: (linha['solicitante_email'] ?? '').toString(),
      iniciadoEm: lerDataHora(linha['created_at']),
      concluidoEm: lerDataHora(linha['decidido_em']),
      nomeDecisor: decisorId == null ? null : nomesPorId[decisorId],
      motivoSolicitacao: linha['motivo_solicitacao']?.toString(),
      motivoDecisao: linha['motivo_decisao']?.toString(),
      detalhes: linha,
    );
  }

  factory PedidoConsolidado.deEliminacao(
    Map<String, dynamic> linha, {
    Map<String, String> nomesPorId = const {},
  }) {
    final entidade = (linha['entidade'] ?? '').toString();
    final decisorId = linha['decidido_por']?.toString();

    return PedidoConsolidado(
      categoria: CategoriaPedido.eliminacao,
      id: (linha['id'] ?? '').toString(),
      entidade: 'solicitacoes_eliminacao',
      referencia: (linha['referencia'] ?? rotuloEntidade(entidade)).toString(),
      tipoAcao: 'Eliminação de ${rotuloEntidade(entidade).toLowerCase()}',
      estado: (linha['estado'] ?? 'pendente').toString(),
      perfilSolicitante: 'Cliente ou colaborador',
      nomeSolicitante: (linha['solicitante_nome'] ?? '').toString(),
      emailSolicitante: (linha['solicitante_email'] ?? '').toString(),
      iniciadoEm: lerDataHora(linha['created_at']),
      concluidoEm: lerDataHora(linha['decidido_em']),
      nomeDecisor: decisorId == null ? null : nomesPorId[decisorId],
      motivoSolicitacao: linha['motivo_solicitacao']?.toString(),
      motivoDecisao: linha['motivo_decisao']?.toString(),
      detalhes: linha,
    );
  }

  static Map<String, dynamic>? _comoMapa(dynamic valor) {
    if (valor is Map) return Map<String, dynamic>.from(valor);
    return null;
  }
}

/// Junta os três tipos de pedidos, do mais recente para o mais antigo.
List<PedidoConsolidado> consolidarPedidos({
  List<Map<String, dynamic>> adesoes = const [],
  List<Map<String, dynamic>> edicoes = const [],
  List<Map<String, dynamic>> eliminacoes = const [],
  Map<String, String> nomesPorId = const {},
}) {
  final pedidos = <PedidoConsolidado>[
    ...adesoes.map(
      (linha) => PedidoConsolidado.deAdesao(linha, nomesPorId: nomesPorId),
    ),
    ...edicoes.map(
      (linha) => PedidoConsolidado.deEdicao(linha, nomesPorId: nomesPorId),
    ),
    ...eliminacoes.map(
      (linha) => PedidoConsolidado.deEliminacao(linha, nomesPorId: nomesPorId),
    ),
  ];

  pedidos.sort((a, b) {
    final dataA = a.iniciadoEm;
    final dataB = b.iniciadoEm;
    if (dataA == null && dataB == null) return 0;
    if (dataA == null) return 1;
    if (dataB == null) return -1;
    return dataB.compareTo(dataA);
  });

  return pedidos;
}

/// Item da lixeira (registo apagado e recuperável durante 30 dias).
class ItemLixeira {
  const ItemLixeira({
    required this.id,
    required this.entidade,
    required this.referencia,
    required this.estado,
    this.eliminadoEm,
    this.expiraEm,
    this.eliminadoPorNome,
    this.motivo,
    this.restauradoEm,
  });

  factory ItemLixeira.deLinha(Map<String, dynamic> linha) {
    final entidade = (linha['entidade'] ?? '').toString();
    final referencia = (linha['referencia'] ?? '').toString().trim();

    return ItemLixeira(
      id: (linha['id'] ?? '').toString(),
      entidade: entidade,
      referencia: referencia.isEmpty ? rotuloEntidade(entidade) : referencia,
      estado: (linha['estado'] ?? 'na_lixeira').toString(),
      eliminadoEm: lerDataHora(linha['eliminado_em']),
      expiraEm: lerDataHora(linha['expira_em']),
      eliminadoPorNome: linha['eliminado_por_nome']?.toString(),
      motivo: linha['motivo']?.toString(),
      restauradoEm: lerDataHora(linha['restaurado_em']),
    );
  }

  final String id;
  final String entidade;
  final String referencia;
  final String estado;
  final DateTime? eliminadoEm;
  final DateTime? expiraEm;
  final String? eliminadoPorNome;
  final String? motivo;
  final DateTime? restauradoEm;

  bool get naLixeira => estado.trim().toLowerCase() == 'na_lixeira';

  bool get podeRestaurar => naLixeira && !lixeiraExpirada(expiraEm);

  String get tipoTexto => rotuloEntidade(entidade);

  String get eliminadoTexto {
    final por = (eliminadoPorNome ?? '').trim();
    return por.isEmpty
        ? formatarDataHora(eliminadoEm)
        : '${formatarDataHora(eliminadoEm)} · $por';
  }

  String get validadeTexto =>
      naLixeira ? validadeLixeiraTexto(expiraEm) : rotuloEstadoPedido(estado);
}

/// Atalho para o cliente Supabase usado por todos os ecrãs.
SupabaseClient get _clienteSupabase => Supabase.instance.client;

/// Cria (ou aplica, quando é administrador) um pedido de alteração.
Future<String> pedirAlteracaoRegisto({
  required String entidade,
  required String registoId,
  required Map<String, dynamic> dadosNovos,
  String? motivo,
}) async {
  final resposta = await _clienteSupabase.rpc(
    'pedir_alteracao_registo',
    params: {
      'p_entidade': entidade,
      'p_registo_id': registoId,
      'p_dados_novos': dadosNovos,
      'p_motivo': (motivo ?? '').trim().isEmpty ? null : motivo!.trim(),
    },
  );
  return (resposta ?? '').toString();
}

/// Aprova ou rejeita um pedido de alteração (só administradores).
Future<void> decidirPedidoAlteracao({
  required String pedidoId,
  required bool aprovado,
  String? motivo,
}) async {
  await _clienteSupabase.rpc(
    'decidir_pedido_alteracao',
    params: {
      'p_pedido_id': pedidoId,
      'p_aprovado': aprovado,
      'p_motivo': (motivo ?? '').trim().isEmpty ? null : motivo!.trim(),
    },
  );
}

/// Move um registo para a lixeira (apaga e permite restaurar 30 dias).
Future<String> enviarParaLixeira({
  required String entidade,
  required String registoId,
  String? motivo,
}) async {
  final resposta = await _clienteSupabase.rpc(
    'enviar_para_lixeira',
    params: {
      'p_entidade': entidade,
      'p_registo_id': registoId,
      'p_motivo': (motivo ?? '').trim().isEmpty ? null : motivo!.trim(),
    },
  );
  return (resposta ?? '').toString();
}

/// Devolve o registo apagado à base de dados.
Future<void> restaurarDaLixeira(String lixeiraId) async {
  await _clienteSupabase.rpc(
    'restaurar_da_lixeira',
    params: {'p_lixeira_id': lixeiraId},
  );
}

/// Elimina definitivamente (sem restauro possível) um item da lixeira.
Future<void> eliminarDaLixeira(String lixeiraId) async {
  await _clienteSupabase.rpc(
    'eliminar_da_lixeira',
    params: {'p_lixeira_id': lixeiraId},
  );
}

/// Marca como definitivos os itens com mais de 30 dias. Devolve quantos.
Future<int> limparLixeiraExpirada() async {
  final resposta = await _clienteSupabase.rpc('limpar_lixeira_expirada');
  if (resposta is num) return resposta.toInt();
  return int.tryParse(resposta?.toString() ?? '') ?? 0;
}

/// Mensagem legível para erros das RPCs de pedidos/lixeira.
String mensagemErroPedido(Object erro) {
  if (erro is PostgrestException) {
    final mensagem = erro.message.trim();
    if (mensagem.toLowerCase().contains('could not find the function')) {
      return 'Funcionalidade ainda não disponível. Aplique a migração '
          '202612021000_pedidos_alteracao_e_lixeira.sql na base de dados.';
    }
    return mensagem.isEmpty
        ? 'Não foi possível concluir a operação.'
        : mensagem;
  }
  return erro.toString().replaceFirst('Exception: ', '');
}
