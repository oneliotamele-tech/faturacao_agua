import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'gota_carregamento.dart';
import 'notificacoes.dart';
import 'preferencias_notificacao_page.dart';
import 'tema_app.dart';

/// Sino de notificações: lista as notificações da conta autenticada.
///
/// Tocar numa notificação marca-a como lida (RLS: só o destinatário pode
/// atualizar as suas linhas). A lista é atualizada ao puxar para baixo.
class NotificacoesPage extends StatefulWidget {
  const NotificacoesPage({super.key});

  @override
  State<NotificacoesPage> createState() => _NotificacoesPageState();
}

class _NotificacoesPageState extends State<NotificacoesPage> {
  bool _carregando = true;
  bool _aAtualizar = false;
  String? _erro;
  List<Notificacao> _itens = [];

  SupabaseClient get _supabase => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    if (mounted) {
      setState(() {
        _carregando = true;
        _erro = null;
      });
    }

    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) throw StateError('Sessão expirada. Entre novamente.');

      final dados = await _supabase
          .from('notificacoes')
          .select(
            'id, tipo, titulo, mensagem, lida, lida_em, fatura_id, '
            'acao_url, created_at, push_estado',
          )
          .eq('destinatario_id', uid)
          .order('created_at', ascending: false)
          .limit(100);

      if (!mounted) return;
      setState(() {
        _itens = dados
            .map(
              (linha) =>
                  Notificacao.deLinha(Map<String, dynamic>.from(linha)),
            )
            .toList();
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

  Future<void> _marcarLida(Notificacao notificacao) async {
    if (notificacao.lida || notificacao.id.isEmpty) return;
    final anteriores = _itens;
    setState(() {
      _itens = [
        for (final item in _itens)
          item.id == notificacao.id ? item.comoLida() : item,
      ];
    });

    try {
      await _supabase
          .from('notificacoes')
          .update({
            'lida': true,
            'lida_em': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', notificacao.id);
    } catch (erro) {
      if (!mounted) return;
      setState(() => _itens = anteriores);
      _mostrarErro(mensagemErroNotificacoes(erro));
    }
  }

  Future<void> _marcarTodasLidas() async {
    if (_aAtualizar) return;
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    if (!_itens.any((item) => !item.lida)) return;

    final anteriores = _itens;
    setState(() {
      _aAtualizar = true;
      _itens = [for (final item in _itens) item.comoLida()];
    });

    try {
      await _supabase
          .from('notificacoes')
          .update({
            'lida': true,
            'lida_em': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('destinatario_id', uid)
          .eq('lida', false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Todas as notificações foram marcadas como lidas.'),
          backgroundColor: CoresApp.sucesso,
        ),
      );
    } catch (erro) {
      if (!mounted) return;
      setState(() => _itens = anteriores);
      _mostrarErro(mensagemErroNotificacoes(erro));
    } finally {
      if (mounted) setState(() => _aAtualizar = false);
    }
  }

  Future<void> _abrirPreferencias() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const PreferenciasNotificacaoPage()),
    );
  }

  void _mostrarErro(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem), backgroundColor: CoresApp.perigo),
    );
  }

  bool get _temNaoLidas => _itens.any((item) => !item.lida);

  Widget _corpo() {
    if (_carregando) {
      return const Center(
        child: GotaCarregamento(mensagem: 'A carregar notificações...'),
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

    if (_itens.isEmpty) {
      return RefreshIndicator(
        onRefresh: _carregar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 60),
            EstadoVazio(
              icone: Icons.notifications_none_rounded,
              titulo: 'Sem notificações',
              mensagem:
                  'Quando houver novidades sobre faturas, pagamentos ou '
                  'pedidos, aparecem aqui.',
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _carregar,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        itemCount: _itens.length,
        itemBuilder: (context, index) => _cartao(_itens[index]),
      ),
    );
  }

  Widget _cartao(Notificacao notificacao) {
    final cor = _corNotificacao(notificacao.tipo);
    final icone = _iconeNotificacao(notificacao.tipo);

    return CartaoApp(
      margem: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
      cor: notificacao.lida ? null : const Color(0xFFF3F8FF),
      borda: notificacao.lida
          ? null
          : CoresApp.azul.withValues(alpha: 0.28),
      aoTocar: notificacao.lida ? null : () => _marcarLida(notificacao),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: cor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icone, color: cor, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!notificacao.lida)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, right: 6),
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: CoresApp.azul,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    Expanded(
                      child: Text(
                        notificacao.titulo,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: notificacao.lida
                              ? FontWeight.w600
                              : FontWeight.w800,
                          color: CoresApp.marinho,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  notificacao.mensagem,
                  style: const TextStyle(
                    fontSize: 12.8,
                    height: 1.35,
                    color: CoresApp.tinta,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        notificacao.dataTexto,
                        style: const TextStyle(
                          fontSize: 11,
                          color: CoresApp.tintaSuave,
                        ),
                      ),
                    ),
                    if (!notificacao.lida)
                      TextButton(
                        onPressed: () => _marcarLida(notificacao),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Marcar como lida',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final naoLidas = _itens.where((item) => !item.lida).length;
    return Scaffold(
      appBar: barraAzul(
        context,
        titulo: 'Notificações',
        subtitulo: naoLidas == 0
            ? 'Tudo em dia'
            : naoLidas == 1
            ? '1 por ler'
            : '$naoLidas por ler',
        acoes: [
          IconButton(
            tooltip: 'Preferências de notificação',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _abrirPreferencias,
          ),
          IconButton(
            tooltip: 'Marcar todas como lidas',
            icon: const Icon(Icons.done_all_rounded),
            onPressed: _temNaoLidas && !_aAtualizar ? _marcarTodasLidas : null,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _corpo(),
    );
  }
}

IconData _iconeNotificacao(String tipo) {
  final valor = tipo.toLowerCase();
  if (valor.contains('rejeitad')) return Icons.error_outline_rounded;
  if (valor.contains('lembrete')) return Icons.schedule_rounded;
  if (valor.contains('pagamento') || valor.contains('comprovativo')) {
    return Icons.payments_outlined;
  }
  if (valor.contains('fatura')) return Icons.receipt_long_rounded;
  if (valor.contains('pedido') || valor.contains('elimina')) {
    return Icons.assignment_outlined;
  }
  return Icons.notifications_none_rounded;
}

Color _corNotificacao(String tipo) {
  final valor = tipo.toLowerCase();
  if (valor.contains('rejeitad')) return CoresApp.perigo;
  if (valor.contains('aprovad') ||
      valor.contains('emitida') ||
      valor.contains('confirmado')) {
    return CoresApp.sucesso;
  }
  if (valor.contains('aguarda') ||
      valor.contains('pendente') ||
      valor.contains('recebido') ||
      valor.contains('lembrete')) {
    return CoresApp.aviso;
  }
  return CoresApp.azul;
}
