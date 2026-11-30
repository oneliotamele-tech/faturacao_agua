import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'gestao_cliente_colaborador_page.dart';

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

      final data = await supabase
          .from('clientes')
          .select(
            'id, codigo_cliente, endereco, profile_id, nome, email, profiles(nome, email)',
          )
          .order('codigo_cliente');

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
          SnackBar(content: Text('Erro: $e'), backgroundColor: Colors.red),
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

  void _adicionarCliente() {
    final nome = TextEditingController();
    final email = TextEditingController();
    final telefone = TextEditingController();
    final endereco = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sugerir Novo Cliente'),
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
              final nomeTrim = nome.text.trim();
              final emailTrim = email.text.trim();
              final telefoneTrim = telefone.text.trim();
              final enderecoTrim = endereco.text.trim();

              if (nomeTrim.isEmpty ||
                  emailTrim.isEmpty ||
                  telefoneTrim.isEmpty ||
                  enderecoTrim.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Preencha o nome, email, telefone e endereço.',
                    ),
                    backgroundColor: Colors.orange,
                  ),
                );
                return;
              }

              if (!emailTrim.contains('@') || !emailTrim.contains('.')) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Introduza um endereço de email válido.'),
                    backgroundColor: Colors.orange,
                  ),
                );
                return;
              }

              Navigator.pop(context);
              try {
                final supabase = Supabase.instance.client;
                await supabase.from('solicitacoes_adesao').insert({
                  'nome': nomeTrim,
                  'email': emailTrim,
                  'telefone': telefoneTrim,
                  'endereco': enderecoTrim,
                  'documento_url': 'criado_pelo_colaborador.jpg',
                  'tipo_conta': 'client',
                  'estado': 'pendente',
                });
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Pedido enviado ao Admin!'),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
                await _carregarClientes();
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Erro: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            child: const Text('Enviar Pedido'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _pesquisaController,
              onChanged: _filtrarClientes,
              decoration: InputDecoration(
                labelText: 'Pesquisar cliente',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _pesquisaController.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _pesquisaController.clear();
                          _filtrarClientes('');
                        },
                        icon: const Icon(Icons.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: _clientesFiltrados.isEmpty
                ? Center(
                    child: Text(
                      _clientes.isEmpty
                          ? 'Nenhum cliente registado.'
                          : 'Nenhum cliente corresponde à pesquisa.',
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _carregarClientes,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _clientesFiltrados.length,
                      itemBuilder: (context, index) {
                        final cli = _clientesFiltrados[index];
                        final nomeExibicao = cli['nome_exibicao'] ?? 'Sem Nome';

                        return Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.person,
                              color: Colors.blue,
                              size: 40,
                            ),
                            title: Text(
                              nomeExibicao,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Código: ${cli['codigo_cliente']} | '
                                  '${cli['endereco'] ?? 'Sem endereço'}',
                                ),
                                if (cli['email_exibicao'] != null &&
                                    cli['email_exibicao'].toString().isNotEmpty)
                                  Text(
                                    'Email: ${cli['email_exibicao']}',
                                    style: TextStyle(
                                      color: Colors.grey[700],
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                            trailing: const Icon(Icons.arrow_forward_ios),
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => GestaoClienteColaboradorPage(
                                    clienteId: cli['id'],
                                    nomeCliente: nomeExibicao,
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _adicionarCliente,
        tooltip: 'Sugerir Novo Cliente',
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        child: const Icon(Icons.add),
      ),
    );
  }
}
