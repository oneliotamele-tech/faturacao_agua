import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'leitura_inicial.dart';
import 'tema_app.dart';
import 'upload_utils.dart';

/// Dados recolhidos pelo [NovaContaDialog].
class NovaContaDados {
  const NovaContaDados({
    required this.nome,
    required this.email,
    required this.telefone,
    required this.endereco,
    this.documento,
    this.leituraAnterior,
  });

  final String nome;
  final String email;
  final String telefone;
  final String endereco;

  /// Leitura do contador (m³) na fatura anterior. Opcional na criação da
  /// conta; passa a ser obrigatória para emitir a primeira fatura.
  final double? leituraAnterior;

  /// Documento escolhido (BI/contrato). O envio para o Storage é feito pelo
  /// ecrã que abriu o diálogo, para não deixar ficheiros órfãos se cancelar.
  final XFile? documento;
}

/// Formulário de criação de contas, partilhado pelo dashboard do administrador
/// e pelo dashboard do colaborador.
///
/// Devolve um [NovaContaDados] (via `Navigator.pop`) ou `null` se cancelado.
class NovaContaDialog extends StatefulWidget {
  const NovaContaDialog({
    super.key,
    required this.titulo,
    required this.rotuloAcao,
    this.mostrarEndereco = false,
    this.mostrarDocumento = false,
    this.mostrarLeituraInicial = false,
  });

  final String titulo;
  final String rotuloAcao;

  /// Clientes têm endereço (usado na faturação/geolocalização).
  final bool mostrarEndereco;

  /// Anexo do documento de adesão (BI ou contrato).
  final bool mostrarDocumento;

  /// Leitura do contador na fatura anterior (m³), usada como ponto de partida
  /// da primeira fatura do cliente. Opcional.
  final bool mostrarLeituraInicial;

  @override
  State<NovaContaDialog> createState() => _NovaContaDialogState();
}

class _NovaContaDialogState extends State<NovaContaDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nomeController = TextEditingController();
  final _emailController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _enderecoController = TextEditingController();
  final _leituraAnteriorController = TextEditingController();
  final _picker = ImagePicker();

  XFile? _documento;

  @override
  void initState() {
    super.initState();
    // Se o Android destruiu a atividade enquanto o utilizador escolhia o
    // documento, o resultado fica guardado pelo image_picker: recuperamo-lo em
    // vez de obrigar a escolher outra vez.
    _recuperarDocumentoPerdido();
  }

  Future<void> _recuperarDocumentoPerdido() async {
    final documento = await recuperarFotoPerdida(_picker);
    if (documento == null || !mounted) return;
    setState(() => _documento = documento);
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _emailController.dispose();
    _telefoneController.dispose();
    _enderecoController.dispose();
    _leituraAnteriorController.dispose();
    super.dispose();
  }

  Future<void> _escolherDocumento() async {
    final escolhido = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 2000,
    );
    if (escolhido == null) return;
    setState(() {
      _documento = escolhido;
    });
  }

  void _submeter() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final nome = _nomeController.text.trim();
    final email = _emailController.text.trim();
    final telefone = _telefoneController.text.trim();
    final endereco = _enderecoController.text.trim();

    Navigator.pop(
      context,
      NovaContaDados(
        nome: nome,
        email: email,
        telefone: telefone,
        endereco: endereco,
        documento: _documento,
        leituraAnterior: interpretarLeituraInicial(
          _leituraAnteriorController.text,
        ),
      ),
    );
  }

  Widget _campo(
    TextEditingController controller,
    String etiqueta, {
    TextInputType? teclado,
    required String campo,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CampoApp(
        controlador: controller,
        rotulo: etiqueta,
        icone: switch (campo) {
          'o nome' => Icons.person_outline_rounded,
          'o email' => Icons.alternate_email_rounded,
          'o telefone' => Icons.phone_outlined,
          _ => Icons.location_on_outlined,
        },
        tipoTeclado: teclado,
        capitalizacao: campo == 'o nome'
            ? TextCapitalization.words
            : TextCapitalization.none,
        semSugestoes: campo == 'o email',
        validador: (value) {
          final texto = value?.trim() ?? '';
          if (texto.isEmpty) return 'Preencha $campo.';
          if (campo == 'o email' &&
              !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(texto)) {
            return 'Introduza um email válido.';
          }
          return null;
        },
      ),
    );
  }

  Widget _seletorDocumento() {
    final nome = _documento?.name;
    return FormField<XFile>(
      validator: (value) =>
          value == null ? 'Anexe o documento de identificação.' : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              await _escolherDocumento();
              field.didChange(_documento);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
              decoration: BoxDecoration(
                gradient: nome == null
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFF9FCFF), CoresApp.neblina],
                      )
                    : null,
                color: nome == null ? null : CoresApp.neblina,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: field.hasError ? CoresApp.perigo : CoresApp.borda,
                  width: field.hasError ? 1.6 : 1.2,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: SombrasApp.cartao,
                    ),
                    child: Icon(
                      nome == null
                          ? Icons.upload_file_rounded
                          : Icons.verified_outlined,
                      color: nome == null ? CoresApp.azul : CoresApp.sucesso,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          nome ?? 'Anexar documento',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: nome == null
                                ? CoresApp.tinta
                                : CoresApp.marinho,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          nome == null
                              ? 'BI ou contrato · imagem'
                              : 'Documento pronto a enviar',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (nome != null)
                    IconButton(
                      tooltip: 'Remover documento',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() => _documento = null);
                        field.didChange(null);
                      },
                      icon: const Icon(Icons.close_rounded, size: 19),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.add_rounded,
                        color: CoresApp.azul,
                        size: 20,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              field.hasError
                  ? field.errorText!
                  : 'Este documento é obrigatório para validar o pedido.',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.3,
                fontWeight: field.hasError ? FontWeight.w600 : FontWeight.w400,
                color: field.hasError ? CoresApp.perigo : CoresApp.tintaSuave,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 470),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        gradient: CoresApp.gradienteProfundo,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: SombrasApp.cartao,
                      ),
                      child: const Icon(
                        Icons.person_add_alt_1_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.titulo,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Os dados ficam pendentes até à aprovação do '
                            'administrador.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _campo(_nomeController, 'Nome completo', campo: 'o nome'),
                _campo(
                  _emailController,
                  'Email',
                  campo: 'o email',
                  teclado: TextInputType.emailAddress,
                ),
                _campo(
                  _telefoneController,
                  'Telefone',
                  campo: 'o telefone',
                  teclado: TextInputType.phone,
                ),
                if (widget.mostrarEndereco)
                  _campo(_enderecoController, 'Endereço', campo: 'o endereço'),
                if (widget.mostrarLeituraInicial)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: CampoApp(
                      controlador: _leituraAnteriorController,
                      rotulo: 'Leitura da fatura anterior (m³)',
                      icone: Icons.speed_rounded,
                      tipoTeclado: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textoAjuda:
                          'Opcional agora, mas obrigatória para emitir a '
                          'primeira fatura. Depois de registada não pode ser '
                          'alterada.',
                      validador: (value) => validarLeituraInicial(value),
                    ),
                  ),
                if (widget.mostrarDocumento)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _seletorDocumento(),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: BotaoPrincipal(
                        rotulo: widget.rotuloAcao,
                        icone: Icons.check_rounded,
                        altura: 48,
                        aoPremir: _submeter,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
