import 'dart:convert';
import 'dart:math' as math;

import 'package:file_saver/file_saver.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'nova_conta_dialog.dart';
import 'upload_utils.dart';
import 'acesso_cliente.dart';
import 'alteracao_password_admin.dart';
import 'auth_recovery.dart';
import 'editar_registo_dialog.dart';
import 'fatura_pdf.dart';
import 'faturas_cliente.dart';
import 'gota_carregamento.dart';
import 'leitura_inicial.dart';
import 'money_input.dart';
import 'pedidos_e_lixeira.dart';
import 'relatorio_colaboradores.dart';
import 'relatorio_resumo.dart';
import 'separadores_faturas.dart';
import 'tarifa_agua.dart';
import 'gestao_cliente_colaborador_page.dart';
import 'tema_app.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _solicitacoes = [];
  List<Map<String, dynamic>> _clientes = [];
  List<Map<String, dynamic>> _comprovativos = [];
  List<Map<String, dynamic>> _faturas = [];

  /// Faturas geradas por leituras de colaboradores que aguardam decisão do
  /// administrador. Ficam fora de `_faturas` para não entrar nos relatórios
  /// enquanto não forem aprovadas.
  List<Map<String, dynamic>> _faturasPendentesAprovacao = [];

  /// Leituras rejeitadas pelo administrador. Também ficam fora dos relatórios,
  /// mas continuam visíveis no separador **Faturas** com todos os detalhes.
  List<Map<String, dynamic>> _faturasRejeitadasAprovacao = [];
  List<Map<String, dynamic>> _faturasAnexadas = [];
  List<Map<String, dynamic>> _eliminacoes = [];
  List<Map<String, dynamic>> _equipa = [];
  List<Map<String, dynamic>> _alteracoes = [];
  List<Map<String, dynamic>> _lixeira = [];
  List<Map<String, dynamic>> _leituras = [];
  Map<String, dynamic>? _usoPacote;

  /// Tarifa da água em vigor na empresa e valores do simulador do separador
  /// **Tarifas**.
  TarifaAgua _tarifa = TarifaAgua.padrao;
  final _simularAnterior = TextEditingController();
  final _simularAtual = TextEditingController();

  /// Falso quando a migração de atribuição de autoria ainda não foi aplicada
  /// (a coluna `registado_por` não existe), para avisar no relatório.
  bool _leiturasAtribuidas = true;
  bool _anexosAtribuidos = true;
  final _pesquisaPedidos = TextEditingController();
  final _pesquisaClientes = TextEditingController();
  final _pesquisaFaturas = TextEditingController();
  int _faturasVisiveis = 10;
  int _anexadasVisiveis = 10;
  int _comprovativosVisiveis = 10;
  DateTimeRange? _filtroDataFaturas;
  late DateTimeRange _periodoRelatorio;
  String _metricaRelatorio = 'pagas';
  String _intervaloRelatorio = 'semanal';

  @override
  void initState() {
    super.initState();
    final hoje = DateTime.now();
    final hojeLocal = DateTime(hoje.year, hoje.month, hoje.day);
    _periodoRelatorio = DateTimeRange(
      start: DateTime(hoje.year, hoje.month, 1),
      end: hojeLocal,
    );
    _carregarTudo();
  }

  Future<void> _carregarTudo() async {
    setState(() => _isLoading = true);
    try {
      final supabase = Supabase.instance.client;

      // 1. Pedidos
      final dataSol = await supabase
          .from('solicitacoes_adesao')
          .select('*')
          .order('created_at', ascending: false);

      // 2. Clientes (com id/estado do perfil, para permitir pausar a conta)
      final dataCli = await _carregarClientesAdmin(supabase);

      final todasFaturas = await _carregarFaturasAdmin();
      final faturasPendentes = todasFaturas
          .where((fatura) => _aprovacaoDaFatura(fatura) == 'pendente')
          .toList();
      final faturasRejeitadas = todasFaturas
          .where((fatura) => _aprovacaoDaFatura(fatura) == 'rejeitada')
          .toList();
      final dataFaturas = todasFaturas.where((fatura) {
        final aprovacao = _aprovacaoDaFatura(fatura);
        return aprovacao != 'pendente' && aprovacao != 'rejeitada';
      }).toList();

      final anexadas = await _carregarHistoricoComAutoria(
        'faturas_anexadas',
        'id, cliente_id, numero_fatura, valor, data_vencimento, foto_fatura_url, estado, created_at, registado_por, clientes(nome, email, codigo_cliente)',
        'id, cliente_id, numero_fatura, valor, data_vencimento, foto_fatura_url, estado, created_at, clientes(nome, email, codigo_cliente)',
        'created_at',
      );

      final dataComp = await _carregarHistorico(
        'comprovativos',
        'id, ficheiro_url, estado, data_upload, validado_por, data_validacao, faturas(numero_fatura, valor, consumo, estado, data_emissao, data_vencimento, leitura_id, clientes(nome, email, codigo_cliente))',
        'data_upload',
      );

      final leituras = await _carregarHistoricoComAutoria(
        'leituras',
        'id, cliente_id, data_leitura, consumo, registado_por, clientes(nome, codigo_cliente)',
        'id, cliente_id, data_leitura, consumo, clientes(nome, codigo_cliente)',
        'data_leitura',
      );

      final dataEliminacoes = await _carregarHistorico(
        'solicitacoes_eliminacao',
        'id, solicitado_por, solicitante_nome, solicitante_email, entidade, registo_id, referencia, motivo_solicitacao, estado, decidido_por, decidido_em, motivo_decisao, created_at',
        'created_at',
      );

      final dataEquipa = await _carregarEquipaAdmin(supabase);

      final dataAlteracoes = await _carregarOpcional(
        () => supabase
            .from('pedidos_alteracao')
            .select('*')
            .order('created_at', ascending: false),
      );

      final dataLixeira = await _carregarOpcional(
        () => supabase
            .from('lixeira')
            .select('*')
            .order('eliminado_em', ascending: false),
      );
      final usoPacote = await _carregarUsoPacote(supabase);
      final tarifa = await _carregarTarifa(supabase);

      if (mounted) {
        setState(() {
          _solicitacoes = List<Map<String, dynamic>>.from(dataSol);
          _clientes = List<Map<String, dynamic>>.from(dataCli);
          _faturas = dataFaturas;
          _faturasPendentesAprovacao = faturasPendentes;
          _faturasRejeitadasAprovacao = faturasRejeitadas;
          _faturasAnexadas = anexadas.dados;
          _anexosAtribuidos = anexadas.atribuido;
          _comprovativos = dataComp;
          _leituras = leituras.dados;
          _leiturasAtribuidas = leituras.atribuido;
          _eliminacoes = dataEliminacoes;
          _equipa = dataEquipa
              .where((perfil) => perfil['role'] != 'client')
              .toList();
          _alteracoes = dataAlteracoes;
          _lixeira = dataLixeira;
          _usoPacote = usoPacote;
          _tarifa = tarifa;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao carregar: $e'),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    }
  }

  Future<List<Map<String, dynamic>>> _carregarHistorico(
    String tabela,
    String colunas,
    String ordenarPor,
  ) async {
    const tamanhoPagina = 1000;
    final registos = <Map<String, dynamic>>[];
    while (true) {
      final inicio = registos.length;
      final pagina = await Supabase.instance.client
          .from(tabela)
          .select(colunas)
          .order(ordenarPor, ascending: false)
          .order('id')
          .range(inicio, inicio + tamanhoPagina - 1);
      registos.addAll(List<Map<String, dynamic>>.from(pagina));
      if (pagina.length < tamanhoPagina) return registos;
    }
  }

  /// Carrega um histórico que pode ainda não ter a coluna de autoria
  /// (`registado_por`), quando a migração de atividade da equipa não está
  /// aplicada. Nesse caso repete a consulta sem essa coluna e devolve
  /// `atribuido: false` para o relatório avisar o administrador.
  Future<({List<Map<String, dynamic>> dados, bool atribuido})>
  _carregarHistoricoComAutoria(
    String tabela,
    String colunasCompletas,
    String colunasMinimas,
    String ordenarPor,
  ) async {
    try {
      final dados = await _carregarHistorico(
        tabela,
        colunasCompletas,
        ordenarPor,
      );
      return (dados: dados, atribuido: true);
    } on PostgrestException catch (e) {
      final mensagem = e.message.toLowerCase();
      final colunaEmFalta =
          e.code == '42703' ||
          (mensagem.contains('column') && mensagem.contains('does not exist'));
      if (!colunaEmFalta) rethrow;
      final dados = await _carregarHistorico(
        tabela,
        colunasMinimas,
        ordenarPor,
      );
      return (dados: dados, atribuido: false);
    }
  }

  /// Lê uma tabela que pode ainda não existir (migração por aplicar).
  ///
  /// Assim o dashboard continua a abrir mesmo antes de a migração de pedidos e
  /// lixeira ser aplicada; as abas respetivas ficam simplesmente vazias.
  Future<List<Map<String, dynamic>>> _carregarOpcional(
    Future<dynamic> Function() consulta,
  ) async {
    try {
      final dados = await consulta();
      return List<Map<String, dynamic>>.from(dados as List);
    } on PostgrestException catch (e) {
      final mensagem = e.message.toLowerCase();
      if (e.code == '42P01' ||
          mensagem.contains('does not exist') ||
          mensagem.contains('schema cache')) {
        return const [];
      }
      rethrow;
    }
  }

  /// Verdadeiro quando o PostgREST recusa uma coluna que ainda não existe.
  bool _colunaEmFalta(PostgrestException e) {
    final mensagem = e.message.toLowerCase();
    return e.code == '42703' ||
        (mensagem.contains('column') && mensagem.contains('does not exist'));
  }

  /// Carrega os clientes com o perfil associado. Os fallbacks mantêm o
  /// dashboard operacional enquanto as migrações (pausa de contas, entrada por
  /// telefone) não estiverem aplicadas.
  Future<List<Map<String, dynamic>>> _carregarClientesAdmin(
    SupabaseClient supabase,
  ) async {
    try {
      final dados = await supabase
          .from('clientes')
          .select(
            '*, profiles(id, nome, telefone, email, pausado, metodo_login, '
            'password_alteracao_solicitada_em)',
          )
          .order('codigo_cliente');
      return List<Map<String, dynamic>>.from(dados);
    } on PostgrestException catch (e) {
      if (!_colunaEmFalta(e)) rethrow;
    }
    try {
      final dados = await supabase
          .from('clientes')
          .select('*, profiles(id, nome, telefone, email, pausado)')
          .order('codigo_cliente');
      return List<Map<String, dynamic>>.from(dados);
    } on PostgrestException catch (e) {
      if (!_colunaEmFalta(e)) rethrow;
    }
    final dados = await supabase
        .from('clientes')
        .select('*, profiles(id, nome, telefone, email)')
        .order('codigo_cliente');
    return List<Map<String, dynamic>>.from(dados);
  }

  /// Carrega as faturas do sistema incluindo o estado de aprovação. O fallback
  /// mantém o dashboard operacional enquanto a migração não estiver aplicada.
  Future<List<Map<String, dynamic>>> _carregarFaturasAdmin() async {
    const colunasBase =
        'id, cliente_id, leitura_id, numero_fatura, valor, consumo, estado, '
        'data_emissao, data_vencimento, clientes(nome, email, codigo_cliente), '
        'leituras(foto_contador_url)';
    try {
      return await _carregarHistorico(
        'faturas',
        '$colunasBase, aprovacao_estado',
        'data_emissao',
      );
    } on PostgrestException catch (e) {
      if (!_colunaEmFalta(e)) rethrow;
      return _carregarHistorico('faturas', colunasBase, 'data_emissao');
    }
  }

  String _aprovacaoDaFatura(Map<String, dynamic> fatura) {
    final valor = fatura['aprovacao_estado']?.toString().trim().toLowerCase();
    if (valor == 'pendente') return 'pendente';
    if (valor == 'rejeitada' || valor == 'rejeitado') return 'rejeitada';
    return 'aprovada';
  }

  /// Carrega administradores e colaboradores com o estado de pausa.
  Future<List<Map<String, dynamic>>> _carregarEquipaAdmin(
    SupabaseClient supabase,
  ) async {
    try {
      final dados = await supabase
          .from('profiles')
          .select('id, nome, email, telefone, role, pausado, created_at')
          .order('nome');
      return List<Map<String, dynamic>>.from(dados);
    } on PostgrestException catch (e) {
      if (!_colunaEmFalta(e)) rethrow;
      final dados = await supabase
          .from('profiles')
          .select('id, nome, email, telefone, role, created_at')
          .order('nome');
      return List<Map<String, dynamic>>.from(dados);
    }
  }

  Future<Map<String, dynamic>?> _carregarUsoPacote(
    SupabaseClient supabase,
  ) async {
    try {
      final resposta = await supabase.rpc('obter_uso_pacote_empresa');
      return Map<String, dynamic>.from(resposta as Map);
    } on PostgrestException catch (error) {
      final mensagem = error.message.toLowerCase();
      if (error.code == 'PGRST202' ||
          mensagem.contains('could not find the function') ||
          mensagem.contains('schema cache')) {
        return null;
      }
      rethrow;
    }
  }

  /// Tarifa da água da empresa; usa a tarifa padrão quando a migração ainda
  /// não está aplicada ou quando a leitura falha.
  Future<TarifaAgua> _carregarTarifa(SupabaseClient supabase) async {
    try {
      return await obterTarifaAtiva(cliente: supabase);
    } catch (_) {
      return TarifaAgua.padrao;
    }
  }

  bool _limiteAtingido(String uso, String maximo) {
    final atual = (_usoPacote?[uso] as num?)?.toInt();
    final limite = (_usoPacote?[maximo] as num?)?.toInt();
    return atual != null && limite != null && atual >= limite;
  }

  /// Nomes dos decisores (administradores/colaboradores) por id.
  Map<String, String> get _nomesPorId => {
    for (final perfil in _equipa)
      if (perfil['id'] != null)
        perfil['id'].toString(): [
          perfil['nome'],
          perfil['email'],
        ].where((v) => v != null && v.toString().trim().isNotEmpty).join(' · '),
  };

  /// Pedidos de adesão, edição e eliminação num formato único.
  List<PedidoConsolidado> get _pedidosConsolidados => consolidarPedidos(
    adesoes: _solicitacoes,
    edicoes: _alteracoes,
    eliminacoes: _eliminacoes,
    nomesPorId: _nomesPorId,
  );

  @override
  void dispose() {
    _pesquisaPedidos.dispose();
    _pesquisaClientes.dispose();
    _pesquisaFaturas.dispose();
    _simularAnterior.dispose();
    _simularAtual.dispose();
    super.dispose();
  }

  String _textoCliente(dynamic cliente) {
    if (cliente is! Map) return '';
    return [
      cliente['nome'],
      cliente['email'],
      cliente['codigo_cliente'],
    ].where((item) => item != null).join(' ').toLowerCase();
  }

  String? _campoTextoMapa(dynamic mapa, String chave) {
    if (mapa is! Map) return null;
    final texto = (mapa[chave] ?? '').toString().trim();
    return texto.isEmpty ? null : texto;
  }

  String? _consumoFormatado(dynamic valor) {
    if (valor == null) return null;
    final numero = valor is num
        ? valor.toDouble()
        : double.tryParse(valor.toString().replaceAll(',', '.'));
    return numero == null ? null : formatarMetrosCubicos(numero);
  }

  String _rotuloEstadoPagamento(dynamic estado) {
    return switch ((estado ?? '').toString().trim().toLowerCase()) {
      'aprovado' || 'aprovada' => 'Pagamento aprovado',
      'rejeitado' || 'rejeitada' => 'Pagamento rejeitado',
      _ => 'Pagamento pendente',
    };
  }

  Color _corEstadoPagamento(dynamic estado) {
    return switch ((estado ?? '').toString().trim().toLowerCase()) {
      'aprovado' || 'aprovada' => CoresApp.sucesso,
      'rejeitado' || 'rejeitada' => CoresApp.perigo,
      _ => CoresApp.aviso,
    };
  }

  Color _corEstadoFaturaSistema(Map<String, dynamic> fatura) {
    final aprovacao = _aprovacaoDaFatura(fatura);
    if (aprovacao == 'pendente') return CoresApp.aviso;
    if (aprovacao == 'rejeitada') return CoresApp.perigo;
    return switch ((fatura['estado'] ?? '').toString().trim().toLowerCase()) {
      'rejeitado' || 'rejeitada' => CoresApp.perigo,
      'aguardando_confirmacao' => CoresApp.aviso,
      _ => CoresApp.sucesso,
    };
  }

  Color _corEstadoFaturaAnexada(dynamic estado) {
    return switch ((estado ?? '').toString().trim().toLowerCase()) {
      'aprovada' || 'aprovado' => CoresApp.sucesso,
      'rejeitada' || 'rejeitado' => CoresApp.perigo,
      _ => CoresApp.aviso,
    };
  }

  bool _corresponde(dynamic value, String pesquisa) {
    return value?.toString().toLowerCase().contains(pesquisa) ?? false;
  }

  String _textoData(dynamic value) {
    if (value == null) return '';
    final raw = value.toString();
    try {
      return '$raw ${DateFormat('dd/MM/yyyy').format(DateTime.parse(raw).toLocal())}'
          .toLowerCase();
    } on FormatException {
      return raw.toLowerCase();
    }
  }

  DateTime? _dataRegisto(dynamic value) {
    if (value == null) return null;
    try {
      return DateTime.parse(value.toString()).toLocal();
    } on FormatException {
      return null;
    }
  }

  bool _estaNoPeriodo(dynamic valor, DateTimeRange? periodo) {
    if (periodo == null) return true;
    final data = _dataRegisto(valor);
    if (data == null) return false;
    final inicio = DateTime(
      periodo.start.year,
      periodo.start.month,
      periodo.start.day,
    );
    final fimExclusivo = DateTime(
      periodo.end.year,
      periodo.end.month,
      periodo.end.day + 1,
    );
    return !data.isBefore(inicio) && data.isBefore(fimExclusivo);
  }

  Future<void> _selecionarPeriodoFaturas() async {
    final periodo = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: _filtroDataFaturas,
      helpText: 'Filtrar registos por período',
      saveText: 'Aplicar',
    );
    if (periodo != null && mounted) {
      setState(() => _filtroDataFaturas = periodo);
    }
  }

  Future<void> _selecionarPeriodoRelatorio() async {
    final periodo = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: _periodoRelatorio,
      helpText: 'Selecionar período do relatório',
      saveText: 'Aplicar',
    );
    if (periodo != null && mounted) {
      setState(() => _periodoRelatorio = periodo);
    }
  }

  DateTime _dataMaisAntiga() {
    final datas = <DateTime?>[
      ..._faturas.map((fatura) => _dataRegisto(fatura['data_emissao'])),
      ..._faturasAnexadas.map((fatura) => _dataRegisto(fatura['created_at'])),
      ..._comprovativos.map((comp) => _dataRegisto(comp['data_upload'])),
    ].whereType<DateTime>().toList();
    if (datas.isEmpty) return DateTime(DateTime.now().year, 1, 1);
    datas.sort();
    return DateTime(datas.first.year, datas.first.month, datas.first.day);
  }

  void _definirPeriodoRapido(String periodo) {
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final inicioSelecionado = switch (periodo) {
      'Hoje' => hoje,
      '7 dias' => hoje.subtract(const Duration(days: 6)),
      'Este mês' => DateTime(hoje.year, hoje.month, 1),
      _ => _dataMaisAntiga(),
    };
    final inicio = inicioSelecionado.isAfter(hoje) ? hoje : inicioSelecionado;
    setState(() => _periodoRelatorio = DateTimeRange(start: inicio, end: hoje));
  }

  Widget _botaoPeriodo(
    DateTimeRange? periodo,
    VoidCallback onPressed, {
    String placeholder = 'Escolher período',
  }) {
    final texto = periodo == null
        ? placeholder
        : '${DateFormat('dd/MM/yyyy').format(periodo.start)} – '
              '${DateFormat('dd/MM/yyyy').format(periodo.end)}';
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.calendar_month),
      label: Text(texto),
    );
  }

  Widget _campoPesquisa(TextEditingController controller, String etiqueta) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: CampoPesquisa(
        controlador: controller,
        dica: etiqueta,
        aoAlterar: (_) => setState(() {}),
        aoLimpar: () {
          controller.clear();
          setState(() {});
        },
      ),
    );
  }

  /// Estilo compacto das ações rápidas (novo cliente/colaborador/administrador)
  /// para caberem numa só linha e não roubarem altura à lista.
  ButtonStyle _estiloAcaoRapida(Color cor) {
    return ElevatedButton.styleFrom(
      backgroundColor: cor,
      foregroundColor: Colors.white,
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(0, 40),
      elevation: 2,
      shadowColor: cor.withValues(alpha: 0.45),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  // ADICIONAR CONTA (cliente, colaborador ou administrador)
  Future<void> _criarContaRapida(String tipo) async {
    final ehCliente = tipo == 'client';
    final (titulo, acao) = switch (tipo) {
      'admin' => ('Adicionar Administrador', 'Criar Administrador'),
      'colaborador' => ('Adicionar Colaborador', 'Criar Colaborador'),
      _ => ('Adicionar Cliente Direto', 'Criar Cliente'),
    };

    final dados = await showDialog<NovaContaDados>(
      context: context,
      builder: (_) => NovaContaDialog(
        titulo: titulo,
        rotuloAcao: acao,
        mostrarEndereco: ehCliente,
        mostrarDocumento: ehCliente,
        mostrarLeituraInicial: ehCliente,
      ),
    );
    if (dados == null || !mounted) return;

    final emailNormalizado = dados.email.trim().toLowerCase();
    final emailJaUsadoNaEmpresa =
        _equipa.any(
          (perfil) =>
              (perfil['email']?.toString().trim().toLowerCase() ?? '') ==
              emailNormalizado,
        ) ||
        _clientes.any((cliente) {
          final perfil = cliente['profiles'];
          final emailPerfil = perfil is Map
              ? perfil['email']?.toString().trim().toLowerCase() ?? ''
              : '';
          return emailPerfil == emailNormalizado;
        });

    if (emailJaUsadoNaEmpresa) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Este email já está associado a uma conta desta empresa.',
          ),
          backgroundColor: CoresApp.perigo,
        ),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    try {
      final documentoUrl = dados.documento == null
          ? ''
          : await uploadDocumentoAdesao(dados.documento!);
      final email = ehCliente
          ? await _criarClienteDireto(dados, documentoUrl)
          : await _criarContaEquipa(dados, tipo);

      if (!mounted) return;
      await _mostrarContaCriada(email);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Conta criada para $email.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: CoresApp.perigo),
      );
    }
  }

  /// Explica ao administrador (e, por sua vez, à pessoa) como entrar na conta
  /// recém-criada: link do email/código de 6 dígitos, ou número de telefone
  /// (que entra diretamente na definição da password).
  Future<void> _mostrarContaCriada(String identificador) {
    final porTelefone = !identificador.contains('@');
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Conta criada'),
        content: SingleChildScrollView(
          child: Text(
            porTelefone
                ? 'A conta do número $identificador já está ativa.\n\n'
                      'O cliente deve entrar com o número de telefone e '
                      'qualquer password (ou tocar em "Esqueci-me da '
                      'password"): é levado diretamente a definir a nova '
                      'password. Esta autorização vale 10 minutos; se expirar, '
                      'use o botão "Permitir alterar password" no registo do '
                      'cliente.'
                : 'A conta de $identificador já está ativa.\n\n'
                      'Enviámos um email para essa pessoa definir a senha. Ela deve:\n'
                      '1. Abrir o link do email; ou\n'
                      '2. No ecrã de entrada, tocar em "Esqueci-me da password", pedir o '
                      'código e introduzir o código de 6 dígitos do email.\n\n'
                      'Importante: cada novo pedido invalida o código anterior, por isso '
                      'use sempre o email mais recente.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Cria o pedido de adesão e aprova-o de imediato (fluxo já existente).
  Future<String> _criarClienteDireto(
    NovaContaDados dados,
    String documentoUrl,
  ) async {
    final res = await Supabase.instance.client
        .from('solicitacoes_adesao')
        .insert({
          'nome': dados.nome,
          'email': dados.email,
          'telefone': dados.telefone,
          'endereco': dados.endereco,
          'documento_url': documentoUrl,
          'tipo_conta': 'client',
          'estado': 'pendente',
          // Só enviamos a coluna quando o valor foi indicado: mantém a
          // compatibilidade com uma base de dados ainda sem a migração.
          if (dados.leituraAnterior != null)
            'leitura_inicial': dados.leituraAnterior,
        })
        .select()
        .single();

    return _aprovarSolicitacaoEEnviarEmail(res['id'].toString());
  }

  /// Cria contas de equipa (administrador/colaborador) pela RPC segura
  /// `criar_utilizador_staff`, que valida que quem chama é administrador.
  Future<String> _criarContaEquipa(NovaContaDados dados, String tipo) async {
    final supabase = Supabase.instance.client;
    try {
      final resultado = await supabase.rpc(
        'criar_utilizador_staff',
        params: {
          'p_nome': dados.nome,
          'p_email': dados.email,
          'p_telefone': dados.telefone,
          'p_role': tipo,
        },
      );
      final email = resultado?.toString().trim() ?? dados.email;
      await _enviarEmailDefinicaoSenha(email);
      return email;
    } on PostgrestException catch (e) {
      if (!_funcaoAindaNaoAplicada(e)) rethrow;

      // Compatibilidade: enquanto a migração não estiver aplicada, o
      // colaborador ainda pode ser criado pelo fluxo de pedidos de adesão.
      if (tipo == 'colaborador') {
        final res = await supabase
            .from('solicitacoes_adesao')
            .insert({
              'nome': dados.nome,
              'email': dados.email,
              'telefone': dados.telefone,
              'endereco': 'Conta de colaborador',
              'documento_url': '',
              'tipo_conta': 'colaborador',
              'estado': 'pendente',
            })
            .select()
            .single();
        return _aprovarSolicitacaoEEnviarEmail(res['id'].toString());
      }

      throw StateError(
        'A criação de administradores ainda não está ativa na base de dados. '
        'Aplique a migração 202612011000_criar_utilizador_staff.sql '
        '(supabase db push ou SQL Editor) e tente novamente.',
      );
    }
  }

  bool _funcaoAindaNaoAplicada(PostgrestException e) {
    return e.code == 'PGRST202' ||
        e.code == '42883' ||
        e.message.contains('Could not find the function') ||
        e.message.contains('does not exist');
  }

  Future<void> _enviarEmailDefinicaoSenha(String email) async {
    if (!email.contains('@')) {
      throw StateError(
        'A conta foi criada, mas a base de dados devolveu um email inválido '
        '($email).',
      );
    }
    try {
      await enviarEmailDefinicaoSenha(email);
    } catch (error) {
      throw StateError(
        'A conta de $email foi criada, mas não foi possível enviar o email: '
        '${mensagemErroRecuperacao(error)}. '
        'A pessoa pode usar "Esqueci-me da password".',
      );
    }
  }

  Future<String> _aprovarSolicitacaoEEnviarEmail(String id) async {
    final supabase = Supabase.instance.client;
    final resultado = await supabase.rpc(
      'aprovar_cliente_seguro',
      params: {'p_solicitacao_id': id},
    );
    final identificador = resultado?.toString().trim() ?? '';
    await _carregarTudo();

    if (identificador.isEmpty) {
      throw StateError(
        'O pedido foi aprovado, mas a migração de configuração segura da senha '
        'ainda não está aplicada. Aplique a migração antes de aprovar outros pedidos.',
      );
    }

    // Contas de telefone devolvem o número (sem "@"): não há email para
    // enviar — a aprovação deixou a janela de 10 minutos aberta e o cliente é
    // levado a definir a password ao entrar com o número.
    if (!identificador.contains('@')) {
      return identificador;
    }

    try {
      await enviarEmailDefinicaoSenha(identificador);
    } catch (error) {
      throw StateError(
        'A conta foi aprovada, mas não foi possível enviar o email para '
        '$identificador: ${mensagemErroRecuperacao(error)}. '
        'O utilizador pode tentar "Esqueci-me da password".',
      );
    }

    return identificador;
  }

  // APROVAR/REJEITAR PEDIDO
  Future<void> _gerirSolicitacao(String id, bool aprovar) async {
    try {
      if (aprovar) {
        final identificador = await _aprovarSolicitacaoEEnviarEmail(id);
        final porTelefone = !identificador.contains('@');
        if (mounted) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Pedido aprovado'),
              content: Text(
                porTelefone
                    ? 'Conta criada para o número $identificador.\n\n'
                          'A autorização para definir a password está aberta '
                          'durante 10 minutos: o cliente entra com o número e '
                          'qualquer password (ou toca em "Esqueci-me da '
                          'password") e é levado diretamente a definir a nova '
                          'password. Se o tempo expirar, use o botão '
                          '"Permitir alterar password" no registo do cliente.'
                    : 'Conta criada para $identificador.\n\n'
                          'Enviámos um email para a pessoa definir a própria senha: pode '
                          'abrir o link ou introduzir o código de 6 dígitos em '
                          '"Esqueci-me da password" no ecrã de entrada.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
        }
      } else {
        await Supabase.instance.client
            .from('solicitacoes_adesao')
            .update({'estado': 'rejeitado'})
            .eq('id', id);
        await _carregarTudo();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: CoresApp.perigo),
      );
    }
  }

  // APAGAR REGISTO -> LIXEIRA (recuperável durante 30 dias)
  Future<void> _apagarRegisto(String tabela, String id) async {
    final etiqueta = rotuloEntidade(tabela).toLowerCase();
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Enviar $etiqueta para a lixeira?'),
        content: Text(
          'O registo sai da lista, mas fica guardado na lixeira durante '
          '${validadeLixeira.inDays} dias. Pode restaurá-lo nesse prazo e, '
          'depois disso, é eliminado definitivamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Enviar para a lixeira',
              style: TextStyle(color: CoresApp.perigo),
            ),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      await enviarParaLixeira(entidade: tabela, registoId: id);
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Registo enviado para a lixeira. Pode restaurá-lo durante '
            '${validadeLixeira.inDays} dias.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao apagar: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  // RESTAURAR / ELIMINAR DA LIXEIRA
  Future<void> _restaurarDaLixeira(ItemLixeira item) async {
    try {
      await restaurarDaLixeira(item.id);
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item.tipoTexto} restaurado com sucesso.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao restaurar: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Future<void> _eliminarDefinitivamente(ItemLixeira item) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar definitivamente?'),
        content: Text(
          '${item.tipoTexto} "${item.referencia}" será eliminado sem '
          'possibilidade de restauro.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Eliminar',
              style: TextStyle(color: CoresApp.perigo),
            ),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      await eliminarDaLixeira(item.id);
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registo eliminado definitivamente.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao eliminar: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Future<void> _limparLixeira() async {
    try {
      final total = await limparLixeiraExpirada();
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            total == 0
                ? 'Não há registos com o prazo terminado.'
                : '$total registo(s) eliminado(s) definitivamente.',
          ),
          backgroundColor: total == 0 ? CoresApp.aviso : CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao limpar a lixeira: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  // VER IMAGEM
  Future<void> _verImagem(
    String bucket,
    String? filePath,
    String titulo,
  ) async {
    if (filePath == null || filePath.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Imagem não encontrada.'),
          backgroundColor: CoresApp.aviso,
        ),
      );
      return;
    }
    try {
      final url = await Supabase.instance.client.storage
          .from(bucket)
          .createSignedUrl(filePath, 60);
      if (mounted) {
        showDialog(
          context: context,
          builder: (c) => Dialog(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppBar(
                  title: Text(titulo),
                  leading: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(c),
                  ),
                ),
                Flexible(child: Image.network(url, fit: BoxFit.contain)),
              ],
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao abrir imagem: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  String? _caminhoFotoContadorFatura(Map<String, dynamic> fatura) {
    final leituras = fatura['leituras'];
    if (leituras is Map) {
      final caminho = (leituras['foto_contador_url'] ?? '').toString().trim();
      if (caminho.isNotEmpty) return caminho;
    } else if (leituras is List && leituras.isNotEmpty) {
      final primeira = leituras.first;
      if (primeira is Map) {
        final caminho = (primeira['foto_contador_url'] ?? '').toString().trim();
        if (caminho.isNotEmpty) return caminho;
      }
    }
    final direto = (fatura['foto_contador_url'] ?? '').toString().trim();
    return direto.isEmpty ? null : direto;
  }

  Future<String?> _resolverFotoContadorFatura(
    Map<String, dynamic> fatura,
  ) async {
    final caminho = _caminhoFotoContadorFatura(fatura);
    if (caminho != null) return caminho;

    final leituraId = fatura['leitura_id'];
    if (leituraId == null) return null;
    try {
      final leitura = await Supabase.instance.client
          .from('leituras')
          .select('foto_contador_url')
          .eq('id', leituraId)
          .maybeSingle();
      final resolvido = (leitura?['foto_contador_url'] ?? '').toString().trim();
      return resolvido.isEmpty ? null : resolvido;
    } catch (_) {
      return null;
    }
  }

  Future<void> _verFotoContadorFatura(Map<String, dynamic> fatura) async {
    final caminho = await _resolverFotoContadorFatura(fatura);
    if (!mounted) return;
    final numero = (fatura['numero_fatura'] ?? '').toString().trim();
    await _verImagem(
      'contadores',
      caminho,
      numero.isEmpty ? 'Foto do contador' : 'Foto do contador · Fatura $numero',
    );
  }

  Future<void> _verFotoContadorComprovativo(
    Map<String, dynamic> comprovativo,
  ) async {
    final fatura = comprovativo['faturas'];
    if (fatura is! Map) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Leitura do contador não encontrada.')),
      );
      return;
    }
    final dadosFatura = Map<String, dynamic>.from(fatura);
    final caminho = await _resolverFotoContadorFatura(dadosFatura);
    if (!mounted) return;
    final numero = (dadosFatura['numero_fatura'] ?? '').toString().trim();
    await _verImagem(
      'contadores',
      caminho,
      numero.isEmpty ? 'Foto do contador' : 'Foto do contador · Fatura $numero',
    );
  }

  // VALIDAR PAGAMENTO
  Future<void> _validarPagamento(String comprovativoId, bool aprovado) async {
    try {
      await Supabase.instance.client.rpc(
        'validar_comprovativo',
        params: {
          'p_comprovativo_id': comprovativoId,
          'p_aprovado': aprovado,
          'p_motivo': aprovado ? null : 'Inválido',
        },
      );
      await _carregarTudo();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: CoresApp.perigo),
      );
    }
  }

  Future<void> _validarFaturaAnexada(String faturaId, bool aprovada) async {
    try {
      await Supabase.instance.client
          .from('faturas_anexadas')
          .update({'estado': aprovada ? 'aprovada' : 'rejeitada'})
          .eq('id', faturaId);
      await _carregarTudo();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao atualizar fatura: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Future<void> _validarFaturaSistema(String faturaId, bool aprovada) async {
    try {
      await Supabase.instance.client.rpc(
        'decidir_aprovacao_fatura',
        params: {'p_fatura_id': faturaId, 'p_aprovada': aprovada},
      );
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            aprovada
                ? 'Leitura aprovada e fatura emitida.'
                : 'Leitura rejeitada.',
          ),
          backgroundColor: aprovada ? CoresApp.sucesso : CoresApp.perigo,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao atualizar a fatura: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Future<void> _decidirEliminacao(String pedidoId, bool aprovado) async {
    final motivoController = TextEditingController();
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          aprovado ? 'Aprovar eliminação?' : 'Rejeitar pedido de eliminação?',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                aprovado
                    ? 'O registo será movido para a lixeira e poderá ser '
                          'restaurado durante ${validadeLixeira.inDays} dias.'
                    : 'O registo será mantido. Pode indicar o motivo da '
                          'rejeição (opcional).',
              ),
              if (!aprovado) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: motivoController,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Motivo da rejeição',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: aprovado ? CoresApp.sucesso : CoresApp.perigo,
            ),
            child: Text(aprovado ? 'Aprovar' : 'Rejeitar'),
          ),
        ],
      ),
    );

    if (confirmar != true) {
      motivoController.dispose();
      return;
    }

    try {
      await Supabase.instance.client.rpc(
        'decidir_eliminacao_registo',
        params: {
          'p_pedido_id': pedidoId,
          'p_aprovado': aprovado,
          'p_motivo': motivoController.text.trim().isEmpty
              ? null
              : motivoController.text.trim(),
        },
      );
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            aprovado ? 'Registo movido para a lixeira.' : 'Pedido rejeitado.',
          ),
          backgroundColor: aprovado ? CoresApp.sucesso : CoresApp.aviso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: CoresApp.perigo),
      );
    } finally {
      motivoController.dispose();
    }
  }

  // AUTORIZAR ALTERAÇÃO DE PASSWORD (10 minutos)
  Future<void> _permitirAlteracaoPasswordNoCliente({
    required String profileId,
    required String nome,
    required String identificador,
  }) async {
    final autorizado = await permitirAlteracaoPasswordCliente(
      context: context,
      profileId: profileId,
      nome: nome,
      identificador: identificador,
    );
    if (autorizado && mounted) await _carregarTudo();
  }

  /// Hora no formato HH:mm, usada nas mensagens de autorização.
  String _horaCurta(DateTime data) {
    final hora = data.hour.toString().padLeft(2, '0');
    final minuto = data.minute.toString().padLeft(2, '0');
    return '$hora:$minuto';
  }

  // PAUSAR / REATIVAR CONTA INDIVIDUAL
  Future<void> _alternarPausaConta({
    required String profileId,
    required String nome,
    required bool pausado,
  }) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(pausado ? 'Reativar conta?' : 'Pausar conta?'),
        content: Text(
          pausado
              ? 'O acesso de "$nome" será restaurado. A pessoa poderá voltar '
                    'a iniciar sessão e a usar os dados da empresa.'
              : 'A conta "$nome" ficará temporariamente sem acesso. O login '
                    'será bloqueado, mas os dados e o histórico são mantidos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(pausado ? 'Reativar' : 'Pausar acesso'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await Supabase.instance.client.rpc(
        'alterar_pausa_conta',
        params: {'p_profile_id': profileId, 'p_pausado': !pausado},
      );
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            pausado
                ? 'A conta de $nome foi reativada.'
                : 'A conta de $nome foi pausada.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Erro ao alterar o acesso: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  // EDITAR CLIENTES E CONTAS DA EQUIPA
  Future<void> _editarCliente(Map<String, dynamic> cliente) async {
    final profile = cliente['profiles'] is Map
        ? Map<String, dynamic>.from(cliente['profiles'] as Map)
        : <String, dynamic>{};
    final nome = cliente['nome']?.toString().trim().isNotEmpty == true
        ? cliente['nome'].toString().trim()
        : (profile['nome'] ?? '').toString();
    final email = cliente['email']?.toString().trim().isNotEmpty == true
        ? cliente['email'].toString().trim()
        : (profile['email'] ?? '').toString();

    final dados = await showDialog<AlteracaoDados>(
      context: context,
      builder: (dialogContext) => EditarRegistoDialog(
        titulo: 'Editar cliente ${cliente['codigo_cliente'] ?? ''}'.trim(),
        nome: nome,
        email: email,
        telefone: (profile['telefone'] ?? '').toString(),
        endereco: (cliente['endereco'] ?? '').toString(),
        leituraInicial: lerLeituraInicial(cliente['leitura_inicial']),
        mostrarEndereco: true,
        mostrarLeituraInicial: true,
      ),
    );
    if (dados == null || !mounted) return;

    await _enviarAlteracao(
      entidade: 'clientes',
      registoId: cliente['id'].toString(),
      dados: dados,
      incluirEndereco: true,
      incluirLeituraInicial: true,
    );
  }

  Future<void> _editarMembro(Map<String, dynamic> perfil) async {
    final dados = await showDialog<AlteracaoDados>(
      context: context,
      builder: (dialogContext) => EditarRegistoDialog(
        titulo: 'Editar conta',
        nome: (perfil['nome'] ?? '').toString(),
        email: (perfil['email'] ?? '').toString(),
        telefone: (perfil['telefone'] ?? '').toString(),
        role: (perfil['role'] ?? 'colaborador').toString(),
        mostrarPerfil: true,
      ),
    );
    if (dados == null || !mounted) return;

    await _enviarAlteracao(
      entidade: 'profiles',
      registoId: perfil['id'].toString(),
      dados: dados,
      incluirPerfil: true,
    );
  }

  Future<void> _enviarAlteracao({
    required String entidade,
    required String registoId,
    required AlteracaoDados dados,
    bool incluirEndereco = false,
    bool incluirPerfil = false,
    bool incluirLeituraInicial = false,
  }) async {
    final novos = dados.paraMapa(
      incluirEndereco: incluirEndereco,
      incluirPerfil: incluirPerfil,
      incluirLeituraInicial: incluirLeituraInicial,
    );
    if (novos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nenhum dado para alterar.'),
          backgroundColor: CoresApp.aviso,
        ),
      );
      return;
    }

    try {
      await pedirAlteracaoRegisto(
        entidade: entidade,
        registoId: registoId,
        dadosNovos: novos,
        motivo: dados.motivo,
      );
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Dados atualizados. A alteração ficou registada.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao guardar: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  // APROVAR/REJEITAR PEDIDO DE ALTERAÇÃO
  Future<void> _decidirAlteracao(
    PedidoConsolidado pedido,
    bool aprovado,
  ) async {
    final motivoController = TextEditingController();
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          aprovado ? 'Aprovar alteração?' : 'Rejeitar pedido de alteração?',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                aprovado
                    ? 'As alterações de ${pedido.referencia} passam a valer '
                          'imediatamente.'
                    : 'Os dados atuais ficam como estão. Pode indicar o motivo '
                          '(opcional).',
              ),
              if (pedido.alteracoesPropostas.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final alteracao in pedido.alteracoesPropostas)
                  Text('• ${alteracao.key}: ${alteracao.value}'),
              ],
              if (!aprovado) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: motivoController,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Motivo da rejeição',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: aprovado ? CoresApp.sucesso : CoresApp.perigo,
            ),
            child: Text(aprovado ? 'Aprovar' : 'Rejeitar'),
          ),
        ],
      ),
    );

    if (confirmar != true) {
      motivoController.dispose();
      return;
    }

    try {
      await decidirPedidoAlteracao(
        pedidoId: pedido.id,
        aprovado: aprovado,
        motivo: motivoController.text.trim(),
      );
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            aprovado ? 'Alteração aprovada.' : 'Pedido de alteração rejeitado.',
          ),
          backgroundColor: aprovado ? CoresApp.sucesso : CoresApp.aviso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      motivoController.dispose();
    }
  }

  // DETALHES DE UM PEDIDO
  Future<void> _abrirDetalhesPedido(PedidoConsolidado pedido) {
    final detalhes = pedido.detalhes;
    final endereco = detalhes['endereco']?.toString();
    final telefone = detalhes['telefone']?.toString();
    final documento = detalhes['documento_url']?.toString();

    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final screenSize = MediaQuery.sizeOf(dialogContext);
        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: math.min(screenSize.width - 32, 900),
            height: math.min(screenSize.height - 32, 760),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${pedido.tipoAcao}: ${pedido.referencia}',
                          style: Theme.of(dialogContext).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fechar',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _linhaDetalhe('Categoria', pedido.categoria.rotulo),
                        _linhaDetalhe(
                          'Estado',
                          rotuloEstadoPedido(pedido.estado),
                        ),
                        _linhaDetalhe(
                          'Iniciado por',
                          '${pedido.nomeSolicitante.isEmpty ? 'Utilizador' : pedido.nomeSolicitante}'
                              ' (${pedido.perfilSolicitante})',
                        ),
                        if (pedido.emailSolicitante.isNotEmpty)
                          _linhaDetalhe('Email', pedido.emailSolicitante),
                        if (telefone != null && telefone.trim().isNotEmpty)
                          _linhaDetalhe('Telefone', telefone),
                        if (endereco != null && endereco.trim().isNotEmpty)
                          _linhaDetalhe('Endereço', endereco),
                        _linhaDetalhe('Iniciado em', pedido.iniciadoTexto),
                        _linhaDetalhe('Concluído em', pedido.concluidoTexto),
                        _linhaDetalhe('Concluído por', pedido.quemTerminou),
                        if (pedido.motivoSolicitacao?.trim().isNotEmpty == true)
                          _linhaDetalhe(
                            'Motivo do pedido',
                            pedido.motivoSolicitacao!,
                          ),
                        if (pedido.motivoDecisao?.trim().isNotEmpty == true)
                          _linhaDetalhe('Justificação', pedido.motivoDecisao!),
                        if (pedido.alteracoesPropostas.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Alterações pedidas',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          for (final alteracao in pedido.alteracoesPropostas)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${alteracao.key}: ${alteracao.value}',
                              ),
                            ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          'Registo: ${pedido.entidade} · ${pedido.id}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: CoresApp.tintaSuave,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    children: [
                      if (documento != null && documento.trim().isNotEmpty)
                        TextButton.icon(
                          onPressed: () => _verImagem(
                            'documentos',
                            documento,
                            'Documento de ${pedido.referencia}',
                          ),
                          icon: const Icon(Icons.file_present),
                          label: const Text('Ver documento'),
                        ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Fechar'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _linhaDetalhe(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: DefaultTextStyle.of(context).style,
          children: [
            TextSpan(
              text: '$etiqueta: ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(text: valor),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: GotaCarregamento(mensagem: 'A carregar o dashboard...'),
      );
    }

    return DefaultTabController(
      length: 7,
      child: Column(
        children: [
          // AÇÕES RÁPIDAS: criar cliente, colaborador ou administrador.
          // Ficam numa única linha rolável para a lista ganhar altura.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: _limiteAtingido('clientes', 'max_clientes')
                        ? null
                        : () => _criarContaRapida('client'),
                    icon: const Icon(Icons.person_add, size: 18),
                    label: const Text('Novo Cliente'),
                    style: _estiloAcaoRapida(CoresApp.azul),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed:
                        _limiteAtingido('colaboradores', 'max_colaboradores')
                        ? null
                        : () => _criarContaRapida('colaborador'),
                    icon: const Icon(Icons.engineering, size: 18),
                    label: const Text('Novo Colaborador'),
                    style: _estiloAcaoRapida(CoresApp.azulForte),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed:
                        _limiteAtingido(
                          'administradores',
                          'max_administradores',
                        )
                        ? null
                        : () => _criarContaRapida('admin'),
                    icon: const Icon(Icons.admin_panel_settings, size: 18),
                    label: const Text('Novo Administrador'),
                    style: _estiloAcaoRapida(CoresApp.marinho),
                  ),
                ],
              ),
            ),
          ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(
                text:
                    'Pedidos (${_pedidosConsolidados.where((p) => p.pendente).length})',
                icon: const Icon(Icons.inbox),
              ),
              const Tab(text: 'Clientes', icon: Icon(Icons.people)),
              Tab(
                text: 'Equipa (${_equipa.length})',
                icon: const Icon(Icons.badge),
              ),
              const Tab(text: 'Pagamentos', icon: Icon(Icons.payment)),
              Tab(
                text:
                    'Lixeira (${_lixeira.where((item) => item['estado'] == 'na_lixeira').length})',
                icon: const Icon(Icons.delete_sweep),
              ),
              const Tab(text: 'Relatórios', icon: Icon(Icons.bar_chart)),
              const Tab(text: 'Tarifas', icon: Icon(Icons.price_change)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildPainelPedidos(),
                _buildListaClientes(),
                _buildPainelEquipa(),
                _buildPainelFaturas(),
                _buildPainelLixeira(),
                _buildPainelRelatorios(),
                _buildPainelTarifas(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // PAINEL DE PEDIDOS (adesões, edições e eliminações)
  Widget _buildPainelPedidos() {
    final pesquisa = _pesquisaPedidos.text.trim().toLowerCase();
    final todos = _pedidosConsolidados;

    List<PedidoConsolidado> filtrar(CategoriaPedido? categoria) {
      return todos.where((pedido) {
        if (categoria != null && pedido.categoria != categoria) return false;
        if (pesquisa.isEmpty) return true;
        return pedido.referencia.toLowerCase().contains(pesquisa) ||
            pedido.nomeSolicitante.toLowerCase().contains(pesquisa) ||
            pedido.emailSolicitante.toLowerCase().contains(pesquisa) ||
            pedido.tipoAcao.toLowerCase().contains(pesquisa) ||
            rotuloEstadoPedido(pedido.estado).toLowerCase().contains(pesquisa);
      }).toList();
    }

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          _campoPesquisa(_pesquisaPedidos, 'Pesquisar pedidos'),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Adesões'),
              Tab(text: 'Edições'),
              Tab(text: 'Eliminações'),
              Tab(text: 'Todos'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _listaPedidos(filtrar(CategoriaPedido.adesao), 'adesão'),
                _listaPedidos(filtrar(CategoriaPedido.edicao), 'edição'),
                _listaPedidos(
                  filtrar(CategoriaPedido.eliminacao),
                  'eliminação',
                ),
                _listaPedidos(filtrar(null), 'pedido'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _listaPedidos(List<PedidoConsolidado> pedidos, String singular) {
    if (pedidos.isEmpty) {
      return Center(
        child: Text(
          _pedidosConsolidados.isEmpty
              ? 'Nenhum pedido de $singular.'
              : 'Nenhum pedido corresponde à pesquisa.',
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: pedidos.length,
      itemBuilder: (context, index) => _cartaoPedido(pedidos[index]),
    );
  }

  Color _corEstadoPedido(String estado) {
    return switch (estado.trim().toLowerCase()) {
      'pendente' => CoresApp.aviso,
      'aprovado' || 'aprovada' || 'aplicado' => CoresApp.sucesso,
      'rejeitado' || 'rejeitada' => CoresApp.perigo,
      _ => CoresApp.tintaSuave,
    };
  }

  IconData _iconePedido(CategoriaPedido categoria) {
    return switch (categoria) {
      CategoriaPedido.adesao => Icons.person_add,
      CategoriaPedido.edicao => Icons.edit_note,
      CategoriaPedido.eliminacao => Icons.delete_outline,
    };
  }

  Widget _cartaoPedido(PedidoConsolidado pedido) {
    final cor = _corEstadoPedido(pedido.estado);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_iconePedido(pedido.categoria), color: CoresApp.azul),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pedido.referencia,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        pedido.tipoAcao,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: CoresApp.tintaSuave,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SeloEstado(texto: rotuloEstadoPedido(pedido.estado), cor: cor),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Iniciado por ${pedido.nomeSolicitante.isEmpty ? 'Utilizador' : pedido.nomeSolicitante}'
              ' · ${pedido.perfilSolicitante} · ${pedido.iniciadoTexto}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 2),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => _abrirDetalhesPedido(pedido),
                  icon: const Icon(Icons.info_outline),
                  label: const Text('Detalhes'),
                ),
                if (pedido.pendente) ...[
                  TextButton(
                    onPressed: () => _decidirPedido(pedido, false),
                    style: TextButton.styleFrom(
                      foregroundColor: CoresApp.perigo,
                    ),
                    child: const Text('Rejeitar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _decidirPedido(pedido, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: CoresApp.sucesso,
                    ),
                    child: const Text('Aprovar'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _decidirPedido(PedidoConsolidado pedido, bool aprovado) {
    return switch (pedido.categoria) {
      CategoriaPedido.adesao => _gerirSolicitacao(pedido.id, aprovado),
      CategoriaPedido.edicao => _decidirAlteracao(pedido, aprovado),
      CategoriaPedido.eliminacao => _decidirEliminacao(pedido.id, aprovado),
    };
  }

  // PAINEL DA EQUIPA (administradores e colaboradores)
  Widget _buildPainelEquipa() {
    if (_equipa.isEmpty) {
      return const Center(
        child: Text('Nenhum administrador ou colaborador registado.'),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _equipa.length,
      itemBuilder: (context, index) {
        final perfil = _equipa[index];
        final nome = (perfil['nome'] ?? '').toString().trim();
        final email = (perfil['email'] ?? '').toString().trim();
        final telefone = (perfil['telefone'] ?? '').toString().trim();
        final role = (perfil['role'] ?? '').toString();
        final admin = role == 'admin';
        final pausado = perfil['pausado'] == true;
        final profileId = perfil['id']?.toString();
        final nomeConta = nome.isEmpty ? 'Sem nome' : nome;

        return Card(
          child: ListTile(
            leading: Icon(
              admin ? Icons.admin_panel_settings : Icons.engineering,
              color: admin ? CoresApp.azulForte : CoresApp.azulClaro,
              size: 36,
            ),
            title: Text(
              nomeConta,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pausado
                      ? '${rotuloPerfil(role)} · acesso pausado'
                      : rotuloPerfil(role),
                  style: TextStyle(
                    color: pausado ? CoresApp.aviso : null,
                    fontWeight: pausado ? FontWeight.w600 : null,
                  ),
                ),
                if (email.isNotEmpty) Text('Email: $email'),
                if (telefone.isNotEmpty) Text('Tel: $telefone'),
                if (perfil['created_at'] != null)
                  Text(
                    'Conta criada em ${formatarDataHora(perfil['created_at'])}',
                  ),
              ],
            ),
            trailing: admin
                ? const Tooltip(
                    message:
                        'A gestão de contas de administrador é do programador.',
                    child: Icon(Icons.lock_outline),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (profileId != null)
                        IconButton(
                          tooltip: pausado
                              ? 'Reativar acesso'
                              : 'Pausar acesso',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            pausado
                                ? Icons.play_circle_outline
                                : Icons.pause_circle_outline,
                            color: pausado ? CoresApp.sucesso : CoresApp.aviso,
                          ),
                          onPressed: () => _alternarPausaConta(
                            profileId: profileId,
                            nome: nomeConta,
                            pausado: pausado,
                          ),
                        ),
                      IconButton(
                        tooltip: 'Editar conta',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit, color: CoresApp.azul),
                        onPressed: () => _editarMembro(perfil),
                      ),
                      IconButton(
                        tooltip: 'Enviar conta para a lixeira',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete, color: CoresApp.perigo),
                        onPressed: () =>
                            _apagarRegisto('profiles', perfil['id'].toString()),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  // PAINEL DA LIXEIRA (registos recuperáveis durante 30 dias)
  Widget _buildPainelLixeira() {
    final itens = _lixeira.map(ItemLixeira.deLinha).toList();
    final naLixeira = itens.where((item) => item.naLixeira).toList();
    final historico = itens.where((item) => !item.naLixeira).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Os registos apagados ficam ${validadeLixeira.inDays} dias na '
                  'lixeira e podem ser restaurados nesse prazo.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: CoresApp.tintaSuave,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _limparLixeira,
                icon: const Icon(Icons.cleaning_services),
                label: const Text('Limpar expirados'),
              ),
            ],
          ),
        ),
        Expanded(
          child: itens.isEmpty
              ? const Center(child: Text('A lixeira está vazia.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (naLixeira.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text('Nenhum registo recuperável na lixeira.'),
                      ),
                    for (final item in naLixeira) _cartaoLixeira(item),
                    if (historico.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Histórico',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      for (final item in historico) _cartaoLixeira(item),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _cartaoLixeira(ItemLixeira item) {
    final expirada = lixeiraExpirada(item.expiraEm);

    return Card(
      child: ListTile(
        leading: Icon(
          expirada ? Icons.delete_forever : Icons.restore_from_trash,
          color: expirada ? CoresApp.tintaSuave : CoresApp.aviso,
        ),
        title: Text(
          item.referencia,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${item.tipoTexto} · ${rotuloEstadoPedido(item.estado)}'),
            Text('Apagado em ${item.eliminadoTexto}'),
            if (item.motivo?.trim().isNotEmpty == true)
              Text('Motivo: ${item.motivo}'),
            Text(
              item.validadeTexto,
              style: TextStyle(
                color: item.podeRestaurar
                    ? CoresApp.sucesso
                    : CoresApp.tintaSuave,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        isThreeLine: true,
        trailing: item.naLixeira
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.podeRestaurar)
                    TextButton.icon(
                      onPressed: () => _restaurarDaLixeira(item),
                      icon: const Icon(Icons.restore, color: CoresApp.sucesso),
                      label: const Text('Restaurar'),
                    ),
                  IconButton(
                    tooltip: 'Eliminar definitivamente',
                    icon: const Icon(
                      Icons.delete_forever,
                      color: CoresApp.perigo,
                    ),
                    onPressed: () => _eliminarDefinitivamente(item),
                  ),
                ],
              )
            : null,
      ),
    );
  }

  Widget _buildListaClientes() {
    final pesquisa = _pesquisaClientes.text.trim().toLowerCase();
    final clientes = _clientes.where((cliente) {
      final profile = cliente['profiles'] ?? {};
      return _corresponde(cliente['nome'], pesquisa) ||
          _corresponde(cliente['email'], pesquisa) ||
          _corresponde(cliente['codigo_cliente'], pesquisa) ||
          _corresponde(cliente['endereco'], pesquisa) ||
          _corresponde(profile['nome'], pesquisa) ||
          _corresponde(profile['email'], pesquisa) ||
          _corresponde(profile['telefone'], pesquisa);
    }).toList();

    return Column(
      children: [
        _campoPesquisa(_pesquisaClientes, 'Pesquisar clientes'),
        Expanded(
          child: clientes.isEmpty
              ? Center(
                  child: Text(
                    _clientes.isEmpty
                        ? 'Nenhum cliente registado.'
                        : 'Nenhum cliente corresponde à pesquisa.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: clientes.length,
                  itemBuilder: (context, index) {
                    final cli = clientes[index];
                    final profile = cli['profiles'] ?? {};
                    final nome =
                        cli['nome']?.toString().trim().isNotEmpty == true
                        ? cli['nome'].toString().trim()
                        : profile['nome']?.toString() ?? 'Sem nome';
                    final email =
                        cli['email']?.toString().trim().isNotEmpty == true
                        ? cli['email'].toString().trim()
                        : profile['email']?.toString() ?? '';
                    final profileId = profile['id']?.toString();
                    final pausado = profile['pausado'] == true;
                    final metodoLogin =
                        profile['metodo_login']?.toString() ?? 'email';
                    final inicioAutorizacao = lerDataHoraResposta(
                      profile['password_alteracao_solicitada_em'],
                    );
                    final autorizacaoAtiva = alteracaoPasswordAtiva(
                      inicioAutorizacao,
                    );
                    final expiraAutorizacao = expiraAlteracaoPasswordEm(
                      inicioAutorizacao,
                    );
                    final identificadorCliente = metodoLogin == 'telefone'
                        ? (profile['telefone'] ?? '').toString()
                        : email;
                    return Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.person,
                          color: CoresApp.azul,
                          size: 40,
                        ),
                        title: Text(
                          nome,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Código: ${cli['codigo_cliente']}'),
                            Text('Tel: ${profile['telefone'] ?? 'N/A'}'),
                            Text('Endereço: ${cli['endereco']}'),
                            if (email.isNotEmpty) Text('Email: $email'),
                            if (metodoLogin == 'telefone')
                              Text(
                                'Entra com o telefone: '
                                '${profile['telefone'] ?? 'N/A'}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            if (autorizacaoAtiva && expiraAutorizacao != null)
                              Text(
                                'Alteração de password autorizada até às '
                                '${_horaCurta(expiraAutorizacao)}',
                                style: const TextStyle(
                                  color: CoresApp.sucesso,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            Text(
                              'Leitura inicial: '
                              '${switch (lerLeituraInicial(cli['leitura_inicial'])) {
                                null => 'por indicar',
                                final valor => formatarMetrosCubicos(valor),
                              }}',
                            ),
                            if (pausado)
                              const Text(
                                'Acesso pausado',
                                style: TextStyle(
                                  color: CoresApp.aviso,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (profileId != null)
                              IconButton(
                                tooltip: 'Permitir alterar password (10 min)',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.key_rounded,
                                  color: CoresApp.marinho,
                                ),
                                onPressed: () =>
                                    _permitirAlteracaoPasswordNoCliente(
                                      profileId: profileId,
                                      nome: nome,
                                      identificador: identificadorCliente,
                                    ),
                              ),
                            if (profileId != null)
                              IconButton(
                                tooltip: pausado
                                    ? 'Reativar acesso'
                                    : 'Pausar acesso',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  pausado
                                      ? Icons.play_circle_outline
                                      : Icons.pause_circle_outline,
                                  color: pausado
                                      ? CoresApp.sucesso
                                      : CoresApp.aviso,
                                ),
                                onPressed: () => _alternarPausaConta(
                                  profileId: profileId,
                                  nome: nome,
                                  pausado: pausado,
                                ),
                              ),
                            IconButton(
                              tooltip: 'Editar cliente e leitura inicial',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(
                                Icons.edit,
                                color: CoresApp.azul,
                              ),
                              onPressed: () => _editarCliente(cli),
                            ),
                            IconButton(
                              tooltip: 'Enviar cliente para a lixeira',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(
                                Icons.delete,
                                color: CoresApp.perigo,
                              ),
                              onPressed: () =>
                                  _apagarRegisto('clientes', cli['id']),
                            ),
                          ],
                        ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => GestaoClienteColaboradorPage(
                                clienteId: cli['id'].toString(),
                                nomeCliente: nome,
                                permitirEdicaoDireta: true,
                              ),
                            ),
                          );
                          if (mounted) await _carregarTudo();
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // PAINEL DE TARIFAS (preço por m³ e valor mínimo da fatura)
  Widget _buildPainelTarifas() {
    final tarifa = _tarifa;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.water_drop, color: CoresApp.azul),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tarifa da água em vigor',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  tarifa.precoFormatado,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: CoresApp.azul,
                  ),
                ),
                const Text('por metro cúbico (m³)'),
                const SizedBox(height: 12),
                Text('Valor mínimo da fatura: ${tarifa.minimoFormatado}'),
                Text('Vigente desde: ${_dataTarifaTexto(tarifa.vigenteDesde)}'),
                if (tarifa.nome.trim().isNotEmpty) Text('Nome: ${tarifa.nome}'),
                if (!tarifa.configurada)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Esta empresa ainda não tem tarifa registada; está a ser '
                      'usada a tarifa padrão. Altere a tarifa para guardar os '
                      'valores da empresa.',
                      style: TextStyle(color: CoresApp.aviso, fontSize: 12),
                    ),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: FilledButton.icon(
                      onPressed: _editarTarifa,
                      icon: const Icon(Icons.edit),
                      label: const Text('Alterar tarifa'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _cartaoRegraTarifa(tarifa),
        const SizedBox(height: 12),
        _cartaoSimuladorTarifa(tarifa),
      ],
    );
  }

  String _dataTarifaTexto(DateTime? data) {
    if (data == null) return 'por definir';
    return DateFormat('dd/MM/yyyy').format(data);
  }

  Widget _tituloCartao(IconData icone, String titulo) {
    return Row(
      children: [
        Icon(icone, color: CoresApp.tintaSuave),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            titulo,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  /// Explica a regra em vigor, com o exemplo do operador.
  Widget _cartaoRegraTarifa(TarifaAgua tarifa) {
    final exemplo = calcularLeitura(
      leituraAnterior: 10,
      leituraAtual: 25,
      tarifa: tarifa,
    );
    final minimo = calcularLeitura(
      leituraAnterior: 0,
      leituraAtual: 2,
      tarifa: tarifa,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _tituloCartao(Icons.rule, 'Como se calcula a fatura'),
            const SizedBox(height: 8),
            const Text('1. Consumo = leitura atual − leitura anterior.'),
            Text('2. Valor do consumo = consumo × ${tarifa.precoFormatado}.'),
            Text(
              '3. Se o valor do consumo for inferior a '
              '${tarifa.minimoFormatado}, a fatura fica em '
              '${tarifa.minimoFormatado}.',
            ),
            const Divider(height: 20),
            if (exemplo != null)
              Text(
                'Exemplo: leitura anterior 10 m³ e atual 25 m³ → '
                '${exemplo.consumoFormatado} × ${tarifa.precoFormatado} = '
                '${exemplo.valorFaturaFormatado}.',
              ),
            if (minimo != null)
              Text(
                'Consumo pequeno: 2 m³ → ${minimo.valorConsumoFormatado}, '
                'pelo que a fatura fica em '
                '${minimo.valorFaturaFormatado} (valor mínimo).',
              ),
            const SizedBox(height: 8),
            const Text(
              'As faturas já emitidas não são recalculadas.',
              style: TextStyle(fontSize: 12, color: CoresApp.tintaSuave),
            ),
          ],
        ),
      ),
    );
  }

  Widget _linhaValorTarifa(
    String etiqueta,
    String valor, {
    bool forte = false,
  }) {
    final estilo = TextStyle(
      fontWeight: forte ? FontWeight.bold : FontWeight.normal,
      fontSize: forte ? 16 : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(etiqueta, style: estilo)),
          const SizedBox(width: 8),
          Text(valor, style: estilo, textAlign: TextAlign.right),
        ],
      ),
    );
  }

  /// Simulador com a tarifa em vigor, para o administrador confirmar a regra.
  Widget _cartaoSimuladorTarifa(TarifaAgua tarifa) {
    final anterior = parseMznAmount(_simularAnterior.text);
    final atual = parseMznAmount(_simularAtual.text);
    final invalido =
        (_simularAnterior.text.trim().isNotEmpty && anterior == null) ||
        (_simularAtual.text.trim().isNotEmpty && atual == null);
    final calculo = anterior == null || atual == null
        ? null
        : calcularLeitura(
            leituraAnterior: anterior,
            leituraAtual: atual,
            tarifa: tarifa,
          );
    final erro = anterior == null || atual == null
        ? null
        : validarLeituras(leituraAnterior: anterior, leituraAtual: atual);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _tituloCartao(Icons.calculate_outlined, 'Simulador da fatura'),
            const SizedBox(height: 4),
            const Text(
              'Introduza duas leituras para ver o consumo e o valor.',
              style: TextStyle(fontSize: 12, color: CoresApp.tintaSuave),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _simularAnterior,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Leitura anterior',
                      suffixText: 'm³',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _simularAtual,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Leitura atual',
                      suffixText: 'm³',
                    ),
                  ),
                ),
              ],
            ),
            if (invalido)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Use apenas números nas leituras.',
                  style: TextStyle(color: CoresApp.aviso, fontSize: 12),
                ),
              ),
            if (erro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  erro,
                  style: const TextStyle(color: CoresApp.perigo, fontSize: 12),
                ),
              ),
            if (calculo != null) ...[
              const Divider(height: 20),
              _linhaValorTarifa('Consumo', calculo.consumoFormatado),
              _linhaValorTarifa(
                'Valor do consumo',
                calculo.valorConsumoFormatado,
              ),
              if (calculo.minimoAplicado)
                _linhaValorTarifa(
                  'Valor mínimo aplicado',
                  calculo.valorFaturaFormatado,
                ),
              const Divider(height: 20),
              _linhaValorTarifa(
                'Valor a faturar',
                calculo.valorFaturaFormatado,
                forte: true,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Diálogo para alterar o preço por m³ e o valor mínimo da empresa.
  Future<void> _editarTarifa() async {
    final precoController = TextEditingController(
      text: _tarifa.precoPorM3.toStringAsFixed(2).replaceAll('.', ','),
    );
    final minimoController = TextEditingController(
      text: _tarifa.valorMinimo.toStringAsFixed(2).replaceAll('.', ','),
    );
    final nomeController = TextEditingController(text: _tarifa.nome);

    final dados = await showDialog<({double preco, double minimo, String nome})>(
      context: context,
      builder: (dialogContext) {
        String? erro;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Tarifa da água'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'A nova tarifa aplica-se às leituras registadas a partir de '
                    'agora. As faturas já emitidas não são alteradas.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: precoController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Preço por m³ (MZN)',
                      helperText: 'Ex.: 65',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: minimoController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Valor mínimo da fatura (MZN)',
                      helperText: 'Ex.: 365',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nomeController,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Nome da tarifa (opcional)',
                    ),
                  ),
                  if (erro != null)
                    Text(
                      erro!,
                      style: const TextStyle(
                        color: CoresApp.perigo,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  final preco = parseMznAmount(precoController.text);
                  final minimo = parseMznAmount(minimoController.text);
                  if (preco == null || preco <= 0) {
                    setDialogState(
                      () => erro = 'Indique um preço por m³ maior que zero.',
                    );
                    return;
                  }
                  if (minimo == null || minimo < 0) {
                    setDialogState(
                      () => erro =
                          'Indique um valor mínimo igual ou superior a zero.',
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, (
                    preco: preco,
                    minimo: minimo,
                    nome: nomeController.text.trim(),
                  ));
                },
                child: const Text('Guardar'),
              ),
            ],
          ),
        );
      },
    );

    if (dados == null || !mounted) {
      precoController.dispose();
      minimoController.dispose();
      nomeController.dispose();
      return;
    }

    try {
      await definirTarifaAtiva(
        precoPorM3: dados.preco,
        valorMinimo: dados.minimo,
        nome: dados.nome.isEmpty ? null : dados.nome,
      );
      if (!mounted) return;
      await _carregarTudo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Tarifa atualizada: ${formatarMzn(dados.preco)} por m³ · mínimo '
            '${formatarMzn(dados.minimo)}.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      final mensagem = e.message.trim();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _funcaoAindaNaoAplicada(e)
                ? 'A migração 202612111100_tarifa_minimo_e_calculo_leitura.sql '
                      'ainda não está aplicada na base de dados.'
                : 'Erro ao guardar a tarifa: '
                      '${mensagem.isEmpty ? e.toString() : mensagem}',
          ),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao guardar a tarifa: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      precoController.dispose();
      minimoController.dispose();
      nomeController.dispose();
    }
  }

  Widget _buildListaComprovativos() {
    final pesquisa = _pesquisaFaturas.text.trim().toLowerCase();
    final comprovativos = _comprovativos.where((comp) {
      final fatura = comp['faturas'] ?? {};
      final cliente = fatura['clientes'];
      final data = _textoData(comp['data_upload']);
      return _estaNoPeriodo(comp['data_upload'], _filtroDataFaturas) &&
          (_corresponde(fatura['numero_fatura'], pesquisa) ||
              _corresponde(comp['estado'], pesquisa) ||
              _textoCliente(cliente).contains(pesquisa) ||
              data.contains(pesquisa));
    }).toList();
    final count = pesquisa.isNotEmpty
        ? comprovativos.length
        : _comprovativosVisiveis.clamp(0, comprovativos.length).toInt();
    final mostrados = comprovativos.take(count).toList();

    return Column(
      children: [
        Expanded(
          child: mostrados.isEmpty
              ? Center(
                  child: Text(
                    _comprovativos.isEmpty
                        ? 'Nenhum comprovativo.'
                        : 'Nenhum comprovativo corresponde à pesquisa.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount:
                      mostrados.length + (count < comprovativos.length ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == mostrados.length) {
                      return TextButton(
                        onPressed: () =>
                            setState(() => _comprovativosVisiveis += 10),
                        child: const Text('Ver comprovativos mais antigos'),
                      );
                    }

                    final comp = mostrados[index];
                    final fatura = comp['faturas'] is Map
                        ? Map<String, dynamic>.from(comp['faturas'] as Map)
                        : <String, dynamic>{};
                    final cliente = fatura['clientes'];
                    final estado = comp['estado'];
                    final formatoMoeda = NumberFormat.simpleCurrency(
                      locale: 'pt_MZ',
                      name: 'MZN',
                    );
                    final numeroFatura = (fatura['numero_fatura'] ?? '—')
                        .toString();
                    final nomeCliente = cliente is Map
                        ? (cliente['nome'] ?? cliente['email'] ?? 'Cliente')
                        : 'Cliente';
                    final temComprovativo = (comp['ficheiro_url'] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty;
                    final temContador =
                        _caminhoFotoContadorFatura(fatura) != null ||
                        fatura['leitura_id'] != null;

                    return CartaoDetalhesFatura(
                      detalhe: DetalheFatura(
                        numero: numeroFatura,
                        estadoRotulo: _rotuloEstadoPagamento(estado),
                        corEstado: _corEstadoPagamento(estado),
                        valorFormatado: formatoMoeda.format(
                          fatura['valor'] ?? 0,
                        ),
                        cliente: nomeCliente.toString(),
                        email: _campoTextoMapa(cliente, 'email'),
                        codigoCliente: _campoTextoMapa(
                          cliente,
                          'codigo_cliente',
                        ),
                        consumo: _consumoFormatado(fatura['consumo']),
                        dataReferenciaRotulo: 'Fatura emitida em',
                        dataReferencia: fatura['data_emissao'] == null
                            ? null
                            : _dataFormatada(fatura['data_emissao']),
                        vencimento: fatura['data_vencimento'] == null
                            ? null
                            : _dataCurta(fatura['data_vencimento']),
                        origemRotulo: 'Pagamento',
                        origem:
                            'Comprovativo enviado em '
                            '${_dataFormatada(comp['data_upload'])}',
                        icone: Icons.payment_rounded,
                        fotoContadorDisponivel: temContador,
                        aoVerFotoContador: temContador
                            ? () => _verFotoContadorComprovativo(comp)
                            : null,
                        fotoFaturaDisponivel: temComprovativo,
                        rotuloFotoFatura: 'Comprovativo',
                        aoVerFotoFatura: temComprovativo
                            ? () => _verImagem(
                                'comprovativos',
                                comp['ficheiro_url'],
                                'Comprovativo · Fatura $numeroFatura',
                              )
                            : null,
                        acoes: estado == 'pendente'
                            ? [
                                IconButton(
                                  tooltip: 'Rejeitar pagamento',
                                  icon: const Icon(
                                    Icons.close,
                                    color: CoresApp.perigo,
                                  ),
                                  onPressed: () =>
                                      _validarPagamento(comp['id'], false),
                                ),
                                IconButton(
                                  tooltip: 'Aprovar pagamento',
                                  icon: const Icon(
                                    Icons.check,
                                    color: CoresApp.sucesso,
                                  ),
                                  onPressed: () =>
                                      _validarPagamento(comp['id'], true),
                                ),
                              ]
                            : const [],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  List<Map<String, dynamic>> _faturasNoPeriodo(DateTimeRange periodo) {
    return _faturas
        .where((fatura) => _estaNoPeriodo(fatura['data_emissao'], periodo))
        .toList();
  }

  List<Map<String, dynamic>> _incumprimentosNoPeriodo(DateTimeRange periodo) {
    final hoje = DateTime.now();
    final inicioHoje = DateTime(hoje.year, hoje.month, hoje.day);
    return _faturas.where((fatura) {
      final vencimento = _dataRegisto(fatura['data_vencimento']);
      return fatura['estado']?.toString().toLowerCase() == 'pendente' &&
          vencimento != null &&
          vencimento.isBefore(inicioHoje) &&
          _estaNoPeriodo(fatura['data_vencimento'], periodo);
    }).toList();
  }

  num _valorFatura(Map<String, dynamic> fatura) {
    final valor = fatura['valor'];
    return valor is num ? valor : num.tryParse(valor?.toString() ?? '') ?? 0;
  }

  String _nomeCliente(dynamic cliente) {
    if (cliente is! Map) return 'Cliente';
    return (cliente['nome'] ?? cliente['email'] ?? 'Cliente').toString();
  }

  DateTime _inicioIntervalo(DateTime data) {
    final dia = DateTime(data.year, data.month, data.day);
    return switch (_intervaloRelatorio) {
      'diario' => dia,
      'semanal' => dia.subtract(Duration(days: dia.weekday - 1)),
      _ => DateTime(data.year, data.month),
    };
  }

  DateTime _proximoIntervalo(DateTime data) {
    return switch (_intervaloRelatorio) {
      'diario' => data.add(const Duration(days: 1)),
      'semanal' => data.add(const Duration(days: 7)),
      _ => DateTime(data.year, data.month + 1),
    };
  }

  String _rotuloIntervalo(DateTime data) {
    return switch (_intervaloRelatorio) {
      'diario' => DateFormat('dd/MM').format(data),
      'semanal' => DateFormat('dd/MM').format(data),
      _ => DateFormat('MMM yy').format(data),
    };
  }

  List<_PontoRelatorio> _calcularSerie(DateTimeRange periodo) {
    final inicio = _inicioIntervalo(periodo.start);
    final fim = _inicioIntervalo(periodo.end);
    final intervalos = <DateTime>[];
    var cursor = inicio;
    while (!cursor.isAfter(fim)) {
      intervalos.add(cursor);
      cursor = _proximoIntervalo(cursor);
    }

    final limitados = intervalos.length > 366
        ? intervalos.sublist(intervalos.length - 366)
        : intervalos;
    final valores = {for (final intervalo in limitados) intervalo: 0.0};
    final clientes = <DateTime, Set<String>>{};
    for (final fatura in _faturas) {
      final incumprimento = _metricaRelatorio == 'incumprimento';
      final dataEvento = incumprimento
          ? fatura['data_vencimento']
          : fatura['data_emissao'];
      if (!_estaNoPeriodo(dataEvento, periodo)) continue;

      final estado = fatura['estado']?.toString().toLowerCase();
      if (_metricaRelatorio == 'pagas' && estado != 'pago') continue;
      if (incumprimento &&
          (estado != 'pendente' ||
              (_dataRegisto(dataEvento)?.isBefore(
                    DateTime(
                      DateTime.now().year,
                      DateTime.now().month,
                      DateTime.now().day,
                    ),
                  ) !=
                  true))) {
        continue;
      }

      final data = _dataRegisto(dataEvento);
      if (data == null) continue;
      final intervalo = _inicioIntervalo(data);
      if (!valores.containsKey(intervalo)) continue;
      if (_metricaRelatorio == 'clientes') {
        final clienteId = fatura['cliente_id']?.toString();
        if (clienteId != null) {
          (clientes[intervalo] ??= <String>{}).add(clienteId);
        }
      } else {
        valores[intervalo] =
            valores[intervalo]! +
            (_metricaRelatorio == 'emitidas' ? 1 : _valorFatura(fatura))
                .toDouble();
      }
    }

    return limitados
        .map(
          (intervalo) => _PontoRelatorio(
            _rotuloIntervalo(intervalo),
            _metricaRelatorio == 'clientes'
                ? (clientes[intervalo]?.length ?? 0).toDouble()
                : valores[intervalo]!,
          ),
        )
        .toList();
  }

  /// Cartão de indicador do relatório.
  ///
  /// Quando [aoTocar] é indicado, o cartão fica clicável e abre o detalhe do
  /// indicador (faturas, clientes, comprovativos...) num diálogo.
  Widget _indicadorRelatorio(
    String titulo,
    String valor,
    IconData icone,
    Color cor, {
    String? subtitulo,
    double largura = 230,
    VoidCallback? aoTocar,
  }) {
    final conteudo = Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, color: cor, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 4),
                Text(
                  valor,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (subtitulo != null && subtitulo.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(subtitulo, style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (aoTocar != null)
            Icon(
              Icons.chevron_right,
              size: 18,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
        ],
      ),
    );

    return SizedBox(
      width: largura,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: aoTocar == null
            ? conteudo
            : InkWell(
                onTap: aoTocar,
                child: Tooltip(message: 'Ver detalhes', child: conteudo),
              ),
      ),
    );
  }

  Widget _tituloSeccaoRelatorio(String titulo) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(titulo, style: Theme.of(context).textTheme.titleMedium),
    );
  }

  Widget _graficoRelatorio(List<_PontoRelatorio> pontos) {
    if (pontos.isEmpty) {
      return const Center(child: Text('Sem dados para este período.'));
    }
    final maxValor = pontos.fold<double>(
      0,
      (maximo, ponto) => math.max(maximo, ponto.valor),
    );
    final maxY = maxValor == 0 ? 1.0 : maxValor * 1.2;
    final largura = math.max(
      MediaQuery.sizeOf(context).width - 100,
      pontos.length * 52.0,
    );
    final espacamentoRotulos = (pontos.length / 8).ceil().clamp(1, 366);
    final moeda =
        _metricaRelatorio == 'pagas' || _metricaRelatorio == 'incumprimento';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: largura,
        height: 260,
        child: BarChart(
          BarChartData(
            maxY: maxY,
            minY: 0,
            gridData: const FlGridData(show: true, drawVerticalLine: false),
            borderData: FlBorderData(show: false),
            barTouchData: BarTouchData(enabled: true),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 58,
                  getTitlesWidget: (valor, meta) => Text(
                    moeda
                        ? NumberFormat.compact(locale: 'pt').format(valor)
                        : valor.toInt().toString(),
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 36,
                  getTitlesWidget: (valor, meta) {
                    final indice = valor.toInt();
                    if (indice < 0 ||
                        indice >= pontos.length ||
                        indice % espacamentoRotulos != 0) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        pontos[indice].rotulo,
                        style: const TextStyle(fontSize: 10),
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < pontos.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: pontos[i].valor,
                      width: math
                          .min(28.0, largura / pontos.length * 0.55)
                          .toDouble(),
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPainelRelatorios() {
    final formatoMoeda = NumberFormat.simpleCurrency(
      locale: 'pt_MZ',
      name: 'MZN',
    );
    final resumo = _resumoDoPeriodo(_periodoRelatorio);
    final periodoAnterior = _periodoAnterior(_periodoRelatorio);
    final resumoAnterior = periodoAnterior == null
        ? null
        : _resumoDoPeriodo(periodoAnterior);
    final variacaoFaturado =
        resumoAnterior == null || resumoAnterior.faturado <= 0
        ? null
        : formatarVariacao(resumo.faturado, resumoAnterior.faturado);
    final variacaoPago = resumoAnterior == null || resumoAnterior.pago <= 0
        ? null
        : formatarVariacao(resumo.pago, resumoAnterior.pago);
    final equipaPeriodo = _relatorioColaboradores(_periodoRelatorio);
    final pontos = _calcularSerie(_periodoRelatorio);
    final datasInicio = _inicioIntervalo(_periodoRelatorio.start);
    final datasFim = _inicioIntervalo(_periodoRelatorio.end);
    var numeroIntervalos = 0;
    for (
      var data = datasInicio;
      !data.isAfter(datasFim);
      data = _proximoIntervalo(data)
    ) {
      numeroIntervalos++;
      if (numeroIntervalos > 366) break;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Relatório resumido',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _botaoPeriodo(_periodoRelatorio, _selecionarPeriodoRelatorio),
              OutlinedButton(
                onPressed: () => _definirPeriodoRapido('Hoje'),
                child: const Text('Hoje'),
              ),
              OutlinedButton(
                onPressed: () => _definirPeriodoRapido('7 dias'),
                child: const Text('Últimos 7 dias'),
              ),
              OutlinedButton(
                onPressed: () => _definirPeriodoRapido('Este mês'),
                child: const Text('Este mês'),
              ),
              OutlinedButton(
                onPressed: () => _definirPeriodoRapido('Todo histórico'),
                child: const Text('Todo histórico'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  initialValue: _metricaRelatorio,
                  decoration: const InputDecoration(
                    labelText: 'O que pretende analisar?',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'pagas',
                      child: Text('Ganhos: faturas pagas'),
                    ),
                    DropdownMenuItem(
                      value: 'emitidas',
                      child: Text('Número de faturas emitidas'),
                    ),
                    DropdownMenuItem(
                      value: 'clientes',
                      child: Text('Clientes com faturação'),
                    ),
                    DropdownMenuItem(
                      value: 'incumprimento',
                      child: Text('Incumprimento vencido'),
                    ),
                  ],
                  onChanged: (valor) {
                    if (valor != null) {
                      setState(() => _metricaRelatorio = valor);
                    }
                  },
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  initialValue: _intervaloRelatorio,
                  decoration: const InputDecoration(labelText: 'Agrupar por'),
                  items: const [
                    DropdownMenuItem(value: 'diario', child: Text('Diário')),
                    DropdownMenuItem(value: 'semanal', child: Text('Semanal')),
                    DropdownMenuItem(value: 'mensal', child: Text('Mensal')),
                  ],
                  onChanged: (valor) {
                    if (valor != null) {
                      setState(() => _intervaloRelatorio = valor);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: _exportarRelatorioPdf,
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text('Exportar histórico PDF'),
              ),
              OutlinedButton.icon(
                onPressed: _exportarRelatorioCsv,
                icon: const Icon(Icons.table_view),
                label: const Text('Exportar histórico Excel (CSV)'),
              ),
              OutlinedButton.icon(
                onPressed: _exportarResumoPdf,
                icon: const Icon(Icons.summarize),
                label: const Text('Exportar resumo PDF'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '"Total faturado" soma as faturas emitidas no período; "Total pago" '
            'são as faturas confirmadas; "Valor em atraso" são as faturas por '
            'pagar cujo vencimento já passou; "Saldo em aberto" é o que falta '
            'receber das faturas emitidas no período. Toque em qualquer cartão '
            'para ver as faturas (cliente, número, datas, estado e valor) que '
            'compõem cada valor. O sistema não guarda a data de pagamento '
            'confirmada, por isso os comprovativos aprovados são contados pela '
            'data de envio.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          _tituloSeccaoRelatorio('Valores'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _indicadorRelatorio(
                'Total faturado',
                formatoMoeda.format(resumo.faturado),
                Icons.receipt_long,
                CoresApp.azul,
                subtitulo: [
                  '${resumo.faturasEmitidas} fatura(s) emitida(s)',
                  if (variacaoFaturado != null) 'vs anterior $variacaoFaturado',
                ].join(' · '),
                aoTocar: () => _detalheFaturas(
                  titulo: 'Total faturado — faturas emitidas',
                  descricao:
                      'Faturas com data de emissão entre '
                      '${_periodoFormatado(_periodoRelatorio)}, pagas e por '
                      'pagar. O total do cartão inclui todas.',
                  faturas: resumo.faturasEmitidasLista,
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.faturado,
                  quantidadeTotal: resumo.faturasEmitidas,
                  mostrarConsumo: true,
                ),
              ),
              _indicadorRelatorio(
                'Total pago',
                formatoMoeda.format(resumo.pago),
                Icons.payments,
                CoresApp.sucesso,
                subtitulo: [
                  '${resumo.faturasPagas} paga(s) · '
                      '${_percentagem(resumo.taxaCobranca)} do faturado',
                  if (variacaoPago != null) 'vs anterior $variacaoPago',
                ].join(' · '),
                aoTocar: () => _detalheFaturas(
                  titulo: 'Total pago — faturas confirmadas',
                  descricao:
                      'Faturas com estado "Pago" emitidas entre '
                      '${_periodoFormatado(_periodoRelatorio)}.',
                  faturas: resumo.faturasEmitidasLista
                      .where((fatura) => fatura.paga)
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.pago,
                  quantidadeTotal: resumo.faturasPagas,
                ),
              ),
              _indicadorRelatorio(
                'Valor em atraso',
                formatoMoeda.format(resumo.vencido),
                Icons.event_busy,
                CoresApp.perigo,
                subtitulo:
                    '${resumo.faturasVencidas} vencida(s) · '
                    '${resumo.clientesEmDivida} cliente(s) em dívida',
                aoTocar: () => _detalheFaturas(
                  titulo: 'Valor em atraso — faturas vencidas por pagar',
                  descricao:
                      'Faturas ainda por pagar cujo vencimento já passou e '
                      'caiu entre ${_periodoFormatado(_periodoRelatorio)}. '
                      'A coluna "Atraso" mostra há quantos dias a fatura está '
                      'vencida.',
                  faturas: resumo.faturasVencidasLista,
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.vencido,
                  quantidadeTotal: resumo.faturasVencidas,
                  mostrarAtraso: true,
                ),
              ),
              _indicadorRelatorio(
                'Saldo em aberto',
                formatoMoeda.format(resumo.emAberto),
                Icons.hourglass_bottom,
                CoresApp.aviso,
                subtitulo: '${resumo.faturasEmAberto} fatura(s) por pagar',
                aoTocar: () => _detalheFaturas(
                  titulo: 'Saldo em aberto — faturas por pagar',
                  descricao:
                      'Faturas emitidas entre '
                      '${_periodoFormatado(_periodoRelatorio)} que ainda não '
                      'estão pagas, vencidas ou não.',
                  faturas: resumo.faturasEmitidasLista
                      .where((fatura) => !fatura.paga)
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.emAberto,
                  quantidadeTotal: resumo.faturasEmAberto,
                ),
              ),
              _indicadorRelatorio(
                'Taxa de cobrança',
                _percentagem(resumo.taxaCobranca),
                Icons.trending_up,
                CoresApp.azulClaro,
                subtitulo: 'Pago ÷ faturado no período',
                aoTocar: () => _detalheFaturas(
                  titulo: 'Taxa de cobrança — faturas pagas',
                  descricao:
                      '${formatoMoeda.format(resumo.pago)} pagos ÷ '
                      '${formatoMoeda.format(resumo.faturado)} faturados no '
                      'período. A lista mostra as faturas que entram no valor '
                      'pago.',
                  faturas: resumo.faturasEmitidasLista
                      .where((fatura) => fatura.paga)
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.pago,
                  quantidadeTotal: resumo.faturasPagas,
                ),
              ),
              _indicadorRelatorio(
                'Valor médio por fatura',
                formatoMoeda.format(resumo.ticketMedio),
                Icons.calculate,
                CoresApp.azulForte,
                subtitulo:
                    'Consumo médio ${_numero(resumo.consumoMedio)} m³/fatura',
                aoTocar: () => _detalheFaturas(
                  titulo: 'Valor médio por fatura — base de cálculo',
                  descricao:
                      '${formatoMoeda.format(resumo.faturado)} ÷ '
                      '${resumo.faturasEmitidas} fatura(s) emitida(s) no '
                      'período. A lista permite conferir o consumo e o valor '
                      'de cada fatura.',
                  faturas: resumo.faturasEmitidasLista,
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.faturado,
                  quantidadeTotal: resumo.faturasEmitidas,
                  mostrarConsumo: true,
                ),
              ),
              _indicadorRelatorio(
                'Recebido por comprovativos',
                formatoMoeda.format(resumo.valorComprovativosAprovados),
                Icons.verified,
                CoresApp.sucesso,
                subtitulo:
                    '${resumo.comprovativosAprovados} comprovativo(s) '
                    'aprovado(s) no período',
                aoTocar: () => _detalheComprovativos(
                  titulo: 'Recebido por comprovativos aprovados',
                  descricao:
                      'Comprovativos aprovados no período, com o valor da '
                      'fatura que confirmam (contados pela data de envio).',
                  comprovativos: resumo.comprovativosLista
                      .where(
                        (comprovativo) =>
                            _comprovativoAprovado(comprovativo.estado),
                      )
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.valorComprovativosAprovados,
                  total: resumo.comprovativosAprovados,
                ),
              ),
              _indicadorRelatorio(
                'Faturas anexadas',
                '${resumo.anexadas} · ${formatoMoeda.format(resumo.anexado)}',
                Icons.attach_file,
                CoresApp.tintaSuave,
                subtitulo: 'Documentos enviados fora do sistema',
                aoTocar: () => _detalheAnexos(
                  titulo: 'Faturas anexadas no período',
                  descricao:
                      'Documentos anexados entre '
                      '${_periodoFormatado(_periodoRelatorio)}, com o cliente, '
                      'a data de envio e o valor declarado.',
                  anexos: resumo.faturasAnexadasLista,
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.anexado,
                  total: resumo.anexadas,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _tituloSeccaoRelatorio('Clientes'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _indicadorRelatorio(
                'Clientes registados',
                resumo.clientesRegistados.toString(),
                Icons.people,
                CoresApp.azulForte,
                subtitulo: '${resumo.clientesAtivos} ativo(s)',
                aoTocar: () => _detalheClientes(
                  titulo: 'Clientes registados',
                  descricao:
                      'Todos os clientes registados, com a situação no '
                      'período: fatura emitida, comprovativo enviado e dívida '
                      'vencida.',
                  clientes: resumo.clientesLista,
                  formatoMoeda: formatoMoeda,
                  total: resumo.clientesRegistados,
                ),
              ),
              _indicadorRelatorio(
                'Clientes com fatura',
                resumo.clientesComFatura.toString(),
                Icons.receipt,
                CoresApp.azul,
                subtitulo: 'Com fatura emitida no período',
                aoTocar: () => _detalheClientes(
                  titulo: 'Clientes com fatura no período',
                  descricao:
                      'Clientes com pelo menos uma fatura emitida entre '
                      '${_periodoFormatado(_periodoRelatorio)}.',
                  clientes: resumo.clientesLista
                      .where((cliente) => cliente.temFatura)
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  total: resumo.clientesComFatura,
                ),
              ),
              _indicadorRelatorio(
                'Partilharam comprovativo',
                resumo.clientesComComprovativo.toString(),
                Icons.upload_file,
                CoresApp.sucesso,
                subtitulo:
                    '${resumo.comprovativos} comprovativo(s) recebido(s)',
                aoTocar: () => _detalheClientes(
                  titulo: 'Clientes que partilharam comprovativo',
                  descricao:
                      'Clientes com pelo menos um comprovativo enviado entre '
                      '${_periodoFormatado(_periodoRelatorio)}.',
                  clientes: resumo.clientesLista
                      .where((cliente) => cliente.temComprovativo)
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  total: resumo.clientesComComprovativo,
                ),
              ),
              _indicadorRelatorio(
                'Clientes em dívida',
                resumo.clientesEmDivida.toString(),
                Icons.warning_amber,
                CoresApp.perigo,
                subtitulo: 'Com fatura vencida por pagar',
                aoTocar: () => _detalheClientes(
                  titulo: 'Clientes em dívida — faturas vencidas',
                  descricao:
                      'Clientes com faturas por pagar cujo vencimento já '
                      'passou, ordenados pelo valor em dívida.',
                  clientes:
                      (resumo.clientesLista
                          .where((cliente) => cliente.emDivida)
                          .toList()
                        ..sort(
                          (a, b) => b.valorVencido.compareTo(a.valorVencido),
                        )),
                  formatoMoeda: formatoMoeda,
                  total: resumo.clientesEmDivida,
                ),
              ),
              _indicadorRelatorio(
                'Clientes sem fatura',
                resumo.clientesSemFatura.toString(),
                Icons.person_off,
                CoresApp.tintaSuave,
                subtitulo: 'Registados sem fatura no período',
                aoTocar: () => _detalheClientes(
                  titulo: 'Clientes sem fatura no período',
                  descricao:
                      'Clientes registados que não têm qualquer fatura emitida '
                      'entre ${_periodoFormatado(_periodoRelatorio)}.',
                  clientes: resumo.clientesLista
                      .where((cliente) => !cliente.temFatura)
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  total: resumo.clientesSemFatura,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _tituloSeccaoRelatorio('Comprovativos e consumo'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _indicadorRelatorio(
                'Comprovativos recebidos',
                resumo.comprovativos.toString(),
                Icons.fact_check,
                CoresApp.azulClaro,
                subtitulo:
                    'aprovados ${resumo.comprovativosAprovados} · '
                    'pendentes ${resumo.comprovativosPendentes} · '
                    'rejeitados ${resumo.comprovativosRejeitados}',
                aoTocar: () => _detalheComprovativos(
                  titulo: 'Comprovativos recebidos no período',
                  descricao:
                      'Todos os comprovativos enviados entre '
                      '${_periodoFormatado(_periodoRelatorio)}, com o estado '
                      'atual e o valor da fatura.',
                  comprovativos: resumo.comprovativosLista,
                  formatoMoeda: formatoMoeda,
                  total: resumo.comprovativos,
                ),
              ),
              _indicadorRelatorio(
                'Por validar',
                resumo.comprovativosPorValidar.toString(),
                Icons.pending_actions,
                CoresApp.aviso,
                subtitulo:
                    '${formatoMoeda.format(resumo.valorComprovativosPendentes)} '
                    'em análise',
                aoTocar: () => _detalheComprovativos(
                  titulo: 'Comprovativos por validar',
                  descricao:
                      'Comprovativos ainda sem decisão do administrador. '
                      'Abra a secção de comprovativos para aprovar ou '
                      'rejeitar cada um.',
                  comprovativos: resumo.comprovativosLista
                      .where(
                        (comprovativo) =>
                            _comprovativoPendente(comprovativo.estado),
                      )
                      .toList(),
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.valorComprovativosPendentes,
                  total: resumo.comprovativosPendentes,
                ),
              ),
              _indicadorRelatorio(
                'Consumo faturado',
                '${_numero(resumo.consumoTotal)} m³',
                Icons.water_drop,
                CoresApp.azulClaro,
                subtitulo:
                    'Média de ${_numero(resumo.consumoMedio)} m³ por fatura',
                aoTocar: () => _detalheFaturas(
                  titulo: 'Consumo faturado — por fatura',
                  descricao:
                      'Consumo registado em cada fatura emitida entre '
                      '${_periodoFormatado(_periodoRelatorio)}.',
                  faturas: resumo.faturasEmitidasLista,
                  formatoMoeda: formatoMoeda,
                  valorTotal: resumo.faturado,
                  quantidadeTotal: resumo.faturasEmitidas,
                  mostrarConsumo: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(switch (_metricaRelatorio) {
                    'pagas' => 'Ganhos · faturas pagas',
                    'emitidas' => 'Faturas emitidas',
                    'clientes' => 'Clientes com faturação',
                    _ => 'Incumprimento vencido',
                  }, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  SizedBox(height: 280, child: _graficoRelatorio(pontos)),
                  if (numeroIntervalos > 366)
                    const Text(
                      'Para manter o gráfico legível, são mostrados os '
                      'últimos 366 intervalos. Reduza o período ou escolha '
                      'uma agregação semanal/mensal.',
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _cartaoSituacaoFaturas(resumo, formatoMoeda),
          const SizedBox(height: 12),
          _cartaoDevedores(resumo, formatoMoeda),
          const SizedBox(height: 16),
          _seccaoColaboradores(equipaPeriodo, formatoMoeda),
        ],
      ),
    );
  }

  /// Atividade da equipa no período escolhido (ecrã e PDF).
  RelatorioColaboradores _relatorioColaboradores(DateTimeRange periodo) {
    return calcularRelatorioColaboradores(
      equipa: _equipa,
      leituras: _leituras,
      faturas: _faturas,
      faturasAnexadas: _faturasAnexadas,
      comprovativos: _comprovativos,
      eliminacoes: _eliminacoes,
      alteracoes: _alteracoes,
      clientes: _clientes,
      inicio: periodo.start,
      fim: periodo.end,
      limiteDetalhes: 500,
    );
  }

  /// Resumo calculado para um período (reutilizado pelo ecrã e pelo PDF).
  ResumoRelatorio _resumoDoPeriodo(DateTimeRange periodo) {
    return calcularResumoRelatorio(
      faturas: _faturas,
      faturasAnexadas: _faturasAnexadas,
      comprovativos: _comprovativos,
      clientes: _clientes,
      inicio: periodo.start,
      fim: periodo.end,
      limiteDevedores: 200,
    );
  }

  /// Período imediatamente anterior, com a mesma duração.
  DateTimeRange? _periodoAnterior(DateTimeRange periodo) {
    final dias = periodo.end.difference(periodo.start).inDays;
    if (dias < 0) return null;
    final fimAnterior = periodo.start.subtract(const Duration(days: 1));
    return DateTimeRange(
      start: fimAnterior.subtract(Duration(days: dias)),
      end: fimAnterior,
    );
  }

  String _percentagem(double fracao) {
    final valor = (fracao * 100).clamp(0, 100);
    return '${valor.toStringAsFixed(1).replaceAll('.', ',')}%';
  }

  String _numero(double valor) {
    return NumberFormat('#,##0.##', 'pt_MZ').format(valor);
  }

  Widget _linhaResumo(
    List<String> valores, {
    bool negrito = false,
    bool destaque = false,
  }) {
    final estilo = TextStyle(
      fontWeight: negrito ? FontWeight.bold : FontWeight.normal,
      color: destaque ? CoresApp.sucesso : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text(valores[0], style: estilo)),
          Expanded(
            flex: 2,
            child: Text(valores[1], style: estilo, textAlign: TextAlign.end),
          ),
          Expanded(
            flex: 3,
            child: Text(valores[2], style: estilo, textAlign: TextAlign.end),
          ),
          Expanded(
            flex: 2,
            child: Text(valores[3], style: estilo, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }

  Widget _cartaoSituacaoFaturas(
    ResumoRelatorio resumo,
    NumberFormat formatoMoeda,
  ) {
    if (resumo.estados.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Sem faturas emitidas neste período.'),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Situação das faturas emitidas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Percentagens calculadas sobre o valor total faturado.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            _linhaResumo(const [
              'Estado',
              'Faturas',
              'Valor',
              '% do valor',
            ], negrito: true),
            const Divider(height: 12),
            for (final linha in resumo.estados)
              _linhaResumo([
                linha.rotulo,
                linha.quantidade.toString(),
                formatoMoeda.format(linha.valor),
                _percentagem(linha.percentagemDoValor(resumo.faturado)),
              ], destaque: linha.estado == 'pago'),
            const Divider(height: 12),
            _linhaResumo([
              'Total',
              resumo.faturasEmitidas.toString(),
              formatoMoeda.format(resumo.faturado),
              resumo.faturado <= 0 ? '—' : '100%',
            ], negrito: true),
          ],
        ),
      ),
    );
  }

  Widget _cartaoDevedores(ResumoRelatorio resumo, NumberFormat formatoMoeda) {
    if (resumo.devedores.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Nenhum cliente com valores vencidos neste período.'),
        ),
      );
    }
    final estiloCabecalho = TextStyle(
      fontWeight: FontWeight.bold,
      color: Theme.of(context).textTheme.bodySmall?.color,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Clientes com valores vencidos',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Ordenados pelo valor em dívida '
              '(top ${resumo.devedores.length}).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text('Cliente', style: estiloCabecalho),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Faturas',
                    style: estiloCabecalho,
                    textAlign: TextAlign.end,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Atraso',
                    style: estiloCabecalho,
                    textAlign: TextAlign.end,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Em dívida',
                    style: estiloCabecalho,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
            const Divider(height: 12),
            for (final devedor in resumo.devedores)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(flex: 5, child: Text(devedor.identificacao)),
                    Expanded(
                      flex: 2,
                      child: Text(
                        devedor.faturasVencidas.toString(),
                        textAlign: TextAlign.end,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${devedor.diasAtraso} dia(s)',
                        textAlign: TextAlign.end,
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        formatoMoeda.format(devedor.valorVencido),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: CoresApp.perigo,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Secção do relatório dedicada à atividade da equipa.
  Widget _seccaoColaboradores(
    RelatorioColaboradores equipa,
    NumberFormat formatoMoeda,
  ) {
    final semAtribuicao = !_leiturasAtribuidas || !_anexosAtribuidos;
    final maisAtivo = equipa.maisAtivo;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tituloSeccaoRelatorio('Colaboradores'),
        Text(
          'Dias trabalhados, ações registadas e clientes atendidos por cada '
          'membro da equipa (colaboradores e administradores), no período '
          'escolhido. Toque num cartão para ver o detalhe que compõe o valor.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (semAtribuicao) ...[
          const SizedBox(height: 8),
          Card(
            color: CoresApp.neblina,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: CoresApp.aviso),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'A base de dados ainda não identifica quem registou '
                      'cada leitura ou fatura anexada. Aplique a migração '
                      '202612031000_atividade_colaboradores.sql para que '
                      'essas ações passem a contar por colaborador. As '
                      'validações de comprovativos e as decisões de pedidos '
                      'já têm autor registado.',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _indicadorRelatorio(
              'Colaboradores com atividade',
              '${equipa.colaboradoresComAtividade} de '
                  '${equipa.colaboradores.length}',
              Icons.badge,
              CoresApp.azulForte,
              subtitulo: maisAtivo == null
                  ? 'Sem atividade no período'
                  : 'Mais ativo: ${maisAtivo.nome}',
              aoTocar: () => _detalheColaboradoresEquipa(equipa, formatoMoeda),
            ),
            _indicadorRelatorio(
              'Dias trabalhados',
              equipa.diasComAtividade.toString(),
              Icons.calendar_month,
              CoresApp.azulClaro,
              subtitulo: 'Dias distintos com pelo menos uma ação',
              aoTocar: () => _detalheDiasEquipa(equipa),
            ),
            _indicadorRelatorio(
              'Ações registadas',
              equipa.totalAcoes.toString(),
              Icons.task_alt,
              CoresApp.azul,
              subtitulo:
                  '${equipa.totalLeituras} leitura(s) · '
                  '${equipa.totalAnexos} anexo(s) · '
                  '${equipa.totalValidacoes} validação(ões) · '
                  '${equipa.totalPedidos} pedido(s)',
              aoTocar: () => _detalheAcoesEquipa(equipa),
            ),
            _indicadorRelatorio(
              'Clientes atendidos',
              equipa.clientesAtendidos.toString(),
              Icons.groups,
              CoresApp.tintaSuave,
              subtitulo: 'Clientes distintos com ação da equipa',
              aoTocar: () => _detalheClientesEquipa(equipa),
            ),
            _indicadorRelatorio(
              'Faturado pela equipa',
              formatoMoeda.format(equipa.valorFaturado),
              Icons.receipt_long,
              CoresApp.sucesso,
              subtitulo:
                  '${equipa.totalFaturas} fatura(s) · '
                  '${_numero(equipa.consumoRegistado)} m³',
              aoTocar: () => _detalheFaturadoEquipa(equipa, formatoMoeda),
            ),
            _indicadorRelatorio(
              'Validado em comprovativos',
              formatoMoeda.format(equipa.valorValidado),
              Icons.verified,
              CoresApp.aviso,
              subtitulo: '${equipa.totalValidacoes} validação(ões)',
              aoTocar: () => _detalheValidacoesEquipa(equipa, formatoMoeda),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _cartaoAtividadeEquipa(equipa, formatoMoeda),
      ],
    );
  }

  Widget _cartaoAtividadeEquipa(
    RelatorioColaboradores equipa,
    NumberFormat formatoMoeda,
  ) {
    if (equipa.colaboradores.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Sem contas de colaborador ou administrador registadas. Crie uma '
            'conta em "Equipa" para começar a acompanhar a atividade.',
          ),
        ),
      );
    }
    if (!equipa.temDados) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Sem atividade da equipa registada neste período.'),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Atividade da equipa',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Toque numa linha para ver os dias trabalhados, os clientes '
              'atendidos e as últimas ações de cada colaborador.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                showCheckboxColumn: false,
                columnSpacing: 20,
                columns: const [
                  DataColumn(label: Text('Colaborador')),
                  DataColumn(label: Text('Dias'), numeric: true),
                  DataColumn(label: Text('Leituras'), numeric: true),
                  DataColumn(label: Text('Faturas'), numeric: true),
                  DataColumn(label: Text('Valor faturado'), numeric: true),
                  DataColumn(label: Text('Anexos'), numeric: true),
                  DataColumn(label: Text('Validações'), numeric: true),
                  DataColumn(label: Text('Pedidos'), numeric: true),
                  DataColumn(label: Text('Clientes'), numeric: true),
                  DataColumn(label: Text('Ações'), numeric: true),
                  DataColumn(label: Text('Última atividade')),
                ],
                rows: [
                  for (final resumo in equipa.colaboradores)
                    DataRow(
                      onSelectChanged: (_) =>
                          _mostrarDetalheColaborador(resumo, formatoMoeda),
                      cells: [
                        DataCell(
                          Text(
                            '${resumo.nome}\n'
                            '${rotuloPerfil(resumo.perfil)}',
                            style: TextStyle(
                              color: resumo.semAtividade
                                  ? CoresApp.tintaSuave
                                  : null,
                            ),
                          ),
                        ),
                        DataCell(Text('${resumo.diasAtividade}')),
                        DataCell(Text('${resumo.leituras}')),
                        DataCell(Text('${resumo.faturas}')),
                        DataCell(
                          Text(formatoMoeda.format(resumo.valorFaturado)),
                        ),
                        DataCell(Text('${resumo.anexos}')),
                        DataCell(
                          Text('${resumo.aprovacoes}/${resumo.rejeicoes}'),
                        ),
                        DataCell(Text('${resumo.pedidos}')),
                        DataCell(Text('${resumo.clientesAtendidos}')),
                        DataCell(Text('${resumo.totalAcoes}')),
                        DataCell(
                          Text(formatarDataHora(resumo.ultimaAtividade)),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Validações: aprovados/rejeitados. A leitura e a fatura '
              'correspondente contam como uma só ação.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _etiquetaDetalhe(String rotulo, String valor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(rotulo, style: Theme.of(context).textTheme.bodySmall),
          Text(valor, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Future<void> _mostrarDetalheColaborador(
    ResumoColaborador resumo,
    NumberFormat formatoMoeda,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          resumo.nome,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text(
                    '${rotuloPerfil(resumo.perfil)} · '
                    '${_periodoFormatado(_periodoRelatorio)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _etiquetaDetalhe('Dias', '${resumo.diasAtividade}'),
                      _etiquetaDetalhe('Ações', '${resumo.totalAcoes}'),
                      _etiquetaDetalhe(
                        'Média/dia',
                        _numero(resumo.mediaAcoesPorDia),
                      ),
                      _etiquetaDetalhe(
                        'Clientes',
                        '${resumo.clientesAtendidos}',
                      ),
                      _etiquetaDetalhe(
                        'Faturado',
                        formatoMoeda.format(resumo.valorFaturado),
                      ),
                      _etiquetaDetalhe(
                        'Consumo',
                        '${_numero(resumo.consumoRegistado)} m³',
                      ),
                      _etiquetaDetalhe(
                        'Validações',
                        '${resumo.aprovacoes} aprov. · '
                            '${resumo.rejeicoes} rejeit.',
                      ),
                      _etiquetaDetalhe(
                        'Pedidos',
                        '${resumo.pedidosSubmetidos} submetidos · '
                            '${resumo.pedidosDecididos} decididos',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Dias em que trabalhou',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    resumo.dias.isEmpty
                        ? 'Sem dias registados.'
                        : resumo.dias
                              .map((dia) => DateFormat('dd/MM').format(dia))
                              .join(' · '),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Clientes atendidos',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  if (resumo.clientes.isEmpty)
                    const Text('Sem clientes registados.')
                  else
                    for (final cliente in resumo.clientes.take(10))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(child: Text(cliente.identificacao)),
                            Text('${cliente.acoes} ação(ões)'),
                          ],
                        ),
                      ),
                  if (resumo.clientes.length > 10)
                    Text(
                      '… e mais ${resumo.clientes.length - 10} cliente(s).',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  const SizedBox(height: 16),
                  Text(
                    'Últimas ações',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  if (resumo.ultimasAcoes.isEmpty)
                    const Text('Sem ações registadas.')
                  else
                    for (final acao in resumo.ultimasAcoes.take(15))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${acao.tipo.rotulo} · ${acao.detalhe}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${acao.cliente} · '
                              '${formatarDataHora(acao.data)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Fechar'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Detalhe do cartão «Colaboradores com atividade».
  Future<void> _detalheColaboradoresEquipa(
    RelatorioColaboradores equipa,
    NumberFormat formatoMoeda,
  ) async {
    final semAtividade =
        equipa.colaboradores.length - equipa.colaboradoresComAtividade;

    await _dialogoDetalheRelatorio(
      titulo: 'Colaboradores — atividade no período',
      descricao:
          'Cada linha mostra o que um membro da equipa registou em '
          '${_periodoFormatado(_periodoRelatorio)}. A leitura e a fatura '
          'correspondente contam como uma só ação.',
      resumo: [
        (
          'Com atividade',
          '${equipa.colaboradoresComAtividade} de '
              '${equipa.colaboradores.length}',
        ),
        ('Ações', equipa.totalAcoes.toString()),
        ('Dias', equipa.diasComAtividade.toString()),
        ('Clientes', equipa.clientesAtendidos.toString()),
        ('Faturado', formatoMoeda.format(equipa.valorFaturado)),
        ('Validado', formatoMoeda.format(equipa.valorValidado)),
      ],
      colunas: const [
        'Colaborador',
        'Perfil',
        'Ações',
        'Dias',
        'Clientes',
        'Faturado',
        'Validado',
        'Última atividade',
      ],
      colunasNumericas: const {2, 3, 4, 5, 6},
      linhas: [
        for (final resumo in equipa.colaboradores)
          <String>[
            resumo.nome,
            rotuloPerfil(resumo.perfil),
            '${resumo.totalAcoes}',
            '${resumo.diasAtividade}',
            '${resumo.clientesAtendidos}',
            formatoMoeda.format(resumo.valorFaturado),
            formatoMoeda.format(resumo.valorValidado),
            formatarDataHora(resumo.ultimaAtividade),
          ],
      ],
      nota: semAtividade <= 0
          ? null
          : '$semAtividade membro(s) da equipa sem atividade no período '
                'aparecem com valores a zero.',
    );
  }

  /// Detalhe do cartão «Dias trabalhados».
  Future<void> _detalheDiasEquipa(RelatorioColaboradores equipa) async {
    await _dialogoDetalheRelatorio(
      titulo: 'Dias trabalhados',
      descricao:
          'Dias com pelo menos uma ação da equipa em '
          '${_periodoFormatado(_periodoRelatorio)}, com o total de ações e '
          'quem trabalhou em cada dia.',
      resumo: [
        ('Dias', equipa.diasComAtividade.toString()),
        ('Ações', equipa.totalAcoes.toString()),
        ('Média/dia', _numero(equipa.mediaAcoesPorDia)),
        if (equipa.diasDetalhe.length < equipa.diasComAtividade)
          (
            'Em detalhe',
            '${equipa.diasDetalhe.length} de ${equipa.diasComAtividade}',
          ),
      ],
      colunas: const ['Dia', 'Ações', 'Colaboradores'],
      colunasNumericas: const {1},
      linhas: [
        for (final dia in equipa.diasDetalhe)
          <String>[
            DateFormat('dd/MM/yyyy').format(dia.dia),
            '${dia.acoes}',
            dia.colaboradoresTexto.isEmpty ? '—' : dia.colaboradoresTexto,
          ],
      ],
    );
  }

  /// Detalhe do cartão «Ações registadas».
  Future<void> _detalheAcoesEquipa(RelatorioColaboradores equipa) async {
    final comAcoes = equipa.colaboradores
        .where((resumo) => resumo.totalAcoes > 0)
        .toList();

    await _dialogoDetalheRelatorio(
      titulo: 'Ações registadas — por colaborador',
      descricao:
          'Ações registadas pela equipa em '
          '${_periodoFormatado(_periodoRelatorio)}, separadas por tipo. A '
          'leitura e a fatura correspondente contam como uma só ação; as '
          'validações contam aprovados e rejeitados.',
      resumo: [
        ('Ações', equipa.totalAcoes.toString()),
        ('Leituras', equipa.totalLeituras.toString()),
        ('Anexos', equipa.totalAnexos.toString()),
        ('Validações', equipa.totalValidacoes.toString()),
        ('Pedidos', equipa.totalPedidos.toString()),
      ],
      colunas: const [
        'Colaborador',
        'Leituras',
        'Faturas',
        'Anexos',
        'Validações',
        'Pedidos',
        'Ações',
      ],
      colunasNumericas: const {1, 2, 3, 4, 5, 6},
      linhas: [
        for (final resumo in comAcoes)
          <String>[
            resumo.nome,
            '${resumo.leituras}',
            '${resumo.faturas}',
            '${resumo.anexos}',
            '${resumo.validacoes}',
            '${resumo.pedidos}',
            '${resumo.totalAcoes}',
          ],
      ],
      nota: comAcoes.isEmpty
          ? 'Nenhum colaborador registou ações neste período.'
          : null,
    );
  }

  /// Detalhe do cartão «Clientes atendidos».
  Future<void> _detalheClientesEquipa(RelatorioColaboradores equipa) async {
    final acoesComCliente = equipa.clientesDetalhe.fold<int>(
      0,
      (soma, cliente) => soma + cliente.acoes,
    );

    await _dialogoDetalheRelatorio(
      titulo: 'Clientes atendidos pela equipa',
      descricao:
          'Clientes com pelo menos uma ação da equipa em '
          '${_periodoFormatado(_periodoRelatorio)}. A coluna «Colaboradores» '
          'mostra quem atendeu cada cliente.',
      resumo: [
        ('Clientes', equipa.clientesAtendidos.toString()),
        ('Ações com cliente', acoesComCliente.toString()),
        if (equipa.clientesDetalhe.length < equipa.clientesAtendidos)
          (
            'Em detalhe',
            '${equipa.clientesDetalhe.length} de ${equipa.clientesAtendidos}',
          ),
      ],
      colunas: const [
        'Cliente',
        'Código',
        'Ações',
        'Colaboradores',
        'Última ação',
      ],
      colunasNumericas: const {2},
      linhas: [
        for (final cliente in equipa.clientesDetalhe)
          <String>[
            cliente.nome,
            cliente.codigo.isEmpty ? '—' : cliente.codigo,
            '${cliente.acoes}',
            cliente.colaboradoresTexto.isEmpty
                ? '—'
                : cliente.colaboradoresTexto,
            formatarDataHora(cliente.ultimaAcao),
          ],
      ],
      nota: equipa.clientesDetalhe.isEmpty
          ? 'Nenhum cliente foi atendido pela equipa neste período.'
          : null,
    );
  }

  /// Detalhe do cartão «Faturado pela equipa».
  Future<void> _detalheFaturadoEquipa(
    RelatorioColaboradores equipa,
    NumberFormat formatoMoeda,
  ) async {
    await _dialogoDetalheRelatorio(
      titulo: 'Faturado pela equipa — por fatura',
      descricao:
          'Faturas emitidas em ${_periodoFormatado(_periodoRelatorio)} a '
          'partir de leituras registadas pela equipa, com o autor e o valor '
          'de cada uma.',
      resumo: [
        ('Total faturado', formatoMoeda.format(equipa.valorFaturado)),
        ('Faturas', equipa.totalFaturas.toString()),
        ('Consumo', '${_numero(equipa.consumoRegistado)} m³'),
        if (equipa.faturasDetalhe.length < equipa.totalFaturas)
          (
            'Em detalhe',
            '${equipa.faturasDetalhe.length} de ${equipa.totalFaturas}',
          ),
      ],
      colunas: const [
        'Colaborador',
        'Fatura',
        'Cliente',
        'Emissão',
        'Consumo',
        'Valor',
      ],
      colunasNumericas: const {4, 5},
      linhas: [
        for (final fatura in equipa.faturasDetalhe)
          <String>[
            fatura.colaboradorNome,
            fatura.numero.isEmpty ? '—' : fatura.numero,
            fatura.cliente.isEmpty ? '—' : fatura.cliente,
            DateFormat('dd/MM/yyyy HH:mm').format(fatura.data),
            '${_numero(fatura.consumo)} m³',
            formatoMoeda.format(fatura.valor),
          ],
      ],
      nota: equipa.faturasDetalhe.isEmpty
          ? 'Nenhuma fatura da equipa foi emitida neste período.'
          : null,
    );
  }

  /// Detalhe do cartão «Validado em comprovativos».
  Future<void> _detalheValidacoesEquipa(
    RelatorioColaboradores equipa,
    NumberFormat formatoMoeda,
  ) async {
    final aprovados = equipa.colaboradores.fold<int>(
      0,
      (soma, resumo) => soma + resumo.aprovacoes,
    );
    final rejeitados = equipa.colaboradores.fold<int>(
      0,
      (soma, resumo) => soma + resumo.rejeicoes,
    );

    await _dialogoDetalheRelatorio(
      titulo: 'Comprovativos validados pela equipa',
      descricao:
          'Comprovativos aprovados e rejeitados pela equipa em '
          '${_periodoFormatado(_periodoRelatorio)}. Só os aprovados entram no '
          'valor validado.',
      resumo: [
        ('Validações', equipa.totalValidacoes.toString()),
        ('Aprovados', aprovados.toString()),
        ('Rejeitados', rejeitados.toString()),
        ('Valor validado', formatoMoeda.format(equipa.valorValidado)),
        if (equipa.validacoesDetalhe.length < equipa.totalValidacoes)
          (
            'Em detalhe',
            '${equipa.validacoesDetalhe.length} de ${equipa.totalValidacoes}',
          ),
      ],
      colunas: const [
        'Colaborador',
        'Fatura',
        'Cliente',
        'Validação',
        'Estado',
        'Valor',
      ],
      colunasNumericas: const {5},
      linhas: [
        for (final validacao in equipa.validacoesDetalhe)
          <String>[
            validacao.colaboradorNome,
            validacao.numeroFatura.isEmpty ? '—' : validacao.numeroFatura,
            validacao.cliente.isEmpty ? '—' : validacao.cliente,
            formatarDataHora(validacao.data),
            validacao.rotuloEstado,
            formatoMoeda.format(validacao.valor),
          ],
      ],
      nota: equipa.validacoesDetalhe.isEmpty
          ? 'Nenhum comprovativo foi validado neste período.'
          : null,
    );
  }

  /// Diálogo genérico dos detalhes de um indicador do relatório.
  ///
  /// [resumo] são pares rótulo/valor mostrados como etiquetas, [colunas] e
  /// [linhas] formam a tabela e [colunasNumericas] alinha à direita as colunas
  /// de valores. A tabela mostra no máximo 300 linhas.
  Future<void> _dialogoDetalheRelatorio({
    required String titulo,
    required String descricao,
    required List<(String, String)> resumo,
    required List<String> colunas,
    required List<List<String>> linhas,
    Set<int> colunasNumericas = const {},
    String? nota,
  }) async {
    const limiteLinhas = 300;
    final visiveis = linhas.length > limiteLinhas
        ? linhas.sublist(0, limiteLinhas)
        : linhas;
    final avisos = [
      if (nota != null && nota.isNotEmpty) nota,
      if (visiveis.length < linhas.length)
        'A mostrar as primeiras ${visiveis.length} de ${linhas.length} '
            'linhas; reduza o período para ver o resto.',
    ];

    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 720),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        titulo,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                Text(descricao, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (rotulo, valor) in resumo)
                      _etiquetaDetalhe(rotulo, valor),
                  ],
                ),
                const SizedBox(height: 12),
                if (visiveis.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Sem registos para este indicador no período escolhido.',
                    ),
                  )
                else
                  Flexible(
                    child: SingleChildScrollView(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 18,
                          headingRowHeight: 40,
                          dataRowMinHeight: 32,
                          dataRowMaxHeight: 44,
                          columns: [
                            for (var i = 0; i < colunas.length; i++)
                              DataColumn(
                                numeric: colunasNumericas.contains(i),
                                label: Text(
                                  colunas[i],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                          rows: [
                            for (final linha in visiveis)
                              DataRow(
                                cells: [
                                  for (var i = 0; i < colunas.length; i++)
                                    DataCell(
                                      Text(
                                        i < linha.length ? linha[i] : '',
                                        textAlign: colunasNumericas.contains(i)
                                            ? TextAlign.right
                                            : TextAlign.start,
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (avisos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    avisos.join(' '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _detalheFaturas({
    required String titulo,
    required String descricao,
    required List<FaturaRelatorio> faturas,
    required NumberFormat formatoMoeda,
    double? valorTotal,
    int? quantidadeTotal,
    bool mostrarConsumo = false,
    bool mostrarAtraso = false,
  }) async {
    final valor =
        valorTotal ??
        faturas.fold<double>(0, (soma, fatura) => soma + fatura.valor);
    final quantidade = quantidadeTotal ?? faturas.length;
    final clientes = <String>{};
    for (final fatura in faturas) {
      clientes.add(
        fatura.clienteId.isNotEmpty ? fatura.clienteId : fatura.clienteNome,
      );
    }

    final colunas = <String>[
      'Cliente',
      'Fatura',
      'Emissão',
      'Vencimento',
      'Estado',
      'Valor',
    ];
    final numericas = <int>{5};
    if (mostrarConsumo) {
      colunas.add('Consumo');
      numericas.add(colunas.length - 1);
    }
    if (mostrarAtraso) {
      colunas.add('Atraso');
      numericas.add(colunas.length - 1);
    }

    await _dialogoDetalheRelatorio(
      titulo: titulo,
      descricao: descricao,
      resumo: [
        ('Faturas', quantidade.toString()),
        ('Valor', formatoMoeda.format(valor)),
        ('Clientes', clientes.length.toString()),
        if (faturas.length < quantidade)
          ('Em detalhe', '${faturas.length} de $quantidade'),
      ],
      colunas: colunas,
      colunasNumericas: numericas,
      linhas: [
        for (final fatura in faturas)
          <String>[
            fatura.identificacaoCliente,
            fatura.numero.isEmpty ? '—' : fatura.numero,
            _dataFormatada(fatura.emissao),
            _dataFormatada(fatura.vencimento),
            fatura.rotuloEstado,
            formatoMoeda.format(fatura.valor),
            if (mostrarConsumo) '${_numero(fatura.consumo)} m³',
            if (mostrarAtraso) '${fatura.diasAtraso} dia(s)',
          ],
      ],
    );
  }

  Future<void> _detalheClientes({
    required String titulo,
    required String descricao,
    required List<ClienteRelatorio> clientes,
    required NumberFormat formatoMoeda,
    int? total,
  }) async {
    final faturado = clientes.fold<double>(
      0,
      (soma, cliente) => soma + cliente.valorFaturado,
    );
    final vencido = clientes.fold<double>(
      0,
      (soma, cliente) => soma + cliente.valorVencido,
    );

    await _dialogoDetalheRelatorio(
      titulo: titulo,
      descricao: descricao,
      resumo: [
        ('Clientes', (total ?? clientes.length).toString()),
        ('Faturado', formatoMoeda.format(faturado)),
        ('Em dívida', formatoMoeda.format(vencido)),
        if (clientes.length < (total ?? clientes.length))
          ('Em detalhe', '${clientes.length} de $total'),
      ],
      colunas: const [
        'Cliente',
        'Código',
        'Situação',
        'Fatura no período',
        'Comprovativo',
        'Faturado',
        'Em dívida',
      ],
      colunasNumericas: const {5, 6},
      linhas: [
        for (final cliente in clientes)
          <String>[
            cliente.nome,
            cliente.codigo.isEmpty ? '—' : cliente.codigo,
            cliente.ativo ? 'Ativo' : 'Inativo',
            cliente.temFatura ? 'Sim' : 'Não',
            cliente.temComprovativo ? 'Sim' : 'Não',
            formatoMoeda.format(cliente.valorFaturado),
            formatoMoeda.format(cliente.valorVencido),
          ],
      ],
    );
  }

  /// Verdadeiro quando o estado do comprovativo é de aprovação.
  bool _comprovativoAprovado(String estado) {
    final valor = estado.trim().toLowerCase();
    return valor == 'aprovado' || valor == 'aprovada';
  }

  /// Verdadeiro quando o comprovativo ainda não tem decisão do administrador.
  bool _comprovativoPendente(String estado) {
    final valor = estado.trim().toLowerCase();
    return valor != 'aprovado' &&
        valor != 'aprovada' &&
        valor != 'rejeitado' &&
        valor != 'rejeitada';
  }

  Future<void> _detalheComprovativos({
    required String titulo,
    required String descricao,
    required List<ComprovativoRelatorio> comprovativos,
    required NumberFormat formatoMoeda,
    double? valorTotal,
    int? total,
  }) async {
    final valor =
        valorTotal ??
        comprovativos.fold<double>(
          0,
          (soma, comprovativo) => soma + comprovativo.valor,
        );
    final quantidade = total ?? comprovativos.length;
    final clientes = <String>{};
    for (final comprovativo in comprovativos) {
      clientes.add(
        comprovativo.codigo.isEmpty
            ? comprovativo.clienteNome
            : comprovativo.codigo,
      );
    }

    await _dialogoDetalheRelatorio(
      titulo: titulo,
      descricao: descricao,
      resumo: [
        ('Comprovativos', quantidade.toString()),
        ('Valor das faturas', formatoMoeda.format(valor)),
        ('Clientes', clientes.length.toString()),
        if (comprovativos.length < quantidade)
          ('Em detalhe', '${comprovativos.length} de $quantidade'),
      ],
      colunas: const [
        'Cliente',
        'Fatura',
        'Enviado em',
        'Estado',
        'Valor da fatura',
      ],
      colunasNumericas: const {4},
      linhas: [
        for (final comprovativo in comprovativos)
          <String>[
            comprovativo.identificacaoCliente,
            comprovativo.numeroFatura.isEmpty ? '—' : comprovativo.numeroFatura,
            _dataFormatada(comprovativo.dataUpload),
            comprovativo.rotuloEstado,
            formatoMoeda.format(comprovativo.valor),
          ],
      ],
    );
  }

  Future<void> _detalheAnexos({
    required String titulo,
    required String descricao,
    required List<AnexoRelatorio> anexos,
    required NumberFormat formatoMoeda,
    double? valorTotal,
    int? total,
  }) async {
    final valor =
        valorTotal ??
        anexos.fold<double>(0, (soma, anexo) => soma + anexo.valor);
    final quantidade = total ?? anexos.length;

    await _dialogoDetalheRelatorio(
      titulo: titulo,
      descricao: descricao,
      resumo: [
        ('Faturas anexadas', quantidade.toString()),
        ('Valor', formatoMoeda.format(valor)),
        if (anexos.length < quantidade)
          ('Em detalhe', '${anexos.length} de $quantidade'),
      ],
      colunas: const ['Cliente', 'Documento', 'Enviado em', 'Valor'],
      colunasNumericas: const {3},
      linhas: [
        for (final anexo in anexos)
          <String>[
            anexo.identificacaoCliente,
            anexo.numero.isEmpty ? '—' : anexo.numero,
            _dataFormatada(anexo.data),
            formatoMoeda.format(anexo.valor),
          ],
      ],
      nota:
          'Estes documentos foram enviados fora do sistema e não entram '
          'nas faturas emitidas nem no gráfico.',
    );
  }

  Future<bool> _guardarExportacao({
    required String nome,
    required Uint8List bytes,
    required String extensao,
    required MimeType tipo,
  }) async {
    final saver = FileSaver.instance;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final path = await saver.saveAs(
        name: nome,
        bytes: bytes,
        fileExtension: extensao,
        mimeType: tipo,
      );
      return path != null;
    }

    await saver.saveFile(
      name: nome,
      bytes: bytes,
      fileExtension: extensao,
      mimeType: tipo,
    );
    return true;
  }

  Future<void> _exportarResumoPdf() async {
    try {
      final periodo = _periodoRelatorio;
      final resumo = _resumoDoPeriodo(periodo);
      final equipa = _relatorioColaboradores(periodo);
      final anterior = _periodoAnterior(periodo);
      final resumoAnterior = anterior == null
          ? null
          : _resumoDoPeriodo(anterior);
      final formatoMoeda = NumberFormat.simpleCurrency(
        locale: 'pt_MZ',
        name: 'MZN',
      );
      final indicadores = <List<String>>[
        ['Total faturado no período', formatoMoeda.format(resumo.faturado)],
        ['Total pago', formatoMoeda.format(resumo.pago)],
        [
          'Valor em atraso (vencido por pagar)',
          formatoMoeda.format(resumo.vencido),
        ],
        ['Saldo em aberto', formatoMoeda.format(resumo.emAberto)],
        ['Taxa de cobrança', _percentagem(resumo.taxaCobranca)],
        ['Valor médio por fatura', formatoMoeda.format(resumo.ticketMedio)],
        [
          'Recebido por comprovativos aprovados',
          formatoMoeda.format(resumo.valorComprovativosAprovados),
        ],
        [
          'Faturas anexadas (fora do sistema)',
          '${resumo.anexadas} · ${formatoMoeda.format(resumo.anexado)}',
        ],
        ['Faturas emitidas', '${resumo.faturasEmitidas}'],
        ['Faturas pagas', '${resumo.faturasPagas}'],
        ['Faturas vencidas', '${resumo.faturasVencidas}'],
        ['Faturas em aberto', '${resumo.faturasEmAberto}'],
        ['Consumo faturado', '${_numero(resumo.consumoTotal)} m³'],
        ['Consumo médio por fatura', '${_numero(resumo.consumoMedio)} m³'],
        [
          'Clientes registados',
          '${resumo.clientesRegistados} (${resumo.clientesAtivos} ativos)',
        ],
        ['Clientes com fatura no período', '${resumo.clientesComFatura}'],
        [
          'Clientes que partilharam comprovativo',
          '${resumo.clientesComComprovativo}',
        ],
        ['Clientes em dívida', '${resumo.clientesEmDivida}'],
        ['Clientes sem fatura no período', '${resumo.clientesSemFatura}'],
        ['Comprovativos recebidos', '${resumo.comprovativos}'],
        [
          'Comprovativos por validar',
          '${resumo.comprovativosPorValidar} · '
              '${formatoMoeda.format(resumo.valorComprovativosPendentes)}',
        ],
        ['Comprovativos aprovados', '${resumo.comprovativosAprovados}'],
        ['Comprovativos rejeitados', '${resumo.comprovativosRejeitados}'],
        if (equipa.temDados) ...[
          ['Dias trabalhados pela equipa', '${equipa.diasComAtividade}'],
          [
            'Ações registadas pela equipa',
            '${equipa.totalAcoes} (${equipa.colaboradoresComAtividade} '
                'colaborador(es) com atividade)',
          ],
          ['Clientes atendidos pela equipa', '${equipa.clientesAtendidos}'],
          [
            'Faturado pela equipa',
            '${formatoMoeda.format(equipa.valorFaturado)} · '
                '${equipa.totalFaturas} fatura(s)',
          ],
          [
            'Validado em comprovativos',
            '${formatoMoeda.format(equipa.valorValidado)} · '
                '${equipa.totalValidacoes} validação(ões)',
          ],
          [
            'Consumo registado pela equipa',
            '${_numero(equipa.consumoRegistado)} m³',
          ],
        ],
      ];

      final documento = pw.Document();
      documento.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          maxPages: 20,
          build: (context) => [
            pw.Header(
              level: 0,
              child: pw.Text('Resumo do relatório de faturação'),
            ),
            pw.Text('Período: ${_periodoFormatado(periodo)}'),
            pw.Text(
              'Gerado em: '
              '${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now())}',
            ),
            if (resumoAnterior != null && resumoAnterior.faturado > 0)
              pw.Text(
                'Face ao período anterior — faturado: '
                '${formatarVariacao(resumo.faturado, resumoAnterior.faturado)}'
                ', pago: '
                '${formatarVariacao(resumo.pago, resumoAnterior.pago)}',
              ),
            pw.SizedBox(height: 14),
            pw.Header(level: 1, child: pw.Text('Indicadores')),
            pw.TableHelper.fromTextArray(
              headers: const ['Indicador', 'Valor'],
              data: indicadores,
            ),
            pw.SizedBox(height: 14),
            pw.Header(level: 1, child: pw.Text('Situação das faturas')),
            pw.TableHelper.fromTextArray(
              headers: const ['Estado', 'Faturas', 'Valor', '% do valor'],
              data: resumo.estados
                  .map(
                    (linha) => [
                      linha.rotulo,
                      linha.quantidade.toString(),
                      formatoMoeda.format(linha.valor),
                      _percentagem(linha.percentagemDoValor(resumo.faturado)),
                    ],
                  )
                  .toList(),
            ),
            if (resumo.devedores.isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Header(
                level: 1,
                child: pw.Text('Clientes com valores vencidos'),
              ),
              pw.TableHelper.fromTextArray(
                headers: const [
                  'Cliente',
                  'Código',
                  'Faturas',
                  'Atraso',
                  'Em dívida',
                ],
                data: resumo.devedores
                    .map(
                      (devedor) => [
                        devedor.nome,
                        devedor.codigo,
                        devedor.faturasVencidas.toString(),
                        '${devedor.diasAtraso} dia(s)',
                        formatoMoeda.format(devedor.valorVencido),
                      ],
                    )
                    .toList(),
              ),
            ],
            if (equipa.temDados) ...[
              pw.SizedBox(height: 14),
              pw.Header(
                level: 1,
                child: pw.Text('Atividade da equipa no período'),
              ),
              pw.TableHelper.fromTextArray(
                headers: const [
                  'Colaborador',
                  'Perfil',
                  'Dias',
                  'Leituras',
                  'Faturas',
                  'Valor faturado',
                  'Anexos',
                  'Validações',
                  'Pedidos',
                  'Clientes',
                  'Ações',
                ],
                data: [
                  for (final colaborador in equipa.colaboradores)
                    [
                      colaborador.nome,
                      rotuloPerfil(colaborador.perfil),
                      colaborador.diasAtividade.toString(),
                      colaborador.leituras.toString(),
                      colaborador.faturas.toString(),
                      formatoMoeda.format(colaborador.valorFaturado),
                      colaborador.anexos.toString(),
                      '${colaborador.aprovacoes}/'
                          '${colaborador.rejeicoes}',
                      colaborador.pedidos.toString(),
                      colaborador.clientesAtendidos.toString(),
                      colaborador.totalAcoes.toString(),
                    ],
                ],
              ),
            ],
            if (equipa.colaboradores.any((c) => c.clientes.isNotEmpty)) ...[
              pw.SizedBox(height: 14),
              pw.Header(
                level: 1,
                child: pw.Text('Clientes atendidos (top 5 por colaborador)'),
              ),
              pw.TableHelper.fromTextArray(
                headers: const ['Colaborador', 'Cliente', 'Ações'],
                data: [
                  for (final colaborador in equipa.colaboradores)
                    for (final cliente in colaborador.clientes.take(5))
                      [
                        colaborador.nome,
                        cliente.identificacao,
                        cliente.acoes.toString(),
                      ],
                ],
              ),
            ],
            pw.SizedBox(height: 14),
            pw.Text(
              'Notas: os valores pagos usam a data de emissão da fatura; os '
              'valores vencidos usam a data de vencimento; os comprovativos '
              'são contados pela data de envio, porque a base de dados não '
              'guarda a data de pagamento confirmada.',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ),
      );

      final bytes = await documento.save();
      final guardado = await _guardarExportacao(
        nome:
            'resumo_relatorio_${DateFormat('yyyyMMdd').format(DateTime.now())}',
        bytes: Uint8List.fromList(bytes),
        extensao: 'pdf',
        tipo: MimeType.pdf,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            guardado
                ? 'Resumo do relatório exportado em PDF.'
                : 'Exportação cancelada; o ficheiro não foi guardado.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao gerar o resumo do relatório: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  String _dataFormatada(dynamic valor) {
    final data = _dataRegisto(valor);
    return data == null ? '—' : DateFormat('dd/MM/yyyy HH:mm').format(data);
  }

  String _dataCurta(dynamic valor) {
    final data = _dataRegisto(valor);
    return data == null ? '—' : DateFormat('dd/MM/yyyy').format(data);
  }

  String _periodoFormatado(DateTimeRange periodo) {
    return '${DateFormat('dd/MM/yyyy').format(periodo.start)} a '
        '${DateFormat('dd/MM/yyyy').format(periodo.end)}';
  }

  Future<void> _exportarRelatorioPdf() async {
    try {
      final periodo = _periodoRelatorio;
      final faturas = _faturasNoPeriodo(periodo);
      final anexadas = _faturasAnexadas
          .where((fatura) => _estaNoPeriodo(fatura['created_at'], periodo))
          .toList();
      final comprovativos = _comprovativos
          .where((comp) => _estaNoPeriodo(comp['data_upload'], periodo))
          .toList();
      final resumo = _resumoDoPeriodo(periodo);
      final incumpridas = _incumprimentosNoPeriodo(periodo);
      final formatoMoeda = NumberFormat.simpleCurrency(
        locale: 'pt_MZ',
        name: 'MZN',
      );
      final pagas = faturas
          .where(
            (fatura) => fatura['estado']?.toString().toLowerCase() == 'pago',
          )
          .fold<num>(0, (total, fatura) => total + _valorFatura(fatura));
      final documento = pw.Document();
      documento.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4.landscape,
          maxPages: 10000,
          build: (context) => [
            pw.Header(
              level: 0,
              child: pw.Text('Relatório histórico de faturação'),
            ),
            pw.Text('Período: ${_periodoFormatado(periodo)}'),
            pw.SizedBox(height: 8),
            pw.Text(
              'Faturado: ${formatoMoeda.format(faturas.fold<num>(0, (total, fatura) => total + _valorFatura(fatura)))}'
              '  |  Pago: ${formatoMoeda.format(pagas)}'
              '  |  Faturas vencidas: ${incumpridas.length}'
              '  |  Valor vencido: ${formatoMoeda.format(incumpridas.fold<num>(0, (total, fatura) => total + _valorFatura(fatura)))}',
            ),
            pw.Text(
              'Taxa de cobrança: ${_percentagem(resumo.taxaCobranca)}'
              '  |  Saldo em aberto: ${formatoMoeda.format(resumo.emAberto)}'
              '  |  Clientes: ${resumo.clientesRegistados}'
              '  |  Partilharam comprovativo: ${resumo.clientesComComprovativo}'
              '  |  Comprovativos: ${resumo.comprovativos}'
              '  |  Clientes em dívida: ${resumo.clientesEmDivida}'
              '  |  Consumo faturado: ${_numero(resumo.consumoTotal)} m³',
            ),
            pw.SizedBox(height: 14),
            pw.Header(level: 1, child: pw.Text('Faturas emitidas')),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Data',
                'N.º fatura',
                'Cliente',
                'Valor',
                'Estado',
              ],
              data: faturas
                  .map(
                    (fatura) => [
                      _dataFormatada(fatura['data_emissao']),
                      fatura['numero_fatura']?.toString() ?? '—',
                      _nomeCliente(fatura['clientes']),
                      formatoMoeda.format(_valorFatura(fatura)),
                      fatura['estado']?.toString() ?? '—',
                    ],
                  )
                  .toList(),
            ),
            pw.SizedBox(height: 14),
            pw.Header(level: 1, child: pw.Text('Faturas anexadas')),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Data de envio',
                'N.º fatura',
                'Cliente',
                'Valor',
                'Estado',
              ],
              data: anexadas
                  .map(
                    (fatura) => [
                      _dataFormatada(fatura['created_at']),
                      fatura['numero_fatura']?.toString() ?? '—',
                      _nomeCliente(fatura['clientes']),
                      formatoMoeda.format(_valorFatura(fatura)),
                      fatura['estado']?.toString() ?? '—',
                    ],
                  )
                  .toList(),
            ),
            pw.SizedBox(height: 14),
            pw.Header(level: 1, child: pw.Text('Comprovativos de pagamento')),
            pw.TableHelper.fromTextArray(
              headers: const [
                'Data de envio',
                'N.º fatura',
                'Cliente',
                'Valor',
                'Estado',
              ],
              data: comprovativos.map((comp) {
                final fatura = comp['faturas'] ?? {};
                return [
                  _dataFormatada(comp['data_upload']),
                  fatura['numero_fatura']?.toString() ?? '—',
                  _nomeCliente(fatura['clientes']),
                  formatoMoeda.format(_valorFatura(fatura)),
                  comp['estado']?.toString() ?? '—',
                ];
              }).toList(),
            ),
            pw.SizedBox(height: 14),
            pw.Text(
              'Os valores pagos são agrupados pela data de emissão, pois a '
              'base atual não guarda a data de pagamento confirmado.',
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ),
      );

      final bytes = await documento.save();
      final guardado = await _guardarExportacao(
        nome:
            'historico_faturacao_${DateFormat('yyyyMMdd').format(DateTime.now())}',
        bytes: Uint8List.fromList(bytes),
        extensao: 'pdf',
        tipo: MimeType.pdf,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            guardado
                ? 'Relatório PDF exportado.'
                : 'Exportação cancelada; o ficheiro não foi guardado.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao gerar PDF do histórico: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  String _campoCsv(Object? valor) {
    final texto = valor?.toString() ?? '';
    final seguro = RegExp(r'^\s*[=+\-@]').hasMatch(texto) ? "'$texto" : texto;
    return '"${seguro.replaceAll('"', '""')}"';
  }

  Future<void> _exportarRelatorioCsv() async {
    try {
      final periodo = _periodoRelatorio;
      final faturas = _faturasNoPeriodo(periodo);
      final anexadas = _faturasAnexadas
          .where((fatura) => _estaNoPeriodo(fatura['created_at'], periodo))
          .toList();
      final comprovativos = _comprovativos
          .where((comp) => _estaNoPeriodo(comp['data_upload'], periodo))
          .toList();
      final linhas = <List<Object?>>[
        [
          'Tipo',
          'Data',
          'Número',
          'Cliente',
          'Email',
          'Código',
          'Consumo',
          'Valor MZN',
          'Vencimento',
          'Estado',
        ],
      ];
      for (final fatura in faturas) {
        final cliente = fatura['clientes'] ?? {};
        linhas.add([
          'Fatura emitida',
          _dataFormatada(fatura['data_emissao']),
          fatura['numero_fatura'] ?? '',
          _nomeCliente(cliente),
          cliente['email'] ?? '',
          cliente['codigo_cliente'] ?? '',
          fatura['consumo'] ?? '',
          _valorFatura(fatura),
          _dataFormatada(fatura['data_vencimento']),
          fatura['estado'] ?? '',
        ]);
      }
      for (final fatura in anexadas) {
        final cliente = fatura['clientes'] ?? {};
        linhas.add([
          'Fatura anexada',
          _dataFormatada(fatura['created_at']),
          fatura['numero_fatura'] ?? '',
          _nomeCliente(cliente),
          cliente['email'] ?? '',
          cliente['codigo_cliente'] ?? '',
          '',
          _valorFatura(fatura),
          _dataFormatada(fatura['data_vencimento']),
          fatura['estado'] ?? '',
        ]);
      }
      for (final comp in comprovativos) {
        final fatura = comp['faturas'] ?? {};
        final cliente = fatura['clientes'] ?? {};
        linhas.add([
          'Comprovativo de pagamento',
          _dataFormatada(comp['data_upload']),
          fatura['numero_fatura'] ?? '',
          _nomeCliente(cliente),
          cliente['email'] ?? '',
          cliente['codigo_cliente'] ?? '',
          fatura['consumo'] ?? '',
          _valorFatura(fatura),
          '',
          comp['estado'] ?? '',
        ]);
      }

      final csv = StringBuffer('\uFEFFsep=;\r\n');
      for (final linha in linhas) {
        csv.writeln(linha.map(_campoCsv).join(';'));
      }
      final guardado = await _guardarExportacao(
        nome:
            'historico_faturacao_${DateFormat('yyyyMMdd').format(DateTime.now())}',
        bytes: Uint8List.fromList(utf8.encode(csv.toString())),
        extensao: 'csv',
        tipo: MimeType.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            guardado
                ? 'CSV exportado; pode abrir o histórico no Excel.'
                : 'Exportação cancelada; o ficheiro não foi guardado.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao exportar histórico CSV: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Future<void> _gerarPdfFatura(Map<String, dynamic> fatura) async {
    try {
      final cliente = fatura['clientes'] ?? {};
      final formatoMoeda = NumberFormat.simpleCurrency(
        locale: 'pt_MZ',
        name: 'MZN',
      );
      final numero = fatura['numero_fatura']?.toString() ?? '';
      final bytes = await construirPdfFatura(
        DadosPdfFatura(
          numero: numero,
          cliente: _nomeCliente(cliente),
          email: _campoTextoMapa(cliente, 'email'),
          codigoCliente: _campoTextoMapa(cliente, 'codigo_cliente'),
          consumo: '${fatura['consumo'] ?? '—'} m³',
          valorFormatado: formatoMoeda.format(_valorFatura(fatura)),
          data: _dataFormatada(fatura['data_emissao']),
          vencimento: _dataFormatada(fatura['data_vencimento']),
          estado: fatura['estado']?.toString().toUpperCase() ?? '—',
        ),
      );
      final guardado = await _guardarExportacao(
        nome: nomeFicheiroPdfFatura(numero),
        bytes: bytes,
        extensao: 'pdf',
        tipo: MimeType.pdf,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            guardado
                ? 'Fatura PDF exportada.'
                : 'Exportação cancelada; a fatura não foi guardada.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao gerar PDF da fatura: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Widget _buildPainelFaturas() {
    final anexadasPendentes = _faturasAnexadas
        .where((fatura) => fatura['estado'] == 'pendente')
        .length;
    final faturasPorAprovar = _faturasPendentesAprovacao.length;
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _botaoPeriodo(
                      _filtroDataFaturas,
                      _selecionarPeriodoFaturas,
                      placeholder: 'Filtrar por datas',
                    ),
                  ),
                ),
                if (_filtroDataFaturas != null)
                  IconButton(
                    tooltip: 'Limpar período',
                    onPressed: () => setState(() => _filtroDataFaturas = null),
                    icon: const Icon(Icons.clear),
                  ),
              ],
            ),
          ),
          _campoPesquisa(_pesquisaFaturas, 'Pesquisar fatura, cliente ou data'),
          TabBar(
            isScrollable: true,
            tabs: [
              Tab(
                text: faturasPorAprovar > 0
                    ? 'Faturas ($faturasPorAprovar)'
                    : 'Faturas',
              ),
              Tab(
                text: anexadasPendentes > 0
                    ? 'Anexadas ($anexadasPendentes)'
                    : 'Anexadas',
              ),
              const Tab(text: 'Pagamentos'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildListaFaturasSistema(),
                _buildListaFaturasAnexadas(),
                _buildListaComprovativos(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListaFaturasSistema() {
    final pesquisa = _pesquisaFaturas.text.trim().toLowerCase();
    final todas = <Map<String, dynamic>>[
      ..._faturasPendentesAprovacao,
      ..._faturas,
      ..._faturasRejeitadasAprovacao,
    ];
    final faturas = todas.where((fatura) {
      final data = _textoData(fatura['data_emissao']);
      final vencimento = _textoData(fatura['data_vencimento']);
      final dentroDoPeriodo =
          _filtroDataFaturas == null ||
          _estaNoPeriodo(fatura['data_emissao'], _filtroDataFaturas) ||
          _estaNoPeriodo(fatura['data_vencimento'], _filtroDataFaturas);
      return dentroDoPeriodo &&
          (_corresponde(fatura['numero_fatura'], pesquisa) ||
              _corresponde(fatura['estado'], pesquisa) ||
              _corresponde(fatura['aprovacao_estado'], pesquisa) ||
              _textoCliente(fatura['clientes']).contains(pesquisa) ||
              data.contains(pesquisa) ||
              vencimento.contains(pesquisa));
    }).toList();
    final count = pesquisa.isNotEmpty
        ? faturas.length
        : _faturasVisiveis.clamp(0, faturas.length).toInt();
    final mostradas = faturas.take(count).toList();

    return Column(
      children: [
        Expanded(
          child: mostradas.isEmpty
              ? const Center(child: Text('Nenhuma fatura encontrada.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount:
                      mostradas.length + (count < faturas.length ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == mostradas.length) {
                      return TextButton(
                        onPressed: () => setState(() => _faturasVisiveis += 10),
                        child: const Text('Ver faturas mais antigas'),
                      );
                    }
                    final fatura = mostradas[index];
                    final cliente = fatura['clientes'];
                    final nomeCliente = cliente is Map
                        ? (cliente['nome'] ?? cliente['email'] ?? 'Cliente')
                        : 'Cliente';
                    final formatoMoeda = NumberFormat.simpleCurrency(
                      locale: 'pt_MZ',
                      name: 'MZN',
                    );
                    final aprovacao = _aprovacaoDaFatura(fatura);
                    final pendenteAprovacao = aprovacao == 'pendente';
                    final estadoRotulo = rotuloEstadoFaturaCliente(
                      origem: OrigemFatura.sistema,
                      estado: fatura['estado']?.toString() ?? '',
                      aprovacaoEstado: aprovacao,
                    );
                    final numeroFatura = (fatura['numero_fatura'] ?? '—')
                        .toString();
                    final temFotoContador =
                        _caminhoFotoContadorFatura(fatura) != null ||
                        fatura['leitura_id'] != null;

                    final acoes = <Widget>[
                      if (pendenteAprovacao) ...[
                        IconButton(
                          tooltip: 'Rejeitar leitura',
                          icon: const Icon(Icons.close, color: CoresApp.perigo),
                          onPressed: () => _validarFaturaSistema(
                            fatura['id'].toString(),
                            false,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Aprovar leitura',
                          icon: const Icon(
                            Icons.check,
                            color: CoresApp.sucesso,
                          ),
                          onPressed: () => _validarFaturaSistema(
                            fatura['id'].toString(),
                            true,
                          ),
                        ),
                      ] else if (aprovacao != 'rejeitada')
                        IconButton(
                          tooltip: 'Gerar fatura em PDF',
                          icon: const Icon(
                            Icons.picture_as_pdf,
                            color: CoresApp.perigo,
                          ),
                          onPressed: () => _gerarPdfFatura(fatura),
                        ),
                    ];

                    return CartaoDetalhesFatura(
                      detalhe: DetalheFatura(
                        numero: numeroFatura,
                        estadoRotulo: estadoRotulo,
                        corEstado: _corEstadoFaturaSistema(fatura),
                        valorFormatado: formatoMoeda.format(
                          _valorFatura(fatura),
                        ),
                        cliente: nomeCliente.toString(),
                        email: _campoTextoMapa(cliente, 'email'),
                        codigoCliente: _campoTextoMapa(
                          cliente,
                          'codigo_cliente',
                        ),
                        consumo: _consumoFormatado(fatura['consumo']),
                        dataReferenciaRotulo: 'Emitida em',
                        dataReferencia: fatura['data_emissao'] == null
                            ? null
                            : _dataFormatada(fatura['data_emissao']),
                        vencimento: fatura['data_vencimento'] == null
                            ? null
                            : _dataCurta(fatura['data_vencimento']),
                        origemRotulo: 'Origem',
                        origem: 'Gerada pela leitura do contador',
                        fotoContadorDisponivel: temFotoContador,
                        aoVerFotoContador: temFotoContador
                            ? () => _verFotoContadorFatura(fatura)
                            : null,
                        acoes: acoes,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildListaFaturasAnexadas() {
    final pesquisa = _pesquisaFaturas.text.trim().toLowerCase();
    final faturas = _faturasAnexadas.where((fatura) {
      final data = _textoData(fatura['created_at']);
      final vencimento = _textoData(fatura['data_vencimento']);
      final dentroDoPeriodo =
          _filtroDataFaturas == null ||
          _estaNoPeriodo(fatura['created_at'], _filtroDataFaturas) ||
          _estaNoPeriodo(fatura['data_vencimento'], _filtroDataFaturas);
      return dentroDoPeriodo &&
          (_corresponde(fatura['numero_fatura'], pesquisa) ||
              _corresponde(fatura['estado'], pesquisa) ||
              _textoCliente(fatura['clientes']).contains(pesquisa) ||
              data.contains(pesquisa) ||
              vencimento.contains(pesquisa));
    }).toList();
    final count = pesquisa.isNotEmpty
        ? faturas.length
        : _anexadasVisiveis.clamp(0, faturas.length).toInt();
    final mostradas = faturas.take(count).toList();

    return Column(
      children: [
        Expanded(
          child: mostradas.isEmpty
              ? const Center(child: Text('Nenhuma fatura anexada encontrada.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount:
                      mostradas.length + (count < faturas.length ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == mostradas.length) {
                      return TextButton(
                        onPressed: () =>
                            setState(() => _anexadasVisiveis += 10),
                        child: const Text('Ver faturas anexadas mais antigas'),
                      );
                    }
                    final fatura = mostradas[index];
                    final cliente = fatura['clientes'];
                    final nomeCliente = cliente is Map
                        ? (cliente['nome'] ?? cliente['email'] ?? 'Cliente')
                        : 'Cliente';
                    final estado = fatura['estado'];
                    final estadoNormalizado = (estado ?? '')
                        .toString()
                        .trim()
                        .toLowerCase();
                    final pendente = estadoNormalizado == 'pendente';
                    final numeroFatura = (fatura['numero_fatura'] ?? '—')
                        .toString();
                    final formatoMoeda = NumberFormat.simpleCurrency(
                      locale: 'pt_MZ',
                      name: 'MZN',
                    );
                    final temFoto = (fatura['foto_fatura_url'] ?? '')
                        .toString()
                        .trim()
                        .isNotEmpty;

                    return CartaoDetalhesFatura(
                      detalhe: DetalheFatura(
                        numero: numeroFatura,
                        estadoRotulo: rotuloEstadoFaturaCliente(
                          origem: OrigemFatura.anexada,
                          estado: estado.toString(),
                        ),
                        corEstado: _corEstadoFaturaAnexada(estado),
                        valorFormatado: formatoMoeda.format(
                          _valorFatura(fatura),
                        ),
                        cliente: nomeCliente.toString(),
                        email: _campoTextoMapa(cliente, 'email'),
                        codigoCliente: _campoTextoMapa(
                          cliente,
                          'codigo_cliente',
                        ),
                        dataReferenciaRotulo: 'Registada em',
                        dataReferencia: fatura['created_at'] == null
                            ? null
                            : _dataFormatada(fatura['created_at']),
                        vencimento: fatura['data_vencimento'] == null
                            ? null
                            : _dataCurta(fatura['data_vencimento']),
                        origemRotulo: 'Origem',
                        origem: 'Anexada pelo cliente',
                        icone: Icons.attach_file_rounded,
                        fotoFaturaDisponivel: temFoto,
                        aoVerFotoFatura: temFoto
                            ? () => _verImagem(
                                'faturas',
                                fatura['foto_fatura_url'],
                                'Fatura $numeroFatura',
                              )
                            : null,
                        acoes: pendente
                            ? [
                                IconButton(
                                  tooltip: 'Rejeitar fatura',
                                  icon: const Icon(
                                    Icons.close,
                                    color: CoresApp.perigo,
                                  ),
                                  onPressed: () => _validarFaturaAnexada(
                                    fatura['id'],
                                    false,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Aprovar fatura',
                                  icon: const Icon(
                                    Icons.check,
                                    color: CoresApp.sucesso,
                                  ),
                                  onPressed: () =>
                                      _validarFaturaAnexada(fatura['id'], true),
                                ),
                              ]
                            : const [],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PontoRelatorio {
  const _PontoRelatorio(this.rotulo, this.valor);

  final String rotulo;
  final double valor;
}
