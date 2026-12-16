import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'password_policy.dart';
import 'tema_app.dart';

class AlterarPasswordPage extends StatefulWidget {
  const AlterarPasswordPage({super.key});

  @override
  State<AlterarPasswordPage> createState() => _AlterarPasswordPageState();
}

class _AlterarPasswordPageState extends State<AlterarPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _novaPasswordController = TextEditingController();
  final _confirmacaoController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmacao = true;

  @override
  void dispose() {
    _novaPasswordController.dispose();
    _confirmacaoController.dispose();
    super.dispose();
  }

  Future<void> _alterarPassword() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final novaPassword = _novaPasswordController.text;
    final erroPassword = validarNovaPassword(novaPassword);
    if (erroPassword != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(erroPassword), backgroundColor: CoresApp.aviso),
      );
      return;
    }

    setState(() => _isLoading = true);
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              auditError == null
                  ? 'Password alterada com sucesso!'
                  : 'Password alterada, mas não foi possível registar a ação: $auditError',
            ),
            backgroundColor: auditError == null
                ? CoresApp.sucesso
                : CoresApp.aviso,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao alterar: $e'),
            backgroundColor: CoresApp.perigo,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CoresApp.fundo,
      appBar: barraAzul(
        context,
        titulo: 'Alterar password',
        subtitulo: 'Segurança da sua conta',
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
                          Icons.shield_outlined,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Defina uma nova password',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Escolha uma password que não use em mais nenhum '
                        'serviço.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: CoresApp.tintaSuave,
                        ),
                      ),
                      const SizedBox(height: 22),
                      CampoApp(
                        controlador: _novaPasswordController,
                        rotulo: 'Nova password',
                        icone: Icons.lock_outline_rounded,
                        obscuro: _obscurePassword,
                        textoAjuda: 'Mínimo de 6 caracteres.',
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
                      const BannerInformacao(
                        mensagem:
                            'Use letras maiúsculas e minúsculas, números e '
                            'símbolos. Ex.: AguaForte#2026.',
                        icone: Icons.tips_and_updates_outlined,
                      ),
                      const SizedBox(height: 22),
                      BotaoPrincipal(
                        rotulo: 'Guardar nova password',
                        icone: Icons.check_rounded,
                        carregando: _isLoading,
                        aoPremir: _isLoading ? null : _alterarPassword,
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
