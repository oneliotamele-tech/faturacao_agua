import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'captura_contador_page.dart';
import 'anexar_fatura_page.dart';

class GestaoClienteColaboradorPage extends StatefulWidget {
  final String clienteId;
  final String nomeCliente;

  const GestaoClienteColaboradorPage({
    super.key,
    required this.clienteId,
    required this.nomeCliente,
  });

  @override
  State<GestaoClienteColaboradorPage> createState() =>
      _GestaoClienteColaboradorPageState();
}

class _GestaoClienteColaboradorPageState
    extends State<GestaoClienteColaboradorPage> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _faturasAnexadas = [];

  @override
  void initState() {
    super.initState();
    _carregarFaturas();
  }

  Future<void> _carregarFaturas() async {
    setState(() => _isLoading = true);
    try {
      final data = await Supabase.instance.client
          .from('faturas_anexadas')
          .select(
            'id, numero_fatura, valor, data_vencimento, foto_fatura_url, estado, created_at',
          )
          .eq('cliente_id', widget.clienteId)
          .order('created_at', ascending: false);

      if (mounted) {
        setState(() {
          _faturasAnexadas = List<Map<String, dynamic>>.from(data);
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao carregar as faturas: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _verFatura(String caminho, String numero) async {
    try {
      final url = await Supabase.instance.client.storage
          .from('faturas')
          .createSignedUrl(caminho, 60);
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppBar(
                title: Text('Fatura $numero'),
                leading: IconButton(
                  onPressed: () => Navigator.pop(context),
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
          content: Text('Erro ao abrir a fatura: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildListaFaturas(String estado, NumberFormat formatoMoeda) {
    final faturas = _faturasAnexadas
        .where((fatura) => fatura['estado'] == estado)
        .toList();

    if (faturas.isEmpty) {
      return Center(child: Text('Nenhuma fatura ${estado}s.'));
    }

    return RefreshIndicator(
      onRefresh: _carregarFaturas,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: faturas.length,
        itemBuilder: (context, index) {
          final fatura = faturas[index];
          final vencimento = DateFormat(
            'dd/MM/yyyy',
          ).format(DateTime.parse(fatura['data_vencimento']));

          return Card(
            child: ListTile(
              leading: Icon(
                Icons.receipt_long,
                color: estado == 'aprovada' ? Colors.green : Colors.orange,
              ),
              title: Text('Fatura ${fatura['numero_fatura']}'),
              subtitle: Text('Vencimento: $vencimento'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatoMoeda.format(fatura['valor'] as num),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    tooltip: 'Ver fatura',
                    onPressed: () => _verFatura(
                      fatura['foto_fatura_url'] as String,
                      fatura['numero_fatura'].toString(),
                    ),
                    icon: const Icon(Icons.visibility),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final formatoMoeda = NumberFormat.simpleCurrency(
      locale: 'pt_MZ',
      name: 'MZN',
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('Gestão: ${widget.nomeCliente}'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: DefaultTabController(
        length: 3,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'O que deseja fazer para este cliente?',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final resultado = await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CapturaContadorPage(
                            clienteIdForcado: widget.clienteId,
                          ),
                        ),
                      );
                      if (resultado == true && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Leitura registada e fatura gerada com sucesso!',
                            ),
                            backgroundColor: Colors.green,
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.camera_alt, size: 28),
                    label: const Text(
                      'Tirar Foto do Contador',
                      style: TextStyle(fontSize: 18),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final resultado = await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => AnexarFaturaPage(
                            clienteIdForcado: widget.clienteId,
                          ),
                        ),
                      );
                      if (resultado == true && context.mounted) {
                        await _carregarFaturas();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Fatura anexada com sucesso!'),
                            backgroundColor: Colors.green,
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.receipt_long, size: 28),
                    label: const Text(
                      'Anexar Foto da Fatura',
                      style: TextStyle(fontSize: 18),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            const TabBar(
              tabs: [
                Tab(text: 'Pendentes'),
                Tab(text: 'Aprovadas'),
                Tab(text: 'Rejeitadas'),
              ],
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      children: [
                        _buildListaFaturas('pendente', formatoMoeda),
                        _buildListaFaturas('aprovada', formatoMoeda),
                        _buildListaFaturas('rejeitada', formatoMoeda),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
