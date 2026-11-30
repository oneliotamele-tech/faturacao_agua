import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class AnexarFaturaPage extends StatefulWidget {
  final String? clienteIdForcado;

  const AnexarFaturaPage({super.key, this.clienteIdForcado});

  @override
  State<AnexarFaturaPage> createState() => _AnexarFaturaPageState();
}

class _AnexarFaturaPageState extends State<AnexarFaturaPage> {
  final _numeroController = TextEditingController();
  final _valorController = TextEditingController();
  final _picker = ImagePicker();
  XFile? _imagem;
  File? _imagemArquivo;
  DateTime? _dataVencimento;
  bool _isUploading = false;

  Future<void> _escolherImagem() async {
    final imagem = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1600,
    );

    if (imagem == null) return;

    setState(() {
      _imagem = imagem;
      _imagemArquivo = kIsWeb ? null : File(imagem.path);
    });
  }

  Future<void> _escolherData() async {
    final hoje = DateTime.now();
    final data = await showDatePicker(
      context: context,
      initialDate: _dataVencimento ?? hoje,
      firstDate: hoje.subtract(const Duration(days: 365 * 5)),
      lastDate: hoje.add(const Duration(days: 365 * 5)),
    );

    if (data != null) setState(() => _dataVencimento = data);
  }

  void _mostrarErro(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem), backgroundColor: Colors.red),
    );
  }

  Future<void> _anexarFatura() async {
    final numero = _numeroController.text.trim();
    final valor = double.tryParse(
      _valorController.text.trim().replaceAll(',', '.'),
    );

    if (numero.isEmpty) {
      _mostrarErro('Informe o número da fatura.');
      return;
    }
    if (valor == null || valor <= 0) {
      _mostrarErro('Informe um valor válido.');
      return;
    }
    if (_dataVencimento == null) {
      _mostrarErro('Informe a data de vencimento.');
      return;
    }
    if (_imagem == null) {
      _mostrarErro('Anexe uma imagem da fatura.');
      return;
    }

    setState(() => _isUploading = true);
    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Sessão expirada.');

      String clienteId;
      if (widget.clienteIdForcado != null) {
        clienteId = widget.clienteIdForcado!;
      } else {
        final cliente = await supabase
            .from('clientes')
            .select('id')
            .eq('profile_id', user.id)
            .maybeSingle();
        if (cliente == null) throw Exception('Cliente não encontrado.');
        clienteId = cliente['id'] as String;
      }

      final extensao = _imagem!.name.split('.').last;
      final caminho = '${user.id}/${const Uuid().v4()}.$extensao';

      if (kIsWeb) {
        final bytes = await _imagem!.readAsBytes();
        await supabase.storage.from('faturas').uploadBinary(caminho, bytes);
      } else {
        await supabase.storage.from('faturas').upload(caminho, _imagemArquivo!);
      }

      await supabase.from('faturas_anexadas').insert({
        'cliente_id': clienteId,
        'numero_fatura': numero,
        'valor': valor,
        'data_vencimento': _dataVencimento!.toIso8601String().substring(0, 10),
        'foto_fatura_url': caminho,
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Fatura anexada para análise.'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      _mostrarErro('Falha ao anexar fatura: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  void dispose() {
    _numeroController.dispose();
    _valorController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Anexar Fatura')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _numeroController,
              decoration: const InputDecoration(
                labelText: 'Número da fatura',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _valorController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Valor',
                suffixText: 'MZN',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _escolherData,
              icon: const Icon(Icons.calendar_month),
              label: Text(
                _dataVencimento == null
                    ? 'Selecionar vencimento'
                    : '${_dataVencimento!.day.toString().padLeft(2, '0')}/'
                          '${_dataVencimento!.month.toString().padLeft(2, '0')}/'
                          '${_dataVencimento!.year}',
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: _isUploading ? null : _escolherImagem,
              child: Container(
                height: 260,
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  border: Border.all(color: Colors.grey),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _imagem == null
                    ? const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.receipt_long, size: 48),
                            SizedBox(height: 8),
                            Text('Selecionar imagem da fatura'),
                          ],
                        ),
                      )
                    : kIsWeb
                    ? Image.network(_imagem!.path, fit: BoxFit.contain)
                    : Image.file(_imagemArquivo!, fit: BoxFit.contain),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: _isUploading ? null : _anexarFatura,
                child: _isUploading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Anexar Fatura'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
