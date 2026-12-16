import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'editar_registo_dialog.dart';
import 'gestao_cliente_colaborador_page.dart';
import 'gota_carregamento.dart';
import 'leitura_inicial.dart';
import 'nova_conta_dialog.dart';
import 'pedidos_e_lixeira.dart';
import 'upload_utils.dart';
import 'tema_app.dart';

class ColaboradorPage extends StatefulWidget {
  const ColaboradorPage({super.key});

  @override
  State<ColaboradorPage> createState() => _ColaboradorPageState();
}

class _ColaboradorPageState extends State<ColaboradorPage> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _clientes = [];
  List<Map<String, dynamic>> _clientesFiltrados = [];
  final _pesquisaController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregarClientes();
  }

  Future<void> _carregarClientes() async {
    setState(() => _isLoading = true);
    try {
      final supabase = Supabase.instance.client;

      List<Map<String, dynamic>> data;
      try {
        data = await supabase
            .from('clientes')
            .select(
              'id, codigo_cliente, endereco, profile_id, nome, email, '
              'leitura_inicial, profiles(nome, email, telefone)',
            )
            .order('codigo_cliente');
      } on PostgrestException catch (e) {
        // O painel continua a funcionar antes de a migração da leitura
        // inicial estar aplicada.
        if (e.code != '42703' && !e.message.contains('leitura_inicial')) {
          rethrow;
        }
        data = await supabase
            .from('clientes')
            .select(
              'id, codigo_cliente, endereco, profile_id, nome, email, '
              'profiles(nome, email, telefone)',
            )
            .order('codigo_cliente');
      }

      final listaFinal = List<Map<String, dynamic>>.from(data).map((cliente) {
        final cliMap = Map<String, dynamic>.from(cliente);
        final profile = cliMap['profiles'];
        final nome = profile is Map && profile['nome'] != null
            ? profile['nome'].toString()
            : cliMap['nome']?.toString() ?? '';
        final email = cliMap['email']?.toString().trim();
        cliMap['nome_exibicao'] = nome.isNotEmpty
            ? nome
            : 'Cliente ${cliMap['codigo_cliente']}';
        cliMap['email_exibicao'] = email != null && email.isNotEmpty
            ? email
            : '';
        return cliMap;
      }).toList();

      if (mounted) {
        setState(() {
          _clientes = listaFinal;
          _clientesFiltrados = listaFinal;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro: $e'), backgroundColor: CoresApp.perigo),
        );
      }
    }
  }

  void _filtrarClientes(String pesquisa) {
    final texto = pesquisa.trim().toLowerCase();
    setState(() {
      _clientesFiltrados = texto.isEmpty
          ? List<Map<String, dynamic>>.from(_clientes)
          : _clientes.where((cliente) {
              final nome =
                  cliente['nome_exibicao']?.toString().toLowerCase() ?? '';
              final email =
                  cliente['email_exibicao']?.toString().toLowerCase() ?? '';
              final codigo =
                  cliente['codigo_cliente']?.toString().toLowerCase() ?? '';
              final endereco =
                  cliente['endereco']?.toString().toLowerCase() ?? '';
              return nome.contains(texto) ||
                  codigo.contains(texto) ||
                  endereco.contains(texto) ||
                  email.contains(texto);
            }).toList();
    });
  }

  @override
  void dispose() {
    _pesquisaController.dispose();
    super.dispose();
  }

  Future<void> _adicionarCliente() async {
    final dados = await showDialog<NovaContaDados>(
      context: context,
      builder: (_) => const NovaContaDialog(
        titulo: 'Sugerir Novo Cliente',
        rotuloAcao: 'Enviar Pedido',
        mostrarEndereco: true,
        mostrarDocumento: true,
        mostrarLeituraInicial: true,
      ),
    );
    if (dados == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final documentoUrl = dados.documento == null
          ? ''
          : await uploadDocumentoAdesao(dados.documento!);

      await Supabase.instance.client.from('solicitacoes_adesao').insert({
        'nome': dados.nome,
        'email': dados.email,
        'telefone': dados.telefone,
        'endereco': dados.endereco,
        'documento_url': documentoUrl,
        'tipo_conta': 'client',
        'estado': 'pendente',
        if (dados.leituraAnterior != null)
          'leitura_inicial': dados.leituraAnterior,
      });

      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Pedido enviado ao Admin!'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
      await _carregarClientes();
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: CoresApp.perigo),
      );
    }
  }

  /// O colaborador não altera dados diretamente: envia um pedido que fica
  /// pendente até o administrador aprovar.
  Future<void> _solicitarAlteracaoCliente(Map<String, dynamic> cli) async {
    final profile = cli['profiles'] is Map
        ? Map<String, dynamic>.from(cli['profiles'] as Map)
        : <String, dynamic>{};
    final nome = (cli['nome'] ?? profile['nome'] ?? '').toString();

    final dados = await showDialog<AlteracaoDados>(
      context: context,
      builder: (_) => EditarRegistoDialog(
        titulo: 'Solicitar alteração',
        nome: nome,
        email: (cli['email'] ?? profile['email'] ?? '').toString(),
        telefone: (profile['telefone'] ?? '').toString(),
        endereco: (cli['endereco'] ?? '').toString(),
        leituraInicial: lerLeituraInicial(cli['leitura_inicial']),
        mostrarEndereco: true,
        mostrarLeituraInicial: true,
        requerAprovacao: true,
      ),
    );
    if (dados == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      await pedirAlteracaoRegisto(
        entidade: 'clientes',
        registoId: cli['id'].toString(),
        dadosNovos: dados.paraMapa(
          incluirEndereco: true,
          incluirLeituraInicial: true,
        ),
        motivo: dados.motivo,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Pedido enviado ao administrador para aprovação.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text('Erro: ${mensagemErroPedido(e)}'),
          backgroundColor: CoresApp.perigo,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: GotaCarregamento(mensagem: 'A carregar clientes...'),
      );
    }

    final vazio = _clientesFiltrados.isEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _carregarClientes,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 96),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: vazio ? 2 : _clientesFiltrados.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              final total = _clientesFiltrados.length;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CampoPesquisa(
                      controlador: _pesquisaController,
                      dica: 'Pesquisar por nome, código ou endereço',
                      aoAlterar: _filtrarClientes,
                      aoLimpar: () {
                        _pesquisaController.clear();
                        _filtrarClientes('');
                      },
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        total == 0
                            ? 'Sem resultados'
                            : total == 1
                            ? '1 cliente'
                            : '$total clientes',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
              );
            }

            if (vazio) {
              return EstadoVazio(
                icone: _clientes.isEmpty
                    ? Icons.people_outline_rounded
                    : Icons.search_off_rounded,
                titulo: _clientes.isEmpty
                    ? 'Ainda sem clientes'
                    : 'Nada encontrado',
                mensagem: _clientes.isEmpty
                    ? 'Os clientes da empresa aparecem aqui assim que forem '
                          'aprovados.'
                    : 'Nenhum cliente corresponde à pesquisa.',
              );
            }

            final cli = _clientesFiltrados[index - 1];
            final nomeExibicao = (cli['nome_exibicao'] ?? 'Sem Nome')
                .toString();
            final email = cli['email_exibicao']?.toString() ?? '';

            return CartaoApp(
              margem: const EdgeInsets.symmetric(vertical: 5),
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
              aoTocar: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => GestaoClienteColaboradorPage(
                      clienteId: cli['id'],
                      nomeCliente: nomeExibicao,
                    ),
                  ),
                );
              },
              child: Row(
                children: [
                  AvatarLetra(nome: nomeExibicao),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nomeExibicao,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: CoresApp.marinho,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Código ${cli['codigo_cliente']} · '
                          '${cli['endereco'] ?? 'Sem endereço'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            height: 1.3,
                            color: CoresApp.tintaSuave,
                          ),
                        ),
                        if (email.isNotEmpty)
                          Text(
                            email,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              height: 1.3,
                              color: CoresApp.tintaSuave,
                            ),
                          ),
                        Text(
                          'Leitura inicial: '
                          '${switch (lerLeituraInicial(cli['leitura_inicial'])) {
                            null => 'por indicar',
                            final valor => '${formatarLeituraInicial(valor)} m³',
                          }}',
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
                    tooltip: 'Solicitar alteração',
                    onPressed: () => _solicitarAlteracaoCliente(cli),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: CoresApp.tintaSuave,
                  ),
                ],
              ),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _adicionarCliente,
        tooltip: 'Sugerir Novo Cliente',
        child: const Icon(Icons.add_rounded),
      ),
    );
  }
}
