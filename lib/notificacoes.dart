import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'pedidos_e_lixeira.dart' show formatarDataHora, lerDataHora;

/// Categorias de notificação usadas nas preferências.
///
/// As chaves têm de coincidir com `public.categoria_notificacao` (SQL) e com o
/// mapa do Cloudflare Worker (`worker_notificacoes/src/index.js`).
const categoriasNotificacao = <String, String>{
  'faturas': 'Faturas',
  'pagamentos': 'Pagamentos',
  'pedidos': 'Pedidos e aprovações',
  'conta': 'Conta e acesso',
  'geral': 'Outros avisos',
};

/// Período sugerido para silenciar os lembretes de pagamento.
const duracaoSilencioLembretes = Duration(days: 7);

/// Tipo do aviso de lembrete de pagamento (gerado pelo Worker).
const tipoLembretePagamento = 'lembrete_pagamento';

/// Plataforma a enviar na RPC `guardar_token_dispositivo`.
String plataformaAtual() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.macOS => 'macos',
    _ => 'android',
  };
}

bool _lerBooleano(dynamic valor, {bool porOmissao = true}) {
  if (valor is bool) return valor;
  if (valor is num) return valor != 0;
  final texto = (valor ?? '').toString().trim().toLowerCase();
  if (texto == 'true' || texto == '1' || texto == 'sim') return true;
  if (texto == 'false' || texto == '0' || texto == 'nao' || texto == 'não') {
    return false;
  }
  return porOmissao;
}

/// Notificação da caixa de entrada (tabela `notificacoes`).
class Notificacao {
  const Notificacao({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.mensagem,
    this.lida = false,
    this.lidaEm,
    this.faturaId,
    this.acaoUrl,
    this.createdAt,
    this.pushEstado = 'pendente',
  });

  factory Notificacao.deLinha(Map<String, dynamic> linha) {
    return Notificacao(
      id: (linha['id'] ?? '').toString(),
      tipo: (linha['tipo'] ?? 'geral').toString(),
      titulo: (linha['titulo'] ?? '').toString(),
      mensagem: (linha['mensagem'] ?? '').toString(),
      lida: _lerBooleano(linha['lida'], porOmissao: false),
      lidaEm: lerDataHora(linha['lida_em']),
      faturaId: linha['fatura_id']?.toString(),
      acaoUrl: linha['acao_url']?.toString(),
      createdAt: lerDataHora(linha['created_at']),
      pushEstado: (linha['push_estado'] ?? 'pendente').toString(),
    );
  }

  final String id;
  final String tipo;
  final String titulo;
  final String mensagem;
  final bool lida;
  final DateTime? lidaEm;
  final String? faturaId;
  final String? acaoUrl;
  final DateTime? createdAt;
  final String pushEstado;

  String get dataTexto => formatarDataHora(createdAt);

  String get lidaEmTexto => formatarDataHora(lidaEm);

  Notificacao comoLida({DateTime? quando}) {
    if (lida) return this;
    return Notificacao(
      id: id,
      tipo: tipo,
      titulo: titulo,
      mensagem: mensagem,
      lida: true,
      lidaEm: quando ?? DateTime.now(),
      faturaId: faturaId,
      acaoUrl: acaoUrl,
      createdAt: createdAt,
      pushEstado: pushEstado,
    );
  }
}

/// Versão simples de uma mensagem recebida por FCM (já sem tipos do Firebase),
/// para o resto da app não depender do plugin.
class MensagemNotificacao {
  const MensagemNotificacao({
    this.id,
    this.titulo = '',
    this.corpo = '',
    this.tipo = 'geral',
    this.faturaId,
    this.acaoUrl,
  });

  factory MensagemNotificacao.dosDados({
    String? id,
    String? titulo,
    String? corpo,
    Map<String, dynamic>? dados,
  }) {
    final mapa = dados ?? const <String, dynamic>{};
    return MensagemNotificacao(
      id: id ?? mapa['notificacao_id']?.toString(),
      titulo: (titulo ?? mapa['titulo'] ?? '').toString(),
      corpo: (corpo ?? mapa['mensagem'] ?? '').toString(),
      tipo: (mapa['tipo'] ?? 'geral').toString(),
      faturaId: mapa['fatura_id']?.toString(),
      acaoUrl: mapa['acao_url']?.toString(),
    );
  }

  final String? id;
  final String titulo;
  final String corpo;
  final String tipo;
  final String? faturaId;
  final String? acaoUrl;

  bool get vazia => titulo.trim().isEmpty && corpo.trim().isEmpty;
}

