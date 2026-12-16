import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'upload_utils.dart';
import 'tema_app.dart';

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

  @override
  void initState() {
    super.initState();
    _recuperarImagemPerdida();
  }

  /// Recupera a imagem se o Android destruiu a atividade durante a escolha.
  Future<void> _recuperarImagemPerdida() async {
    final imagem = await recuperarFotoPerdida(_picker);
    if (imagem == null || !mounted) return;
    setState(() {
      _webImage = imagem;
      _imageFile = kIsWeb ? null : File(imagem.path);
    });
  }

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
        SnackBar(content: Text(msg), backgroundColor: CoresApp.perigo),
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

      final fileExt = imageFileExtension(_webImage!.name);
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.$fileExt';
      // Formato exigido pela policy: <uid>/<fatura_id>/<ficheiro>
      final filePath = '${user.id}/${widget.faturaId}/$fileName';
      final uploadOptions = imageUploadOptions(_webImage!.name);

      // 1. Upload para o Storage
      if (kIsWeb) {
        final bytes = await _webImage!.readAsBytes();
        await supabase.storage
            .from('comprovativos')
            .uploadBinary(filePath, bytes, fileOptions: uploadOptions);
      } else {
        await supabase.storage
            .from('comprovativos')
            .upload(filePath, _imageFile!, fileOptions: uploadOptions);
      }

      // 2. Chamar a RPC que criámos na base de dados
      await supabase.rpc(
        'submeter_comprovativo',
        params: {'p_fatura_id': widget.faturaId, 'p_ficheiro_url': filePath},
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Comprovativo enviado! Aguardando confirmação.'),
            backgroundColor: CoresApp.sucesso,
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
      backgroundColor: CoresApp.fundo,
      appBar: barraAzul(
        context,
        titulo: 'Enviar comprovativo',
        subtitulo: 'Fatura ${widget.numeroFatura}',
      ),
      body: FundoAzul(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            CartaoApp(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              sombra: SombrasApp.elevada,
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: CoresApp.gradienteProfundo,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: SombrasApp.botao,
                    ),
                    child: const Icon(
                      Icons.receipt_long_rounded,
                      color: Colors.white,
                      size: 25,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Fatura ${widget.numeroFatura}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Total a pagar',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${widget.valor.toStringAsFixed(2)} MZN',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: CoresApp.azulForte,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            CartaoApp(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CabecalhoSeccao(
                    titulo: 'Comprovativo de pagamento',
                    descricao:
                        'Fotografe ou escolha a imagem da transferência.',
                    icone: Icons.account_balance_wallet_outlined,
                  ),
                  const SizedBox(height: 14),
                  _seletorImagem(),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const BannerInformacao(
              mensagem:
                  'Depois do envio, o comprovativo fica em análise até o '
                  'administrador confirmar o pagamento.',
              icone: Icons.schedule_rounded,
            ),
            const SizedBox(height: 20),
            BotaoPrincipal(
              rotulo: 'Confirmar pagamento',
              icone: Icons.check_circle_outline_rounded,
              carregando: _isUploading,
              aoPremir: (_webImage == null || _isUploading)
                  ? null
                  : _enviarComprovativo,
            ),
          ],
        ),
      ),
    );
  }

  Widget _seletorImagem() {
    return GestureDetector(
      onTap: _isUploading ? null : _escolherFicheiro,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 230,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: _webImage == null
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF9FCFF), CoresApp.neblina],
                )
              : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: CoresApp.borda, width: 1.2),
        ),
        child: _webImage == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: SombrasApp.cartao,
                    ),
                    child: const Icon(
                      Icons.add_photo_alternate_outlined,
                      color: CoresApp.azul,
                      size: 26,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Selecionar comprovativo',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Toque para abrir a galeria',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  kIsWeb
                      ? Image.network(_webImage!.path, fit: BoxFit.contain)
                      : Image.file(_imageFile!, fit: BoxFit.contain),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: IconButton(
                        tooltip: 'Trocar imagem',
                        onPressed: _escolherFicheiro,
                        icon: const Icon(Icons.edit_outlined, size: 19),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
