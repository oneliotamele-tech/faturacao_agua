import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:file_saver/file_saver.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'mapa_clientes_page.dart';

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
  List<Map<String, dynamic>> _faturasAnexadas = [];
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

      // 2. Clientes (com os dados do perfil)
      final dataCli = await supabase
          .from('clientes')
          .select('*, profiles(nome, telefone, email)')
          .order('codigo_cliente');

      final dataFaturas = await _carregarHistorico(
        'faturas',
        'id, cliente_id, numero_fatura, valor, consumo, estado, data_emissao, data_vencimento, clientes(nome, email, codigo_cliente)',
        'data_emissao',
      );

      final dataAnexadas = await _carregarHistorico(
        'faturas_anexadas',
        'id, cliente_id, numero_fatura, valor, data_vencimento, foto_fatura_url, estado, created_at, clientes(nome, email, codigo_cliente)',
        'created_at',
      );

      final dataComp = await _carregarHistorico(
        'comprovativos',
        'id, ficheiro_url, estado, data_upload, faturas(numero_fatura, valor, consumo, leitura_id, clientes(nome, email, codigo_cliente))',
        'data_upload',
      );

      if (mounted) {
        setState(() {
          _solicitacoes = List<Map<String, dynamic>>.from(dataSol);
          _clientes = List<Map<String, dynamic>>.from(dataCli);
          _faturas = dataFaturas;
          _faturasAnexadas = dataAnexadas;
          _comprovativos = dataComp;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao carregar: $e'),
            backgroundColor: Colors.red,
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

  @override
  void dispose() {
    _pesquisaPedidos.dispose();
    _pesquisaClientes.dispose();
    _pesquisaFaturas.dispose();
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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: TextField(
        controller: controller,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: etiqueta,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  onPressed: () {
                    controller.clear();
                    setState(() {});
                  },
                  icon: const Icon(Icons.clear),
                ),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  // ADICIONAR CLIENTE RÁPIDO
  void _mostrarFormularioClienteDireto() {
    final nome = TextEditingController();
    final email = TextEditingController();
    final telefone = TextEditingController();
    final endereco = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adicionar Cliente Direto'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nome,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: email,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              TextField(
                controller: telefone,
                decoration: const InputDecoration(labelText: 'Telefone'),
              ),
              TextField(
                controller: endereco,
                decoration: const InputDecoration(labelText: 'Endereço'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              try {
                final supabase = Supabase.instance.client;
                final res = await supabase
                    .from('solicitacoes_adesao')
                    .insert({
                      'nome': nome.text,
                      'email': email.text,
                      'telefone': telefone.text,
                      'endereco': endereco.text,
                      'documento_url': 'criado_pelo_admin.jpg',
                      'tipo_conta': 'client',
                      'estado': 'pendente',
                    })
                    .select()
                    .single();

                final emailAcesso = await _aprovarSolicitacaoEEnviarEmail(
                  res['id'].toString(),
                );

                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Cliente criado. Enviámos um email para $emailAcesso definir a senha.',
                    ),
                    backgroundColor: Colors.green,
                  ),
                );
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Erro: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
            child: const Text('Criar'),
          ),
        ],
      ),
    );
  }

  Future<String> _aprovarSolicitacaoEEnviarEmail(String id) async {
    final supabase = Supabase.instance.client;
    final resultado = await supabase.rpc(
      'aprovar_cliente_seguro',
      params: {'p_solicitacao_id': id},
    );
    final email = resultado?.toString().trim() ?? '';
    await _carregarTudo();

    if (!email.contains('@')) {
      throw StateError(
        'O pedido foi aprovado, mas a migração de configuração segura da senha '
        'ainda não está aplicada. Aplique a migração antes de aprovar outros pedidos.',
      );
    }

    try {
      await supabase.auth.resetPasswordForEmail(email);
    } catch (error) {
      throw StateError(
        'A conta foi aprovada, mas não foi possível enviar o email para '
        '$email: $error. O utilizador pode tentar "Esqueci-me da password".',
      );
    }

    return email;
  }

  // APROVAR/REJEITAR PEDIDO
  Future<void> _gerirSolicitacao(String id, bool aprovar) async {
    try {
      if (aprovar) {
        final email = await _aprovarSolicitacaoEEnviarEmail(id);
        if (mounted) {
          showDialog(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Pedido aprovado'),
              content: Text(
                'Conta criada para $email.\n\nEnviámos um email para a pessoa '
                'definir a própria senha. Se não o receber, pode usar '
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
        SnackBar(content: Text('Erro: $e'), backgroundColor: Colors.red),
      );
    }
  }

  // APAGAR REGISTO
  Future<void> _apagarRegisto(String tabela, String id) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apagar Registo?'),
        content: const Text(
          'Tem a certeza que quer apagar este registo do histórico?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apagar', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await Supabase.instance.client.from(tabela).delete().eq('id', id);
      _carregarTudo();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Registo apagado com sucesso!'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao apagar: $e'),
          backgroundColor: Colors.red,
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
          backgroundColor: Colors.orange,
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao abrir imagem: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _verFotoContadorComprovativo(
    Map<String, dynamic> comprovativo,
  ) async {
    final fatura = comprovativo['faturas'];
    final leituraId = fatura is Map ? fatura['leitura_id'] : null;
    if (leituraId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Leitura do contador não encontrada.')),
      );
      return;
    }
    try {
      final leitura = await Supabase.instance.client
          .from('leituras')
          .select('foto_contador_url')
          .eq('id', leituraId)
          .single();
      if (!mounted) return;
      await _verImagem('contadores', leitura['foto_contador_url'], 'Contador');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao carregar foto do contador: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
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
      _carregarTudo();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Erro: $e'), backgroundColor: Colors.red),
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
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          // BOTÃO DE ADICIONAR CLIENTE RÁPIDO
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _mostrarFormularioClienteDireto,
                icon: const Icon(Icons.person_add),
                label: const Text('Adicionar Novo Cliente (Ação Rápida)'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ),
          const TabBar(
            labelColor: Colors.blue,
            tabs: [
              Tab(text: 'Pedidos', icon: Icon(Icons.person_add)),
              Tab(text: 'Clientes', icon: Icon(Icons.people)),
              Tab(text: 'Pagamentos', icon: Icon(Icons.payment)),
              Tab(text: 'Relatórios', icon: Icon(Icons.bar_chart)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildListaSolicitacoes(),
                _buildListaClientes(),
                _buildPainelFaturas(),
                _buildPainelRelatorios(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListaSolicitacoes() {
    final pesquisa = _pesquisaPedidos.text.trim().toLowerCase();
    final pedidos = _solicitacoes.where((pedido) {
      return _corresponde(pedido['nome'], pesquisa) ||
          _corresponde(pedido['email'], pesquisa) ||
          _corresponde(pedido['telefone'], pesquisa) ||
          _corresponde(pedido['estado'], pesquisa);
    }).toList();

    return Column(
      children: [
        _campoPesquisa(_pesquisaPedidos, 'Pesquisar pedidos'),
        Expanded(
          child: pedidos.isEmpty
              ? Center(
                  child: Text(
                    _solicitacoes.isEmpty
                        ? 'Nenhum pedido.'
                        : 'Nenhum pedido corresponde à pesquisa.',
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: pedidos.length,
                  itemBuilder: (context, index) {
                    final sol = pedidos[index];
                    final estado = sol['estado'];
                    Color cor = estado == 'aprovado'
                        ? Colors.green
                        : (estado == 'rejeitado' ? Colors.red : Colors.orange);
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${sol['nome']} (${sol['tipo_conta'] == 'colaborador' ? 'Colaborador' : 'Cliente'})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete,
                                    color: Colors.red,
                                  ),
                                  onPressed: () => _apagarRegisto(
                                    'solicitacoes_adesao',
                                    sol['id'],
                                  ),
                                ),
                              ],
                            ),
                            Text('Email: ${sol['email']}'),
                            Text(
                              'Estado: ${estado.toString().toUpperCase()}',
                              style: TextStyle(
                                color: cor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Divider(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                TextButton.icon(
                                  onPressed: () => _verImagem(
                                    'documentos',
                                    sol['documento_url'],
                                    'Documento',
                                  ),
                                  icon: const Icon(Icons.file_present),
                                  label: const Text('Ver Doc'),
                                ),
                                if (estado == 'pendente') ...[
                                  ElevatedButton(
                                    onPressed: () =>
                                        _gerirSolicitacao(sol['id'], false),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red,
                                    ),
                                    child: const Text(
                                      'Rejeitar',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                  ElevatedButton(
                                    onPressed: () =>
                                        _gerirSolicitacao(sol['id'], true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green,
                                    ),
                                    child: const Text(
                                      'Aprovar',
                                      style: TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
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
                    return Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.person,
                          color: Colors.blue,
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
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.map, color: Colors.green),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const MapaClientesPage(),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () =>
                                  _apagarRegisto('clientes', cli['id']),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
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
                    final fatura = comp['faturas'] ?? {};
                    final cliente = fatura['clientes'];
                    final estado = comp['estado'];
                    final formatoMoeda = NumberFormat.simpleCurrency(
                      locale: 'pt_MZ',
                      name: 'MZN',
                    );
                    final cor = estado == 'aprovado'
                        ? Colors.green
                        : (estado == 'rejeitado' ? Colors.red : Colors.orange);
                    final nomeCliente = cliente is Map
                        ? (cliente['nome'] ?? cliente['email'] ?? 'Cliente')
                        : 'Cliente';

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cliente: $nomeCliente',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (cliente is Map && cliente['email'] != null)
                              Text('Email: ${cliente['email']}'),
                            Text('Fatura: ${fatura['numero_fatura']}'),
                            Text(
                              'Valor: ${formatoMoeda.format(fatura['valor'] ?? 0)}',
                            ),
                            Text(
                              'Estado: ${estado.toString().toUpperCase()}',
                              style: TextStyle(
                                color: cor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Divider(),
                            Wrap(
                              alignment: WrapAlignment.spaceEvenly,
                              children: [
                                TextButton.icon(
                                  onPressed: () =>
                                      _verFotoContadorComprovativo(comp),
                                  icon: const Icon(Icons.water_drop),
                                  label: const Text('Contador'),
                                ),
                                TextButton.icon(
                                  onPressed: () => _verImagem(
                                    'comprovativos',
                                    comp['ficheiro_url'],
                                    'Comprovativo',
                                  ),
                                  icon: const Icon(Icons.receipt),
                                  label: const Text('Comprovativo'),
                                ),
                                if (estado == 'pendente') ...[
                                  IconButton(
                                    tooltip: 'Rejeitar pagamento',
                                    icon: const Icon(
                                      Icons.close,
                                      color: Colors.red,
                                    ),
                                    onPressed: () =>
                                        _validarPagamento(comp['id'], false),
                                  ),
                                  IconButton(
                                    tooltip: 'Aprovar pagamento',
                                    icon: const Icon(
                                      Icons.check,
                                      color: Colors.green,
                                    ),
                                    onPressed: () =>
                                        _validarPagamento(comp['id'], true),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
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

  Widget _indicadorRelatorio(
    String titulo,
    String valor,
    IconData icone,
    Color cor,
  ) {
    return SizedBox(
      width: 220,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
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
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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
    final faturasPeriodo = _faturasNoPeriodo(_periodoRelatorio);
    final pagas = faturasPeriodo
        .where((fatura) => fatura['estado']?.toString().toLowerCase() == 'pago')
        .toList();
    final incumpridas = _incumprimentosNoPeriodo(_periodoRelatorio);
    final clientesFaturados = faturasPeriodo
        .map((fatura) => fatura['cliente_id']?.toString())
        .whereType<String>()
        .toSet()
        .length;
    final formatoMoeda = NumberFormat.simpleCurrency(
      locale: 'pt_MZ',
      name: 'MZN',
    );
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
                    border: OutlineInputBorder(),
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
                  decoration: const InputDecoration(
                    labelText: 'Agrupar por',
                    border: OutlineInputBorder(),
                  ),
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
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Indicadores financeiros usam a data de emissão da fatura; '
            'o incumprimento usa a data de vencimento. O sistema não guarda '
            'uma data de pagamento confirmada.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _indicadorRelatorio(
                'Valor faturado',
                formatoMoeda.format(
                  faturasPeriodo.fold<num>(
                    0,
                    (total, fatura) => total + _valorFatura(fatura),
                  ),
                ),
                Icons.receipt_long,
                Colors.blue,
              ),
              _indicadorRelatorio(
                'Faturas pagas',
                formatoMoeda.format(
                  pagas.fold<num>(
                    0,
                    (total, fatura) => total + _valorFatura(fatura),
                  ),
                ),
                Icons.payments,
                Colors.green,
              ),
              _indicadorRelatorio(
                'Clientes com fatura',
                clientesFaturados.toString(),
                Icons.people,
                Colors.indigo,
              ),
              _indicadorRelatorio(
                'Incumprimento vencido',
                '${incumpridas.length} · ${formatoMoeda.format(incumpridas.fold<num>(0, (total, fatura) => total + _valorFatura(fatura)))}',
                Icons.warning_amber,
                Colors.red,
              ),
            ],
          ),
          const SizedBox(height: 12),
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
        ],
      ),
    );
  }

  String _dataFormatada(dynamic valor) {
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
      await FileSaver.instance.saveFile(
        name:
            'historico_faturacao_${DateFormat('yyyyMMdd').format(DateTime.now())}',
        bytes: Uint8List.fromList(bytes),
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Relatório PDF exportado.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao gerar PDF do histórico: $e'),
          backgroundColor: Colors.red,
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
      await FileSaver.instance.saveFile(
        name:
            'historico_faturacao_${DateFormat('yyyyMMdd').format(DateTime.now())}',
        bytes: Uint8List.fromList(utf8.encode(csv.toString())),
        fileExtension: 'csv',
        mimeType: MimeType.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('CSV exportado; pode abrir o histórico no Excel.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao exportar histórico CSV: $e'),
          backgroundColor: Colors.red,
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
      final documento = pw.Document();
      documento.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(40),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'FATURA DE ÁGUA',
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Text('N.º ${fatura['numero_fatura'] ?? '—'}'),
              pw.Divider(),
              pw.Text('Cliente: ${_nomeCliente(cliente)}'),
              if (cliente['email'] != null)
                pw.Text('Email: ${cliente['email']}'),
              if (cliente['codigo_cliente'] != null)
                pw.Text('Código do cliente: ${cliente['codigo_cliente']}'),
              pw.SizedBox(height: 16),
              pw.TableHelper.fromTextArray(
                headers: const ['Descrição', 'Consumo', 'Valor'],
                data: [
                  [
                    'Serviço de abastecimento de água',
                    '${fatura['consumo'] ?? '—'} m³',
                    formatoMoeda.format(_valorFatura(fatura)),
                  ],
                ],
              ),
              pw.SizedBox(height: 20),
              pw.Text(
                'Data de emissão: ${_dataFormatada(fatura['data_emissao'])}',
              ),
              pw.Text(
                'Data de vencimento: ${_dataFormatada(fatura['data_vencimento'])}',
              ),
              pw.Text(
                'Estado: ${fatura['estado']?.toString().toUpperCase() ?? '—'}',
              ),
              pw.Spacer(),
              pw.Divider(),
              pw.Text(
                'Documento gerado eletronicamente pela aplicação de faturação de água.',
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
        ),
      );
      final bytes = await documento.save();
      final numero = fatura['numero_fatura']?.toString() ?? 'fatura';
      final nomeSeguro = numero.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      await FileSaver.instance.saveFile(
        name: 'fatura_$nomeSeguro',
        bytes: Uint8List.fromList(bytes),
        fileExtension: 'pdf',
        mimeType: MimeType.pdf,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Fatura PDF exportada.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao gerar PDF da fatura: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildPainelFaturas() {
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
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Faturas'),
              Tab(text: 'Anexadas'),
              Tab(text: 'Pagamentos'),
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
    final faturas = _faturas.where((fatura) {
      final data = _textoData(fatura['data_emissao']);
      final vencimento = _textoData(fatura['data_vencimento']);
      final dentroDoPeriodo =
          _filtroDataFaturas == null ||
          _estaNoPeriodo(fatura['data_emissao'], _filtroDataFaturas) ||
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
                    final data = DateFormat(
                      'dd/MM/yyyy',
                    ).format(DateTime.parse(fatura['data_emissao']).toLocal());
                    final formatoMoeda = NumberFormat.simpleCurrency(
                      locale: 'pt_MZ',
                      name: 'MZN',
                    );
                    return Card(
                      child: ListTile(
                        title: Text('Fatura ${fatura['numero_fatura']}'),
                        subtitle: Text(
                          '$nomeCliente\n$data · '
                          '${fatura['estado'].toString().toUpperCase()}',
                        ),
                        isThreeLine: true,
                        trailing: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              formatoMoeda.format(fatura['valor'] as num),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Gerar fatura em PDF',
                              icon: const Icon(
                                Icons.picture_as_pdf,
                                color: Colors.red,
                              ),
                              onPressed: () => _gerarPdfFatura(fatura),
                            ),
                          ],
                        ),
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
                    final formatoMoeda = NumberFormat.simpleCurrency(
                      locale: 'pt_MZ',
                      name: 'MZN',
                    );
                    return Card(
                      child: ListTile(
                        title: Text(
                          '$nomeCliente · Fatura ${fatura['numero_fatura']}',
                        ),
                        subtitle: Text(
                          'Estado: ${estado.toString().toUpperCase()}'
                          '${cliente is Map && cliente['email'] != null ? '\n${cliente['email']}' : ''}',
                        ),
                        isThreeLine: cliente is Map && cliente['email'] != null,
                        trailing: estado == 'pendente'
                            ? Wrap(
                                children: [
                                  IconButton(
                                    tooltip: 'Ver fatura anexada',
                                    icon: const Icon(Icons.visibility),
                                    onPressed: () => _verImagem(
                                      'faturas',
                                      fatura['foto_fatura_url'],
                                      'Fatura ${fatura['numero_fatura']}',
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Rejeitar fatura',
                                    icon: const Icon(
                                      Icons.close,
                                      color: Colors.red,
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
                                      color: Colors.green,
                                    ),
                                    onPressed: () => _validarFaturaAnexada(
                                      fatura['id'],
                                      true,
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                formatoMoeda.format(fatura['valor'] as num),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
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
