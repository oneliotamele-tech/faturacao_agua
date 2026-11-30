import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'login_page.dart';
import 'captura_contador_page.dart';
import 'upload_comprovativo_page.dart';
import 'admin_page.dart';
import 'alterar_password_page.dart';
import 'colaborador_page.dart';
import 'anexar_fatura_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _nome = 'A carregar...';
  String _role = '';
  bool _isLoading = true;
  String? _erroCarregamento;
  bool _contaPendente = false;
  List<Map<String, dynamic>> _faturas = [];
  List<Map<String, dynamic>> _faturasAnexadas = [];
  final _pesquisaFaturasController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregarDados();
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
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Sessão expirada. Entre novamente.');
      }

      Map<String, dynamic>? profileData;
      try {
        profileData = await supabase
            .from('profiles')
            .select('nome, role')
            .eq('id', user.id)
            .maybeSingle();
      } on PostgrestException catch (e) {
        final isRecursion = e.message.contains('infinite recursion');
        if (!isRecursion) rethrow;
      }

      String role = '';
      String nome = '';

      if (profileData != null) {
        role = (profileData['role'] as String?)?.trim().toLowerCase() ?? '';
        nome = (profileData['nome'] as String?)?.trim() ?? '';
      }

      if (role.isEmpty) {
        final metadata = <String, dynamic>{
          ...user.appMetadata,
          ...user.userMetadata ?? {},
        };
        role = (metadata['role'] as String?)?.trim().toLowerCase() ?? '';
        nome =
            (metadata['nome'] as String?)?.trim() ??
            (metadata['full_name'] as String?)?.trim() ??
            nome;
      }

      if (role.isEmpty) {
        if (mounted) {
          setState(() {
            _nome = nome.isNotEmpty
                ? nome
                : user.email?.split('@').first ?? 'Utilizador';
            _role = '';
            _contaPendente = true;
            _isLoading = false;
          });
        }
        return;
      }

      List<Map<String, dynamic>> faturasCarregadas = [];
      List<Map<String, dynamic>> faturasAnexadasCarregadas = [];
      if (role == 'client') {
        final clienteData = await supabase
            .from('clientes')
            .select('id')
            .eq('profile_id', user.id)
            .maybeSingle();

        if (clienteData != null) {
          final faturasData = await supabase
              .from('faturas')
              .select('*, leituras(foto_contador_url)')
              .eq('cliente_id', clienteData['id'])
              .order('data_emissao', ascending: false);

          faturasCarregadas = List<Map<String, dynamic>>.from(faturasData);

          final faturasAnexadasData = await supabase
              .from('faturas_anexadas')
              .select('*')
              .eq('cliente_id', clienteData['id'])
              .order('created_at', ascending: false);

          faturasAnexadasCarregadas = List<Map<String, dynamic>>.from(
            faturasAnexadasData,
          );
        }
      }

      if (mounted) {
        setState(() {
          _nome = nome.isNotEmpty ? nome : 'Utilizador';
          _role = role;
          _faturas = faturasCarregadas;
          _faturasAnexadas = faturasAnexadasCarregadas;
          _isLoading = false;
          _erroCarregamento = null;
        });
      }
    } catch (e) {
      if (mounted) {
        final mensagem = e is PostgrestException
            ? 'Não foi possível comunicar com a base de dados.'
            : e is Exception
            ? e.toString().replaceFirst('Exception: ', '')
            : 'Não foi possível carregar o seu painel.';
        setState(() {
          _nome = 'Não foi possível carregar';
          _isLoading = false;
          _erroCarregamento = mensagem;
        });
      }
    }
  }

  void _logout() async {
    await Supabase.instance.client.auth.signOut();
    if (mounted) {
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginPage()));
    }
  }

  @override
  void dispose() {
    _pesquisaFaturasController.dispose();
    super.dispose();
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

  Widget _buildListaFaturasAnexadas() {
    final pesquisa = _pesquisaFaturasController.text.trim().toLowerCase();
    final faturas = _faturasAnexadas.where((fatura) {
      return fatura['numero_fatura'].toString().toLowerCase().contains(
            pesquisa,
          ) ||
          fatura['estado'].toString().toLowerCase().contains(pesquisa) ||
          _textoDataPesquisa(fatura['data_vencimento']).contains(pesquisa) ||
          _textoDataPesquisa(fatura['created_at']).contains(pesquisa);
    }).toList();
    if (faturas.isEmpty) {
      return const SizedBox.shrink();
    }

    final formatoMoeda = NumberFormat.simpleCurrency(
      locale: 'pt_MZ',
      name: 'MZN',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 32),
        const Text(
          'Faturas anexadas',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ...faturas.map((fatura) {
          final estado = fatura['estado'].toString();
          final cor = estado == 'aprovada'
              ? Colors.green
              : estado == 'rejeitada'
              ? Colors.red
              : Colors.orange;

          return Card(
            margin: const EdgeInsets.symmetric(vertical: 8),
            child: ListTile(
              leading: const Icon(Icons.attach_file, color: Colors.blue),
              title: Text('Fatura: ${fatura['numero_fatura']}'),
              subtitle: Text(
                'Estado: ${estado.toUpperCase()}',
                style: TextStyle(color: cor, fontWeight: FontWeight.bold),
              ),
              trailing: Text(
                formatoMoeda.format(fatura['valor'] as num),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildListaFaturas() {
    final pesquisa = _pesquisaFaturasController.text.trim().toLowerCase();
    final faturas = _faturas.where((fatura) {
      return fatura['numero_fatura'].toString().toLowerCase().contains(
            pesquisa,
          ) ||
          fatura['estado'].toString().toLowerCase().contains(pesquisa) ||
          _textoDataPesquisa(fatura['data_emissao']).contains(pesquisa) ||
          _textoDataPesquisa(fatura['data_vencimento']).contains(pesquisa);
    }).toList();

    if (faturas.isEmpty) {
      return const Center(child: Text('Nenhuma fatura encontrada.'));
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: faturas.length,
      itemBuilder: (context, index) {
        final fatura = faturas[index];
        final valor = fatura['valor'] as num;
        final estado = fatura['estado'];
        final formatoMoeda = NumberFormat.simpleCurrency(
          locale: 'pt_MZ',
          name: 'MZN',
        );

        Color corEstado = Colors.orange;
        if (estado == 'pago') corEstado = Colors.green;
        if (estado == 'rejeitado') corEstado = Colors.red;
        if (estado == 'aguardando_confirmacao') corEstado = Colors.blue;

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 8),
          child: ListTile(
            onTap: () async {
              if (estado == 'pendente' || estado == 'rejeitado') {
                final atualizou = await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => UploadComprovativoPage(
                      faturaId: fatura['id'],
                      numeroFatura: fatura['numero_fatura'],
                      valor: (fatura['valor'] as num).toDouble(),
                    ),
                  ),
                );
                if (atualizou == true) _carregarDados();
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Esta fatura não pode ser paga neste momento.',
                    ),
                  ),
                );
              }
            },
            leading: const Icon(
              Icons.receipt_long,
              color: Colors.blue,
              size: 36,
            ),
            title: Text('Fatura: ${fatura['numero_fatura']}'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Consumo: ${fatura['consumo']} m³'),
                Text(
                  'Estado: ${estado.toString().toUpperCase()}',
                  style: TextStyle(
                    color: corEstado,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatoMoeda.format(valor),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (_contaPendente) {
      return Scaffold(
        appBar: AppBar(title: const Text('Faturação de Água')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.hourglass_top, size: 64, color: Colors.orange),
                const SizedBox(height: 16),
                const Text(
                  'Conta aguardando aprovação',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Olá, $_nome. Um administrador precisa aprovar a sua conta '
                  'antes de poder utilizar o painel.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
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
        appBar: AppBar(title: const Text('Faturação de Água')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 64, color: Colors.red),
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
                  style: TextStyle(color: Colors.grey[700]),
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
      appBar: AppBar(
        title: const Text('Faturação de Água'),
        actions: [
          IconButton(
            icon: const Icon(Icons.password),
            tooltip: 'Alterar Password',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AlterarPasswordPage()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
            tooltip: 'Sair',
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Olá, $_nome!',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Tipo de conta: $_role',
                  style: TextStyle(fontSize: 16, color: Colors.grey[700]),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          Expanded(
            child: _role == 'admin'
                ? const AdminPage()
                : _role == 'colaborador'
                ? const ColaboradorPage()
                : _role == 'client'
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const CapturaContadorPage(),
                                    ),
                                  );
                                  _carregarDados();
                                },
                                icon: const Icon(Icons.camera_alt),
                                label: const Text('Gerar pela leitura'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  backgroundColor: Colors.blue,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () async {
                                  final anexada = await Navigator.of(context)
                                      .push<bool>(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const AnexarFaturaPage(),
                                        ),
                                      );
                                  if (anexada == true) _carregarDados();
                                },
                                icon: const Icon(Icons.attach_file),
                                label: const Text('Anexar fatura'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  backgroundColor: Colors.green,
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 32),
                        const Text(
                          'As minhas Faturas',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        TextField(
                          controller: _pesquisaFaturasController,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            labelText: 'Pesquisar fatura ou data',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _pesquisaFaturasController.text.isEmpty
                                ? null
                                : IconButton(
                                    onPressed: () {
                                      _pesquisaFaturasController.clear();
                                      setState(() {});
                                    },
                                    icon: const Icon(Icons.clear),
                                  ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _buildListaFaturas(),
                        _buildListaFaturasAnexadas(),
                      ],
                    ),
                  )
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
          ),
        ],
      ),
    );
  }
}
