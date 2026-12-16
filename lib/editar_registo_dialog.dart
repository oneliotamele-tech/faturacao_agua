import 'package:flutter/material.dart';
import 'leitura_inicial.dart';
import 'tema_app.dart';

/// Dados devolvidos pelo [EditarRegistoDialog].
class AlteracaoDados {
  const AlteracaoDados({
    required this.nome,
    required this.email,
    required this.telefone,
    required this.endereco,
    required this.motivo,
    this.role,
    this.leituraInicial,
  });

  final String nome;
  final String email;
  final String telefone;
  final String endereco;
  final String motivo;
  final String? role;

  /// Novo valor da leitura da fatura anterior, quando foi alterado.
  final double? leituraInicial;

  /// Mapa enviado à RPC `pedir_alteracao_registo` (só campos preenchidos).
  Map<String, dynamic> paraMapa({
    bool incluirEndereco = false,
    bool incluirPerfil = false,
    bool incluirLeituraInicial = false,
  }) {
    final dados = <String, dynamic>{};
    if (nome.trim().isNotEmpty) dados['nome'] = nome.trim();
    if (email.trim().isNotEmpty) dados['email'] = email.trim();
    if (telefone.trim().isNotEmpty) dados['telefone'] = telefone.trim();
    if (incluirEndereco && endereco.trim().isNotEmpty) {
      dados['endereco'] = endereco.trim();
    }
    if (incluirPerfil && (role ?? '').trim().isNotEmpty) {
      dados['role'] = role!.trim();
    }
    if (incluirLeituraInicial && leituraInicial != null) {
      dados['leitura_inicial'] = leituraInicial;
    }
    return dados;
  }
}

/// Formulário de edição de clientes e de contas da equipa.
///
/// Usado pelo administrador (aplicação imediata), pelo colaborador e pelo
/// cliente (o pedido fica pendente até o administrador aprovar). Quando
/// [requerAprovacao] é `true`, o diálogo avisa que nada muda até à aprovação.
class EditarRegistoDialog extends StatefulWidget {
  const EditarRegistoDialog({
    super.key,
    required this.titulo,
    this.nome = '',
    this.email = '',
    this.telefone = '',
    this.endereco = '',
    this.role,
    this.leituraInicial,
    this.mostrarEndereco = false,
    this.mostrarPerfil = false,
    this.mostrarLeituraInicial = false,
    this.requerAprovacao = false,
    this.aprovadorDescricao = 'administrador',
  });

  final String titulo;
  final String nome;
  final String email;
  final String telefone;
  final String endereco;
  final String? role;
  final double? leituraInicial;
  final bool mostrarEndereco;
  final bool mostrarPerfil;
  final bool mostrarLeituraInicial;
  final bool requerAprovacao;
  final String aprovadorDescricao;

  @override
  State<EditarRegistoDialog> createState() => _EditarRegistoDialogState();
}

class _EditarRegistoDialogState extends State<EditarRegistoDialog> {
  late final TextEditingController _nomeController;
  late final TextEditingController _emailController;
  late final TextEditingController _telefoneController;
  late final TextEditingController _enderecoController;
  late final TextEditingController _leituraInicialController;
  final _motivoController = TextEditingController();