/// Preferências de notificação de uma conta (`preferencias_notificacao`).
///
/// Sem linha na base de dados, a conta recebe tudo: `receberTodas = true`,
/// nenhuma categoria desligada e nenhum tipo silenciado.
class PreferenciasNotificacao {
  const PreferenciasNotificacao({
    this.receberTodas = true,
    this.categorias = const <String, bool>{},
    this.silenciadas = const <String, DateTime>{},
  });

  factory PreferenciasNotificacao.deLinha(Map<String, dynamic>? linha) {
    if (linha == null) return const PreferenciasNotificacao();

    final categorias = <String, bool>{};
    final originaisCategorias = linha['categorias'];
    if (originaisCategorias is Map) {
      for (final entrada in originaisCategorias.entries) {
        categorias[entrada.key.toString()] = _lerBooleano(entrada.value);
      }
    }

    final silenciadas = <String, DateTime>{};
    final originaisSilenciadas = linha['silenciadas'];
    if (originaisSilenciadas is Map) {
      for (final entrada in originaisSilenciadas.entries) {
        final data = DateTime.tryParse((entrada.value ?? '').toString());
        if (data != null) {
          silenciadas[entrada.key.toString()] = data.toLocal();
        }
      }
    }

    return PreferenciasNotificacao(
      receberTodas: _lerBooleano(linha['receber_todas']),
      categorias: categorias,
      silenciadas: silenciadas,
    );
  }

  final bool receberTodas;
  final Map<String, bool> categorias;
  final Map<String, DateTime> silenciadas;

  /// Uma categoria só está ativa se o interruptor geral estiver ligado e a
  /// categoria não tiver sido desligada (categoria ausente = ativa).
  bool categoriaActiva(String categoria) {
    if (!receberTodas) return false;
    return categorias[categoria] ?? true;
  }

  bool estaSilenciada(String tipo, {DateTime? agora}) {
    final ate = silenciadas[tipo];
    if (ate == null) return false;
    return ate.isAfter((agora ?? DateTime.now()).toLocal());
  }

  PreferenciasNotificacao copiarCom({
    bool? receberTodas,
    Map<String, bool>? categorias,
    Map<String, DateTime>? silenciadas,
  }) {
    return PreferenciasNotificacao(
      receberTodas: receberTodas ?? this.receberTodas,
      categorias: categorias ?? this.categorias,
      silenciadas: silenciadas ?? this.silenciadas,
    );
  }

  PreferenciasNotificacao comCategoria(String categoria, bool activa) {
    final novo = Map<String, bool>.from(categorias);
    novo[categoria] = activa;
    return copiarCom(categorias: novo);
  }

  PreferenciasNotificacao silenciarAte(String tipo, DateTime ate) {
    final novo = Map<String, DateTime>.from(silenciadas);
    novo[tipo] = ate;
    return copiarCom(silenciadas: novo);
  }

  PreferenciasNotificacao removerSilencio(String tipo) {
    if (!silenciadas.containsKey(tipo)) return this;
    final novo = Map<String, DateTime>.from(silenciadas)..remove(tipo);
    return copiarCom(silenciadas: novo);
  }

  Map<String, dynamic> paraMapa() {
    final todasCategorias = <String, bool>{
      for (final categoria in categoriasNotificacao.keys)
        categoria: categorias[categoria] ?? true,
    };
    for (final entrada in categorias.entries) {
      todasCategorias.putIfAbsent(entrada.key, () => entrada.value);
    }

    return {
      'receber_todas': receberTodas,
      'categorias': todasCategorias,
      'silenciadas': {
        for (final entrada in silenciadas.entries)
          entrada.key: entrada.value.toUtc().toIso8601String(),
      },
    };
  }
}

/// Traduz erros do Supabase em mensagens legíveis, incluindo o aviso para
/// aplicar a migração quando as tabelas de notificações ainda não existem.
String mensagemErroNotificacoes(Object erro) {
  if (erro is PostgrestException) {
    final mensagem = erro.message.trim();
    final minuscula = mensagem.toLowerCase();
    final emFalta =
        erro.code == 'PGRST205' ||
        erro.code == '42P01' ||
        erro.code == 'PGRST202' ||
        minuscula.contains('schema cache') ||
        minuscula.contains('does not exist');
    if (emFalta) {
      return 'As notificações ainda não estão disponíveis. '
          'Aplique a migração 202612181000_notificacoes_push.sql.';
    }
    return mensagem.isEmpty ? 'Não foi possível concluir a operação.' : mensagem;
  }
  if (erro is Exception) {
    return erro.toString().replaceFirst('Exception: ', '');
  }
  return 'Não foi possível concluir a operação.';
}

