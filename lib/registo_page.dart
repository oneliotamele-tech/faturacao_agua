import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class RegistoPage extends StatefulWidget {
  const RegistoPage({super.key});

  @override
  State<RegistoPage> createState() => _RegistoPageState();
}

class _RegistoPageState extends State<RegistoPage> {
  final _nomeController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _enderecoController = TextEditingController();
  
  String _tipoConta = 'client'; // 'client' ou 'colaborador'
  
  File? _docFile;
  XFile? _docWeb;
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = false;

  double? _latitude = -25.9692;
  double? _longitude = 32.5732;

  Future<void> _escolherDocumento() async {
    final pickedFile = await _picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      setState(() {
        _docWeb = pickedFile;
        if (!kIsWeb) _docFile = File(pickedFile.path);
      });
    }
  }

  Future<void> _submeterRegisto() async {
    if (_nomeController.text.isEmpty || _emailController.text.isEmpty || _docWeb == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preencha todos os dados e anexe o documento.'), backgroundColor: Colors.red),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final supabase = Supabase.instance.client;
      
      final fileExt = _docWeb!.name.split('.').last;
      final fileName = '${const Uuid().v4()}.$fileExt';
      
      if (kIsWeb) {
        final bytes = await _docWeb!.readAsBytes();
        await supabase.storage.from('documentos').uploadBinary(fileName, bytes);
      } else {
        await supabase.storage.from('documentos').upload(fileName, _docFile!);
      }

      // Inserir na tabela com o tipo_conta escolhido
      await supabase.from('solicitacoes_adesao').insert({
        'nome': _nomeController.text.trim(),
        'telefone': _telefoneController.text.trim(),
        'email': _emailController.text.trim(),
        'endereco': _enderecoController.text.trim(),
        'latitude': _latitude,
        'longitude': _longitude,
        'documento_url': fileName,
        'tipo_conta': _tipoConta, // NOVO CAMPO AQUI
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pedido enviado! Aguarde aprovação do Admin.'), backgroundColor: Colors.green),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao enviar: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Criar Conta')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // SELETOR DO TIPO DE CONTA
            DropdownButtonFormField<String>(
              value: _tipoConta,
              decoration: const InputDecoration(labelText: 'Tipo de Conta', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'client', child: Text('Cliente (Consumidor)')),
                DropdownMenuItem(value: 'colaborador', child: Text('Colaborador (Leitor)')),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _tipoConta = val);
              },
            ),
            const SizedBox(height: 12),
            
            TextField(controller: _nomeController, decoration: const InputDecoration(labelText: 'Nome Completo', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _emailController, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _telefoneController, decoration: const InputDecoration(labelText: 'Telefone', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: _enderecoController, decoration: const InputDecoration(labelText: 'Endereço da Casa', border: OutlineInputBorder())),
            const SizedBox(height: 16),
            
            const Text('Anexar Documento (BI ou Contrato)', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: _escolherDocumento,
              child: Container(
                height: 150,
                width: double.infinity,
                color: Colors.grey[200],
                child: _docWeb == null
                    ? const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [Icon(Icons.upload_file, size: 40), Text('Toque para anexar foto do documento')],
                      )
                    : kIsWeb
                        ? Image.network(_docWeb!.path, fit: BoxFit.cover)
                        : Image.file(_docFile!, fit: BoxFit.cover),
              ),
            ),
            
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: _isLoading ? null : _submeterRegisto,
                child: _isLoading ? const CircularProgressIndicator(color: Colors.white) : const Text('Enviar Pedido de Adesão', style: TextStyle(fontSize: 18)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}