  late String _role;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _nomeController = TextEditingController(text: widget.nome);
    _emailController = TextEditingController(text: widget.email);
    _telefoneController = TextEditingController(text: widget.telefone);
    _enderecoController = TextEditingController(text: widget.endereco);
    _leituraInicialController = TextEditingController(
      text: formatarLeituraInicial(widget.leituraInicial),
    );
    _role = (widget.role ?? 'client').trim();
    if (!const ['admin', 'colaborador', 'client'].contains(_role)) {
      _role = 'client';
    }
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _emailController.dispose();
    _telefoneController.dispose();
    _enderecoController.dispose();
    _leituraInicialController.dispose();
    _motivoController.dispose();
    super.dispose();
  }

  bool get _mudouAlgo {
    if (_nomeController.text.trim() != widget.nome.trim()) return true;
    if (_emailController.text.trim() != widget.email.trim()) return true;
    if (_telefoneController.text.trim() != widget.telefone.trim()) return true;
    if (widget.mostrarEndereco &&
        _enderecoController.text.trim() != widget.endereco.trim()) {
      return true;
    }
    if (widget.mostrarPerfil && _role != (widget.role ?? 'client')) return true;
    if (widget.mostrarLeituraInicial &&
        interpretarLeituraInicial(_leituraInicialController.text) !=
            widget.leituraInicial) {
      return true;
    }
    return false;
  }

  void _submeter() {
    final nome = _nomeController.text.trim();
    final email = _emailController.text.trim();
    final telefone = _telefoneController.text.trim();
    final endereco = _enderecoController.text.trim();

    if (nome.isEmpty || email.isEmpty) {
      setState(() => _erro = 'Preencha o nome e o email.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _erro = 'Introduza um endereço de email válido.');
      return;
    }

    double? leituraInicial;
    if (widget.mostrarLeituraInicial) {
      final texto = _leituraInicialController.text.trim();
      if (texto.isEmpty && widget.leituraInicial != null) {
        setState(
          () => _erro =
              'Indique a leitura da fatura anterior ou cancele a alteração.',
        );
        return;
      }
      final erroLeitura = validarLeituraInicial(texto);
      if (erroLeitura != null) {
        setState(() => _erro = erroLeitura);
        return;
      }
      final valor = interpretarLeituraInicial(texto);
      if (valor != widget.leituraInicial) leituraInicial = valor;
    }

    if (!_mudouAlgo) {
      setState(() => _erro = 'Não alterou nenhum dado.');
      return;
    }

    Navigator.pop(
      context,
      AlteracaoDados(
        nome: nome,
        email: email,
        telefone: telefone,
        endereco: endereco,
        motivo: _motivoController.text.trim(),
        role: _role,
        leituraInicial: leituraInicial,
      ),
    );
  }

  Widget _campo(
    TextEditingController controller,
    String etiqueta, {
    TextInputType? teclado,
    IconData icone = Icons.person_outline_rounded,
    String? ajuda,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CampoApp(
        controlador: controller,
        rotulo: etiqueta,
        icone: icone,
        tipoTeclado: teclado,
        capitalizacao: icone == Icons.person_outline_rounded
            ? TextCapitalization.words
            : TextCapitalization.none,
        semSugestoes: icone == Icons.alternate_email_rounded,
        textoAjuda: ajuda,
      ),
    );
  }

  Widget _seletorPerfil() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        initialValue: _role,
        decoration: const InputDecoration(
          labelText: 'Tipo de conta',
          prefixIcon: Icon(Icons.badge_outlined, size: 21),
        ),
        items: const [
          DropdownMenuItem(value: 'client', child: Text('Cliente')),
          DropdownMenuItem(value: 'colaborador', child: Text('Colaborador')),
          DropdownMenuItem(value: 'admin', child: Text('Administrador')),
        ],
        onChanged: (valor) => setState(() => _role = valor ?? _role),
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
                      Icons.edit_note_rounded,
                      color: Colors.white,
                      size: 24,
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
                          widget.requerAprovacao
                              ? 'As alterações só ficam visíveis depois de '
                                    'aprovadas.'
                              : 'Guardar aplica as alterações de imediato.',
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
              const SizedBox(height: 16),
              if (widget.requerAprovacao) ...[
                BannerInformacao(
                  mensagem:
                      'Esta alteração será enviada para aprovação da '
                      '${widget.aprovadorDescricao}. Os dados só mudam depois '
                      'da aprovação.',
                  icone: Icons.hourglass_top_rounded,
                  cor: CoresApp.aviso,
                ),
                const SizedBox(height: 14),
              ],
              _campo(_nomeController, 'Nome completo'),
              _campo(
                _emailController,
                'Email',
                teclado: TextInputType.emailAddress,
                icone: Icons.alternate_email_rounded,
              ),
              _campo(
                _telefoneController,
                'Telefone',
                teclado: TextInputType.phone,
                icone: Icons.phone_outlined,
              ),
              if (widget.mostrarEndereco)
                _campo(
                  _enderecoController,
                  'Endereço',
                  icone: Icons.location_on_outlined,
                ),
              if (widget.mostrarLeituraInicial)
                _campo(
                  _leituraInicialController,
                  'Leitura da fatura anterior (m³)',
                  teclado: const TextInputType.numberWithOptions(decimal: true),
                  icone: Icons.speed_rounded,
                  ajuda: widget.requerAprovacao
                      ? 'A alteração só é aplicada depois da aprovação do '
                            '${widget.aprovadorDescricao}. As faturas já '
                            'emitidas não são recalculadas.'
                      : 'A alteração é aplicada de imediato. As faturas já '
                            'emitidas não são recalculadas.',
                ),
              if (widget.mostrarPerfil) _seletorPerfil(),
              CampoApp(
                controlador: _motivoController,
                rotulo: 'Motivo (opcional)',
                icone: Icons.notes_rounded,
                maxLinhas: 3,
                acaoTeclado: TextInputAction.newline,
                textoAjuda: 'Explique a alteração para o administrador.',
              ),
              if (_erro != null) ...[
                const SizedBox(height: 10),
                BannerInformacao(
                  mensagem: _erro!,
                  icone: Icons.error_outline_rounded,
                  cor: CoresApp.perigo,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancelar'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: BotaoPrincipal(
                      rotulo: widget.requerAprovacao
                          ? 'Enviar pedido'
                          : 'Guardar',
                      icone: widget.requerAprovacao
                          ? Icons.send_rounded
                          : Icons.check_rounded,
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
    );
  }
}
