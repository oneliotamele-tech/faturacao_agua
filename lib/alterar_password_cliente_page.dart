import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'acesso_cliente.dart';
import 'password_policy.dart';
import 'tema_app.dart';

/// Ecrã de definição de nova password para clientes, aberto sem sessão.
///
/// É aqui que o cliente é levado quando o administrador autorizou a alteração
/// (botão "Permitir alterar password" no registo do cliente):
///  * ao tentar entrar com o número de telefone (com qualquer password);
///  * ao tocar em "Esqueci-me da password";
///  * logo depois de a conta de telefone ser aprovada.
///
/// A autorização vale 10 minutos; quando expira, o ecrã bloqueia e o
/// administrador tem de clicar novamente. A nova password é definida pela RPC
/// `definir_password_cliente` (o cliente ainda não tem sessão).
class AlterarPasswordClientePage extends StatefulWidget {
  const AlterarPasswordClientePage({
    super.key,
    required this.identificador,
    this.expiraEm,
  });

  /// Email ou número de telefone com que o cliente entra.
  final String identificador;

  /// Fim da autorização dada pelo administrador. `null` quando a janela já
  /// não é conhecida (o servidor continua a validar os 10 minutos).
  final DateTime? expiraEm;

  @override
  State<AlterarPasswordClientePage> createState() =>
      _AlterarPasswordClientePageState();
}

