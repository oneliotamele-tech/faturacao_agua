import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'captura_contador_page.dart';
import 'anexar_fatura_page.dart';
import 'alteracao_password_admin.dart';
import 'editar_registo_dialog.dart';
import 'fatura_pdf.dart';
import 'faturas_cliente.dart';
import 'gota_carregamento.dart';
import 'leitura_inicial.dart';
import 'pedidos_e_lixeira.dart';
import 'separadores_faturas.dart';
import 'tema_app.dart';
import 'tarifa_agua.dart';

class GestaoClienteColaboradorPage extends StatefulWidget {
  final String clienteId;
  final String nomeCliente;
  final bool permitirEdicaoDireta;

  const GestaoClienteColaboradorPage({
    super.key,
    required this.clienteId,
    required this.nomeCliente,
    this.permitirEdicaoDireta = false,
  });

  @override
  State<GestaoClienteColaboradorPage> createState() =>
      _GestaoClienteColaboradorPageState();
}

class _GestaoClienteColaboradorPageState
    extends State<GestaoClienteColaboradorPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _indiceGrupo = 0;
  bool _isLoading = true;

  /// Faturas do sistema (`faturas`) e anexadas (`faturas_anexadas`), já
  /// normalizadas por `faturas_cliente.dart`.
  List<FaturaCliente> _faturas = const [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: gruposSeparadoresFaturas.length,
      vsync: this,
    )..addListener(_aoTrocarSeparador);
    _carregarFaturas();
  }

  /// Mantém a lista de faturas sincronizada com o separador escolhido.
  void _aoTrocarSeparador() {
    if (_indiceGrupo == _tabController.index) return;
    setState(() => _indiceGrupo = _tabController.index);
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_aoTrocarSeparador)
      ..dispose();
    super.dispose();
  }

  Future<void> _carregarFaturas() async {
    if (!mounted) return;
    // Só mostra o indicador central quando ainda não há faturas: nas
    // atualizações (pull-to-refresh) a lista anterior continua visível.
    if (_faturas.isEmpty) setState(() => _isLoading = true);
    try {
      final faturas = await carregarFaturasDoCliente(widget.clienteId);

      if (mounted) {
        setState(() {
          _faturas = faturas;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao carregar as faturas: $e'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  Future<void> _verImagem(String bucket, String? caminho, String titulo) async {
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

  Color _corDoGrupo(GrupoFatura grupo) {
    return switch (grupo) {
      GrupoFatura.pendente => CoresApp.aviso,
      GrupoFatura.aprovada => CoresApp.sucesso,
      GrupoFatura.rejeitada => CoresApp.perigo,
    };
  }

  String _mensagemVazia(GrupoFatura grupo) {
    return switch (grupo) {
      GrupoFatura.pendente =>
        'Nenhuma fatura pendente.\nAs faturas anexadas e as leituras '
            'registadas por colaboradores aparecem aqui até serem aprovadas '
            'ou rejeitadas pelo administrador.',
      GrupoFatura.aprovada => 'Nenhuma fatura aprovada.',
      GrupoFatura.rejeitada => 'Nenhuma fatura rejeitada.',
    };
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
          cliente: fatura.clienteNome ?? widget.nomeCliente,
          email: fatura.clienteEmail,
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

  /// Cartão único de detalhes da fatura (o mesmo do painel do administrador),
  /// com os botões visíveis da foto do contador, da imagem e do PDF.
  Widget _cartaoFatura(FaturaCliente fatura, NumberFormat formatoMoeda) {
    final cor = _corDoGrupo(fatura.grupo);
    final data = fatura.dataReferencia;
    final vencimento = fatura.vencimento;
    final podeDecidir = widget.permitirEdicaoDireta && fatura.precisaAprovacao;
    final numero = fatura.numero.trim().isEmpty ? '—' : fatura.numero.trim();

    return CartaoDetalhesFatura(
      detalhe: DetalheFatura(
        numero: numero,
        estadoRotulo: fatura.estadoRotulo,
        corEstado: cor,
        valorFormatado: formatoMoeda.format(fatura.valor),
        cliente: fatura.clienteNome ?? widget.nomeCliente,
        email: fatura.clienteEmail,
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
            ? () => _verImagem(
                'contadores',
                fatura.fotoContadorCaminho,
                'Foto do contador · Fatura $numero',
              )
            : null,
        fotoFaturaDisponivel: fatura.temFoto,
        aoVerFotoFatura: fatura.temFoto
            ? () => _verImagem('faturas', fatura.fotoCaminho, 'Fatura $numero')
            : null,
        acoes: [
          TextButton.icon(
            onPressed: () => _gerarPdfFatura(fatura),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('Baixar PDF'),
          ),
          if (podeDecidir) ...[
            TextButton.icon(
              onPressed: () => _decidirFatura(fatura, false),
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text('Rejeitar'),
              style: TextButton.styleFrom(foregroundColor: CoresApp.perigo),
            ),
            FilledButton.icon(
              onPressed: () => _decidirFatura(fatura, true),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Aprovar'),
              style: FilledButton.styleFrom(
                backgroundColor: CoresApp.sucesso,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Converte as faturas de um separador em slivers. Assim o cabeçalho e a
  /// lista fazem parte da mesma área rolável: ao rolar para baixo o cabeçalho
  /// desaparece e a lista preenche todo o ecrã.
  List<Widget> _sliversFaturas(GrupoFatura grupo, NumberFormat formatoMoeda) {
    final faturas = _faturas.where((fatura) => fatura.grupo == grupo).toList();

    if (faturas.isEmpty) {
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
            mensagem: _mensagemVazia(grupo),
          ),
        ),
      ];
    }

    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        sliver: SliverList.builder(
          itemCount: faturas.length,
          itemBuilder: (context, index) =>
              _cartaoFatura(faturas[index], formatoMoeda),
        ),
      ),
    ];
  }

  /// Permite mudar de separador deslizando o dedo para os lados, tal como
  /// acontecia com o `TabBarView`.
  void _alternarPorGesto(DragEndDetails detalhes) {
    final velocidade = detalhes.primaryVelocity ?? 0;
    if (velocidade.abs() < 250) return;

    final destino = velocidade < 0 ? _indiceGrupo + 1 : _indiceGrupo - 1;
    if (destino < 0 || destino >= gruposSeparadoresFaturas.length) return;
    _tabController.animateTo(destino);
  }

  /// Aprova ou rejeita uma fatura pendente. As anexadas são atualizadas
  /// diretamente; as geradas pela leitura de um colaborador passam pela RPC
  /// `decidir_aprovacao_fatura`. Só o administrador pode decidir; o colaborador
  /// vê o estado mas não altera a decisão.
  Future<void> _decidirFatura(FaturaCliente fatura, bool aprovada) async {
    if (!fatura.precisaAprovacao) return;
    try {
      if (fatura.origem == OrigemFatura.anexada) {
        await Supabase.instance.client
            .from('faturas_anexadas')
            .update({'estado': aprovada ? 'aprovada' : 'rejeitada'})
            .eq('id', fatura.id);
      } else {
        await Supabase.instance.client.rpc(
          'decidir_aprovacao_fatura',
          params: {'p_fatura_id': fatura.id, 'p_aprovada': aprovada},
        );
      }
      if (!mounted) return;
      await _carregarFaturas();
      if (!mounted) return;
      final ehLeitura = fatura.origem == OrigemFatura.sistema;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ehLeitura
                ? (aprovada
                      ? 'Leitura aprovada. A fatura ${fatura.numero} foi emitida.'
                      : 'Leitura rejeitada. A fatura ${fatura.numero} não foi emitida.')
                : (aprovada
                      ? 'Fatura ${fatura.numero} aprovada.'
                      : 'Fatura ${fatura.numero} rejeitada.'),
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

  /// Pede ao administrador a alteração dos dados do cliente. O colaborador
  /// não escreve diretamente em `clientes`/`profiles`.
  Future<void> _solicitarAlteracaoCliente() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      Map<String, dynamic>? cliente;
      try {
        cliente = await Supabase.instance.client
            .from('clientes')
            .select(
              'id, nome, email, endereco, leitura_inicial, '
              'profiles(nome, email, telefone)',
            )
            .eq('id', widget.clienteId)
            .maybeSingle();
      } on PostgrestException catch (e) {
        // Compatibilidade antes de a migração da leitura inicial ser aplicada.
        if (e.code != '42703' && !e.message.contains('leitura_inicial')) {
          rethrow;
        }
        cliente = await Supabase.instance.client
            .from('clientes')
            .select(
              'id, nome, email, endereco, profiles(nome, email, telefone)',
            )
            .eq('id', widget.clienteId)
            .maybeSingle();
      }

      final dadosCliente = cliente;
      if (dadosCliente == null) {
        throw Exception('Cliente não encontrado.');
      }
      if (!mounted) return;

      final profile = dadosCliente['profiles'] is Map
          ? Map<String, dynamic>.from(dadosCliente['profiles'] as Map)
          : <String, dynamic>{};

      final dados = await showDialog<AlteracaoDados>(
        context: context,
        builder: (_) => EditarRegistoDialog(
          titulo: widget.permitirEdicaoDireta
              ? 'Editar dados do cliente'
              : 'Solicitar alteração',
          nome: (dadosCliente['nome'] ?? profile['nome'] ?? widget.nomeCliente)
              .toString(),
          email: (dadosCliente['email'] ?? profile['email'] ?? '').toString(),
          telefone: (profile['telefone'] ?? '').toString(),
          endereco: (dadosCliente['endereco'] ?? '').toString(),
          leituraInicial: lerLeituraInicial(dadosCliente['leitura_inicial']),
          mostrarEndereco: true,
          mostrarLeituraInicial: true,
          requerAprovacao: !widget.permitirEdicaoDireta,
        ),
      );
      if (dados == null || !mounted) return;

      // A RPC `pedir_alteracao_registo` aplica imediatamente quando quem pede
      // é o administrador e cria um pedido pendente quando é o colaborador.
      await pedirAlteracaoRegisto(
        entidade: 'clientes',
        registoId: widget.clienteId,
        dadosNovos: dados.paraMapa(
          incluirEndereco: true,
          incluirLeituraInicial: true,
        ),
        motivo: dados.motivo,
      );

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            widget.permitirEdicaoDireta
                ? 'Dados do cliente atualizados.'
                : 'Pedido enviado ao administrador para aprovação.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Erro: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  /// Botão do administrador: autoriza o cliente a definir uma nova password
  /// durante 10 minutos (o cliente é levado ao ecrã de alteração ao entrar com
  /// o telefone ou ao tocar em "Esqueci-me da password").
  Future<void> _permitirAlteracaoPassword() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      Map<String, dynamic>? cliente;
      try {
        cliente = await Supabase.instance.client
            .from('clientes')
            .select(
              'id, profile_id, email, profiles(nome, telefone, email, '
              'metodo_login)',
            )
            .eq('id', widget.clienteId)
            .maybeSingle();
      } on PostgrestException catch (e) {
        // Compatibilidade antes de a migração da entrada por telefone existir.
        if (e.code != '42703' && !e.message.contains('metodo_login')) {
          rethrow;
        }
        cliente = await Supabase.instance.client
            .from('clientes')
            .select('id, profile_id, email, profiles(nome, telefone, email)')
            .eq('id', widget.clienteId)
            .maybeSingle();
      }

      final dados = cliente;
      if (dados == null) throw Exception('Cliente não encontrado.');
      final profile = dados['profiles'] is Map
          ? Map<String, dynamic>.from(dados['profiles'] as Map)
          : <String, dynamic>{};
      final profileId = (dados['profile_id'] ?? '').toString();
      if (profileId.isEmpty) {
        throw Exception('O cliente não tem uma conta de acesso associada.');
      }
      final nome = (profile['nome'] ?? widget.nomeCliente).toString();
      final metodoLogin = profile['metodo_login']?.toString() ?? 'email';
      final identificador = metodoLogin == 'telefone'
          ? (profile['telefone'] ?? '').toString()
          : (profile['email'] ?? dados['email'] ?? '').toString();
      if (!mounted) return;
      await permitirAlteracaoPasswordCliente(
        context: context,
        profileId: profileId,
        nome: nome,
        identificador: identificador,
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Erro: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  /// Explica a regra dos separadores, para não haver dúvidas sobre onde
  /// aparece cada fatura em qualquer dashboard.
  Widget _legendaEstados() {
    return const BannerInformacao(
      icone: Icons.info_outline,
      mensagem:
          'As leituras registadas pelo administrador ou pelo cliente são '
          'aprovadas automaticamente. As leituras registadas por colaboradores '
          'e as faturas anexadas ficam em "Pendentes" até o administrador '
          'aprovar ou rejeitar.',
    );
  }

  /// Abre a captura do contador e, quando a leitura é registada, recarrega as
  /// faturas. A leitura do administrador entra em "Aprovadas"; a do colaborador
  /// fica em "Pendentes" até ser aprovada.
  Future<void> _abrirCapturaContador() async {
    final resultado = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CapturaContadorPage(clienteIdForcado: widget.clienteId),
      ),
    );
    if (resultado != true || !mounted) return;

    await _carregarFaturas();
    if (!mounted) return;
    final aprovadaAutomaticamente = widget.permitirEdicaoDireta;
    final indice = gruposSeparadoresFaturas.indexOf(
      aprovadaAutomaticamente ? GrupoFatura.aprovada : GrupoFatura.pendente,
    );
    if (indice >= 0) _tabController.animateTo(indice);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          aprovadaAutomaticamente
              ? 'Leitura registada e fatura gerada. A fatura já aparece em '
                    '"Aprovadas".'
              : 'Leitura registada. A fatura aguarda aprovação do '
                    'administrador.',
        ),
        backgroundColor: CoresApp.sucesso,
      ),
    );
  }

  /// Abre o anexo da fatura. As faturas anexadas entram em "Pendentes" até o
  /// administrador aprovar ou rejeitar.
  Future<void> _abrirAnexarFatura() async {
    final resultado = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AnexarFaturaPage(clienteIdForcado: widget.clienteId),
      ),
    );
    if (resultado != true || !mounted) return;

    await _carregarFaturas();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Fatura anexada com sucesso!'),
        backgroundColor: CoresApp.sucesso,
      ),
    );
  }

  /// Cabeçalho com as ações do cliente. Faz parte da área rolável, por isso
  /// desaparece quando se rola para baixo: é o que liberta espaço para a lista
  /// de faturas ocupar todo o ecrã.
  Widget _cabecalhoAcoes() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CartaoApp(
            gradiente: CoresApp.gradienteMarca,
            sombra: SombrasApp.elevada,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'O QUE DESEJA FAZER?',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.3,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _AcaoGestao(
                        icone: Icons.camera_alt_rounded,
                        rotulo: 'Foto do contador',
                        aoPremir: _abrirCapturaContador,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _AcaoGestao(
                        icone: Icons.receipt_long_rounded,
                        rotulo: 'Anexar fatura',
                        aoPremir: _abrirAnexarFatura,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Material(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _solicitarAlteracaoCliente,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.edit_outlined,
                            size: 19,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.permitirEdicaoDireta
                                  ? 'Editar dados do cliente'
                                  : 'Solicitar alteração de dados',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.permitirEdicaoDireta) ...[
                  const SizedBox(height: 10),
                  Material(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _permitirAlteracaoPassword,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.key_rounded,
                              size: 19,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Permitir alterar password (10 min)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          BannerInformacao(
            mensagem: widget.permitirEdicaoDireta
                ? 'O administrador aplica a alteração dos dados diretamente.'
                : 'A alteração dos dados só é aplicada depois de o '
                      'administrador aprovar o pedido.',
          ),
          const SizedBox(height: 10),
          _legendaEstados(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formatoMoeda = NumberFormat.simpleCurrency(
      locale: 'pt_MZ',
      name: 'MZN',
    );
    final pendentes = contarFaturasPorGrupo(_faturas, GrupoFatura.pendente);
    final aprovadas = contarFaturasPorGrupo(_faturas, GrupoFatura.aprovada);
    final rejeitadas = contarFaturasPorGrupo(_faturas, GrupoFatura.rejeitada);
    final grupoAtual = gruposSeparadoresFaturas[_indiceGrupo];

    return Scaffold(
      appBar: barraAzul(
        context,
        titulo: widget.nomeCliente,
        subtitulo: 'Gestão do cliente',
      ),
      body: RefreshIndicator(
        onRefresh: _carregarFaturas,
        child: GestureDetector(
          onHorizontalDragEnd: _alternarPorGesto,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Cabeçalho rolável: sai do ecrã ao rolar para baixo.
              SliverToBoxAdapter(child: _cabecalhoAcoes()),
              // Separadores fixos no topo, para trocar de lista a qualquer
              // momento sem voltar a subir.
              SliverPersistentHeader(
                pinned: true,
                delegate: BarraSeparadoresFaturas(
                  TabBar(
                    controller: _tabController,
                    tabs: [
                      Tab(text: tituloSeparadorFaturas('Pendentes', pendentes)),
                      Tab(text: tituloSeparadorFaturas('Aprovadas', aprovadas)),
                      Tab(
                        text: tituloSeparadorFaturas('Rejeitadas', rejeitadas),
                      ),
                    ],
                  ),
                  corDeFundo: Theme.of(context).scaffoldBackgroundColor,
                ),
              ),
              if (_isLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: GotaCarregamento(mensagem: 'A carregar faturas...'),
                  ),
                )
              else
                ..._sliversFaturas(grupoAtual, formatoMoeda),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ação rápida do cartão azul de gestão do cliente.
class _AcaoGestao extends StatelessWidget {
  const _AcaoGestao({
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
