import 'package:faturacao_agua/notificacoes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('Notificacao', () {
    test('lê uma linha da tabela notificacoes', () {
      final notificacao = Notificacao.deLinha({
        'id': 'n1',
        'tipo': 'fatura_emitida',
        'titulo': 'Nova fatura',
        'mensagem': 'Foi emitida a fatura 12/2026.',
        'lida': false,
        'lida_em': null,
        'fatura_id': 'f1',
        'acao_url': 'faturas',
        'created_at': '2026-12-18T10:00:00Z',
        'push_estado': 'pendente',
      });

      expect(notificacao.id, 'n1');
      expect(notificacao.tipo, 'fatura_emitida');
      expect(notificacao.titulo, 'Nova fatura');
      expect(notificacao.mensagem, 'Foi emitida a fatura 12/2026.');
      expect(notificacao.lida, isFalse);
      expect(notificacao.lidaEm, isNull);
      expect(notificacao.faturaId, 'f1');
      expect(notificacao.acaoUrl, 'faturas');
      expect(notificacao.createdAt?.toUtc(), DateTime.utc(2026, 12, 18, 10));
      expect(notificacao.dataTexto, isNot('—'));
    });

    test('usa valores por omissão e aceita lida em texto', () {
      final notificacao = Notificacao.deLinha({'id': 'n2', 'lida': 'true'});

      expect(notificacao.tipo, 'geral');
      expect(notificacao.titulo, '');
      expect(notificacao.lida, isTrue);
      expect(notificacao.pushEstado, 'pendente');
      expect(notificacao.createdAt, isNull);
      expect(notificacao.dataTexto, '—');
    });

    test('comoLida marca a data e não muda uma já lida', () {
      final quando = DateTime(2026, 12, 18, 11, 30);
      const notificacao = Notificacao(
        id: 'n3',
        tipo: 'geral',
        titulo: 'T',
        mensagem: 'M',
      );

      final lida = notificacao.comoLida(quando: quando);
      expect(lida.lida, isTrue);
      expect(lida.lidaEm, quando);
      expect(lida.titulo, 'T');

      final outra = lida.comoLida(quando: DateTime(2026, 12, 19));
      expect(outra.lidaEm, quando);
    });
  });

  group('MensagemNotificacao', () {
    test('lê os dados enviados pelo FCM', () {
      final mensagem = MensagemNotificacao.dosDados(
        titulo: 'Nova fatura',
        corpo: 'Fatura 12/2026',
        dados: {
          'notificacao_id': 'n9',
          'tipo': 'fatura_emitida',
          'fatura_id': 'f2',
          'acao_url': 'faturas',
        },
      );

      expect(mensagem.id, 'n9');
      expect(mensagem.titulo, 'Nova fatura');
      expect(mensagem.corpo, 'Fatura 12/2026');
      expect(mensagem.tipo, 'fatura_emitida');
      expect(mensagem.faturaId, 'f2');
      expect(mensagem.acaoUrl, 'faturas');
      expect(mensagem.vazia, isFalse);
    });

    test('usa os dados como alternativa e deteta mensagem vazia', () {
      final mensagem = MensagemNotificacao.dosDados(
        dados: {'titulo': 'T', 'mensagem': 'M'},
      );

      expect(mensagem.titulo, 'T');
      expect(mensagem.corpo, 'M');
      expect(const MensagemNotificacao().vazia, isTrue);
    });
  });

  group('PreferenciasNotificacao', () {
    test('sem linha recebe tudo', () {
      final prefs = PreferenciasNotificacao.deLinha(null);

      expect(prefs.receberTodas, isTrue);
      for (final categoria in categoriasNotificacao.keys) {
        expect(prefs.categoriaActiva(categoria), isTrue);
      }
      expect(prefs.estaSilenciada(tipoLembretePagamento), isFalse);
    });

    test('lê categorias e silenciadas da base de dados', () {
      final prefs = PreferenciasNotificacao.deLinha({
        'receber_todas': true,
        'categorias': {'faturas': false, 'pagamentos': 'true'},
        'silenciadas': {
          'lembrete_pagamento': '2030-01-01T00:00:00Z',
          'outro': 'inválido',
        },
      });

      expect(prefs.categoriaActiva('faturas'), isFalse);
      expect(prefs.categoriaActiva('pagamentos'), isTrue);
      expect(prefs.categoriaActiva('pedidos'), isTrue);
      expect(
        prefs.estaSilenciada(
          tipoLembretePagamento,
          agora: DateTime(2026, 12, 18),
        ),
        isTrue,
      );
      expect(prefs.estaSilenciada('outro'), isFalse);
      expect(prefs.silenciadas.containsKey('outro'), isFalse);
    });

    test('interruptor geral desliga todas as categorias', () {
      final prefs = const PreferenciasNotificacao().copiarCom(
        receberTodas: false,
      );

      expect(prefs.categoriaActiva('faturas'), isFalse);
      expect(prefs.categoriaActiva('pedidos'), isFalse);
    });

    test('o silêncio termina na data indicada', () {
      final prefs = const PreferenciasNotificacao().silenciarAte(
        tipoLembretePagamento,
        DateTime.utc(2026, 12, 25, 10),
      );

      expect(
        prefs.estaSilenciada(
          tipoLembretePagamento,
          agora: DateTime.utc(2026, 12, 25, 9, 59),
        ),
        isTrue,
      );
      expect(
        prefs.estaSilenciada(
          tipoLembretePagamento,
          agora: DateTime.utc(2026, 12, 25, 10),
        ),
        isFalse,
      );
      expect(prefs.removerSilencio(tipoLembretePagamento).silenciadas, isEmpty);
    });

    test('comCategoria não altera o objeto original', () {
      const original = PreferenciasNotificacao();

      final nova = original.comCategoria('faturas', false);

      expect(original.categoriaActiva('faturas'), isTrue);
      expect(nova.categoriaActiva('faturas'), isFalse);
    });

    test('paraMapa guarda todas as categorias e o silêncio em UTC', () {
      final prefs = const PreferenciasNotificacao()
          .comCategoria('faturas', false)
          .silenciarAte(tipoLembretePagamento, DateTime.utc(2026, 12, 25, 10));

      final mapa = prefs.paraMapa();
      expect(mapa['receber_todas'], isTrue);

      final categorias = mapa['categorias'] as Map<String, bool>;
      expect(categorias['faturas'], isFalse);
      expect(categorias['pagamentos'], isTrue);
      expect(categorias.keys, containsAll(categoriasNotificacao.keys));

      final silenciadas = mapa['silenciadas'] as Map<String, String>;
      expect(silenciadas[tipoLembretePagamento], '2026-12-25T10:00:00.000Z');
    });
  });

  group('mensagemErroNotificacoes', () {
    test('explica que falta aplicar a migração', () {
      final mensagem = mensagemErroNotificacoes(
        const PostgrestException(
          message:
              'Could not find the table public.notificacoes in the schema '
              'cache',
          code: 'PGRST205',
        ),
      );

      expect(mensagem, contains('202612181000_notificacoes_push.sql'));
    });

    test('traduz erros do Postgrest e de exceções comuns', () {
      expect(
        mensagemErroNotificacoes(
          const PostgrestException(message: 'Sem permissão.'),
        ),
        'Sem permissão.',
      );
      expect(mensagemErroNotificacoes(Exception('falhou')), 'falhou');
      expect(
        mensagemErroNotificacoes(const PostgrestException(message: '   ')),
        'Não foi possível concluir a operação.',
      );
    });
  });

  group('plataformaAtual', () {
    test('devolve uma plataforma conhecida', () {
      expect(['android', 'ios', 'macos', 'web'], contains(plataformaAtual()));
    });
  });
}
