import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'upload_utils.dart';
import 'acesso_cliente.dart';
import 'leitura_inicial.dart';
import 'tema_app.dart';

class RegistoPage extends StatefulWidget {
  const RegistoPage({super.key});

  @override
  State<RegistoPage> createState() => _RegistoPageState();
}

class _RegistoPageState extends State<RegistoPage> {
  final _formKey = GlobalKey<FormState>();
  final _nomeController = TextEditingController();
  final _telefoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _enderecoController = TextEditingController();
  final _empresaController = TextEditingController();
  final _leituraInicialController = TextEditingController();

  String _tipoConta = 'client'; // 'client' ou 'colaborador'

  /// Como o cliente vai entrar na conta: 'email' (recomendado) ou 'telefone'
  /// (exclusivo de clientes; o administrador aprova e o cliente define a
  /// password depois de aprovado).
  String _metodoLogin = 'email';

  bool get _entradaPorTelefone =>
      _tipoConta == 'client' && _metodoLogin == 'telefone';

  File? _docFile;
  XFile? _docWeb;
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = false;
  bool _submetido = false;
  String? _erroSugestoesEmpresa;

  final double _latitude = -25.9692;
  final double _longitude = 32.5732;

  @override
  void initState() {
    super.initState();
    _recuperarDocumentoPerdido();
  }

  /// Recupera o documento se o Android destruiu a atividade durante a escolha.
  Future<void> _recuperarDocumentoPerdido() async {
    final documento = await recuperarFotoPerdida(_picker);
    if (documento == null || !mounted) return;
    setState(() {
      _docWeb = documento;
      _docFile = kIsWeb ? null : File(documento.path);
    });
  }

  Future<bool> _confirmarCriacaoEmpresa() async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Empresa não encontrada'),
            content: Text(
              'Não encontrámos "${_empresaController.text.trim()}". '
              'Queres pedir a criação desta empresa? O pedido precisa de '
              'aprovação do programador e esta primeira conta será '
              'administradora da empresa.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Voltar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Pedir criação'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _escolherDocumento() async {
    final pickedFile = await _picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null && mounted) {
      setState(() {
        _docWeb = pickedFile;
        if (!kIsWeb) _docFile = File(pickedFile.path);
      });
    }
  }

