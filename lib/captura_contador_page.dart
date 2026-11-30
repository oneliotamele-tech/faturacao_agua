import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'ocr_service.dart';

class CapturaContadorPage extends StatefulWidget {
  // Se o Colaborador estiver a usar, ele passa o ID do cliente aqui
  final String? clienteIdForcado;

  const CapturaContadorPage({super.key, this.clienteIdForcado});

  @override
  State<CapturaContadorPage> createState() => _CapturaContadorPageState();
}

class _CapturaContadorPageState extends State<CapturaContadorPage> {
  File? _imageFile;
  XFile? _webImage;
  final ImagePicker _picker = ImagePicker();
  final _leituraController = TextEditingController();
  bool _isUploading = false;
  bool _isProcessingOcr = false;

  Future<void> _tirarFoto(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 70,
        maxWidth: 1280,
      );

      if (pickedFile != null) {
        setState(() {
          _webImage = pickedFile;
          if (kIsWeb) {
            _imageFile = null;
          } else {
            _imageFile = File(pickedFile.path);
          }
        });
      }
    } catch (e) {
      _mostrarErro('Erro ao aceder à câmara: $e');
    }
  }

  Future<void> _executarOcr() async {
    if (_webImage == null) {
      _mostrarErro('Tire uma foto primeiro.');
      return;
    }

    if (kIsWeb) {
      _mostrarErro(
        'O OCR automático está disponível no aplicativo Android/iOS. '
        'Introduza o valor manualmente nesta versão web.',
      );
      return;
    }

    setState(() => _isProcessingOcr = true);

    try {
      final valor = await extrairNumeroContador(_webImage!.path);
      if (!mounted) return;
      if (valor == null) {
        _mostrarErro(
          'Não foi possível reconhecer o número. Ajuste a foto ou introduza manualmente.',
        );
      } else {
        setState(() => _leituraController.text = valor);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Número reconhecido. Verifique antes de confirmar.'),
            backgroundColor: Colors.blue,
          ),
        );
      }
    } catch (e) {
      _mostrarErro('Falha no OCR: $e');
    } finally {
      if (mounted) setState(() => _isProcessingOcr = false);
    }
  }

  void _mostrarErro(String mensagem) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensagem), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _processarLeitura() async {
    if (_leituraController.text.isEmpty) {
      _mostrarErro('Por favor, insira o valor do contador.');
      return;
    }

    final valorLeitura = double.tryParse(
      _leituraController.text.replaceAll(',', '.'),
    );
    if (valorLeitura == null) {
      _mostrarErro('Valor inválido. Use apenas números.');
      return;
    }

    setState(() => _isUploading = true);

    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Utilizador não autenticado');

      String clienteId;

      // Se o Colaborador forçou um ID, usamos esse. Senão, procuramos o ID do próprio utilizador logado.
      if (widget.clienteIdForcado != null) {
        clienteId = widget.clienteIdForcado!;
      } else {
        final clienteData = await supabase
            .from('clientes')
            .select('id')
            .eq('profile_id', user.id)
            .single();
        clienteId = clienteData['id'];
      }

      final fileExt = _webImage!.name.split('.').last;
      final fileName = '${const Uuid().v4()}.$fileExt';
      // Guarda a foto na pasta do dono da conta (seja cliente ou colaborador)
      final filePath = '${user.id}/$fileName';

      // Upload da imagem para o Storage
      if (kIsWeb) {
        final bytes = await _webImage!.readAsBytes();
        await supabase.storage.from('contadores').uploadBinary(filePath, bytes);
      } else {
        await supabase.storage.from('contadores').upload(filePath, _imageFile!);
      }

      // Chamar a RPC para gerar fatura
      await supabase.rpc(
        'registar_leitura_e_fatura',
        params: {
          'p_cliente_id': clienteId,
          'p_leitura_actual': valorLeitura,
          'p_foto_url': filePath,
          'p_ocr_raw': _leituraController
              .text, // Guardamos o que estava escrito (OCR ou manual)
          'p_corrigido_manual': true,
        },
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Leitura registada e fatura gerada!'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(
          context,
          true,
        ); // Retorna true para avisar a HomePage/Colaborador para atualizar
      }
    } catch (e) {
      _mostrarErro('Falha ao processar: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.clienteIdForcado != null
              ? 'Leitura (Colaborador)'
              : 'Foto do Contador',
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: SingleChildScrollView(
          child: Column(
            children: [
              // Área da Imagem
              Container(
                width: double.infinity,
                height: 300, // Altura fixa para não estourar o layout
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey),
                ),
                child: _webImage == null
                    ? const Center(child: Text('Nenhuma foto tirada ainda'))
                    : kIsWeb
                    ? Image.network(_webImage!.path, fit: BoxFit.contain)
                    : Image.file(_imageFile!, fit: BoxFit.contain),
              ),
              const SizedBox(height: 16),

              // Botões da Câmara/Galeria
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ElevatedButton.icon(
                    onPressed: _isUploading
                        ? null
                        : () => _tirarFoto(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Câmara'),
                  ),
                  ElevatedButton.icon(
                    onPressed: _isUploading
                        ? null
                        : () => _tirarFoto(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Galeria'),
                  ),
                ],
              ),

              // Botão de OCR (Simulado por agora)
              if (_webImage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: OutlinedButton.icon(
                    onPressed: _isProcessingOcr ? null : _executarOcr,
                    icon: _isProcessingOcr
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.document_scanner),
                    label: Text(
                      _isProcessingOcr
                          ? 'A ler...'
                          : 'Ler Número Automaticamente (OCR)',
                    ),
                  ),
                ),

              const SizedBox(height: 16),

              // Caixa de texto para o valor
              TextField(
                controller: _leituraController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor lido no contador',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.water_drop),
                  helperText: 'Confirme ou corrija o valor lido',
                ),
              ),
              const SizedBox(height: 24),

              // Botão Final
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  onPressed: (_webImage == null || _isUploading)
                      ? null
                      : _processarLeitura,
                  child: _isUploading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text(
                          'Confirmar Leitura',
                          style: TextStyle(fontSize: 18),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
