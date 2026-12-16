import 'package:faturacao_agua/relatorio_resumo.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fatura({
  String? id,
  String? clienteId,
  String estado = 'pendente',
  double valor = 0,
  double consumo = 0,
  String? emissao,
  String? vencimento,
  Map<String, dynamic>? cliente,
}) {
  return {
    'id': id,
    'cliente_id': clienteId,
    'estado': estado,
    'valor': valor,
    'consumo': consumo,
    'data_emissao': emissao,
    'data_vencimento': vencimento,
    'clientes': ?cliente,
  };
}

Map<String, dynamic> comprovativo({
  String? id,
  String estado = 'pendente',
  String? dataUpload,
  Map<String, dynamic>? faturaAssociada,
}) {
  return {
    'id': id,
    'estado': estado,
    'data_upload': dataUpload,
    'faturas': faturaAssociada,
  };
}

void main() {
  final inicio = DateTime(2026, 2, 1);
  final fim = DateTime(2026, 2, 28);
  final hoje = DateTime(2026, 3, 1);

  group('rótulos', () {
    test('estados de fatura e de comprovativo', () {
      expect(rotuloEstadoFatura('pago'), 'Paga');
      expect(
        rotuloEstadoFatura('aguardando_confirmacao'),
        'Aguarda confirmação',
      );
      expect(rotuloEstadoFatura('rejeitado'), 'Rejeitada');
      expect(rotuloEstadoFatura(null), 'Sem estado');
      expect(rotuloEstadoFatura('extra'), 'Extra');

      expect(rotuloEstadoComprovativo('aprovado'), 'Aprovado');
      expect(rotuloEstadoComprovativo('pendente'), 'Pendente');
      expect(rotuloEstadoComprovativo('Rejeitada'), 'Rejeitado');
      expect(rotuloEstadoComprovativo(''), 'Sem estado');
    });

    test('formatarVariacao devolve percentagens com sinal', () {
      expect(formatarVariacao(120, 100), '+20,0%');
      expect(formatarVariacao(80, 100), '-20,0%');
      expect(formatarVariacao(100, 100), '0%');
      expect(formatarVariacao(0, 0), '—');
      expect(formatarVariacao(50, 0), 'novo');
    });
  });

  group('valores do período', () {
    test('separa faturado, pago e em aberto', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            estado: 'pago',
            valor: 500,
            consumo: 10,
            emissao: '2026-02-02',
            vencimento: '2026-02-10',
          ),
          fatura(
            id: 'f2',
            clienteId: 'c2',
            estado: 'pendente',
            valor: 300,
            consumo: 6,
            emissao: '2026-02-10',
            vencimento: '2026-02-20',
          ),
          fatura(
            id: 'f3',
            clienteId: 'c3',
            estado: 'aguardando_confirmacao',
            valor: 200,
            consumo: 4,
            emissao: '2026-02-28',
            vencimento: '2026-03-10',
          ),
          fatura(
            id: 'fora',
            clienteId: 'c4',
            estado: 'pago',
            valor: 999,
            emissao: '2026-03-01',
          ),
        ],
      );

      expect(resumo.faturasEmitidas, 3);
      expect(resumo.faturado, 1000);
      expect(resumo.faturasPagas, 1);
      expect(resumo.pago, 500);
      expect(resumo.faturasEmAberto, 2);
      expect(resumo.emAberto, 500);
      expect(resumo.taxaCobranca, 0.5);
      expect(resumo.consumoTotal, 20);
      expect(resumo.consumoMedio, closeTo(6.666, 0.001));
      expect(resumo.ticketMedio, closeTo(333.333, 0.001));
      expect(resumo.clientesComFatura, 3);
      expect(resumo.vazio, isFalse);
    });

    test('vencido usa a data de vencimento já ultrapassada', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: [
          fatura(
            id: 'vencida',
            clienteId: 'c1',
            valor: 400,
            emissao: '2026-02-01',
            vencimento: '2026-02-15',
          ),
          fatura(
            id: 'futura',
            clienteId: 'c2',
            valor: 100,
            emissao: '2026-02-02',
            vencimento: '2026-03-15',
          ),
          fatura(
            id: 'paga',
            clienteId: 'c3',
            estado: 'pago',
            valor: 700,
            emissao: '2026-02-03',
            vencimento: '2026-02-20',
          ),
        ],
      );

      expect(resumo.faturasVencidas, 1);
      expect(resumo.vencido, 400);
      expect(resumo.clientesEmDivida, 1);
      expect(resumo.devedores, hasLength(1));
      expect(resumo.devedores.first.clienteId, 'c1');
      expect(resumo.devedores.first.diasAtraso, 14);
      expect(resumo.devedores.first.valorVencido, 400);
    });

    test('faturas anexadas somam quantidade e valor', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: const [],
        faturasAnexadas: [
          {'valor': 150, 'created_at': '2026-02-05'},
          {'valor': '50.5', 'created_at': '2026-02-06'},
          {'valor': 999, 'created_at': '2026-05-06'},
        ],
      );

      expect(resumo.anexadas, 2);
      expect(resumo.anexado, 200.5);
      expect(resumo.faturasEmitidas, 0);
      expect(resumo.vazio, isFalse);
    });
  });

  group('comprovativos', () {
    test('conta estados, valores e clientes distintos', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: const [],
        comprovativos: [
          comprovativo(
            id: 'a',
            estado: 'aprovado',
            dataUpload: '2026-02-03',
            faturaAssociada: {'cliente_id': 'c1', 'valor': 500},
          ),
          comprovativo(
            id: 'b',
            estado: 'pendente',
            dataUpload: '2026-02-04',
            faturaAssociada: {'cliente_id': 'c2', 'valor': 300},
          ),
          comprovativo(
            id: 'c',
            estado: 'rejeitado',
            dataUpload: '2026-02-05',
            faturaAssociada: {'cliente_id': 'c2', 'valor': 200},
          ),
          comprovativo(
            id: 'fora',
            estado: 'aprovado',
            dataUpload: '2026-04-05',
            faturaAssociada: {'cliente_id': 'c3', 'valor': 999},
          ),
        ],
      );

      expect(resumo.comprovativos, 3);
      expect(resumo.comprovativosAprovados, 1);
      expect(resumo.comprovativosPendentes, 1);
      expect(resumo.comprovativosRejeitados, 1);
      expect(resumo.comprovativosPorValidar, 1);
      expect(resumo.valorComprovativosAprovados, 500);
      expect(resumo.valorComprovativosPendentes, 300);
      expect(resumo.clientesComComprovativo, 2);
    });
  });

  group('clientes', () {
    test('distingue registados, ativos e sem fatura', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        clientes: const [
          {'id': 'c1', 'ativo': true},
          {'id': 'c2', 'ativo': false},
          {'id': 'c3'},
        ],
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            valor: 100,
            emissao: '2026-02-10',
            vencimento: '2026-02-20',
          ),
        ],
      );

      expect(resumo.clientesRegistados, 3);
      expect(resumo.clientesAtivos, 2);
      expect(resumo.clientesComFatura, 1);
      expect(resumo.clientesSemFatura, 2);
      expect(resumo.clientesEmDivida, 1);
      expect(resumo.clientesSemDivida, 2);
    });
  });

  group('situação das faturas', () {
    test('agrupa por estado e calcula percentagens', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            estado: 'pago',
            valor: 500,
            emissao: '2026-02-02',
            vencimento: '2026-02-10',
          ),
          fatura(
            id: 'f2',
            clienteId: 'c2',
            estado: 'pago',
            valor: 300,
            emissao: '2026-02-03',
            vencimento: '2026-02-11',
          ),
          fatura(
            id: 'f3',
            clienteId: 'c3',
            valor: 100,
            emissao: '2026-02-04',
            vencimento: '2026-03-04',
          ),
        ],
      );

      expect(resumo.estados, hasLength(2));
      final pago = resumo.estados.first;
      expect(pago.estado, 'pago');
      expect(pago.rotulo, 'Paga');
      expect(pago.quantidade, 2);
      expect(pago.valor, 800);
      expect(pago.percentagemDoValor(resumo.faturado), closeTo(0.888, 0.001));
      expect(
        pago.percentagemDaQuantidade(resumo.faturasEmitidas),
        closeTo(0.666, 0.01),
      );
      expect(resumo.estados.last.estado, 'pendente');
    });
  });

  group('devedores', () {
    test('soma por cliente, ordena e respeita o limite', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        limiteDevedores: 2,
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            valor: 100,
            emissao: '2026-02-01',
            vencimento: '2026-02-02',
            cliente: {'nome': 'Ana', 'codigo_cliente': 'A-1'},
          ),
          fatura(
            id: 'f2',
            clienteId: 'c2',
            valor: 500,
            emissao: '2026-02-01',
            vencimento: '2026-02-10',
            cliente: {'nome': 'Bruno', 'codigo_cliente': 'B-2'},
          ),
          fatura(
            id: 'f3',
            clienteId: 'c2',
            valor: 100,
            emissao: '2026-02-02',
            vencimento: '2026-02-05',
            cliente: {'nome': 'Bruno', 'codigo_cliente': 'B-2'},
          ),
          fatura(
            id: 'f4',
            clienteId: 'c3',
            valor: 300,
            emissao: '2026-02-03',
            vencimento: '2026-02-20',
            cliente: {'nome': 'Carla', 'codigo_cliente': 'C-3'},
          ),
        ],
      );

      expect(resumo.vencido, 1000);
      expect(resumo.faturasVencidas, 4);
      expect(resumo.clientesEmDivida, 3);
      expect(resumo.devedores, hasLength(2));
      expect(resumo.devedores.first.clienteId, 'c2');
      expect(resumo.devedores.first.valorVencido, 600);
      expect(resumo.devedores.first.faturasVencidas, 2);
      expect(resumo.devedores.first.diasAtraso, 24);
      expect(resumo.devedores.first.identificacao, 'Bruno (B-2)');
      expect(resumo.devedores.last.clienteId, 'c3');
    });
  });

  group('detalhes dos indicadores', () {
    test('faturas emitidas ficam ordenadas e completas', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            estado: 'pago',
            valor: 500,
            consumo: 10,
            emissao: '2026-02-02',
            vencimento: '2026-02-10',
            cliente: {'nome': 'Ana', 'codigo_cliente': 'A-1'},
          ),
          fatura(
            id: 'f2',
            clienteId: 'c2',
            valor: 300,
            consumo: 6,
            emissao: '2026-02-20',
            vencimento: '2026-03-20',
            cliente: {'nome': 'Bruno'},
          ),
          fatura(
            id: 'fora',
            clienteId: 'c3',
            estado: 'pago',
            valor: 999,
            emissao: '2026-03-05',
          ),
        ],
      );

      expect(resumo.faturasEmitidasLista, hasLength(2));
      final recente = resumo.faturasEmitidasLista.first;
      expect(recente.id, 'f2');
      expect(recente.identificacaoCliente, 'Bruno');
      expect(recente.valor, 300);
      expect(recente.consumo, 6);
      expect(recente.paga, isFalse);
      expect(recente.rotuloEstado, 'Pendente');
      expect(recente.emAtraso, isFalse);

      final antiga = resumo.faturasEmitidasLista.last;
      expect(antiga.id, 'f1');
      expect(antiga.identificacaoCliente, 'Ana (A-1)');
      expect(antiga.paga, isTrue);
      expect(antiga.rotuloEstado, 'Paga');
      expect(antiga.emissao, DateTime(2026, 2, 2));
      expect(antiga.vencimento, DateTime(2026, 2, 10));
      expect(antiga.diasAtraso, 0, reason: 'faturas pagas não contam atraso');
    });

    test('faturas vencidas trazem dias de atraso e ordem própria', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: [
          fatura(
            id: 'pouco',
            clienteId: 'c1',
            valor: 100,
            emissao: '2026-02-01',
            vencimento: '2026-02-10',
          ),
          fatura(
            id: 'muito',
            clienteId: 'c2',
            valor: 600,
            emissao: '2026-02-01',
            vencimento: '2026-02-02',
          ),
          fatura(
            id: 'futura',
            clienteId: 'c3',
            valor: 200,
            emissao: '2026-02-01',
            vencimento: '2026-03-15',
          ),
          fatura(
            id: 'paga',
            clienteId: 'c4',
            estado: 'pago',
            valor: 700,
            emissao: '2026-02-01',
            vencimento: '2026-02-05',
          ),
        ],
      );

      expect(resumo.faturasVencidasLista, hasLength(2));
      expect(resumo.faturasVencidasLista.map((fatura) => fatura.id), [
        'muito',
        'pouco',
      ]);
      expect(resumo.faturasVencidasLista.first.diasAtraso, 27);
      expect(resumo.faturasVencidasLista.last.diasAtraso, 19);
      expect(resumo.vencido, 700);
    });

    test('anexos e comprovativos trazem cliente, data e valor', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        faturas: const [],
        faturasAnexadas: [
          {
            'id': 'a1',
            'numero_fatura': 'EXT-1',
            'valor': 150,
            'created_at': '2026-02-05',
            'clientes': {'nome': 'Ana', 'codigo_cliente': 'A-1'},
          },
          {'valor': 999, 'created_at': '2026-05-06'},
        ],
        comprovativos: [
          comprovativo(
            id: 'cp1',
            estado: 'aprovado',
            dataUpload: '2026-02-03',
            faturaAssociada: {
              'cliente_id': 'c1',
              'valor': 500,
              'numero_fatura': 'FT-1',
              'clientes': {'nome': 'Ana', 'codigo_cliente': 'A-1'},
            },
          ),
          comprovativo(
            id: 'cp2',
            estado: 'pendente',
            dataUpload: '2026-02-20',
            faturaAssociada: {'valor': 300},
          ),
        ],
      );

      expect(resumo.faturasAnexadasLista, hasLength(1));
      final anexo = resumo.faturasAnexadasLista.first;
      expect(anexo.id, 'a1');
      expect(anexo.numero, 'EXT-1');
      expect(anexo.identificacaoCliente, 'Ana (A-1)');
      expect(anexo.valor, 150);
      expect(anexo.data, DateTime(2026, 2, 5));

      expect(resumo.comprovativosLista, hasLength(2));
      final recente = resumo.comprovativosLista.first;
      expect(recente.id, 'cp2');
      expect(recente.rotuloEstado, 'Pendente');
      expect(recente.numeroFatura, '');
      expect(recente.dataUpload, DateTime(2026, 2, 20));
      final aprovado = resumo.comprovativosLista.last;
      expect(aprovado.id, 'cp1');
      expect(aprovado.identificacaoCliente, 'Ana (A-1)');
      expect(aprovado.numeroFatura, 'FT-1');
      expect(aprovado.valor, 500);
      expect(aprovado.rotuloEstado, 'Aprovado');
    });

    test('clientes trazem fatura, comprovativo e dívida do período', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        clientes: const [
          {'id': 'c2', 'nome': 'Bruno', 'ativo': false},
          {'id': 'c1', 'nome': 'Ana', 'codigo_cliente': 'A-1', 'ativo': true},
        ],
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            valor: 400,
            emissao: '2026-02-01',
            vencimento: '2026-02-10',
          ),
        ],
        comprovativos: [
          comprovativo(
            id: 'cp1',
            estado: 'aprovado',
            dataUpload: '2026-02-03',
            faturaAssociada: {'cliente_id': 'c1', 'valor': 400},
          ),
        ],
      );

      expect(resumo.clientesLista, hasLength(2));
      final ana = resumo.clientesLista.first;
      expect(ana.nome, 'Ana');
      expect(ana.identificacao, 'Ana (A-1)');
      expect(ana.ativo, isTrue);
      expect(ana.temFatura, isTrue);
      expect(ana.temComprovativo, isTrue);
      expect(ana.valorFaturado, 400);
      expect(ana.valorVencido, 400);
      expect(ana.emDivida, isTrue);

      final bruno = resumo.clientesLista.last;
      expect(bruno.nome, 'Bruno');
      expect(bruno.ativo, isFalse);
      expect(bruno.temFatura, isFalse);
      expect(bruno.temComprovativo, isFalse);
      expect(bruno.emDivida, isFalse);
    });

    test('limiteDetalhes corta as listas sem afetar os totais', () {
      final resumo = calcularResumoRelatorio(
        hoje: hoje,
        inicio: inicio,
        fim: fim,
        limiteDetalhes: 1,
        faturas: [
          fatura(
            id: 'f1',
            clienteId: 'c1',
            valor: 100,
            emissao: '2026-02-01',
            vencimento: '2026-02-05',
          ),
          fatura(
            id: 'f2',
            clienteId: 'c2',
            valor: 200,
            emissao: '2026-02-02',
            vencimento: '2026-02-06',
          ),
        ],
      );

      expect(resumo.faturasEmitidasLista, hasLength(1));
      expect(resumo.faturasVencidasLista, hasLength(1));
      expect(resumo.faturasEmitidas, 2);
      expect(resumo.faturado, 300);
      expect(resumo.faturasVencidas, 2);
      expect(resumo.vencido, 300);
    });
  });
}
