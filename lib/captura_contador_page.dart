import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'ocr_service.dart';
import 'leitura_inicial.dart';
import 'tarifa_agua.dart';
import 'tema_app.dart';
import 'upload_utils.dart';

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
  final _leituraInicialController = TextEditingController();
  bool _isUploading = false;
  bool _isProcessingOcr = false;

  /// Tarifa da empresa e última leitura, usadas para mostrar o valor da fatura
  /// antes de confirmar (o servidor volta a calcular no registo).
  TarifaAgua _tarifa = TarifaAgua.padrao;
  double? _leituraAnterior;
  bool _aCarregarCalculo = true;

  /// Verdadeiro quando o cliente ainda não tem leituras e a leitura da fatura
  /// anterior também não foi indicada na criação da conta. Nesse caso, a
  /// primeira fatura só pode ser emitida depois de escrever esse valor.
  bool _exigeLeituraInicial = false;

  @override
  void initState() {
    super.initState();
    _carregarContextoFatura();
    _recuperarFotoPerdida();
  }

  /// Recupera uma fotografia cujo resultado se perdeu se o Android destruiu a
  /// atividade enquanto a câmara estava aberta.
  Future<void> _recuperarFotoPerdida() async {
    final foto = await recuperarFotoPerdida(_picker);
    if (foto == null || !mounted) return;
    setState(() {
      _webImage = foto;
      _imageFile = kIsWeb ? null : File(foto.path);
    });
  }

  @override
  void dispose() {
    _leituraController.dispose();
    _leituraInicialController.dispose();
    super.dispose();
  }

  Future<void> _carregarContextoFatura() async {
    final supabase = Supabase.instance.client;
    var tarifa = TarifaAgua.padrao;
    double? anterior;
    var exigeInicial = false;

    try {
      tarifa = await obterTarifaAtiva(cliente: supabase);
    } catch (_) {
      tarifa = TarifaAgua.padrao;
    }

    try {
      final cliente = await _obterClienteContexto(supabase);
      anterior = await _obterLeituraAnterior(supabase, cliente.id);
      if (anterior == null) {
        anterior = cliente.leituraInicial;
        // Sem leituras e sem leitura inicial guardada: o primeiro registo tem
        // de a indicar.
        exigeInicial = anterior == null;
      }
    } catch (_) {
      anterior = null;
    }

    if (!mounted) return;
    setState(() {
      _tarifa = tarifa;
      _leituraAnterior = anterior;
      _exigeLeituraInicial = exigeInicial;
      _aCarregarCalculo = false;
    });
  }

  /// Cliente do colaborador (quando indicado) ou da conta autenticada,
  /// incluindo a leitura da fatura anterior guardada na criação da conta.
  Future<({String? id, double? leituraInicial})> _obterClienteContexto(
    SupabaseClient supabase,
  ) async {
    dynamic linha;
    if (widget.clienteIdForcado != null) {
      linha = await supabase
          .from('clientes')
          .select('id, leitura_inicial')
          .eq('id', widget.clienteIdForcado!)
          .maybeSingle();
    } else {
      final user = supabase.auth.currentUser;
      if (user == null) return (id: null, leituraInicial: null);
      linha = await supabase
          .from('clientes')
          .select('id, leitura_inicial')
          .eq('profile_id', user.id)
          .maybeSingle();
    }
    if (linha == null) return (id: null, leituraInicial: null);
    return (
      id: linha['id']?.toString(),
      leituraInicial: _valorNumerico(linha['leitura_inicial']),
    );
  }

  double? _valorNumerico(dynamic valor) {
    if (valor is num) return valor.toDouble();
    return interpretarLeituraInicial(valor?.toString());
  }

  /// Última leitura registada do cliente (`null` quando é a primeira).
  Future<double?> _obterLeituraAnterior(
    SupabaseClient supabase,
    String? clienteId,
  ) async {
    if (clienteId == null) return null;
    final linha = await supabase
        .from('leituras')
        .select('leitura_actual')
        .eq('cliente_id', clienteId)
        .order('data_leitura', ascending: false)
        .order('id', ascending: false)
        .limit(1)
        .maybeSingle();
    if (linha == null) return null;
    return _valorNumerico(linha['leitura_actual']);
  }

  /// Leitura anterior usada no cálculo: a última leitura registada ou, na
  /// primeira fatura, o valor que o utilizador escreveu no formulário.
  double? get _leituraAnteriorEfetiva =>
      _leituraAnterior ??
      interpretarLeituraInicial(_leituraInicialController.text);

  /// Lê o número escrito no campo do contador (aceita vírgula decimal).
  double? _parseLeitura(String texto) {
    final valor = double.tryParse(texto.trim().replaceAll(',', '.'));
    if (valor == null || !valor.isFinite) return null;
    return valor;
  }

  Future<void> _tirarFoto(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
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
    if (_isProcessingOcr) return;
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
    // Deixa o indicador de progresso aparecer antes de arrancar o OCR.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;

    try {
      // O reconhecimento corre em segundo plano, mas não pode prender o ecrã
      // para sempre: se o ML Kit não responder, o utilizador volta a poder
      // escrever o número à mão.
      final valor = await extrairNumeroContador(
        _webImage!.path,
      ).timeout(const Duration(seconds: 45));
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
            backgroundColor: CoresApp.azul,
          ),
        );
      }
    } on TimeoutException {
      _mostrarErro(
        'O OCR demorou demasiado a responder. Tente novamente ou introduza '
        'o número do contador manualmente.',
      );
    } catch (e) {
      final mensagem = e.toString();
      _mostrarErro(
        'Não foi possível iniciar o OCR neste dispositivo. '
        'Pode introduzir o número do contador manualmente.'
        '${mensagem.isEmpty ? '' : '\nDetalhe: $mensagem'}',
      );
    } finally {
      if (mounted) setState(() => _isProcessingOcr = false);
    }
  }

  void _mostrarErro(String mensagem) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensagem), backgroundColor: CoresApp.perigo),
      );
    }
  }

  Future<void> _processarLeitura() async {
    if (_leituraController.text.trim().isEmpty) {
      _mostrarErro('Por favor, insira o valor do contador.');
      return;
    }

    final valorLeitura = _parseLeitura(_leituraController.text);
    if (valorLeitura == null) {
      _mostrarErro('Valor inválido. Use apenas números.');
      return;
    }

    final leituraAnterior = _leituraAnteriorEfetiva;
    final leituraInicial = interpretarLeituraInicial(
      _leituraInicialController.text,
    );

    // Primeira fatura do cliente: sem a leitura da fatura anterior o consumo
    // começaria em zero e a fatura sairia errada.
    final erroLeituraInicial = validarLeituraInicial(
      _leituraInicialController.text,
      obrigatoria: _exigeLeituraInicial,
    );
    if (erroLeituraInicial != null) {
      _mostrarErro(erroLeituraInicial);
      return;
    }

    final erroLeitura = validarLeituras(
      leituraAnterior: leituraAnterior,
      leituraAtual: valorLeitura,
    );
    if (erroLeitura != null) {
      _mostrarErro(erroLeitura);
      return;
    }

    final calculo = leituraAnterior == null
        ? null
        : calcularLeitura(
            leituraAnterior: leituraAnterior,
            leituraAtual: valorLeitura,
            tarifa: _tarifa,
          );

    setState(() => _isUploading = true);

    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;
      if (user == null) throw Exception('Utilizador não autenticado');

      final cliente = await _obterClienteContexto(supabase);
      final clienteId = cliente.id;
      if (clienteId == null) {
        throw Exception('Cliente não encontrado para esta conta.');
      }

      final fileExt = imageFileExtension(_webImage!.name);
      final fileName = '${const Uuid().v4()}.$fileExt';
      // Guarda a foto na pasta do dono da conta (seja cliente ou colaborador)
      final filePath = '${user.id}/$fileName';
      final uploadOptions = imageUploadOptions(_webImage!.name);
      final tamanhoBytes = await tamanhoImagemBytes(_webImage!);
      if (tamanhoBytes > maxOperationalImageBytes) {
        _mostrarErro('A imagem excede o limite de 50 MB.');
        return;
      }

      try {
        await validarUploadOperacional('contadores', tamanhoBytes);
        if (kIsWeb) {
          final bytes = await _webImage!.readAsBytes();
          await supabase.storage
              .from('contadores')
              .uploadBinary(filePath, bytes, fileOptions: uploadOptions);
        } else {
          await supabase.storage
              .from('contadores')
              .upload(filePath, _imageFile!, fileOptions: uploadOptions);
        }
      } catch (e) {
        _mostrarErro('Falha no envio da imagem: ${mensagemErroUpload(e)}');
        return;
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
          if (_exigeLeituraInicial && leituraInicial != null)
            'p_leitura_inicial': leituraInicial,
        },
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              calculo == null
                  ? 'Leitura registada e fatura gerada!'
                  : 'Leitura registada: ${calculo.consumoFormatado} → fatura de '
                        '${calculo.valorFaturaFormatado}.',
            ),
            backgroundColor: CoresApp.sucesso,
          ),
        );
        Navigator.pop(
          context,
          true,
        ); // Retorna true para avisar a HomePage/Colaborador para atualizar
      }
    } on PostgrestException catch (e) {
      // Mensagem da base de dados em vez do dump do PostgrestException.
      final mensagem = e.message.trim();
      if (e.code == 'PGRST202' || mensagem.contains('p_leitura_inicial')) {
        _mostrarErro(
          'A base de dados ainda não tem a migração da leitura inicial. '
          'Aplique supabase/migrations/202612121000_leitura_inicial_cliente.sql.',
        );
        return;
      }
      _mostrarErro(
        'Falha ao processar: ${mensagem.isEmpty ? e.toString() : mensagem}',
      );
    } catch (e) {
      _mostrarErro('Falha ao processar: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Widget _linhaCalculo(
    String etiqueta,
    String valor, {
    bool destaque = false,
    bool forte = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              etiqueta,
              style: TextStyle(
                fontSize: 13,
                color: forte ? CoresApp.tinta : CoresApp.tintaSuave,
                fontWeight: forte ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            valor,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: forte ? 17 : 13.5,
              fontWeight: forte
                  ? FontWeight.w800
                  : (destaque ? FontWeight.w700 : FontWeight.w600),
              color: destaque
                  ? CoresApp.aviso
                  : (forte ? CoresApp.azulForte : CoresApp.tinta),
              letterSpacing: forte ? -0.3 : 0,
            ),
          ),
        ],
      ),
    );
  }

  /// Mostra o consumo e o valor da fatura antes de confirmar a leitura.
  ///
  /// A regra é a mesma da RPC `registar_leitura_e_fatura`:
  /// `max(consumo × preço por m³, valor mínimo)`.
  Widget _buildCalculoFatura() {
    final tarifa = _tarifa;
    final leituraAnterior = _leituraAnteriorEfetiva;
    final leituraAtual = _parseLeitura(_leituraController.text);
    final calculo = leituraAtual == null || leituraAnterior == null
        ? null
        : calcularLeitura(
            leituraAnterior: leituraAnterior,
            leituraAtual: leituraAtual,
            tarifa: tarifa,
          );
    final erro = validarLeituras(
      leituraAnterior: leituraAnterior,
      leituraAtual: leituraAtual,
    );

    return CartaoApp(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CabecalhoSeccao(
            titulo: 'Cálculo da fatura',
            descricao: 'Confira os valores antes de registar.',
            icone: Icons.calculate_outlined,
          ),
          const SizedBox(height: 8),
          Text(
            '1 m³ = ${tarifa.precoFormatado} · valor mínimo '
            '${tarifa.minimoFormatado}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (!tarifa.configurada) ...[
            const SizedBox(height: 10),
            const BannerInformacao(
              mensagem:
                  'A empresa ainda não definiu a tarifa; está a ser usada a '
                  'tarifa padrão.',
              icone: Icons.info_outline_rounded,
              cor: CoresApp.aviso,
            ),
          ],
          if (_exigeLeituraInicial) ...[
            const SizedBox(height: 12),
            const BannerInformacao(
              mensagem:
                  'Primeiro registo deste cliente. Indique a leitura que '
                  'aparecia na fatura anterior; depois de guardada não pode '
                  'ser alterada.',
              icone: Icons.info_outline_rounded,
              cor: CoresApp.aviso,
            ),
            const SizedBox(height: 12),
            CampoApp(
              controlador: _leituraInicialController,
              rotulo: 'Leitura da fatura anterior (m³)',
              icone: Icons.history_rounded,
              dica: 'Ex.: 1180',
              tipoTeclado: const TextInputType.numberWithOptions(decimal: true),
              aoAlterar: (_) => setState(() {}),
              semSugestoes: true,
              validador: (value) =>
                  validarLeituraInicial(value, obrigatoria: true),
            ),
          ],
          const SizedBox(height: 12),
          if (_aCarregarCalculo)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: const LinearProgressIndicator(minHeight: 4),
            ),
          const Divider(height: 20),
          _linhaCalculo(
            'Leitura anterior',
            _aCarregarCalculo
                ? 'A carregar…'
                : leituraAnterior == null
                ? 'Não disponível'
                : formatarMetrosCubicos(leituraAnterior),
          ),
          _linhaCalculo(
            'Leitura atual',
            leituraAtual == null ? '—' : formatarMetrosCubicos(leituraAtual),
          ),
          _linhaCalculo(
            'Consumo',
            calculo == null ? '—' : calculo.consumoFormatado,
          ),
          _linhaCalculo(
            'Valor do consumo',
            calculo == null ? '—' : calculo.valorConsumoFormatado,
          ),
          if (calculo != null && calculo.minimoAplicado)
            _linhaCalculo(
              'Valor mínimo aplicado',
              calculo.valorFaturaFormatado,
              destaque: true,
            ),
          const Divider(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF7FBFF), CoresApp.neblina],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: CoresApp.neblinaForte),
            ),
            child: _linhaCalculo(
              'Valor a faturar',
              calculo == null ? '—' : calculo.valorFaturaFormatado,
              forte: true,
            ),
          ),
          if (erro != null) ...[
            const SizedBox(height: 10),
            BannerInformacao(
              mensagem: erro,
              icone: Icons.error_outline_rounded,
              cor: CoresApp.perigo,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CoresApp.fundo,
      appBar: barraAzul(
        context,
        titulo: widget.clienteIdForcado != null
            ? 'Leitura do contador'
            : 'Foto do contador',
        subtitulo: widget.clienteIdForcado != null
            ? 'Registo em nome do cliente'
            : 'Leitura mensal',
      ),
      body: FundoAzul(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            CartaoApp(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _seletorImagem(),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isUploading
                              ? null
                              : () => _tirarFoto(ImageSource.camera),
                          icon: const Icon(
                            Icons.photo_camera_outlined,
                            size: 20,
                          ),
                          label: const Text('Câmara'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _isUploading
                              ? null
                              : () => _tirarFoto(ImageSource.gallery),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 20,
                          ),
                          label: const Text('Galeria'),
                        ),
                      ),
                    ],
                  ),
                  if (_webImage != null) ...[
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: _isProcessingOcr ? null : _executarOcr,
                      icon: _isProcessingOcr
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.document_scanner_outlined,
                              size: 19,
                            ),
                      label: Text(
                        _isProcessingOcr
                            ? 'A ler o número…'
                            : 'Ler número automaticamente',
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            CartaoApp(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CabecalhoSeccao(
                    titulo: 'Leitura',
                    descricao: 'Escreva o número que aparece no contador.',
                    icone: Icons.speed_rounded,
                  ),
                  const SizedBox(height: 12),
                  CampoApp(
                    controlador: _leituraController,
                    rotulo: 'Valor lido (m³)',
                    icone: Icons.water_drop_outlined,
                    dica: 'Ex.: 1284,5',
                    tipoTeclado: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    acaoTeclado: TextInputAction.done,
                    aoAlterar: (_) => setState(() {}),
                    aoSubmeter: (_) => _processarLeitura(),
                    textoAjuda: 'Confirme ou corrija o valor lido.',
                    semSugestoes: true,
                    estiloTexto: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: CoresApp.marinho,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _buildCalculoFatura(),
            const SizedBox(height: 20),
            BotaoPrincipal(
              rotulo: 'Confirmar leitura',
              icone: Icons.check_rounded,
              carregando: _isUploading,
              aoPremir: (_webImage == null || _isUploading)
                  ? null
                  : _processarLeitura,
            ),
          ],
        ),
      ),
    );
  }

  Widget _seletorImagem() {
    return GestureDetector(
      onTap: _isUploading ? null : () => _tirarFoto(ImageSource.camera),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 250,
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
                      Icons.water_drop_outlined,
                      color: CoresApp.azul,
                      size: 26,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Fotografar o contador',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'A foto ajuda a confirmar a leitura',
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
                        tooltip: 'Trocar fotografia',
                        onPressed: _isUploading
                            ? null
                            : () => _tirarFoto(ImageSource.camera),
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
