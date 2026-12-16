import 'package:faturacao_agua/faturas_cliente.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('grupoFatura', () {
    test('fatura do sistema pendente de aprovação fica em Pendentes', () {
      expect(
        grupoFatura(
          origem: OrigemFatura.sistema,
          estado: 'pendente',
          aprovacaoEstado: 'pendente',
        ),
        GrupoFatura.pendente,
      );
    });

    test(
      'fatura do sistema rejeitada pelo administrador fica em Rejeitadas',
      () {
        expect(
          grupoFatura(
            origem: OrigemFatura.sistema,
            estado: 'pendente',
            aprovacaoEstado: 'rejeitada',
          ),
          GrupoFatura.rejeitada,
        );
      },
    );

    test('faturas do sistema contam como aprovadas, mesmo por pagar', () {
      expect(
        grupoFatura(origem: OrigemFatura.sistema, estado: 'pendente'),
        GrupoFatura.aprovada,
      );
      expect(
        grupoFatura(
          origem: OrigemFatura.sistema,
          estado: 'aguardando_confirmacao',
        ),
        GrupoFatura.aprovada,
      );
      expect(
        grupoFatura(origem: OrigemFatura.sistema, estado: 'pago'),
        GrupoFatura.aprovada,
      );
    });

    test('fatura do sistema com pagamento rejeitado fica em Rejeitadas', () {
      expect(
        grupoFatura(origem: OrigemFatura.sistema, estado: 'rejeitado'),
        GrupoFatura.rejeitada,
      );
    });

    test('fatura anexada sem decisão fica em Pendentes', () {
      expect(
        grupoFatura(origem: OrigemFatura.anexada, estado: 'pendente'),
        GrupoFatura.pendente,
      );
    });

    test('fatura anexada aprovada fica em Aprovadas', () {
      expect(
        grupoFatura(origem: OrigemFatura.anexada, estado: 'aprovada'),
        GrupoFatura.aprovada,
      );
    });

    test('fatura anexada rejeitada fica em Rejeitadas', () {
      expect(
        grupoFatura(origem: OrigemFatura.anexada, estado: 'rejeitada'),
        GrupoFatura.rejeitada,
      );
    });
  });

  group('rotuloEstadoFaturaCliente', () {
    test('descreve os estados das faturas do sistema', () {
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.sistema,
          estado: 'pendente',
        ),
        'Aguarda pagamento',
      );
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.sistema,
          estado: 'pendente',
          aprovacaoEstado: 'pendente',
        ),
        'Pendente de aprovação',
      );
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.sistema,
          estado: 'pendente',
          aprovacaoEstado: 'rejeitada',
        ),
        'Rejeitada',
      );
      expect(
        rotuloEstadoFaturaCliente(origem: OrigemFatura.sistema, estado: 'pago'),
        'Pago',
      );
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.sistema,
          estado: 'aguardando_confirmacao',
        ),
        'Aguarda confirmação do pagamento',
      );
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.sistema,
          estado: 'rejeitado',
        ),
        'Pagamento rejeitado',
      );
    });

    test('descreve os estados das faturas anexadas', () {
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.anexada,
          estado: 'pendente',
        ),
        'Pendente de aprovação',
      );
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.anexada,
          estado: 'aprovada',
        ),
        'Aprovada',
      );
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.anexada,
          estado: 'rejeitada',
        ),
        'Rejeitada',
      );
    });

    test('usa o estado original quando não é reconhecido', () {
      expect(
        rotuloEstadoFaturaCliente(
          origem: OrigemFatura.sistema,
          estado: 'em_analise',
        ),
        'em_analise',
      );
    });
  });

  group('FaturaCliente.doSistema', () {
    test('lê uma fatura criada pela leitura do contador', () {
      final fatura = FaturaCliente.doSistema({
        'id': 'fatura-1',
        'numero_fatura': 'FT 2026/1',
        'valor': 975.0,
        'consumo': 15,
        'estado': 'pendente',
        'data_emissao': '2026-12-11T09:30:00+00:00',
        'data_vencimento': '2026-12-31',
      });

      expect(fatura.origem, OrigemFatura.sistema);
      expect(fatura.grupo, GrupoFatura.aprovada);
      expect(fatura.estadoRotulo, 'Aguarda pagamento');
      expect(fatura.origemRotulo, 'Gerada pela leitura do contador');
      expect(fatura.numero, 'FT 2026/1');
      expect(fatura.valor, 975);
      expect(fatura.consumo, 15);
      expect(
        fatura.dataReferencia,
        DateTime.parse('2026-12-11T09:30:00+00:00'),
      );
      expect(fatura.vencimento, DateTime.parse('2026-12-31'));
      expect(fatura.precisaAprovacao, isFalse);
      expect(fatura.temFoto, isFalse);
      expect(fatura.podeSerPaga, isTrue);
    });

    test('lê uma fatura pendente de aprovação criada por colaborador', () {
      final fatura = FaturaCliente.doSistema({
        'id': 'fatura-colab',
        'numero_fatura': 'FT 2026/9',
        'valor': 365,
        'estado': 'pendente',
        'aprovacao_estado': 'pendente',
      });

      expect(fatura.grupo, GrupoFatura.pendente);
      expect(fatura.estadoRotulo, 'Pendente de aprovação');
      expect(fatura.precisaAprovacao, isTrue);
      expect(fatura.podeSerPaga, isFalse);
    });

    test('assume pendente quando o estado vem vazio', () {
      final fatura = FaturaCliente.doSistema({'id': 'fatura-2'});

      expect(fatura.estado, 'pendente');
      expect(fatura.grupo, GrupoFatura.aprovada);
      expect(fatura.valor, 0);
      expect(fatura.consumo, isNull);
    });
  });

  group('FaturaCliente.deAnexada', () {
    test('lê uma fatura anexada à espera de aprovação', () {
      final fatura = FaturaCliente.deAnexada({
        'id': 'anexada-1',
        'numero_fatura': 'A/2026/77',
        'valor': '365,00',
        'estado': 'PENDENTE',
        'data_vencimento': '2026-12-31',
        'foto_fatura_url': 'user/ficheiro.jpg',
        'created_at': '2026-12-12T05:00:00+00:00',
      });

      expect(fatura.origem, OrigemFatura.anexada);
      expect(fatura.estado, 'pendente');
      expect(fatura.grupo, GrupoFatura.pendente);
      expect(fatura.estadoRotulo, 'Pendente de aprovação');
      expect(fatura.origemRotulo, 'Anexada pelo cliente');
      expect(fatura.valor, 365);
      expect(fatura.consumo, isNull);
      expect(fatura.temFoto, isTrue);
      expect(fatura.fotoCaminho, 'user/ficheiro.jpg');
      expect(fatura.precisaAprovacao, isTrue);
      expect(fatura.podeSerPaga, isFalse);
      expect(
        fatura.dataReferencia,
        DateTime.parse('2026-12-12T05:00:00+00:00'),
      );
    });

    test('fatura anexada aprovada deixa de precisar de aprovação', () {
      final fatura = FaturaCliente.deAnexada({
        'id': 'anexada-2',
        'numero_fatura': 'A/2026/78',
        'valor': 500,
        'estado': 'aprovada',
      });

      expect(fatura.grupo, GrupoFatura.aprovada);
      expect(fatura.precisaAprovacao, isFalse);
    });
  });

  group('detalhes completos da fatura', () {
    test('lê a foto do contador e o cliente da fatura do sistema', () {
      final fatura = FaturaCliente.doSistema({
        'id': 'fatura-foto',
        'numero_fatura': 'FT 2026/10',
        'valor': 365,
        'consumo': 10,
        'estado': 'pendente',
        'aprovacao_estado': 'pendente',
        'leituras': {'foto_contador_url': 'user/contador.jpg'},
        'clientes': {
          'nome': 'Cliente Teste',
          'email': 'cliente@exemplo.mz',
          'codigo_cliente': 'CLI-001',
        },
      });

      expect(fatura.temFotoContador, isTrue);
      expect(fatura.fotoContadorCaminho, 'user/contador.jpg');
      expect(fatura.clienteNome, 'Cliente Teste');
      expect(fatura.clienteEmail, 'cliente@exemplo.mz');
      expect(fatura.clienteCodigo, 'CLI-001');
      expect(fatura.grupo, GrupoFatura.pendente);
    });

    test('aceita a relação leituras devolvida como lista', () {
      final fatura = FaturaCliente.doSistema({
        'id': 'fatura-lista',
        'numero_fatura': 'FT 2026/11',
        'leituras': [
          {'foto_contador_url': 'user/contador2.jpg'},
        ],
      });

      expect(fatura.temFotoContador, isTrue);
      expect(fatura.fotoContadorCaminho, 'user/contador2.jpg');
    });

    test('lê os dados do cliente da fatura anexada', () {
      final fatura = FaturaCliente.deAnexada({
        'id': 'anexada-cliente',
        'numero_fatura': 'A/2026/90',
        'valor': 500,
        'estado': 'aprovada',
        'foto_fatura_url': 'user/anexada.jpg',
        'clientes': {
          'nome': 'Cliente Anexo',
          'email': 'anexo@exemplo.mz',
          'codigo_cliente': 'CLI-090',
        },
      });

      expect(fatura.temFoto, isTrue);
      expect(fatura.temFotoContador, isFalse);
      expect(fatura.clienteNome, 'Cliente Anexo');
      expect(fatura.clienteEmail, 'anexo@exemplo.mz');
      expect(fatura.clienteCodigo, 'CLI-090');
    });
  });

  group('ordenarFaturas', () {
    test('ordena da mais recente para a mais antiga e deixa as sem data no '
        'fim', () {
      final faturas = [
        FaturaCliente.deAnexada({
          'id': 'antiga',
          'created_at': '2026-11-01T08:00:00Z',
        }),
        FaturaCliente.doSistema({
          'id': 'recente',
          'data_emissao': '2026-12-11T08:00:00Z',
        }),
        FaturaCliente.deAnexada({'id': 'sem-data'}),
      ];

      final ordenadas = ordenarFaturas(faturas);

      expect(ordenadas.map((fatura) => fatura.id), [
        'recente',
        'antiga',
        'sem-data',
      ]);
      // A lista original não é alterada.
      expect(faturas.first.id, 'antiga');
    });
  });

  group('contarFaturasPorGrupo', () {
    test('conta as faturas de cada separador', () {
      final faturas = [
        FaturaCliente.doSistema({'id': '1', 'estado': 'pendente'}),
        FaturaCliente.doSistema({'id': '2', 'estado': 'pago'}),
        FaturaCliente.deAnexada({'id': '3', 'estado': 'pendente'}),
        FaturaCliente.deAnexada({'id': '4', 'estado': 'rejeitada'}),
      ];

      expect(contarFaturasPorGrupo(faturas, GrupoFatura.pendente), 1);
      expect(contarFaturasPorGrupo(faturas, GrupoFatura.aprovada), 2);
      expect(contarFaturasPorGrupo(faturas, GrupoFatura.rejeitada), 1);
    });
  });
}
