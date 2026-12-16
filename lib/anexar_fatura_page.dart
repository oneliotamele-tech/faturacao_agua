import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'upload_utils.dart';
import 'money_input.dart';
import 'tema_app.dart';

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
      _imagem = imagem;
      _imagemArquivo = kIsWeb ? null : File(imagem.path);
    });
  }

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
      SnackBar(content: Text(mensagem), backgroundColor: CoresApp.perigo),
    );
  }

  Future<void> _anexarFatura() async {
    final numero = _numeroController.text.trim();
    final valor = parseMznAmount(_valorController.text);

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

      final extensao = imageFileExtension(_imagem!.name);
      final caminho = '${user.id}/${const Uuid().v4()}.$extensao';
      final uploadOptions = imageUploadOptions(_imagem!.name);
      final tamanhoBytes = await tamanhoImagemBytes(_imagem!);
      if (tamanhoBytes > maxOperationalImageBytes) {
        _mostrarErro('A imagem excede o limite de 50 MB.');
        return;
      }

      try {
        await validarUploadOperacional('faturas', tamanhoBytes);
        if (kIsWeb) {
          final bytes = await _imagem!.readAsBytes();
          await supabase.storage
              .from('faturas')
              .uploadBinary(caminho, bytes, fileOptions: uploadOptions);
        } else {
          await supabase.storage
              .from('faturas')
              .upload(caminho, _imagemArquivo!, fileOptions: uploadOptions);
        }
      } catch (e) {
        _mostrarErro('Falha no envio da imagem: ${mensagemErroUpload(e)}');
        return;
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
          backgroundColor: CoresApp.sucesso,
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
      appBar: barraAzul(
        context,
        titulo: 'Anexar fatura',
        subtitulo: 'A fatura fica pendente até ser aprovada',
      ),
      body: FundoAzul(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CartaoApp(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CabecalhoSeccao(
                      titulo: 'Dados da fatura',
                      descricao:
                          'O administrador usa estes dados para validar.',
                      icone: Icons.receipt_long_rounded,
                    ),
                    const SizedBox(height: 16),
                    CampoApp(
                      controlador: _numeroController,
                      rotulo: 'Número da fatura',
                      icone: Icons.tag_rounded,
                      capitalizacao: TextCapitalization.characters,
                      semSugestoes: true,
                    ),
                    const SizedBox(height: 12),
                    CampoApp(
                      controlador: _valorController,
                      rotulo: 'Valor (MZN)',
                      icone: Icons.payments_outlined,
                      tipoTeclado: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      acaoTeclado: TextInputAction.done,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _escolherData,
                      icon: const Icon(Icons.calendar_month_rounded, size: 20),
                      label: Text(
                        _dataVencimento == null
                            ? 'Selecionar vencimento'
                            : 'Vence a '
                                  '${_dataVencimento!.day.toString().padLeft(2, '0')}/'
                                  '${_dataVencimento!.month.toString().padLeft(2, '0')}/'
                                  '${_dataVencimento!.year}',
                      ),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        alignment: Alignment.centerLeft,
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
                      titulo: 'Fotografia da fatura',
                      descricao: 'Nítida, com o número e o valor visíveis.',
                      icone: Icons.photo_camera_outlined,
                    ),
                    const SizedBox(height: 14),
                    _seletorImagem(),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              BotaoPrincipal(
                rotulo: 'Anexar fatura',
                icone: Icons.upload_rounded,
                carregando: _isUploading,
                aoPremir: _anexarFatura,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seletorImagem() {
    return GestureDetector(
      onTap: _isUploading ? null : _escolherImagem,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 240,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: _imagem == null
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF9FCFF), CoresApp.neblina],
                )
              : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: CoresApp.borda, width: 1.2),
        ),
        child: _imagem == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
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
                    'Selecionar imagem da fatura',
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
                      ? Image.network(_imagem!.path, fit: BoxFit.contain)
                      : Image.file(_imagemArquivo!, fit: BoxFit.contain),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: IconButton(
                        tooltip: 'Trocar imagem',
                        onPressed: _escolherImagem,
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
