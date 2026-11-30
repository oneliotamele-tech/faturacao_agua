import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class UploadComprovativoPage extends StatefulWidget {
  final String faturaId;
  final String numeroFatura;
  final double valor;

  const UploadComprovativoPage({
    super.key,
    required this.faturaId,
    required this.numeroFatura,
    required this.valor,
  });

  @override
  State<UploadComprovativoPage> createState() => _UploadComprovativoPageState();
}

class _UploadComprovativoPageState extends State<UploadComprovativoPage> {
  File? _imageFile;
  XFile? _webImage;
  final ImagePicker _picker = ImagePicker();
  bool _isUploading = false;

  Future<void> _escolherFicheiro() async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
      );

      if (pickedFile != null) {
        setState(() {
          _webImage = pickedFile;
          if (!kIsWeb) _imageFile = File(pickedFile.path);
        });
      }
    } catch (e) {
      _mostrarErro('Erro ao escolher imagem: $e');
    }
  }

  void _mostrarErro(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _enviarComprovativo() async {
    if (_webImage == null) {
      _mostrarErro('Por favor, escolha uma imagem do comprovativo.');
      return;
    }

    setState(() => _isUploading = true);
    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;

      if (user == null) throw Exception('Sessão expirada');

      final fileExt = _webImage!.name.split('.').last;
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.$fileExt';
      final filePath = '${user.id}/$fileName'; // Guarda na pasta do utilizador

      // 1. Upload para o Storage
      if (kIsWeb) {
        final bytes = await _webImage!.readAsBytes();
        await supabase.storage
            .from('comprovativos')
            .uploadBinary(filePath, bytes);
      } else {
        await supabase.storage
            .from('comprovativos')
            .upload(filePath, _imageFile!);
      }

      // 2. Chamar a RPC que criámos na base de dados
      await supabase.rpc('submeter_comprovativo', params: {
        'p_fatura_id': widget.faturaId,
        'p_ficheiro_url': filePath,
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Comprovativo enviado! Aguardando confirmação.'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context, true); // Volta e avisa que atualizou
      }
    } catch (e) {
      _mostrarErro('Falha ao enviar: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Enviar Comprovativo')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    Text('Fatura: ${widget.numeroFatura}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text('Valor: ${widget.valor} MZN', style: const TextStyle(fontSize: 18, color: Colors.blue)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text('Faça a transferência para a conta da empresa e anexe o comprovativo abaixo.'),
            const SizedBox(height: 16),
            Expanded(
              child: GestureDetector(
                onTap: _escolherFicheiro,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.grey[200],
                    border: Border.all(color: Colors.grey),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: _webImage == null
                      ? const Center(child: Text('Toque aqui para escolher a imagem/PDF'))
                      : kIsWeb
                          ? Image.network(_webImage!.path, fit: BoxFit.contain)
                          : Image.file(_imageFile!, fit: BoxFit.contain),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 50,
              child: FilledButton(
                onPressed: (_webImage == null || _isUploading) ? null : _enviarComprovativo,
                child: _isUploading
                    ? const CircularProgressIndicator(color: Colors.white)
                    : const Text('Confirmar Pagamento', style: TextStyle(fontSize: 18)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}