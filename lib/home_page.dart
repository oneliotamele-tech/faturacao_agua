import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'login_page.dart';
import 'registo_page.dart';
import 'alterar_leitura_inicial_dialog.dart';
import 'captura_contador_page.dart';
import 'confirmar_saida.dart';
import 'leitura_inicial.dart';
import 'pedidos_e_lixeira.dart';
import 'upload_comprovativo_page.dart';
import 'admin_page.dart';
import 'colaborador_page.dart';
import 'anexar_fatura_page.dart';
import 'programador_page.dart';
import 'definicoes_page.dart';
import 'fatura_pdf.dart';
import 'faturas_cliente.dart';
import 'gota_carregamento.dart';
import 'separadores_faturas.dart';
import 'tarifa_agua.dart';
import 'tema_app.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  String _nome = 'A carregar...';
  String _role = '';
  String? _empresaNome;
  bool _isLoading = true;
  String? _erroCarregamento;
  bool _contaPendente = false;
  String? _empresaBloqueada;
  List<Map<String, dynamic>> _faturas = [];
  List<Map<String, dynamic>> _faturasAnexadas = [];
  List<Map<String, dynamic>> _leituras = [];
  Set<String> _pedidosEliminacaoPendentes = {};
  String? _clienteId;
  double? _leituraInicial;
  bool _leituraInicialPendente = false;
  final _pesquisaFaturasController = TextEditingController();
  StreamSubscription<AuthState>? _authSubscription;
  bool _aTerminarSessao = false;

  /// Separadores do painel do cliente: Pendentes → Aprovadas → Rejeitadas.
  late final TabController _tabFaturas;
  int _indiceGrupoFaturas = 0;

  @override
  void initState() {
    super.initState();
    _tabFaturas = TabController(
      length: gruposSeparadoresFaturas.length,
      vsync: this,
    )..addListener(_aoTrocarSeparadorFaturas);

    // Se a sessão terminar (refresh token inválido, logout noutro
    // dispositivo, etc.) devolvemos o utilizador ao ecrã de login em vez de
    // o deixar preso num painel sem dados.
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      data,
    ) {
      if (kDebugMode) {
        debugPrint(
          '[auth] evento=${data.event.name} '
          'sessao=${data.session != null}',
        );
      }
      if (!mounted) return;
      if (data.event == AuthChangeEvent.signedOut && !_aTerminarSessao) {
        _voltarAoLogin(mensagem: 'A sua sessão terminou. Entre novamente.');
      }
    });
    _carregarDados();
  }

  /// Mantém a lista de faturas sincronizada com o separador escolhido.
  void _aoTrocarSeparadorFaturas() {
    if (_indiceGrupoFaturas == _tabFaturas.index) return;
    setState(() => _indiceGrupoFaturas = _tabFaturas.index);
  }

  Future<void> _carregarDados() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _erroCarregamento = null;
        _contaPendente = false;
      });
    }

    try {
      final supabase = Supabase.instance.client;
      final user = await _utilizadorAutenticado(supabase.auth);

      if (user == null) {
        // Sem sessão válida: volta ao login em vez de mostrar erro fatal.
        _voltarAoLogin(mensagem: 'Sessão expirada. Entre novamente.');
        return;
      }

      final estadoEmpresa = Map<String, dynamic>.from(
        await supabase.rpc('obter_estado_empresa_atual') as Map,
      );
      final estadoEmpresaAtual = estadoEmpresa['estado']?.toString();
      if (estadoEmpresaAtual == 'eliminacao_pendente' ||
          estadoEmpresaAtual == 'arquivada' ||
          estadoEmpresaAtual == 'pausada' ||
          estadoEmpresaAtual == 'conta_pausada' ||
          estadoEmpresaAtual == 'eliminacao_conta_pendente' ||
          estadoEmpresaAtual == 'conta_arquivada') {
        if (mounted) {
          setState(() {
            _nome = user.email?.split('@').first ?? 'Utilizador';
            _role = '';
            _empresaNome = estadoEmpresa['empresa']?.toString();
            _empresaBloqueada = estadoEmpresaAtual;
            _contaPendente = false;
            _isLoading = false;
            _erroCarregamento = null;
          });
        }
        return;
      }

      Map<String, dynamic>? profileData;
      try {
        profileData = await supabase
            .from('profiles')
            .select('nome, role, empresa_id, empresas(nome)')
            .eq('id', user.id)
            .maybeSingle();
      } on PostgrestException catch (e) {
        final isRecursion = e.message.contains('infinite recursion');
        if (!isRecursion) rethrow;
      }

      String role = '';
      String nome = '';
      String? empresaNome;
      final empresaRelacionada = profileData?['empresas'];
      if (empresaRelacionada is Map<String, dynamic>) {
        empresaNome = empresaRelacionada['nome'] as String?;
      }

      if (profileData != null) {
        role = (profileData['role'] as String?)?.trim().toLowerCase() ?? '';
        nome = (profileData['nome'] as String?)?.trim() ?? '';
      }

      if (role.isEmpty) {
        final metadata = user.userMetadata ?? {};
        nome =
            (metadata['nome'] as String?)?.trim() ??
            (metadata['full_name'] as String?)?.trim() ??
            nome;
      }

      if (role.isEmpty ||
          role == 'pendente' ||
          (role != 'programador' && profileData?['empresa_id'] == null)) {
        if (mounted) {
          setState(() {
            _nome = nome.isNotEmpty
                ? nome
                : user.email?.split('@').first ?? 'Utilizador';
            _role = '';
            _empresaNome = empresaNome;
            _contaPendente = true;
            _isLoading = false;
          });
        }
        return;
      }

      List<Map<String, dynamic>> faturasCarregadas = [];
      List<Map<String, dynamic>> faturasAnexadasCarregadas = [];
      List<Map<String, dynamic>> leiturasCarregadas = [];
      Set<String> pedidosPendentes = {};
      String? clienteId;
      double? leituraInicial;
      var leituraInicialPendente = false;
      if (role == 'client') {
        Map<String, dynamic>? clienteData;
        try {
          clienteData = await supabase
              .from('clientes')
              .select('id, leitura_inicial')
              .eq('profile_id', user.id)
              .maybeSingle();
        } on PostgrestException catch (e) {
          // Compatibilidade enquanto a migração da leitura inicial não estiver
          // aplicada: o painel continua a funcionar sem o campo.
          if (e.code != '42703' && !e.message.contains('leitura_inicial')) {
            rethrow;
          }
          clienteData = await supabase
              .from('clientes')
              .select('id')
              .eq('profile_id', user.id)
              .maybeSingle();
        }

        if (clienteData != null) {
          clienteId = clienteData['id']?.toString();
          leituraInicial = lerLeituraInicial(clienteData['leitura_inicial']);

          final faturasData = await supabase
              .from('faturas')
              .select(
                '*, leituras(foto_contador_url), '
                'clientes(nome, email, codigo_cliente)',
              )
              .eq('cliente_id', clienteData['id'])
              .order('data_emissao', ascending: false);

          faturasCarregadas = List<Map<String, dynamic>>.from(faturasData);

          final faturasAnexadasData = await supabase
              .from('faturas_anexadas')
              .select('*, clientes(nome, email, codigo_cliente)')
              .eq('cliente_id', clienteData['id'])
              .order('created_at', ascending: false);

          faturasAnexadasCarregadas = List<Map<String, dynamic>>.from(
            faturasAnexadasData,
          );

          final leiturasData = await supabase
              .from('leituras')
              .select(
                'id, data_leitura, leitura_anterior, leitura_actual, consumo, foto_contador_url',
              )
              .eq('cliente_id', clienteData['id'])
              .order('data_leitura', ascending: false);

          leiturasCarregadas = List<Map<String, dynamic>>.from(leiturasData);

          final pedidosData = await supabase
              .from('solicitacoes_eliminacao')
              .select('entidade, registo_id')
              .eq('solicitado_por', user.id)
              .eq('estado', 'pendente');

          pedidosPendentes = pedidosData
              .map((pedido) => '${pedido['entidade']}:${pedido['registo_id']}')
              .toSet();

          try {
            // Consulta por cliente, não apenas pelo autor: o colaborador também
            // pode pedir a correção e o cliente deve ver o estado pendente. A
            // policy `pedido_alteracao_select_cliente_leitura_inicial` limita o
            // resultado aos pedidos de leitura inicial do próprio cliente.
            final pedidosAlteracao = await supabase
                .from('pedidos_alteracao')
                .select('dados_novos')
                .eq('entidade', 'clientes')
                .eq('tipo', 'editar')
                .eq('registo_id', clienteData['id'])
                .eq('estado', 'pendente');
            leituraInicialPendente = pedidosAlteracao.any((pedido) {
              final dados = pedido['dados_novos'];
              return dados is Map && dados.containsKey('leitura_inicial');
            });
          } catch (_) {
            // A tabela de pedidos de alteração pode ainda não existir.
          }
        }
      }

      if (mounted) {
        setState(() {
          _nome = nome.isNotEmpty ? nome : 'Utilizador';
          _role = role;
          _empresaNome = empresaNome;
          _empresaBloqueada = null;
          _faturas = faturasCarregadas;
          _faturasAnexadas = faturasAnexadasCarregadas;
          _leituras = leiturasCarregadas;
          _pedidosEliminacaoPendentes = pedidosPendentes;
          _clienteId = clienteId;
          _leituraInicial = leituraInicial;
          _leituraInicialPendente = leituraInicialPendente;
          _isLoading = false;
          _erroCarregamento = null;
        });
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[painel] erro em _carregarDados: $e');
      }
      if (mounted) {
        final mensagem = switch (e) {
          PostgrestException(:final code, :final message) =>
            'Não foi possível comunicar com a base de dados. '
                '(${code ?? 'sem código'}: $message)',
          AuthException(:final message) => message,
          Exception() => e.toString().replaceFirst('Exception: ', ''),
          _ => 'Não foi possível carregar o seu painel.',
        };
        setState(() {
          _nome = 'Não foi possível carregar';
          _isLoading = false;
          _erroCarregamento = mensagem;
        });
      }
    }
  }

  /// Devolve o utilizador autenticado, aguardando brevemente pela reposição da
  /// sessão persistida.
  ///
  /// O `Supabase.initialize()` recupera a sessão em segundo plano
  /// (`recoverSession()` não é aguardado), por isso `currentUser` pode estar
  /// nulo no primeiro frame mesmo com uma sessão guardada no dispositivo.
  Future<User?> _utilizadorAutenticado(GoTrueClient auth) async {
    final atual = auth.currentUser;
    if (atual != null) return atual;

    try {
      return await auth.onAuthStateChange
          .where((estado) => estado.session?.user != null)
          .map((estado) => estado.session!.user)
          .first
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return auth.currentUser;
    } catch (_) {
      return auth.currentUser;
    }
  }

  /// Termina a navegação atual e devolve o utilizador ao ecrã de login.
  void _voltarAoLogin({String? mensagem}) {
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (route) => false,
    );

    if (mensagem != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(mensagem), backgroundColor: CoresApp.aviso),
      );
    }
  }

  Future<void> _logout() async {
    if (_aTerminarSessao) return;
    final confirmado = await confirmarSaida(context);
    if (!confirmado || !mounted) return;

    _aTerminarSessao = true;
    String? auditError;
    try {
      await Supabase.instance.client.rpc(
        'registar_evento_sessao',
        params: {'p_acao': 'logout'},
      );
    } catch (error) {
      auditError = error.toString();
    }
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;

    _voltarAoLogin(
      mensagem: auditError == null
          ? null
          : 'Sessão encerrada, mas não foi possível registar o logout: $auditError',
    );
  }

  Future<void> _abrirDefinicoes() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => DefinicoesPage(role: _role)));
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _tabFaturas
      ..removeListener(_aoTrocarSeparadorFaturas)
      ..dispose();
    _pesquisaFaturasController.dispose();
    super.dispose();
  }

  Future<void> _solicitarEliminacao({
    required String entidade,
    required String registoId,
    required String referencia,
  }) async {
    final chave = '$entidade:$registoId';
    if (_pedidosEliminacaoPendentes.contains(chave)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Já existe um pedido pendente para este registo.'),
          backgroundColor: CoresApp.aviso,
        ),
      );
      return;
    }

    final motivoController = TextEditingController();
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pedir eliminação?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'O pedido de eliminação de $referencia será enviado ao '
                'administrador. O registo só é eliminado após aprovação.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: motivoController,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Motivo (opcional)',
                ),
              ),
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
            child: const Text('Enviar pedido'),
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
        'solicitar_eliminacao_registo',
        params: {
          'p_entidade': entidade,
          'p_registo_id': registoId,
          'p_motivo': motivoController.text.trim().isEmpty
              ? null
              : motivoController.text.trim(),
        },
      );
      await _carregarDados();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pedido enviado. Aguarde a aprovação do administrador.',
          ),
          backgroundColor: CoresApp.sucesso,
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

  /// Pede ao administrador a correção da leitura da fatura anterior.
  ///
  /// O cliente não escreve diretamente em `clientes`: a RPC cria um pedido
  /// pendente e só a aprovação do administrador altera o valor.
  Future<void> _pedirAlteracaoLeituraInicial() async {
    final clienteId = _clienteId;
    if (clienteId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cliente não encontrado. Volte a iniciar sessão.'),
          backgroundColor: CoresApp.perigo,
        ),
      );
      return;
    }
    if (_leituraInicialPendente) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Já existe um pedido pendente para a leitura inicial deste '
            'cliente.',
          ),
          backgroundColor: CoresApp.aviso,
        ),
      );
      return;
    }

    final pedido = await showDialog<PedidoLeituraInicial>(
      context: context,
      builder: (_) => AlterarLeituraInicialDialog(valorAtual: _leituraInicial),
    );
    if (pedido == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await pedirAlteracaoRegisto(
        entidade: 'clientes',
        registoId: clienteId,
        dadosNovos: {'leitura_inicial': pedido.valor},
        motivo: pedido.motivo,
      );
      if (!mounted) return;
      setState(() => _leituraInicialPendente = true);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Pedido enviado. A leitura inicial muda depois da aprovação do '
            'administrador.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
      await _carregarDados();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível enviar o pedido: ${mensagemErroPedido(e)}',
          ),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  String _textoDataPesquisa(dynamic valor) {
    if (valor == null) return '';
    final data = valor.toString();
    try {
      return '$data ${DateFormat('dd/MM/yyyy').format(DateTime.parse(data).toLocal())}'
          .toLowerCase();
    } on FormatException {
      return data.toLowerCase();
    }
  }

  /// Junta as faturas do sistema (`faturas`) e as anexadas
  /// (`faturas_anexadas`) num único modelo, já filtrado pela pesquisa.
  ///
  /// A classificação em Pendentes/Aprovadas/Rejeitadas vem de
  /// `faturas_cliente.dart`, para o cliente ver as faturas exatamente nos
  /// mesmos separadores usados pelo colaborador e pelo administrador.
  List<FaturaCliente> _faturasFiltradas() {
    final pesquisa = _pesquisaFaturasController.text.trim().toLowerCase();
    final todas = ordenarFaturas(<FaturaCliente>[
      ..._faturas.map(FaturaCliente.doSistema),
      ..._faturasAnexadas.map(FaturaCliente.deAnexada),
    ]);

    if (pesquisa.isEmpty) return todas;

    return todas.where((fatura) {
      final data = fatura.dataReferencia == null
          ? ''
          : _textoDataPesquisa(fatura.dataReferencia!.toIso8601String());
      return fatura.numero.toLowerCase().contains(pesquisa) ||
          fatura.estado.toLowerCase().contains(pesquisa) ||
          fatura.estadoRotulo.toLowerCase().contains(pesquisa) ||
          data.contains(pesquisa);
    }).toList();
  }

  String _mensagemVaziaFaturas(GrupoFatura grupo) {
    return switch (grupo) {
      GrupoFatura.pendente =>
        'Nenhuma fatura pendente.\nAs faturas que anexar ou as leituras '
            'registadas por colaboradores aparecem aqui até serem aprovadas '
            'pelo administrador.',
      GrupoFatura.aprovada => 'Nenhuma fatura aprovada.',
      GrupoFatura.rejeitada => 'Nenhuma fatura rejeitada.',
    };
  }

  /// Abre uma imagem guardada no Storage (foto do contador ou fatura anexada).
  Future<void> _verImagemStorage(
    String bucket,
    String? caminho,
    String titulo,
  ) async {
    final caminhoLimpo = (caminho ?? '').trim();
    if (caminhoLimpo.isEmpty) {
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
          .createSignedUrl(caminhoLimpo, 60);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBar(
                title: Text(titulo),
                leading: IconButton(
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close),
                ),
              ),
              Flexible(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Não foi possível carregar a imagem.'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao abrir a imagem: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  /// Abre o comprovativo de pagamento de uma fatura gerada pela leitura.
  Future<void> _pagarFatura(FaturaCliente fatura) async {
    if (!fatura.podeSerPaga) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Esta fatura não pode ser paga agora.')),
      );
      return;
    }

    final atualizou = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => UploadComprovativoPage(
          faturaId: fatura.id,
          numeroFatura: fatura.numero,
          valor: fatura.valor,
        ),
      ),
    );
    if (atualizou == true && mounted) await _carregarDados();
  }

  /// Gera e guarda o PDF da fatura com os mesmos dados do cartão.
  Future<void> _gerarPdfFatura(FaturaCliente fatura) async {
    try {
      final formatoMoeda = NumberFormat.simpleCurrency(
        locale: 'pt_MZ',
        name: 'MZN',
      );
      final data = fatura.dataReferencia;
      final vencimento = fatura.vencimento;
      final guardado = await guardarPdfFatura(
        DadosPdfFatura(
          numero: fatura.numero,
          cliente: fatura.clienteNome ?? _nome,
          email:
              fatura.clienteEmail ??
              Supabase.instance.client.auth.currentUser?.email,
          codigoCliente: fatura.clienteCodigo,
          consumo: fatura.consumo == null
              ? null
              : formatarMetrosCubicos(fatura.consumo!),
          valorFormatado: formatoMoeda.format(fatura.valor),
          dataRotulo: fatura.origem == OrigemFatura.anexada
              ? 'Data de registo'
              : 'Data de emissão',
          data: data == null
              ? null
              : DateFormat('dd/MM/yyyy HH:mm').format(data.toLocal()),
          vencimento: vencimento == null
              ? null
              : DateFormat('dd/MM/yyyy').format(vencimento.toLocal()),
          estado: fatura.estadoRotulo,
          origem: fatura.origemRotulo,
        ),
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

  /// Cartão único de detalhes da fatura: o cliente vê a mesma informação que o
  /// administrador e o colaborador em qualquer separador (Pendentes, Aprovadas
  /// e Rejeitadas), com a foto do contador, a imagem e o PDF sempre à vista.
  Widget _cartaoFaturaCliente(FaturaCliente fatura, NumberFormat formatoMoeda) {
    final cor = switch (fatura.grupo) {
      GrupoFatura.pendente => CoresApp.aviso,
      GrupoFatura.aprovada => CoresApp.sucesso,
      GrupoFatura.rejeitada => CoresApp.perigo,
    };
    final pedidoPendente = _pedidosEliminacaoPendentes.contains(
      'faturas:${fatura.id}',
    );
    final data = fatura.dataReferencia;
    final vencimento = fatura.vencimento;
    final numero = fatura.numero.trim().isEmpty ? '—' : fatura.numero.trim();
    final acoes = <Widget>[
      TextButton.icon(
        onPressed: () => _gerarPdfFatura(fatura),
        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
        label: const Text('Baixar PDF'),
      ),
      if (fatura.podeSerPaga)
        TextButton.icon(
          onPressed: () => _pagarFatura(fatura),
          icon: const Icon(Icons.upload_file_rounded, size: 18),
          label: const Text('Pagar'),
        ),
      if (fatura.origem == OrigemFatura.sistema)
        IconButton(
          tooltip: pedidoPendente
              ? 'Eliminação pendente de aprovação'
              : 'Pedir eliminação',
          visualDensity: VisualDensity.compact,
          onPressed: pedidoPendente
              ? null
              : () => _solicitarEliminacao(
                  entidade: 'faturas',
                  registoId: fatura.id,
                  referencia: 'fatura $numero',
                ),
          icon: Icon(
            pedidoPendente ? Icons.hourglass_top : Icons.delete_outline,
            size: 20,
            color: pedidoPendente ? CoresApp.aviso : CoresApp.perigo,
          ),
        ),
    ];

    return CartaoDetalhesFatura(
      detalhe: DetalheFatura(
        numero: numero,
        estadoRotulo: fatura.estadoRotulo,
        corEstado: cor,
        valorFormatado: formatoMoeda.format(fatura.valor),
        cliente: fatura.clienteNome ?? _nome,
        email:
            fatura.clienteEmail ??
            Supabase.instance.client.auth.currentUser?.email,
        codigoCliente: fatura.clienteCodigo,
        consumo: fatura.consumo == null
            ? null
            : formatarMetrosCubicos(fatura.consumo!),
        dataReferenciaRotulo: fatura.origem == OrigemFatura.anexada
            ? 'Registada em'
            : 'Emitida em',
        dataReferencia: data == null
            ? null
            : DateFormat('dd/MM/yyyy HH:mm').format(data.toLocal()),
        vencimento: vencimento == null
            ? null
            : DateFormat('dd/MM/yyyy').format(vencimento.toLocal()),
        origemRotulo: 'Origem',
        origem: fatura.origemRotulo,
        icone: fatura.origem == OrigemFatura.anexada
            ? Icons.attach_file_rounded
            : Icons.receipt_long_rounded,
        fotoContadorDisponivel: fatura.temFotoContador,
        aoVerFotoContador: fatura.temFotoContador
            ? () => _verImagemStorage(
                'contadores',
                fatura.fotoContadorCaminho,
                'Foto do contador · Fatura $numero',
              )
            : null,
        fotoFaturaDisponivel: fatura.temFoto,
        aoVerFotoFatura: fatura.temFoto
            ? () => _verImagemStorage(
                'faturas',
                fatura.fotoCaminho,
                'Fatura $numero',
              )
            : null,
        acoes: acoes,
      ),
    );
  }

  /// Slivers do separador atual: lista de faturas ou estado vazio.
  List<Widget> _sliversFaturasCliente(
    GrupoFatura grupo,
    List<FaturaCliente> faturas,
    NumberFormat formatoMoeda,
  ) {
    final doGrupo = faturas.where((fatura) => fatura.grupo == grupo).toList();

    if (doGrupo.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: EstadoVazio(
            icone: Icons.receipt_long_outlined,
            titulo: switch (grupo) {
              GrupoFatura.pendente => 'Nada pendente',
              GrupoFatura.aprovada => 'Sem faturas aprovadas',
              GrupoFatura.rejeitada => 'Sem faturas rejeitadas',
            },
            mensagem: _mensagemVaziaFaturas(grupo),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        sliver: SliverList.builder(
          itemCount: doGrupo.length,
          itemBuilder: (context, index) =>
              _cartaoFaturaCliente(doGrupo[index], formatoMoeda),
        ),
      ),
    ];
  }

  /// Muda de separador deslizando o dedo para os lados.
  void _alternarSeparadorPorGesto(DragEndDetails detalhes) {
    final velocidade = detalhes.primaryVelocity ?? 0;
    if (velocidade.abs() < 250) return;

    final destino = velocidade < 0
        ? _indiceGrupoFaturas + 1
        : _indiceGrupoFaturas - 1;
    if (destino < 0 || destino >= gruposSeparadoresFaturas.length) return;
    _tabFaturas.animateTo(destino);
  }

  /// Leva o utilizador ao separador onde a fatura acabou de aparecer.
  void _irParaSeparador(GrupoFatura grupo) {
    final indice = gruposSeparadoresFaturas.indexOf(grupo);
    if (indice < 0) return;
    _tabFaturas.animateTo(indice);
  }

  Widget _buildListaLeituras() {
    if (_leituras.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 26),
        const CabecalhoSeccao(
          titulo: 'As minhas leituras',
          descricao: 'Registos feitos a partir da fotografia do contador.',
          icone: Icons.speed_rounded,
        ),
        const SizedBox(height: 12),
        ..._leituras.map((leitura) {
          final pedidoPendente = _pedidosEliminacaoPendentes.contains(
            'leituras:${leitura['id']}',
          );
          final dataLeitura = DateTime.tryParse(
            leitura['data_leitura']?.toString() ?? '',
          );
          final dataTexto = dataLeitura == null
              ? '—'
              : DateFormat('dd/MM/yyyy HH:mm').format(dataLeitura.toLocal());

          return CartaoApp(
            margem: const EdgeInsets.symmetric(vertical: 5),
            padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: CoresApp.neblina,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.speed_rounded,
                    color: CoresApp.azul,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Leitura de $dataTexto',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: CoresApp.marinho,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Anterior ${leitura['leitura_anterior']} m³ · '
                        'Atual ${leitura['leitura_actual']} m³ · '
                        'Consumo ${leitura['consumo']} m³',
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.3,
                          color: CoresApp.tintaSuave,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: pedidoPendente
                      ? 'Eliminação pendente de aprovação'
                      : 'Pedir eliminação',
                  onPressed: pedidoPendente
                      ? null
                      : () => _solicitarEliminacao(
                          entidade: 'leituras',
                          registoId: leitura['id'].toString(),
                          referencia: 'leitura de $dataTexto',
                        ),
                  icon: Icon(
                    pedidoPendente ? Icons.hourglass_top : Icons.delete_outline,
                    size: 20,
                    color: pedidoPendente ? CoresApp.aviso : CoresApp.perigo,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  /// Cabeçalho do painel do cliente: resumo, ações rápidas, título e pesquisa.
  ///
  /// Faz parte da área rolável, por isso desaparece quando se rola para baixo.
  Widget _cabecalhoFaturasCliente(
    List<FaturaCliente> faturas,
    NumberFormat formatoMoeda,
  ) {
    final pendentes = faturas
        .where((fatura) => fatura.grupo == GrupoFatura.pendente)
        .toList();
    final totalPendente = pendentes.fold<double>(
      0,
      (soma, fatura) => soma + fatura.valor,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CartaoApp(
            gradiente: CoresApp.gradienteMarca,
            sombra: SombrasApp.elevada,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'TOTAL POR PAGAR',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.4,
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Text(
                        pendentes.length == 1
                            ? '1 pendente'
                            : '${pendentes.length} pendentes',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  formatoMoeda.format(totalPendente),
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  faturas.length == 1
                      ? '1 fatura no total'
                      : '${faturas.length} faturas no total',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _AcaoHero(
                        icone: Icons.camera_alt_rounded,
                        rotulo: 'Gerar pela leitura',
                        aoPremir: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const CapturaContadorPage(),
                            ),
                          );
                          if (!mounted) return;
                          await _carregarDados();
                          // A fatura gerada pela leitura entra em "Aprovadas".
                          _irParaSeparador(GrupoFatura.aprovada);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _AcaoHero(
                        icone: Icons.attach_file_rounded,
                        rotulo: 'Anexar fatura',
                        aoPremir: () async {
                          final anexada = await Navigator.of(context)
                              .push<bool>(
                                MaterialPageRoute(
                                  builder: (_) => const AnexarFaturaPage(),
                                ),
                              );
                          if (anexada != true || !mounted) return;
                          await _carregarDados();
                          // A fatura anexada fica pendente até ser aprovada.
                          _irParaSeparador(GrupoFatura.pendente);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_clienteId != null) ...[
            const SizedBox(height: 10),
            _cartaoLeituraInicial(),
          ],
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: CabecalhoSeccao(
              titulo: 'As minhas faturas',
              descricao:
                  'As geradas pela leitura aparecem depois de aprovadas; as '
                  'anexadas aguardam aprovação.',
              icone: Icons.receipt_long_rounded,
            ),
          ),
          const SizedBox(height: 12),
          CampoPesquisa(
            controlador: _pesquisaFaturasController,
            dica: 'Pesquisar fatura ou data',
            aoAlterar: (_) => setState(() {}),
            aoLimpar: () {
              _pesquisaFaturasController.clear();
              setState(() {});
            },
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  /// Mostra o ponto de partida da primeira fatura e permite pedir correção.
  Widget _cartaoLeituraInicial() {
    final valor = _leituraInicial;
    final textoValor = valor == null
        ? 'Ainda não indicada'
        : '${formatarLeituraInicial(valor)} m³';

    return CartaoApp(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: CoresApp.neblina,
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.speed_rounded,
              color: CoresApp.azul,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Leitura da fatura anterior',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: CoresApp.marinho,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  textoValor,
                  style: const TextStyle(
                    fontSize: 12,
                    color: CoresApp.tintaSuave,
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: _leituraInicialPendente
                ? null
                : _pedirAlteracaoLeituraInicial,
            icon: Icon(
              _leituraInicialPendente
                  ? Icons.hourglass_top_rounded
                  : Icons.edit_outlined,
              size: 18,
            ),
            label: Text(_leituraInicialPendente ? 'Pendente' : 'Alterar'),
          ),
        ],
      ),
    );
  }

  /// Painel do cliente: um único scroll com cabeçalho rolável, separadores
  /// fixos (Pendentes/Aprovadas/Rejeitadas) e a lista a preencher o ecrã.
  Widget _painelCliente() {
    final formatoMoeda = NumberFormat.simpleCurrency(
      locale: 'pt_MZ',
      name: 'MZN',
    );
    final faturas = _faturasFiltradas();
    final pendentes = contarFaturasPorGrupo(faturas, GrupoFatura.pendente);
    final aprovadas = contarFaturasPorGrupo(faturas, GrupoFatura.aprovada);
    final rejeitadas = contarFaturasPorGrupo(faturas, GrupoFatura.rejeitada);
    final grupoAtual = gruposSeparadoresFaturas[_indiceGrupoFaturas];

    return RefreshIndicator(
      onRefresh: _carregarDados,
      child: GestureDetector(
        onHorizontalDragEnd: _alternarSeparadorPorGesto,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: _cabecalhoFaturasCliente(faturas, formatoMoeda),
            ),
            // Separadores fixos: ficam acessíveis enquanto a lista rola.
            SliverPersistentHeader(
              pinned: true,
              delegate: BarraSeparadoresFaturas(
                TabBar(
                  controller: _tabFaturas,
                  tabs: [
                    Tab(text: tituloSeparadorFaturas('Pendentes', pendentes)),
                    Tab(text: tituloSeparadorFaturas('Aprovadas', aprovadas)),
                    Tab(text: tituloSeparadorFaturas('Rejeitadas', rejeitadas)),
                  ],
                ),
                corDeFundo: Theme.of(context).scaffoldBackgroundColor,
              ),
            ),
            ..._sliversFaturasCliente(grupoAtual, faturas, formatoMoeda),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildListaLeituras(),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: GotaCarregamento(mensagem: 'A carregar o seu painel...'),
        ),
      );
    }

    if (_empresaBloqueada != null) {
      final contaBloqueada =
          _empresaBloqueada == 'eliminacao_conta_pendente' ||
          _empresaBloqueada == 'conta_arquivada';
      final contaPausada = _empresaBloqueada == 'conta_pausada';
      final arquivada =
          _empresaBloqueada == 'arquivada' ||
          _empresaBloqueada == 'conta_arquivada';
      final pausada = _empresaBloqueada == 'pausada';
      return Scaffold(
        appBar: barraAzul(
          context,
          voltar: false,
          titulo: contaBloqueada || contaPausada
              ? 'Acesso à conta bloqueado'
              : 'Acesso à empresa bloqueado',
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  contaPausada
                      ? Icons.pause_circle_outline
                      : Icons.lock_outline,
                  size: 64,
                  color: arquivada ? CoresApp.perigo : CoresApp.aviso,
                ),
                const SizedBox(height: 16),
                Text(
                  contaBloqueada
                      ? arquivada
                            ? 'Conta arquivada'
                            : 'Eliminação da conta pendente'
                      : contaPausada
                      ? 'Conta pausada'
                      : arquivada
                      ? 'Empresa arquivada'
                      : pausada
                      ? 'Acesso à empresa pausado'
                      : 'Eliminação da empresa pendente',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  contaBloqueada
                      ? arquivada
                            ? 'A sua conta foi arquivada e os dados financeiros '
                                  'associados foram preservados.'
                            : 'A sua conta está bloqueada enquanto o programador '
                                  'analisa o pedido de eliminação.'
                      : contaPausada
                      ? 'O acesso à sua conta foi pausado pelo administrador '
                            'da empresa ${_empresaNome ?? ''}. Contacte o '
                            'administrador para reativar o acesso.'
                      : arquivada
                      ? 'A empresa ${_empresaNome ?? ''} foi arquivada. '
                            'As contas associadas já não têm acesso.'
                      : pausada
                      ? 'O acesso à empresa ${_empresaNome ?? ''} foi pausado '
                            'pelo programador. Contacte o programador para '
                            'mais informações.'
                      : 'A empresa ${_empresaNome ?? ''} está bloqueada '
                            'enquanto o programador analisa o pedido de '
                            'eliminação. Contacte o programador para obter '
                            'mais informações.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sair'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_contaPendente) {
      return Scaffold(
        appBar: barraAzul(context, voltar: false, titulo: 'Conta pendente'),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.hourglass_top,
                  size: 64,
                  color: CoresApp.aviso,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Conta aguardando aprovação',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Olá, $_nome. A sua conta ainda não está associada a uma '
                  'empresa aprovada. Se já enviaste um pedido, aguarda a '
                  'decisão do administrador ou do programador.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const RegistoPage()),
                    );
                    if (mounted) _carregarDados();
                  },
                  icon: const Icon(Icons.business),
                  label: const Text('Pedir ligação a uma empresa'),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sair'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_erroCarregamento != null) {
      return Scaffold(
        appBar: barraAzul(context, voltar: false, titulo: 'Faturação de Água'),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 64,
                  color: CoresApp.perigo,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Não foi possível carregar o seu painel.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  _erroCarregamento!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: CoresApp.tintaSuave),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _carregarDados,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tentar novamente'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: barraAzul(
        context,
        voltar: false,
        titulo: _nome == 'A carregar...' ? 'Faturação de Água' : 'Olá, $_nome',
        subtitulo: _empresaNome == null
            ? 'Conta de ${_rotuloConta()}'
            : '${_rotuloConta()} · $_empresaNome',
        acoes: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Definições',
            onPressed: _abrirDefinicoes,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
            tooltip: 'Sair',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _role == 'admin'
          ? const AdminPage()
          : _role == 'colaborador'
          ? const ColaboradorPage()
          : _role == 'programador'
          ? const ProgramadorPage()
          : _role == 'client'
          ? _painelCliente()
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.no_accounts_outlined, size: 64),
                    const SizedBox(height: 16),
                    const Text(
                      'Tipo de conta não reconhecido.',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Peça ao administrador para verificar o perfil da sua conta.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// Nome do perfil de conta em português, para o cabeçalho não mostrar
  /// `client`/`admin`.
  String _rotuloConta() {
    return switch (_role) {
      'client' => 'Cliente',
      'colaborador' => 'Colaborador',
      'admin' => 'Administrador',
      'programador' => 'Programador',
      _ => _role,
    };
  }
}

/// Ação rápida dentro do cartão de resumo azul (fundo translúcido).
class _AcaoHero extends StatelessWidget {
  const _AcaoHero({
    required this.icone,
    required this.rotulo,
    required this.aoPremir,
  });

  final IconData icone;
  final String rotulo;
  final VoidCallback aoPremir;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: aoPremir,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          child: Column(
            children: [
              Icon(icone, color: Colors.white, size: 22),
              const SizedBox(height: 6),
              Text(
                rotulo,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
