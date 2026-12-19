import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:async';
import 'home_page.dart';
import 'registo_page.dart';
import 'acesso_cliente.dart';
import 'alterar_password_cliente_page.dart';
import 'auth_recovery.dart';
import 'auth_recuperacao_pendente.dart';
import 'auth_dois_passos.dart';
import 'emails_login_guardados.dart';
import 'password_policy.dart';
import 'tema_app.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _isLoading = false;
  bool _obscurePassword = true;
  StreamSubscription<AuthState>? _authSubscription;
  bool _navegouParaPainel = false;

  /// Emails usados anteriormente neste dispositivo (do mais recente para o
  /// mais antigo), usados para completar o campo de email enquanto se escreve.
  List<String> _emailsGuardados = const [];

  /// Último texto observado no campo de email. Serve para distinguir o que o
  /// utilizador acrescenta (dá direito a sugestão) do que apaga (não volta a
  /// ser preenchido).
  String _ultimoEmailTexto = '';

  /// Verdadeiro enquanto decorre a recuperação da password. Nesse estado não
  /// navegamos para o painel: a sessão criada pelo código/link só serve para
  /// definir a nova password.
  bool _emRecuperacao = false;
  bool _aValidarCodigoRecuperacao = false;
  bool _dialogoNovaPasswordAberto = false;

  /// Verdadeiro enquanto a sessão obtida (por exemplo no login Google) espera
  /// o código de confirmação enviado por email. Enquanto estiver activo a app
  /// não navega para o painel, mesmo que exista sessão.
  bool _aConfirmarAcesso = false;

  /// Indica que o diálogo do código de confirmação está aberto (para o fechar
  /// caso a sessão apareça por outra via, como o link do email).
  bool _dialogoAcessoAberto = false;

  /// Indica que o diálogo do código de recuperação está aberto, para não o
  /// abrir duas vezes quando a app volta do email.
  bool _dialogoRecuperacaoAberto = false;

  /// Evita pedir o pedido de recuperação guardado mais do que uma vez em
  /// simultâneo (arranque + regresso do email).
  bool _aRetomarRecuperacao = false;

  /// Evita avaliar a sessão inicial mais do que uma vez em simultâneo.
  bool _aAvaliarSessao = false;

  /// Navega para o painel apenas uma vez, independentemente de quantos
  /// gatilhos (listener de auth, post-frame ou login manual) disparem.
  Future<void> _irParaPainel() async {
    if (_navegouParaPainel || _emRecuperacao || _aConfirmarAcesso || !mounted) {
      return;
    }
    _navegouParaPainel = true;
    String? auditError;
    try {
      await Supabase.instance.client.rpc(
        'registar_evento_sessao',
        params: {'p_acao': 'login'},
      );
    } catch (error) {
      auditError = error.toString();
    }
    // Guarda o email que acabou de autenticar com sucesso (password ou Google)
    // para o próximo arranque do ecrã de login o poder preencher.
    final emailAutenticado = Supabase.instance.client.auth.currentUser?.email;
    if (emailAutenticado != null) {
      try {
        await guardarEmailLogin(emailAutenticado);
      } catch (_) {
        // O histórico local é uma conveniência; não impede o login.
      }
    }
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const HomePage()));
    if (auditError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sessão iniciada, mas o login não foi guardado no histórico. '
            'Aplique a migração 202612061300_settings_approvals_audit.sql. '
            'Detalhe: $auditError',
          ),
          backgroundColor: CoresApp.aviso,
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _carregarEmailsGuardados();
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      data,
    ) {
      if (!mounted) return;
      // O link do email de recuperação abre a app através do deep link e o
      // supabase_flutter emite este evento: pedimos logo a nova password.
      if (data.event == AuthChangeEvent.passwordRecovery) {
        _emRecuperacao = true;
        // O código digitado no diálogo deixou de ser necessário: o link já
        // provou a posse da caixa de correio.
        unawaited(limparRecuperacaoPendente());
        // Um código que está a ser validado no diálogo continua o seu fluxo e
        // abre a nova password no fim.
        if (_aValidarCodigoRecuperacao) return;
        if (_dialogoRecuperacaoAberto) {
          Navigator.of(context, rootNavigator: true).maybePop();
        }
        _mostrarDialogoNovaPassword();
        return;
      }
      if (data.session == null) return;
      if (data.event != AuthChangeEvent.signedIn) return;

      if (_aConfirmarAcesso) {
        // Durante a confirmação por código a sessão pode aparecer por outra
        // via (link do email aberto no telemóvel): fechamos o diálogo e a
        // verificação é concluída pelo próprio fluxo que o abriu.
        if (_dialogoAcessoAberto) {
          Navigator.of(context, rootNavigator: true).maybePop();
        }
        return;
      }

      // A sessão criada pelo código de recuperação só serve para definir a
      // nova password: não pode abrir o painel.
      if (_emRecuperacao || _aValidarCodigoRecuperacao) return;

      _avaliarSessao();
    });

    // Arrancar no ecrã de entrada é obrigatório. Se a app foi reconstruída
    // quando o utilizador foi buscar o código ao email, reabrimos o diálogo
    // no ponto onde ficou em vez de pedir tudo outra vez.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _retomarRecuperacao();
    });
  }

  Future<void> _carregarEmailsGuardados() async {
    try {
      final emails = await emailsLoginGuardados();
      if (!mounted) return;
      setState(() => _emailsGuardados = emails);
    } catch (_) {
      // Sem histórico local o login funciona normalmente.
    }
  }

  /// Completa o email enquanto o utilizador escreve.
  ///
  /// Ao escrever as primeiras letras de um email já usado neste dispositivo, o
  /// resto do endereço é preenchido e fica selecionado: continuar a escrever
  /// substitui a sugestão e apagar (backspace) remove-a sem a voltar a impor.
  void _aoAlterarEmail(String texto) {
    final anterior = _ultimoEmailTexto;
    _ultimoEmailTexto = texto;

    final apagou = texto.length < anterior.length && anterior.startsWith(texto);
    final completo = apagou
        ? null
        : emailAutocompletado(texto, _emailsGuardados);
    if (completo == null || completo == texto) return;

    _ultimoEmailTexto = completo;
    _emailController.value = TextEditingValue(
      text: completo,
      selection: TextSelection(
        baseOffset: texto.length,
        extentOffset: completo.length,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ao voltar da caixa de correio, garante que o diálogo do código continua
    // visível mesmo que o sistema tenha reconstruído a página.
    if (state == AppLifecycleState.resumed) _retomarRecuperacao();
  }

  /// Reabre o diálogo do código de recuperação guardado no dispositivo.
  ///
  /// Só age quando não há outro diálogo de autenticação em curso, para não
  /// sobrepor janelas.
  Future<void> _retomarRecuperacao() async {
    if (!mounted || _aRetomarRecuperacao) return;
    if (_dialogoRecuperacaoAberto ||
        _dialogoNovaPasswordAberto ||
        _aValidarCodigoRecuperacao ||
        _aConfirmarAcesso ||
        _emRecuperacao) {
      return;
    }

    _aRetomarRecuperacao = true;
    try {
      final email = await emailRecuperacaoPendente();
      if (email == null || !mounted || _dialogoRecuperacaoAberto) return;
      _emailController.text = email;
      _ultimoEmailTexto = email;
      await _mostrarDialogoCodigo(email);
    } finally {
      _aRetomarRecuperacao = false;
    }
  }

  /// Decide entre entrar no painel ou exigir primeiro o código de confirmação.
  ///
  /// O login Google (e qualquer sessão criada com verificação pendente) deixa
  /// um registo no dispositivo: só depois de confirmar o código é que o painel
  /// é aberto.
  Future<void> _avaliarSessao() async {
    if (!mounted || _aAvaliarSessao || _emRecuperacao || _aConfirmarAcesso) {
      return;
    }
    _aAvaliarSessao = true;
    try {
      final pendente = await existeVerificacaoPendente();
      if (!mounted) return;
      if (pendente) {
        await _exigirCodigoDeAcesso();
      } else {
        await _irParaPainel();
      }
    } finally {
      _aAvaliarSessao = false;
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() => _isLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final auth = Supabase.instance.client.auth;
      // Limpa qualquer sessão anterior: sem isto, o Supabase devolve o
      // utilizador que já estava autenticado (por exemplo o administrador) e a
      // app entrava directo no painel sem pedir credenciais.
      await auth.signOut(scope: SignOutScope.local);
      _navegouParaPainel = false;
      // Regista que a próxima sessão (a que o Google vai criar) tem de ser
      // confirmada com um código: se o navegador recarregar a app, o registo
      // sobrevive e o acesso continua bloqueado até à confirmação.
      await marcarVerificacaoPendente();
      await auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: urlRedirecionamentoAuth(),
        // Obriga o Google a mostrar o seletor de contas: sem este parâmetro o
        // navegador reutiliza a conta Google já autenticada (a do
        // administrador no mesmo dispositivo) e não pergunta nada.
        queryParams: const {'prompt': 'select_account'},
        authScreenLaunchMode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
      );
    } on AuthException catch (error) {
      await limparVerificacaoPendente();
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(mensagemErroRecuperacao(error)),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } catch (_) {
      await limparVerificacaoPendente();
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Não foi possível iniciar sessão com Google.'),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// No browser, o campo pode continuar marcado como focado no Flutter mesmo
  /// depois de o input nativo perder a ligação (por exemplo após autofill).
  /// Um novo pedido de foco recupera a escrita sem obrigar a recarregar.
  void _reforcarFocoPasswordNoWeb() {
    if (!kIsWeb || !_passwordFocus.hasFocus) return;
    _passwordFocus.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  /// Abre o ecrã de definição de nova password autorizado pelo administrador.
  ///
  /// Quando o cliente termina, o ecrã devolve o identificador usado: o campo
  /// de entrada fica preenchido para ele iniciar sessão com a nova password.
  Future<void> _abrirAlteracaoPasswordCliente({
    required String identificador,
    DateTime? expiraEm,
  }) async {
    final devolvido = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => AlterarPasswordClientePage(
          identificador: identificador,
          expiraEm: expiraEm,
        ),
      ),
    );
    if (!mounted || devolvido == null) return;
    _emailController.text = devolvido;
    _ultimoEmailTexto = devolvido;
    _passwordController.clear();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSubscription?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final identificador = _emailController.text.trim();
    final password = _passwordController.text.trim();
    if (identificador.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Por favor, preencha o email ou número de telefone e a password.',
          ),
          backgroundColor: CoresApp.aviso,
        ),
      );
      return;
    }

    // Sem "@" é um número de telefone: só existe para clientes e a conta usa
    // um email interno (nunca mostrado ao cliente).
    final porTelefone = !pareceEmail(identificador);
    setState(() => _isLoading = true);
    try {
      // Um login com password não depende do código de confirmação do Google:
      // limpamos qualquer pedido pendente antes de autenticar.
      await limparVerificacaoPendente();
      await limparRecuperacaoPendente();

      if (porTelefone) {
        final EstadoEntradaCliente estado;
        try {
          estado = await consultarEstadoEntradaCliente(identificador);
        } catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  funcaoRpcEmFalta(error)
                      ? 'A entrada por número de telefone ainda não está '
                            'ativa na base de dados. Aplique a migração '
                            '202612141000_login_telefone_cliente.sql.'
                      : 'Não foi possível verificar o número: '
                            '${mensagemErroAcessoCliente(error)}',
                ),
                backgroundColor: CoresApp.perigo,
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        if (!estado.existe) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Não existe nenhuma conta de cliente com este número de '
                'telefone.',
              ),
              backgroundColor: CoresApp.aviso,
            ),
          );
        } else if (estado.pausado) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'A sua conta está pausada. Contacte o administrador da '
                'empresa.',
              ),
              backgroundColor: CoresApp.aviso,
            ),
          );
        } else if (estado.alterarPassword) {
          // O administrador autorizou a alteração: a password digitada não é
          // usada — o cliente é levado diretamente a definir a nova.
          await _abrirAlteracaoPasswordCliente(
            identificador: normalizarTelefoneLogin(identificador),
            expiraEm: estado.expiraEm,
          );
        } else {
          await Supabase.instance.client.auth.signInWithPassword(
            email: emailInternoTelefone(identificador),
            password: password,
          );
          await _irParaPainel();
        }
        return;
      }

      await Supabase.instance.client.auth.signInWithPassword(
        email: identificador,
        password: password,
      );
      await _irParaPainel();
    } on AuthException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              porTelefone
                  ? 'Número de telefone ou password inválidos. Se ainda não '
                        'definiu a password, peça ao administrador da empresa '
                        'para autorizar a alteração.'
                  : mensagemErroRecuperacao(error),
            ),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ocorreu um erro inesperado.'),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // 1. Escolhe entre usar o código que já recebeu (email de criação da conta)
  //    ou pedir um novo email (o que invalida o código anterior).
  Future<void> _pedirCodigo() async {
    final identificador = _emailController.text.trim();
    if (identificador.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Insira o seu email ou número de telefone primeiro.'),
          backgroundColor: CoresApp.aviso,
        ),
      );
      return;
    }

    final porTelefone = !pareceEmail(identificador);

    // O administrador pode ter autorizado a alteração da password: nesse caso
    // o cliente vai diretamente definir a nova password (sem código nem email).
    EstadoEntradaCliente? estado;
    var funcaoEmFalta = false;
    try {
      estado = await consultarEstadoEntradaCliente(identificador);
    } catch (error) {
      if (!funcaoRpcEmFalta(error)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Não foi possível verificar a conta: '
                '${mensagemErroAcessoCliente(error)}',
              ),
              backgroundColor: CoresApp.perigo,
            ),
          );
        }
        return;
      }
      funcaoEmFalta = true;
    }
    if (!mounted) return;

    if (estado != null && estado.existe && estado.alterarPassword) {
      await limparVerificacaoPendente();
      if (!mounted) return;
      await _abrirAlteracaoPasswordCliente(
        identificador: porTelefone
            ? normalizarTelefoneLogin(identificador)
            : identificador.toLowerCase(),
        expiraEm: estado.expiraEm,
      );
      return;
    }

    if (porTelefone) {
      final mensagem = estado == null || !estado.existe
          ? 'Não existe nenhuma conta de cliente com este número de telefone.'
          : estado.pausado
          ? 'A sua conta está pausada. Contacte o administrador da empresa.'
          : funcaoEmFalta
          ? 'A entrada por número de telefone ainda não está ativa na base de '
                'dados. Aplique a migração '
                '202612141000_login_telefone_cliente.sql.'
          : 'A alteração da password por telefone é autorizada pelo '
                'administrador da empresa. Peça-lhe que clique em "Permitir '
                'alterar password" no seu registo — a autorização vale 10 '
                'minutos.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensagem), backgroundColor: CoresApp.aviso),
      );
      return;
    }

    final email = identificador;
    final opcao = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Recuperar Password'),
        content: Text(
          'Se a sua conta foi criada por um administrador, já recebeu um email '
          'com um código de 6 dígitos: pode introduzi-lo agora.\n\n'
          'Se pedir um novo email, o código anterior deixa de ser válido.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'usar'),
            child: const Text('Já tenho o código'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'enviar'),
            child: const Text('Enviar novo email'),
          ),
        ],
      ),
    );

    if (!mounted || opcao == null) return;

    // A recuperação de password não deve ficar presa ao código de confirmação
    // de um login Google anterior.
    await limparVerificacaoPendente();
    if (!mounted) return;

    if (opcao == 'usar') {
      await guardarRecuperacaoPendente(email);
      if (!mounted) return;
      _mostrarDialogoCodigo(email);
      return;
    }

    setState(() => _isLoading = true);
    try {
      await enviarEmailDefinicaoSenha(email);
      await guardarRecuperacaoPendente(email);
      if (mounted) {
        _mostrarDialogoCodigo(email);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Erro ao enviar email: ${mensagemErroRecuperacao(e)}',
            ),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // 2. Janela para inserir o código de 6 dígitos (ou o link do email)
  Future<void> _mostrarDialogoCodigo(String email) async {
    if (!mounted || _dialogoRecuperacaoAberto) return;
    _dialogoRecuperacaoAberto = true;
    final codigoController = TextEditingController();

    DadosRecuperacao? dados;
    try {
      dados = await showDialog<DadosRecuperacao>(
        context: context,
        builder: (dialogContext) {
          String? erro;
          bool aVerificar = false;

          return StatefulBuilder(
            builder: (dialogContext, setDialogState) {
              return AlertDialog(
                title: const Text('Recuperar Password'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enviámos um email para $email. Introduza o código de 6 '
                        'dígitos do email mais recente ou cole aqui o link '
                        'completo que recebeu.',
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: codigoController,
                        keyboardType: TextInputType.text,
                        autofocus: true,
                        maxLines: 2,
                        minLines: 1,
                        decoration: const InputDecoration(
                          labelText: 'Código ou link do email',
                        ),
                      ),
                      if (erro != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          erro!,
                          style: const TextStyle(
                            color: CoresApp.perigo,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: aVerificar
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('Cancelar'),
                  ),
                  TextButton(
                    onPressed: aVerificar
                        ? null
                        : () async {
                            final lidos = lerDadosRecuperacao(
                              codigoController.text,
                            );
                            if (lidos == null || !lidos.temDados) {
                              setDialogState(
                                () => erro =
                                    'Introduza o código de 6 dígitos ou o link '
                                    'do email.',
                              );
                              return;
                            }

                            setDialogState(() {
                              aVerificar = true;
                              erro = null;
                            });

                            // Bloqueia a navegação automática para o painel
                            // enquanto decorre a definição da nova password.
                            _emRecuperacao = true;
                            _aValidarCodigoRecuperacao = true;
                            try {
                              final resposta = await verificarDadosRecuperacao(
                                email: email,
                                dados: lidos,
                              );
                              if (resposta.session == null) {
                                throw const FormatException(
                                  'O código foi aceite mas não devolveu uma '
                                  'sessão válida. Peça um novo email.',
                                );
                              }
                              if (!dialogContext.mounted) return;
                              Navigator.pop(dialogContext, lidos);
                            } catch (e) {
                              _emRecuperacao = false;
                              if (!dialogContext.mounted) return;
                              setDialogState(() {
                                aVerificar = false;
                                erro = mensagemErroRecuperacao(e);
                              });
                              _aValidarCodigoRecuperacao = false;
                            }
                          },
                    child: aVerificar
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Verificar Código'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      _dialogoRecuperacaoAberto = false;
      _aValidarCodigoRecuperacao = false;
      codigoController.dispose();
    }

    if (dados == null) {
      // Se o link do email fechou este diálogo, o listener já abriu a janela da
      // nova password e a recuperação continua.
      if (_dialogoNovaPasswordAberto) return;
      // Diálogo cancelado: retomamos o comportamento normal do ecrã de login.
      await limparRecuperacaoPendente();
      _emRecuperacao = false;
      return;
    }

    // O código já foi usado: se a app for reconstruída agora, o código antigo
    // não serve, por isso não há nada para retomar.
    await limparRecuperacaoPendente();
    if (!mounted) return;

    _emRecuperacao = true;
    _mostrarDialogoNovaPassword();
  }

  // 3. Confirmação de acesso: mesmo depois de escolher a conta Google é
  //    obrigatório introduzir um código enviado por email.
  Future<void> _exigirCodigoDeAcesso() async {
    if (_aConfirmarAcesso || !mounted) return;

    final auth = Supabase.instance.client.auth;
    final messenger = ScaffoldMessenger.of(context);
    final email = auth.currentUser?.email?.trim();

    if (email == null || email.isEmpty) {
      // Sem email não há como enviar o código: devolvemos ao ecrã de entrada.
      await limparVerificacaoPendente();
      try {
        await auth.signOut(scope: SignOutScope.local);
      } catch (_) {
        // Nada a fazer: não existe sessão utilizável.
      }
      return;
    }

    setState(() => _aConfirmarAcesso = true);

    // A sessão criada pelo Google só serve para identificar a conta: é
    // terminada já, para que nenhum painel fique acessível sem o código.
    try {
      await auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Sem problema: continuamos para o envio do código.
    }

    try {
      await enviarCodigoDeAcesso(email);
    } catch (e) {
      await limparVerificacaoPendente();
      if (!mounted) return;
      setState(() => _aConfirmarAcesso = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível enviar o código: ${mensagemErroRecuperacao(e)}',
          ),
          backgroundColor: CoresApp.perigo,
        ),
      );
      return;
    }

    if (mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Enviámos um código de 6 dígitos para $email.'),
          backgroundColor: CoresApp.azul,
        ),
      );
    }

    var confirmado = await _mostrarDialogoCodigoAcesso(email);

    if (!confirmado) {
      // O utilizador pode ter aberto o link do email: se já existe sessão com
      // o mesmo email, a posse da caixa de correio ficou provada.
      final sessao = auth.currentSession;
      final emailSessao = sessao?.user.email?.trim().toLowerCase();
      if (sessao != null && emailSessao == email.toLowerCase()) {
        confirmado = true;
      }
    }

    await limparVerificacaoPendente();
    if (!mounted) return;

    setState(() => _aConfirmarAcesso = false);

    if (confirmado) {
      _navegouParaPainel = false;
      await _irParaPainel();
      return;
    }

    try {
      await auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Nada a fazer: o ecrã de entrada continua disponível.
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Acesso não confirmado. Entre novamente.'),
        backgroundColor: CoresApp.aviso,
      ),
    );
  }

  /// Diálogo do código de confirmação. Devolve `true` quando a sessão foi
  /// validada com sucesso.
  Future<bool> _mostrarDialogoCodigoAcesso(String email) async {
    final controller = TextEditingController();
    _dialogoAcessoAberto = true;

    final resultado = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        String? erro;
        bool aVerificar = false;
        bool aReenviar = false;

        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Confirmar acesso'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Entrou com a conta Google $email.\n\n'
                      'Por segurança, confirme o acesso com o código de 6 '
                      'dígitos que enviámos para esse email. Também pode colar '
                      'o link recebido.',
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: controller,
                      autofocus: true,
                      enabled: !aVerificar,
                      maxLines: 2,
                      minLines: 1,
                      decoration: const InputDecoration(
                        labelText: 'Código de 6 dígitos',
                      ),
                    ),
                    if (erro != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        erro!,
                        style: const TextStyle(
                          color: CoresApp.perigo,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: aVerificar || aReenviar
                      ? null
                      : () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancelar'),
                ),
                TextButton(
                  onPressed: aVerificar || aReenviar
                      ? null
                      : () async {
                          setDialogState(() {
                            aReenviar = true;
                            erro = null;
                          });
                          try {
                            await enviarCodigoDeAcesso(email);
                            if (!dialogContext.mounted) return;
                            setDialogState(() => aReenviar = false);
                          } catch (e) {
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              aReenviar = false;
                              erro = mensagemErroRecuperacao(e);
                            });
                          }
                        },
                  child: aReenviar
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Reenviar código'),
                ),
                TextButton(
                  onPressed: aVerificar || aReenviar
                      ? null
                      : () async {
                          final lidos = lerDadosRecuperacao(controller.text);
                          if (lidos == null || !lidos.temDados) {
                            setDialogState(
                              () => erro =
                                  'Introduza o código de 6 dígitos que '
                                  'recebeu por email.',
                            );
                            return;
                          }

                          setDialogState(() {
                            aVerificar = true;
                            erro = null;
                          });

                          try {
                            final resposta = await verificarCodigoDeAcesso(
                              email: email,
                              texto: controller.text,
                            );
                            if (resposta.session == null) {
                              throw const FormatException(
                                'O código foi aceite mas não devolveu uma '
                                'sessão válida. Peça um novo código.',
                              );
                            }
                            if (!dialogContext.mounted) return;
                            Navigator.pop(dialogContext, true);
                          } catch (e) {
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              aVerificar = false;
                              erro = mensagemErroRecuperacao(e);
                            });
                          }
                        },
                  child: aVerificar
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Confirmar'),
                ),
              ],
            );
          },
        );
      },
    );

    _dialogoAcessoAberto = false;
    controller.dispose();
    return resultado ?? false;
  }

  // 4. Janela para definir a nova password
  Future<void> _mostrarDialogoNovaPassword() async {
    if (!mounted || _dialogoNovaPasswordAberto) return;
    _dialogoNovaPasswordAberto = true;
    final novaPassController = TextEditingController();
    final confirmarPassController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final messenger = ScaffoldMessenger.of(context);

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          bool obscure = true;
          bool obscureConfirmation = true;
          bool aGuardar = false;

          return StatefulBuilder(
            builder: (dialogContext, setStateDialog) => AlertDialog(
              title: const Text('Definir nova password'),
              content: Form(
                key: formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: novaPassController,
                        obscureText: obscure,
                        enabled: !aGuardar,
                        validator: (value) => validarNovaPassword(value ?? ''),
                        decoration: InputDecoration(
                          labelText: 'Nova password',
                          helperText:
                              'Mín. 6 caracteres, maiúsculas, minúsculas, número e símbolo.',
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure ? Icons.visibility : Icons.visibility_off,
                            ),
                            onPressed: () =>
                                setStateDialog(() => obscure = !obscure),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: confirmarPassController,
                        obscureText: obscureConfirmation,
                        enabled: !aGuardar,
                        validator: (value) => validarConfirmacaoNovaPassword(
                          novaPassController.text,
                          value ?? '',
                        ),
                        decoration: InputDecoration(
                          labelText: 'Confirmar nova password',
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureConfirmation
                                  ? Icons.visibility
                                  : Icons.visibility_off,
                            ),
                            onPressed: () => setStateDialog(
                              () => obscureConfirmation = !obscureConfirmation,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: aGuardar
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: aGuardar
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false)) {
                            return;
                          }
                          final novaPassword = novaPassController.text;
                          setStateDialog(() => aGuardar = true);
                          try {
                            await Supabase.instance.client.auth.updateUser(
                              UserAttributes(password: novaPassword),
                            );
                            String? auditError;
                            try {
                              await Supabase.instance.client.rpc(
                                'registar_evento_sessao',
                                params: {'p_acao': 'password_change'},
                              );
                            } catch (error) {
                              auditError = error.toString();
                            }
                            if (!dialogContext.mounted) return;
                            Navigator.pop(dialogContext);
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  auditError == null
                                      ? 'Password definida com sucesso! '
                                            'Entre agora com a nova password.'
                                      : 'Password definida, mas não foi possível '
                                            'registar a ação: $auditError',
                                ),
                                backgroundColor: auditError == null
                                    ? CoresApp.sucesso
                                    : CoresApp.aviso,
                              ),
                            );
                          } catch (e) {
                            if (!dialogContext.mounted) return;
                            setStateDialog(() => aGuardar = false);
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Não foi possível guardar: '
                                  '${mensagemErroRecuperacao(e)}',
                                ),
                                backgroundColor: CoresApp.perigo,
                              ),
                            );
                          }
                        },
                  child: aGuardar
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Guardar password'),
                ),
              ],
            ),
          );
        },
      );
    } finally {
      _dialogoNovaPasswordAberto = false;
      await limparRecuperacaoPendente();
      novaPassController.dispose();
      confirmarPassController.dispose();
    }

    // A sessão de recuperação só servia para definir a password: terminamos
    // para o utilizador entrar normalmente com a password nova.
    final auth = Supabase.instance.client.auth;
    if (auth.currentSession != null) {
      try {
        await auth.signOut();
      } catch (_) {
        // Sem problema: o ecrã de login continua disponível.
      }
    }
    _emRecuperacao = false;
    _navegouParaPainel = false;
    if (mounted) {
      _emailController.text = _emailController.text.trim();
      _ultimoEmailTexto = _emailController.text;
      _passwordController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: FundoAzul(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _MarcaLogin(),
                    const SizedBox(height: 26),
                    CartaoApp(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                      sombra: SombrasApp.elevada,
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Bem-vindo de volta',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Entre com a conta da sua empresa para '
                              'consultar faturas e leituras.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 20),
                            CampoApp(
                              controlador: _emailController,
                              foco: _emailFocus,
                              rotulo: 'Email ou número de telefone',
                              icone: Icons.alternate_email_rounded,
                              tipoTeclado: TextInputType.emailAddress,
                              preencherAutomaticamente: kIsWeb
                                  ? null
                                  : const [
                                      AutofillHints.username,
                                      AutofillHints.email,
                                    ],
                              aoAlterar: _aoAlterarEmail,
                              aoSubmeter: (_) {
                                if (!_isLoading) {
                                  _passwordFocus.requestFocus();
                                }
                              },
                            ),
                            const SizedBox(height: 14),
                            CampoApp(
                              controlador: _passwordController,
                              foco: _passwordFocus,
                              rotulo: 'Password',
                              icone: Icons.lock_outline_rounded,
                              obscuro: _obscurePassword,
                              preencherAutomaticamente: kIsWeb
                                  ? null
                                  : const [AutofillHints.password],
                              aoTocar: _reforcarFocoPasswordNoWeb,
                              acaoTeclado: TextInputAction.done,
                              aoSubmeter: (_) {
                                if (!_isLoading) _signIn();
                              },
                              sufixo: IconButton(
                                tooltip: _obscurePassword
                                    ? 'Mostrar password'
                                    : 'Ocultar password',
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 20,
                                ),
                                onPressed: () {
                                  final tinhaFoco = _passwordFocus.hasFocus;
                                  setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  );
                                  if (tinhaFoco) {
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          if (mounted) {
                                            _passwordFocus.requestFocus();
                                          }
                                        });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _isLoading ? null : _pedirCodigo,
                                child: const Text('Esqueci-me da password'),
                              ),
                            ),
                            const SizedBox(height: 6),
                            BotaoPrincipal(
                              rotulo: 'Entrar',
                              icone: Icons.arrow_forward_rounded,
                              carregando: _isLoading,
                              aoPremir: _signIn,
                            ),
                            const SizedBox(height: 18),
                            Row(
                              children: [
                                const Expanded(child: Divider()),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Text(
                                    'ou',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: CoresApp.tintaSuave,
                                    ),
                                  ),
                                ),
                                const Expanded(child: Divider()),
                              ],
                            ),
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: _isLoading ? null : _signInWithGoogle,
                              icon: const Icon(Icons.account_circle_outlined),
                              label: const Text('Continuar com Google'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(52),
                                backgroundColor: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const RegistoPage(),
                          ),
                        );
                      },
                      child: const Text('Ainda não tem conta? Criar conta'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Plataforma de faturação de água',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 0.6,
                        color: CoresApp.tintaSuave.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Marca no topo do ecrã de entrada: gota em gradiente e nome da aplicação.
class _MarcaLogin extends StatelessWidget {
  const _MarcaLogin();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: CoresApp.gradienteMarca,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: SombrasApp.elevada,
          ),
          child: const Icon(
            Icons.water_drop_rounded,
            color: Colors.white,
            size: 40,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Faturação de Água',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Leituras, faturas e pagamentos num só lugar',
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: CoresApp.tintaSuave),
        ),
      ],
    );
  }
}