class _AlterarPasswordClientePageState
    extends State<AlterarPasswordClientePage> {
  final _formKey = GlobalKey<FormState>();
  final _novaPasswordController = TextEditingController();
  final _confirmacaoController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmacao = true;
  Timer? _timer;
  DateTime _agora = DateTime.now();

  bool get _entradaPorTelefone => !pareceEmail(widget.identificador);

  bool get _expirado {
    final expira = widget.expiraEm;
    if (expira == null) return false;
    return !expira.isAfter(_agora);
  }

  Duration? get _restante {
    final expira = widget.expiraEm;
    if (expira == null) return null;
    final diferenca = expira.difference(_agora);
    return diferenca.isNegative ? Duration.zero : diferenca;
  }

  @override
  void initState() {
    super.initState();
    if (widget.expiraEm != null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _agora = DateTime.now());
        if (_expirado) _timer?.cancel();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _novaPasswordController.dispose();
    _confirmacaoController.dispose();
    super.dispose();
  }

  String _formatarRestante(Duration restante) {
    final minutos = restante.inMinutes.toString().padLeft(2, '0');
    final segundos = (restante.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutos:$segundos';
  }

  Future<void> _alterarPassword() async {
    if (_expirado) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final novaPassword = _novaPasswordController.text;
    final erroPassword = validarNovaPassword(novaPassword);
    if (erroPassword != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(erroPassword), backgroundColor: CoresApp.aviso),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isLoading = true);
    try {
      await definirPasswordCliente(
        identificador: widget.identificador,
        novaPassword: novaPassword,
      );

      // A autorização foi consumida e a password está definida: a sessão
      // aberta (se existir) deixa de ser necessária.
      final auth = Supabase.instance.client.auth;
      if (auth.currentSession != null) {
        try {
          await auth.signOut(scope: SignOutScope.local);
        } catch (_) {
          // Sem problema: o ecrã de entrada continua disponível.
        }
      }

      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Password alterada com sucesso! Entre agora com a nova password.',
          ),
          backgroundColor: CoresApp.sucesso,
        ),
      );
      Navigator.pop(context, widget.identificador);
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            funcaoRpcEmFalta(e)
                ? 'A alteração de password ainda não está ativa na base de '
                      'dados. Aplique a migração '
                      '202612141000_login_telefone_cliente.sql.'
                : 'Não foi possível alterar: ${mensagemErroAcessoCliente(e)}',
          ),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Aviso com o tempo que falta (ou já esgotado) da autorização.
  Widget _avisoTempo(Duration restante, bool expirado) {
    final cor = expirado ? CoresApp.perigo : CoresApp.aviso;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            expirado ? Icons.timer_off_outlined : Icons.timer_outlined,
            size: 20,
            color: cor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              expirado
                  ? 'O tempo para alterar a password expirou.'
                  : 'Tem ${_formatarRestante(restante)} para definir a nova '
                        'password.',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final restante = _restante;
    final expirado = _expirado;
    return Scaffold(
      backgroundColor: CoresApp.fundo,
      appBar: barraAzul(
        context,
        titulo: 'Alterar password',
        subtitulo: 'Autorização do administrador',
      ),
      body: FundoAzul(
        child: SafeArea(
          top: false,
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                CartaoApp(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                  sombra: SombrasApp.elevada,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          gradient: CoresApp.gradienteMarca,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: SombrasApp.botao,
                        ),
                        child: const Icon(
                          Icons.key_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Defina a sua nova password',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _entradaPorTelefone
                            ? 'O administrador autorizou a alteração da '
                                  'password da conta que entra com o número '
                                  '${widget.identificador}.'
                            : 'O administrador autorizou a alteração da '
                                  'password da conta ${widget.identificador}.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: CoresApp.tintaSuave,
                        ),
                      ),
                      if (restante != null) ...[
                        const SizedBox(height: 14),
                        _avisoTempo(restante, expirado),
                      ],
                      const SizedBox(height: 20),
                      CampoApp(
                        controlador: _novaPasswordController,
                        rotulo: 'Nova password',
                        icone: Icons.lock_outline_rounded,
                        obscuro: _obscurePassword,
                        textoAjuda: 'Mínimo de 6 caracteres.',
                        activo: !expirado,
                        preencherAutomaticamente: const [
                          AutofillHints.newPassword,
                        ],
                        sufixo: IconButton(
                          tooltip: _obscurePassword
                              ? 'Mostrar password'
                              : 'Ocultar password',
                          onPressed: () => setState(
                            () => _obscurePassword = !_obscurePassword,
                          ),
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 20,
                          ),
                        ),
                        validador: (valor) => (valor ?? '').isEmpty
                            ? 'Preencha a password.'
                            : null,
                      ),
                      const SizedBox(height: 14),
                      CampoApp(
                        controlador: _confirmacaoController,
                        rotulo: 'Repetir password',
                        icone: Icons.lock_reset_rounded,
                        obscuro: _obscureConfirmacao,
                        activo: !expirado,
                        acaoTeclado: TextInputAction.done,
                        aoSubmeter: (_) => _alterarPassword(),
                        preencherAutomaticamente: const [
                          AutofillHints.newPassword,
                        ],
                        sufixo: IconButton(
                          tooltip: _obscureConfirmacao
                              ? 'Mostrar password'
                              : 'Ocultar password',
                          onPressed: () => setState(
                            () => _obscureConfirmacao = !_obscureConfirmacao,
                          ),
                          icon: Icon(
                            _obscureConfirmacao
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 20,
                          ),
                        ),
                        validador: (valor) => validarConfirmacaoNovaPassword(
                          _novaPasswordController.text,
                          valor ?? '',
                        ),
                      ),
                      const SizedBox(height: 18),
                      BannerInformacao(
                        mensagem: expirado
                            ? 'Peça ao administrador da empresa para clicar '
                                  'novamente em "Permitir alterar password" no '
                                  'seu registo (a autorização vale 10 '
                                  'minutos).'
                            : 'Use letras maiúsculas e minúsculas, números e '
                                  'símbolos. Ex.: AguaForte#2026.',
                        icone: expirado
                            ? Icons.lock_clock_outlined
                            : Icons.tips_and_updates_outlined,
                      ),
                      const SizedBox(height: 22),
                      BotaoPrincipal(
                        rotulo: expirado
                            ? 'Tempo expirado'
                            : 'Guardar nova password',
                        icone: expirado ? Icons.timer_off : Icons.check_rounded,
                        carregando: _isLoading,
                        aoPremir: (_isLoading || expirado)
                            ? null
                            : _alterarPassword,
                      ),
                      if (expirado)
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Voltar ao login'),
                        ),

                    ],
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