  Future<void> _submeterRegisto() async {
    setState(() => _submetido = true);
    final formularioValido = _formKey.currentState?.validate() ?? false;
    if (!formularioValido || _docWeb == null) return;

    setState(() => _isLoading = true);
    try {
      final supabase = Supabase.instance.client;

      final fileExt = imageFileExtension(_docWeb!.name);
      final fileName = 'adesoes/${const Uuid().v4()}.$fileExt';
      final uploadOptions = imageUploadOptions(_docWeb!.name);

      if (kIsWeb) {
        final bytes = await _docWeb!.readAsBytes();
        await supabase.storage
            .from('documentos')
            .uploadBinary(fileName, bytes, fileOptions: uploadOptions);
      } else {
        await supabase.storage
            .from('documentos')
            .upload(fileName, _docFile!, fileOptions: uploadOptions);
      }

      final leituraInicial = _tipoConta == 'client'
          ? interpretarLeituraInicial(_leituraInicialController.text)
          : null;

      final parametros = {
        'p_nome_empresa': _empresaController.text.trim(),
        'p_nome': _nomeController.text.trim(),
        'p_email': _emailController.text.trim(),
        'p_telefone': _telefoneController.text.trim(),
        'p_endereco': _enderecoController.text.trim(),
        'p_latitude': _latitude,
        'p_longitude': _longitude,
        'p_documento_url': fileName,
        'p_tipo_conta': _tipoConta,
        'p_solicitar_empresa': false,
        // Opcional: omitido quando vazio para continuar compatível com uma
        // base de dados que ainda não tem a migração da leitura inicial.
        'p_leitura_inicial': ?leituraInicial,
      };

      var resultado = await _enviarPedidoAdesao(supabase, parametros);

      if (resultado['estado'] == 'empresa_nao_encontrada') {
        if (_entradaPorTelefone) {
          throw StateError(
            'Não encontrámos essa empresa. Para pedir a criação de uma nova '
            'empresa, escolha entrar com email.',
          );
        }
        if (!mounted || !await _confirmarCriacaoEmpresa()) return;
        resultado = await _enviarPedidoAdesao(supabase, {
          ...parametros,
          'p_solicitar_empresa': true,
        });
      }

      if (resultado['estado'] != 'aguarda_admin' &&
          resultado['estado'] != 'aguarda_programador') {
        throw StateError('A solicitação não foi registada corretamente.');
      }

      if (mounted) {
        final aguardaProgramador =
            resultado['estado'] == 'aguarda_programador';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              aguardaProgramador
                  ? 'Pedido de criação da empresa enviado para aprovação.'
                  : _entradaPorTelefone
                  ? 'Pedido enviado. Depois de aprovado, entre com o número '
                        'de telefone e será levado a definir a password.'
                  : 'Pedido enviado ao administrador da empresa.',
            ),
            backgroundColor: CoresApp.sucesso,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao enviar: $e'),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Chama a RPC do pedido de adesão com o método de entrada escolhido.
  ///
  /// Enquanto a migração de entrada por telefone não estiver aplicada, repete
  /// sem `p_metodo_login` para o registo por email continuar a funcionar.
  Future<Map<String, dynamic>> _enviarPedidoAdesao(
    SupabaseClient supabase,
    Map<String, dynamic> parametros,
  ) async {
    try {
      final resposta = await supabase.rpc(
        'submeter_solicitacao_empresa_ou_adesao',
        params: {...parametros, 'p_metodo_login': _metodoLogin},
      );
      return Map<String, dynamic>.from(resposta);
    } on PostgrestException catch (e) {
      if (!funcaoRpcEmFalta(e)) rethrow;
      if (_entradaPorTelefone) {
        throw StateError(
          'A entrada por número de telefone ainda não está ativa na base de '
          'dados. Aplique a migração 202612141000_login_telefone_cliente.sql.',
        );
      }
      final resposta = await supabase.rpc(
        'submeter_solicitacao_empresa_ou_adesao',
        params: parametros,
      );
      return Map<String, dynamic>.from(resposta);
    }
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _telefoneController.dispose();
    _emailController.dispose();
    _enderecoController.dispose();
    _empresaController.dispose();
    _leituraInicialController.dispose();
    super.dispose();
  }

  String? _validarObrigatorio(String? value, String campo) {
    return value == null || value.trim().isEmpty ? 'Preencha $campo.' : null;
  }

  String? _validarEmail(String? value) {
    final email = value?.trim() ?? '';
    if (email.isEmpty) return 'Preencha o email.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Introduza um email válido.';
    }
    return null;
  }

  Widget _empresaAutocomplete() {
    return Autocomplete<String>(
      optionsBuilder: (value) async {
        final prefixo = value.text.trim();
        if (prefixo.length < 2) return const <String>[];
        try {
          final resultado = await Supabase.instance.client.rpc(
            'sugerir_empresas_registo',
            params: {'p_prefixo': prefixo},
          );
          if (!mounted || _empresaController.text.trim() != prefixo) {
            return const <String>[];
          }
          _erroSugestoesEmpresa = null;
          return List<Map<String, dynamic>>.from(
            resultado as List,
          ).map((linha) => linha['nome'].toString());
        } catch (error) {
          if (mounted && _empresaController.text.trim() == prefixo) {
            setState(() {
              _erroSugestoesEmpresa =
                  'Não foi possível procurar empresas: $error';
            });
          }
          return const <String>[];
        }
      },
      onSelected: (empresa) {
        _empresaController.text = empresa;
        setState(() => _erroSugestoesEmpresa = null);
      },
      fieldViewBuilder:
          (
            context,
            textController,
            focusNode,
            onFieldSubmitted,
          ) => TextFormField(
            controller: textController,
            focusNode: focusNode,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onChanged: (value) {
              _empresaController.text = value;
              if (_erroSugestoesEmpresa != null) {
                setState(() => _erroSugestoesEmpresa = null);
              }
            },
            validator: (value) =>
                _validarObrigatorio(value, 'o nome da empresa'),
            decoration: InputDecoration(
              labelText: 'Nome da empresa',
              helperText:
                  _erroSugestoesEmpresa ??
                  'Escreva pelo menos duas letras para procurar uma empresa existente.',
              helperMaxLines: 2,
              helperStyle: _erroSugestoesEmpresa == null
                  ? null
                  : const TextStyle(color: CoresApp.perigo),
              prefixIcon: const Icon(Icons.business_rounded, size: 21),
              suffixIcon: const Icon(Icons.arrow_drop_down_rounded),
            ),
            onFieldSubmitted: (_) => onFieldSubmitted(),
          ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          color: CoresApp.cartao,
          elevation: 10,
          shadowColor: const Color(0x330B3055),
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240, maxWidth: 480),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: options.length,
              itemBuilder: (context, index) {
                final empresa = options.elementAt(index);
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.apartment_rounded, size: 20),
                  title: Text(empresa),
                  onTap: () => onSelected(empresa),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Opção de escolha do método de entrada (email ou telefone).
  Widget _opcaoMetodoLogin({
    required String valor,
    required String titulo,
    required String descricao,
    required IconData icone,
  }) {
    final selecionado = _metodoLogin == valor;
    return Material(
      color: selecionado ? CoresApp.neblina : Colors.white,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _metodoLogin = valor),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selecionado ? CoresApp.azul : CoresApp.borda,
              width: selecionado ? 1.6 : 1.2,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selecionado
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selecionado ? CoresApp.azul : CoresApp.tintaSuave,
                size: 22,
              ),
              const SizedBox(width: 10),
              Icon(icone, color: CoresApp.azul, size: 21),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      descricao,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _campoObrigatorio({
    required TextEditingController controller,
    required String label,
    required String nomeCampo,
    TextInputType? teclado,
    IconData? icone,
    TextInputAction acaoTeclado = TextInputAction.next,
    TextCapitalization capitalizacao = TextCapitalization.none,
    Iterable<String>? preencherAutomaticamente,
    String? textoAjuda,
  }) {
    return CampoApp(
      controlador: controller,
      rotulo: label,
      icone: icone,
      tipoTeclado: teclado,
      acaoTeclado: acaoTeclado,
      capitalizacao: capitalizacao,
      preencherAutomaticamente: preencherAutomaticamente,
      textoAjuda: textoAjuda,
      semSugestoes: nomeCampo == 'email',
      validador: nomeCampo == 'email'
          ? _validarEmail
          : (value) => _validarObrigatorio(value, nomeCampo),
    );
  }

  /// Zona de anexo do documento: grande, com contorno que fica vermelho se o
  /// utilizador tentar enviar sem anexar.
  Widget _seletorDocumento() {
    final semDocumento = _submetido && _docWeb == null;
    return GestureDetector(
      onTap: _escolherDocumento,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 172,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: _docWeb == null
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFF9FCFF), CoresApp.neblina],
                )
              : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: semDocumento ? CoresApp.perigo : CoresApp.borda,
            width: semDocumento ? 1.8 : 1.2,
          ),
        ),
        child: _docWeb == null
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: SombrasApp.cartao,
                    ),
                    child: const Icon(
                      Icons.upload_file_rounded,
                      color: CoresApp.azul,
                      size: 24,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Toque para anexar o documento',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Foto do BI ou do contrato',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  kIsWeb
                      ? Image.network(_docWeb!.path, fit: BoxFit.cover)
                      : Image.file(_docFile!, fit: BoxFit.cover),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: IconButton(
                        tooltip: 'Trocar documento',
                        onPressed: _escolherDocumento,
                        icon: const Icon(Icons.edit_outlined, size: 19),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barraAzul(
        context,
        titulo: 'Criar conta',
        subtitulo: 'Pedido de adesão a uma empresa',
      ),
      body: FundoAzul(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CartaoApp(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CabecalhoSeccao(
                        titulo: 'Empresa',
                        descricao: 'Procure a empresa a que pertence.',
                        icone: Icons.business_rounded,
                      ),
                      const SizedBox(height: 16),
                      _empresaAutocomplete(),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _tipoConta,
                        decoration: const InputDecoration(
                          labelText: 'Tipo de conta',
                          prefixIcon: Icon(Icons.badge_outlined, size: 21),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'client',
                            child: Text('Cliente (Consumidor)'),
                          ),
                          DropdownMenuItem(
                            value: 'colaborador',
                            child: Text('Colaborador (Leitor)'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() {
                            _tipoConta = val;
                            // A entrada por telefone é exclusiva de clientes.
                            if (val != 'client') _metodoLogin = 'email';
                          });
                        },
                      ),
                    ],
                  ),
                ),
                if (_tipoConta == 'client') ...[
                  const SizedBox(height: 14),
                  CartaoApp(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const CabecalhoSeccao(
                          titulo: 'Entrada na conta',
                          descricao: 'Escolha como quer iniciar sessão.',
                          icone: Icons.login_rounded,
                        ),
                        const SizedBox(height: 14),
                        _opcaoMetodoLogin(
                          valor: 'email',
                          titulo: 'Email (recomendado)',
                          descricao:
                              'Recebe o código de recuperação por email e '
                              'pode alterar a password sozinho.',
                          icone: Icons.mark_email_read_outlined,
                        ),
                        const SizedBox(height: 10),
                        _opcaoMetodoLogin(
                          valor: 'telefone',
                          titulo: 'Número de telefone',
                          descricao:
                              'O administrador aprova a conta e depois o '
                              'cliente define a password ao entrar com o '
                              'número.',
                          icone: Icons.phone_iphone_rounded,
                        ),
                        const SizedBox(height: 12),
                        BannerInformacao(
                          mensagem: _metodoLogin == 'telefone'
                              ? 'Recomendamos o email: com o número de '
                                    'telefone só o administrador pode '
                                    'autorizar a alteração da password '
                                    '(10 minutos de cada vez).'
                              : 'Recomendamos o email: permite recuperar a '
                                    'password sem depender do administrador '
                                    'da empresa.',
                          icone: Icons.info_outline,
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                CartaoApp(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CabecalhoSeccao(
                        titulo: 'Os seus dados',
                        descricao: 'Servem para criar a conta de acesso.',
                        icone: Icons.person_outline_rounded,
                      ),
                      const SizedBox(height: 16),
                      _campoObrigatorio(
                        controller: _nomeController,
                        label: 'Nome completo',
                        nomeCampo: 'o nome completo',
                        icone: Icons.person_rounded,
                        capitalizacao: TextCapitalization.words,
                        preencherAutomaticamente: const [AutofillHints.name],
                      ),
                      const SizedBox(height: 12),
                      if (_entradaPorTelefone)
                        CampoApp(
                          controlador: _emailController,
                          rotulo: 'Email de contacto (opcional)',
                          icone: Icons.alternate_email_rounded,
                          tipoTeclado: TextInputType.emailAddress,
                          semSugestoes: true,
                          preencherAutomaticamente: const [AutofillHints.email],
                          textoAjuda:
                              'Opcional. Não é usado para entrar na conta.',
                          validador: (value) {
                            final email = value?.trim() ?? '';
                            if (email.isEmpty) return null;
                            if (!RegExp(
                              r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                            ).hasMatch(email)) {
                              return 'Introduza um email válido.';
                            }
                            return null;
                          },
                        )
                      else
                        _campoObrigatorio(
                          controller: _emailController,
                          label: 'Email',
                          nomeCampo: 'email',
                          teclado: TextInputType.emailAddress,
                          icone: Icons.alternate_email_rounded,
                          preencherAutomaticamente: const [
                            AutofillHints.email,
                          ],
                        ),
                      const SizedBox(height: 12),
                      CampoApp(
                        controlador: _telefoneController,
                        rotulo: _entradaPorTelefone
                            ? 'Número de telefone (para entrar)'
                            : 'Telefone',
                        icone: Icons.phone_rounded,
                        tipoTeclado: TextInputType.phone,
                        preencherAutomaticamente: const [
                          AutofillHints.telephoneNumber,
                        ],
                        textoAjuda: _entradaPorTelefone
                            ? 'É com este número que vai entrar na conta. '
                                  'Ex.: 84 123 4567.'
                            : null,
                        validador: _entradaPorTelefone
                            ? validarTelefoneLogin
                            : (value) =>
                                  _validarObrigatorio(value, 'o telefone'),
                      ),
                      const SizedBox(height: 12),
                      _campoObrigatorio(
                        controller: _enderecoController,
                        label: 'Endereço da casa',
                        nomeCampo: 'o endereço',
                        icone: Icons.home_rounded,
                        acaoTeclado: TextInputAction.done,
                        capitalizacao: TextCapitalization.words,
                        preencherAutomaticamente: const [
                          AutofillHints.streetAddressLine1,
                        ],
                      ),
                      if (_tipoConta == 'client') ...[
                        const SizedBox(height: 12),
                        CampoApp(
                          controlador: _leituraInicialController,
                          rotulo: 'Leitura da fatura anterior (m³)',
                          icone: Icons.speed_rounded,
                          dica: 'Ex.: 1180',
                          tipoTeclado: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          semSugestoes: true,
                          textoAjuda:
                              'Opcional. Se souber, indique o número que '
                              'aparecia no contador da fatura anterior.',
                          validador: (value) => validarLeituraInicial(value),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                CartaoApp(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CabecalhoSeccao(
                        titulo: 'Documento',
                        descricao: 'BI ou contrato, para validar o pedido.',
                        icone: Icons.upload_file_rounded,
                      ),
                      const SizedBox(height: 14),
                      _seletorDocumento(),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                BotaoPrincipal(
                  rotulo: 'Enviar pedido de adesão',
                  icone: Icons.send_rounded,
                  carregando: _isLoading,
                  aoPremir: _submeterRegisto,
                ),
                if (_submetido && _docWeb == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 10, left: 4),
                    child: Text(
                      'Anexe o documento. Este campo é obrigatório.',
                      style: TextStyle(
                        color: CoresApp.perigo,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
