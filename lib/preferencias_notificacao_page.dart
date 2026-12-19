import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'gota_carregamento.dart';
import 'notificacoes.dart';
import 'pedidos_e_lixeira.dart' show formatarDataHora;
import 'tema_app.dart';

/// Preferências de notificação da conta autenticada.
///
/// Guarda na tabela `preferencias_notificacao`: interruptor geral, categorias
/// ligadas/desligadas e o silêncio temporário dos lembretes de pagamento.
class PreferenciasNotificacaoPage extends StatefulWidget {
  const PreferenciasNotificacaoPage({super.key});

  @override
  State<PreferenciasNotificacaoPage> createState() =>
      _PreferenciasNotificacaoPageState();
}

class _PreferenciasNotificacaoPageState
    extends State<PreferenciasNotificacaoPage> {
  bool _carregando = true;
  bool _aGuardar = false;
  String? _erro;
  PreferenciasNotificacao _prefs = const PreferenciasNotificacao();

  SupabaseClient get _supabase => Supabase.instance.client;

  String? get _uid => _supabase.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });

    try {
      final uid = _uid;
      if (uid == null) throw StateError('Sessão expirada. Entre novamente.');

      final linha = await _supabase
          .from('preferencias_notificacao')
          .select('profile_id, receber_todas, categorias, silenciadas')
          .eq('profile_id', uid)
          .maybeSingle();

      if (!mounted) return;
      setState(() {
        _prefs = PreferenciasNotificacao.deLinha(
          linha == null ? null : Map<String, dynamic>.from(linha),
        );
        _carregando = false;
      });
    } catch (erro) {
      if (!mounted) return;
      setState(() {
        _erro = mensagemErroNotificacoes(erro);
        _carregando = false;
      });
    }
  }

  Future<void> _guardar(PreferenciasNotificacao novas) async {
    if (_aGuardar) return;
    final anteriores = _prefs;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _prefs = novas;
      _aGuardar = true;
    });

    try {
      final uid = _uid;
      if (uid == null) throw StateError('Sessão expirada. Entre novamente.');
      await _supabase.from('preferencias_notificacao').upsert({
        'profile_id': uid,
        ...novas.paraMapa(),
        'atualizado_em': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'profile_id');
    } catch (erro) {
      if (!mounted) return;
      setState(() => _prefs = anteriores);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível guardar: ${mensagemErroNotificacoes(erro)}',
          ),
          backgroundColor: CoresApp.perigo,
        ),
      );
    } finally {
      if (mounted) setState(() => _aGuardar = false);
    }
  }

  String _descricaoCategoria(String categoria) {
    return switch (categoria) {
      'faturas' => 'Faturas emitidas, aprovadas ou rejeitadas.',
      'pagamentos' => 'Comprovativos, pagamentos confirmados e lembretes.',
      'pedidos' => 'Adesões, pedidos de alteração e eliminações.',
      'conta' => 'Avisos sobre o acesso à conta.',
      'geral' => 'Outros avisos do sistema.',
      _ => '',
    };
  }

  Widget _corpo() {
    if (_carregando) {
      return const Center(
        child: GotaCarregamento(mensagem: 'A carregar preferências...'),
      );
    }

    if (_erro != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.notifications_off_outlined,
                size: 56,
                color: CoresApp.tintaSuave,
              ),
              const SizedBox(height: 12),
              Text(_erro!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _carregar,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }

    final bloquear = _aGuardar;
    final lembretesSilenciados = _prefs.estaSilenciada(tipoLembretePagamento);
    final silenciadoAte = _prefs.silenciadas[tipoLembretePagamento];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      children: [
        CartaoApp(
          margem: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: SwitchListTile(
            title: const Text('Receber notificações'),
            subtitle: const Text('Avisos no sino da app e no telemóvel (push).'),
            value: _prefs.receberTodas,
            onChanged: bloquear
                ? null
                : (valor) => _guardar(_prefs.copiarCom(receberTodas: valor)),
          ),
        ),
        const SizedBox(height: 16),
        const CabecalhoSeccao(
          titulo: 'Categorias',
          descricao: 'Desligue apenas o que não precisa de acompanhar.',
          icone: Icons.tune_rounded,
        ),
        const SizedBox(height: 8),
        CartaoApp(
          margem: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            children: [
              for (final entrada in categoriasNotificacao.entries)
                SwitchListTile(
                  title: Text(entrada.value),
                  subtitle: Text(_descricaoCategoria(entrada.key)),
                  value:
                      _prefs.receberTodas &&
                      (_prefs.categorias[entrada.key] ?? true),
                  onChanged: bloquear || !_prefs.receberTodas
                      ? null
                      : (valor) =>
                            _guardar(_prefs.comCategoria(entrada.key, valor)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const CabecalhoSeccao(
          titulo: 'Silenciar temporariamente',
          descricao: 'Pausa um tipo de aviso sem desligar a categoria.',
          icone: Icons.do_not_disturb_on_outlined,
        ),
        const SizedBox(height: 8),
        CartaoApp(
          margem: EdgeInsets.zero,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: SwitchListTile(
            title: const Text('Silenciar lembretes de pagamento'),
            subtitle: Text(
              lembretesSilenciados && silenciadoAte != null
                  ? 'Sem lembretes até ${formatarDataHora(silenciadoAte)}.'
                  : 'Durante ${duracaoSilencioLembretes.inDays} dias.',
            ),
            value: lembretesSilenciados,
            onChanged: bloquear || !_prefs.receberTodas
                ? null
                : (valor) {
                    if (valor) {
                      _guardar(
                        _prefs.silenciarAte(
                          tipoLembretePagamento,
                          DateTime.now().add(duracaoSilencioLembretes),
                        ),
                      );
                    } else {
                      _guardar(_prefs.removerSilencio(tipoLembretePagamento));
                    }
                  },
          ),
        ),
        const SizedBox(height: 16),
        const BannerInformacao(
          mensagem:
              'As notificações desligadas deixam de aparecer no sino da app '
              'e de ser enviadas para o telemóvel. As que já recebeu continuam '
              'na lista.',
          icone: Icons.info_outline,
        ),
        if (_aGuardar) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(minHeight: 4),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barraAzul(
        context,
        titulo: 'Notificações',
        subtitulo: 'Escolha o que quer receber',
      ),
      body: _corpo(),
    );
  }
}
