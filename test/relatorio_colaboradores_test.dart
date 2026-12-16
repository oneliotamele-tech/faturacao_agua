import 'package:faturacao_agua/relatorio_colaboradores.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> perfil({
  required String id,
  required String nome,
  String role = 'colaborador',
}) {
  return {'id': id, 'nome': nome, 'role': role, 'email': '$id@agua.mz'};
}

Map<String, dynamic> leitura({
  required String id,
  required String clienteId,
  String? registadoPor,
  double consumo = 0,
  String? data,
  Map<String, dynamic>? cliente,
}) {
  return {
    'id': id,
    'cliente_id': clienteId,
    'registado_por': registadoPor,
    'consumo': consumo,
    'data_leitura': data,
    'clientes': cliente,
  };
}

Map<String, dynamic> faturaLeitura({
  required String id,
  required String leituraId,
  String? clienteId,
  double valor = 0,
  double consumo = 0,
  String? emissao,
  String numero = 'FT-2026-1',
}) {
  return {
    'id': id,
    'leitura_id': leituraId,
    'cliente_id': clienteId,
    'numero_fatura': numero,
    'valor': valor,
    'consumo': consumo,
    'data_emissao': emissao,
  };
}

Map<String, dynamic> anexada({
  String? registadoPor,
  String? clienteId,
  double valor = 0,
  String? criadoEm,
  Map<String, dynamic>? cliente,
  String numero = 'EXT-1',
}) {
  return {
    'registado_por': registadoPor,
    'cliente_id': clienteId,
    'numero_fatura': numero,
    'valor': valor,
    'created_at': criadoEm,
    'clientes': cliente,
  };
}

Map<String, dynamic> comprovativo({
  String? validadoPor,
  String? dataValidacao,
  String estado = 'aprovado',
  Map<String, dynamic>? fatura,
}) {
  return {
    'validado_por': validadoPor,
    'data_validacao': dataValidacao,
    'estado': estado,
    'faturas': fatura,
  };
}

Map<String, dynamic> pedido({
  String? solicitadoPor,
  String? criadoEm,
  String? decididoPor,
  String? decididoEm,
  String referencia = 'Registo 1',
  String entidade = 'clientes',
}) {
  return {
    'solicitado_por': solicitadoPor,
    'created_at': criadoEm,
    'decidido_por': decididoPor,
    'decidido_em': decididoEm,
    'referencia': referencia,
    'entidade': entidade,
  };
}

void main() {
  final inicio = DateTime(2026, 2, 1);
  final fim = DateTime(2026, 2, 28);
  final equipa = [
    perfil(id: 'u1', nome: 'Ana Silva'),
    perfil(id: 'u2', nome: 'Bruno Costa'),
    perfil(id: 'adm', nome: 'Carla Dias', role: 'admin'),
  ];
  final clientes = [
    {'id': 'c1', 'nome': 'João', 'codigo_cliente': 'A-1'},
    {'id': 'c2', 'nome': 'Maria', 'codigo_cliente': 'B-2'},
    {'id': 'c3', 'nome': 'Pedro', 'codigo_cliente': 'C-3'},
  ];

  group('rótulos e formatação', () {
    test('tipos de ação têm rótulos legíveis', () {
      expect(TipoAcaoEquipa.leitura.rotulo, 'Leitura registada');
      expect(TipoAcaoEquipa.aprovacao.rotulo, 'Comprovativo aprovado');
      expect(TipoAcaoEquipa.pedidoDecidido.rotulo, 'Pedido decidido');
    });

    test('formatarNumeroAtividade usa vírgula e sem zeros', () {
      expect(formatarNumeroAtividade(12), '12');
      expect(formatarNumeroAtividade(12.5), '12,5');
      expect(formatarNumeroAtividade(2.25), '2,25');
      expect(formatarNumeroAtividade(0), '0');
    });

    test('identificação do cliente inclui o código', () {
      const cliente = ClienteAtendido(
        id: 'c1',
        nome: 'João',
        codigo: 'A-1',
        acoes: 2,
      );
      expect(cliente.identificacao, 'João (A-1)');
      const semCodigo = ClienteAtendido(
        id: 'c2',
        nome: 'Maria',
        codigo: '',
        acoes: 1,
      );
      expect(semCodigo.identificacao, 'Maria');
    });
  });

  group('leituras e faturas', () {
    final relatorio = calcularRelatorioColaboradores(
      equipa: equipa,
      clientes: clientes,
      inicio: inicio,
      fim: fim,
      leituras: [
        leitura(
          id: 'l1',
          clienteId: 'c1',
          registadoPor: 'u1',
          consumo: 10,
          data: '2026-02-02',
          cliente: {'nome': 'João', 'codigo_cliente': 'A-1'},
        ),
        leitura(
          id: 'l2',
          clienteId: 'c2',
          registadoPor: 'u1',
          consumo: 5,
          data: '2026-02-05',
        ),
        leitura(
          id: 'l3',
          clienteId: 'c1',
          registadoPor: 'u1',
          consumo: 7,
          data: '2026-02-05 09:30',
        ),
        leitura(
          id: 'l4',
          clienteId: 'c3',
          registadoPor: 'u2',
          consumo: 3,
          data: '2026-02-10',
        ),
        leitura(id: 'l5', clienteId: 'c3', consumo: 9, data: '2026-02-11'),
        leitura(
          id: 'l6',
          clienteId: 'c3',
          registadoPor: 'desconhecido',
          consumo: 9,
          data: '2026-02-12',
        ),
        leitura(
          id: 'l7',
          clienteId: 'c3',
          registadoPor: 'u2',
          consumo: 4,
          data: '2026-03-02',
        ),
      ],
      faturas: [
        faturaLeitura(
          id: 'f1',
          leituraId: 'l1',
          clienteId: 'c1',
          valor: 100,
          consumo: 10,
          emissao: '2026-02-02',
        ),
        faturaLeitura(
          id: 'f2',
          leituraId: 'l2',
          clienteId: 'c2',
          valor: 50,
          consumo: 5,
          emissao: '2026-02-05',
        ),
        faturaLeitura(
          id: 'f3',
          leituraId: 'l3',
          clienteId: 'c1',
          valor: 70,
          consumo: 7,
          emissao: '2026-02-05',
        ),
        faturaLeitura(
          id: 'f4',
          leituraId: 'l4',
          clienteId: 'c3',
          valor: 30,
          consumo: 3,
          emissao: '2026-02-10',
        ),
        faturaLeitura(
          id: 'f5',
          leituraId: 'l-sem-autor',
          clienteId: 'c3',
          valor: 999,
          emissao: '2026-02-10',
        ),
      ],
    );

    test('atribui leituras e faturas ao autor da leitura', () {
      expect(relatorio.colaboradores.first.id, 'u1');
      final ana = relatorio.colaboradores.first;
      expect(ana.nome, 'Ana Silva');
      expect(ana.perfil, 'colaborador');
      expect(ana.leituras, 3);
      expect(ana.faturas, 3);
      expect(ana.valorFaturado, 220);
      expect(ana.consumoRegistado, 22);
      expect(ana.totalAcoes, 3);
      expect(ana.diasAtividade, 2);
      expect(ana.clientesAtendidos, 2);
      expect(ana.primeiraAtividade, DateTime(2026, 2, 2));
      expect(ana.ultimaAtividade, DateTime(2026, 2, 5, 9, 30));
      expect(ana.resumoAcoes, '3 leitura(s)');
    });

    test('ignora autores fora da equipa e registos fora do período', () {
      final bruno = relatorio.colaboradores.firstWhere((c) => c.id == 'u2');
      expect(bruno.leituras, 1);
      expect(bruno.faturas, 1);
      expect(bruno.valorFaturado, 30);
      expect(relatorio.totalLeituras, 4);
      expect(relatorio.totalFaturas, 4);
      expect(relatorio.valorFaturado, 250);
      expect(relatorio.totalAcoes, 4);
    });

    test('totais do período somam dias e clientes distintos', () {
      expect(relatorio.diasComAtividade, 3);
      expect(relatorio.clientesAtendidos, 3);
      expect(relatorio.colaboradoresComAtividade, 2);
      expect(relatorio.colaboradores, hasLength(3));
      expect(relatorio.maisAtivo?.id, 'u1');
      expect(relatorio.temDados, isTrue);
      expect(relatorio.mediaAcoesPorDia, closeTo(4 / 3, 0.001));
      expect(relatorio.mediaAcoesPorColaborador, 2);
    });

    test('guarda as ações mais recentes com cliente e detalhe', () {
      final ana = relatorio.colaboradores.first;
      expect(ana.ultimasAcoes, hasLength(3));
      expect(ana.ultimasAcoes.first.tipo, TipoAcaoEquipa.leitura);
      expect(ana.ultimasAcoes.first.data, DateTime(2026, 2, 5, 9, 30));
      expect(ana.ultimasAcoes.first.cliente, 'João (A-1)');
      expect(ana.ultimasAcoes.first.valor, 70);
      expect(ana.ultimasAcoes.first.detalhe, 'Fatura FT-2026-1 · 7 m³');
      expect(ana.ultimasAcoes[1].cliente, 'Maria (B-2)');
      expect(ana.ultimasAcoes[1].valor, 50);
      expect(ana.ultimasAcoes.last.cliente, 'João (A-1)');
    });
  });

  group('faturas anexadas', () {
    test('conta anexos, valor e clientes por colaborador', () {
      final relatorio = calcularRelatorioColaboradores(
        equipa: equipa,
        clientes: clientes,
        inicio: inicio,
        fim: fim,
        faturasAnexadas: [
          anexada(
            registadoPor: 'u2',
            clienteId: 'c1',
            valor: 150,
            criadoEm: '2026-02-03',
          ),
          anexada(
            registadoPor: 'u2',
            clienteId: 'c2',
            valor: 99.5,
            criadoEm: '2026-02-04',
          ),
          anexada(
            registadoPor: 'u1',
            clienteId: 'c1',
            valor: 20,
            criadoEm: '2026-02-05',
            numero: 'EXT-9',
          ),
          anexada(registadoPor: 'u1', clienteId: 'c1', valor: 70),
          anexada(
            registadoPor: 'u1',
            clienteId: 'c1',
            valor: 70,
            criadoEm: '2026-04-01',
          ),
        ],
      );

      final bruno = relatorio.colaboradores.firstWhere((c) => c.id == 'u2');
      expect(bruno.anexos, 2);
      expect(bruno.valorAnexos, 249.5);
      expect(bruno.diasAtividade, 2);
      expect(bruno.clientesAtendidos, 2);
      expect(bruno.totalAcoes, 2);

      final ana = relatorio.colaboradores.firstWhere((c) => c.id == 'u1');
      expect(ana.anexos, 1);
      expect(ana.valorAnexos, 20);
      expect(ana.ultimasAcoes.single.detalhe, 'Fatura EXT-9');

      expect(relatorio.totalAnexos, 3);
      expect(relatorio.valorAnexos, 269.5);
      expect(relatorio.totalAcoes, 3);
    });
  });

  group('comprovativos validados', () {
    test('atribui aprovações e rejeições a quem validou', () {
      final relatorio = calcularRelatorioColaboradores(
        equipa: equipa,
        clientes: clientes,
        inicio: inicio,
        fim: fim,
        comprovativos: [
          comprovativo(
            validadoPor: 'u2',
            dataValidacao: '2026-02-06',
            fatura: {
              'cliente_id': 'c1',
              'numero_fatura': 'FT-1',
              'valor': 500,
              'clientes': {'nome': 'João', 'codigo_cliente': 'A-1'},
            },
          ),
          comprovativo(
            validadoPor: 'u1',
            dataValidacao: '2026-02-07',
            estado: 'rejeitado',
            fatura: {'cliente_id': 'c2', 'numero_fatura': 'FT-2', 'valor': 300},
          ),
          comprovativo(
            validadoPor: 'u1',
            dataValidacao: '2026-02-08',
            fatura: {'cliente_id': 'c2', 'numero_fatura': 'FT-3', 'valor': 120},
          ),
          comprovativo(
            estado: 'pendente',
            fatura: {'cliente_id': 'c3', 'valor': 999},
          ),
          comprovativo(
            validadoPor: 'u2',
            dataValidacao: '2026-03-05',
            fatura: {'cliente_id': 'c3', 'valor': 999},
          ),
        ],
      );

      final ana = relatorio.colaboradores.firstWhere((c) => c.id == 'u1');
      expect(ana.aprovacoes, 1);
      expect(ana.rejeicoes, 1);
      expect(ana.validacoes, 2);
      expect(ana.valorValidado, 120);
      expect(ana.clientesAtendidos, 1);
      expect(ana.diasAtividade, 2);
      expect(
        ana.ultimasAcoes.map((acao) => acao.tipo),
        contains(TipoAcaoEquipa.rejeicao),
      );
      expect(
        ana.ultimasAcoes
            .firstWhere((acao) => acao.tipo == TipoAcaoEquipa.rejeicao)
            .detalhe,
        'Comprovativo da fatura FT-2',
      );

      final bruno = relatorio.colaboradores.firstWhere((c) => c.id == 'u2');
      expect(bruno.aprovacoes, 1);
      expect(bruno.valorValidado, 500);
      expect(bruno.clientesAtendidos, 1);

      expect(relatorio.totalValidacoes, 3);
      expect(relatorio.valorValidado, 620);
      expect(relatorio.clientesAtendidos, 2);
    });
  });

  group('pedidos', () {
    test('conta pedidos submetidos e decisões por colaborador', () {
      final relatorio = calcularRelatorioColaboradores(
        equipa: equipa,
        clientes: clientes,
        inicio: inicio,
        fim: fim,
        eliminacoes: [
          pedido(
            solicitadoPor: 'u1',
            criadoEm: '2026-02-03',
            decididoPor: 'adm',
            decididoEm: '2026-02-04',
            referencia: 'FT-9',
            entidade: 'faturas',
          ),
        ],
        alteracoes: [
          pedido(solicitadoPor: 'u1', criadoEm: '2026-02-10'),
          pedido(
            solicitadoPor: 'u2',
            criadoEm: '2026-01-20',
            decididoPor: 'adm',
            decididoEm: '2026-02-11',
            referencia: 'Maria',
          ),
        ],
      );

      final ana = relatorio.colaboradores.firstWhere((c) => c.id == 'u1');
      expect(ana.pedidosSubmetidos, 2);
      expect(ana.pedidosDecididos, 0);
      expect(ana.pedidos, 2);
      expect(ana.diasAtividade, 2);
      expect(ana.totalAcoes, 2);

      final admin = relatorio.colaboradores.firstWhere((c) => c.id == 'adm');
      expect(admin.pedidosDecididos, 2);
      expect(admin.perfil, 'admin');
      expect(admin.diasAtividade, 2);
      expect(admin.totalAcoes, 2);
      expect(admin.ultimasAcoes.first.detalhe, startsWith('Decisão · '));

      final bruno = relatorio.colaboradores.firstWhere((c) => c.id == 'u2');
      expect(bruno.pedidosSubmetidos, 0);
      expect(bruno.semAtividade, isTrue);

      expect(relatorio.totalPedidos, 4);
    });
  });

  group('filtros e limites', () {
    test('inclui ou exclui membros sem atividade', () {
      final completo = calcularRelatorioColaboradores(
        equipa: equipa,
        inicio: inicio,
        fim: fim,
      );
      expect(completo.colaboradores, hasLength(3));
      expect(completo.colaboradores.every((c) => c.semAtividade), isTrue);
      expect(completo.temDados, isFalse);
      expect(completo.maisAtivo, isNull);

      final apenasComAtividade = calcularRelatorioColaboradores(
        equipa: equipa,
        inicio: inicio,
        fim: fim,
        incluirSemAtividade: false,
      );
      expect(apenasComAtividade.colaboradores, isEmpty);
    });

    test('respeita os limites de ações e clientes guardados', () {
      final relatorio = calcularRelatorioColaboradores(
        equipa: equipa,
        clientes: clientes,
        inicio: inicio,
        fim: fim,
        limiteAcoesPorColaborador: 2,
        limiteClientesPorColaborador: 1,
        leituras: [
          leitura(
            id: 'l1',
            clienteId: 'c1',
            registadoPor: 'u1',
            consumo: 1,
            data: '2026-02-02',
          ),
          leitura(
            id: 'l2',
            clienteId: 'c2',
            registadoPor: 'u1',
            consumo: 1,
            data: '2026-02-03',
          ),
          leitura(
            id: 'l3',
            clienteId: 'c3',
            registadoPor: 'u1',
            consumo: 1,
            data: '2026-02-04',
          ),
        ],
      );

      final ana = relatorio.colaboradores.firstWhere((c) => c.id == 'u1');
      expect(ana.totalAcoes, 3);
      expect(ana.leituras, 3);
      expect(ana.ultimasAcoes, hasLength(2));
      expect(ana.clientes, hasLength(1));
      expect(ana.ultimasAcoes.first.data, DateTime(2026, 2, 4));
      expect(relatorio.clientesAtendidos, 3);
      expect(relatorio.diasComAtividade, 3);
    });
  });

  group('detalhes dos indicadores', () {
    final leituras = [
      leitura(
        id: 'l1',
        clienteId: 'c1',
        registadoPor: 'u1',
        consumo: 10,
        data: '2026-02-02',
        cliente: {'nome': 'João', 'codigo_cliente': 'A-1'},
      ),
      leitura(
        id: 'l2',
        clienteId: 'c2',
        registadoPor: 'u2',
        consumo: 5,
        data: '2026-02-02',
      ),
      leitura(
        id: 'l3',
        clienteId: 'c1',
        registadoPor: 'adm',
        consumo: 7,
        data: '2026-02-02 14:10',
      ),
      leitura(
        id: 'l4',
        clienteId: 'c3',
        registadoPor: 'u1',
        consumo: 3,
        data: '2026-02-09',
      ),
      leitura(
        id: 'l5',
        clienteId: 'c3',
        registadoPor: 'u1',
        consumo: 4,
        data: '2026-03-02',
      ),
    ];
    final faturas = [
      faturaLeitura(
        id: 'f1',
        leituraId: 'l1',
        clienteId: 'c1',
        valor: 100,
        consumo: 10,
        emissao: '2026-02-02',
        numero: 'FT-1',
      ),
      faturaLeitura(
        id: 'f2',
        leituraId: 'l2',
        clienteId: 'c2',
        valor: 50,
        consumo: 5,
        emissao: '2026-02-03',
        numero: 'FT-2',
      ),
      faturaLeitura(
        id: 'f3',
        leituraId: 'l3',
        clienteId: 'c1',
        valor: 70,
        consumo: 7,
        emissao: '2026-02-04',
        numero: 'FT-3',
      ),
      faturaLeitura(
        id: 'f4',
        leituraId: 'l4',
        clienteId: 'c3',
        valor: 30,
        consumo: 3,
        emissao: '2026-03-01',
        numero: 'FT-4',
      ),
    ];
    final comprovativos = [
      comprovativo(
        validadoPor: 'u2',
        dataValidacao: '2026-02-06',
        fatura: {
          'cliente_id': 'c1',
          'numero_fatura': 'FT-9',
          'valor': 500,
          'clientes': {'nome': 'João', 'codigo_cliente': 'A-1'},
        },
      ),
      comprovativo(
        validadoPor: 'u1',
        dataValidacao: '2026-02-07',
        estado: 'rejeitado',
        fatura: {'cliente_id': 'c2', 'numero_fatura': 'FT-8', 'valor': 300},
      ),
    ];

    final relatorio = calcularRelatorioColaboradores(
      equipa: equipa,
      clientes: clientes,
      inicio: inicio,
      fim: fim,
      leituras: leituras,
      faturas: faturas,
      comprovativos: comprovativos,
    );

    test('dias detalhados somam as ações e listam quem trabalhou', () {
      expect(relatorio.diasDetalhe, hasLength(4));
      expect(relatorio.diasComAtividade, 4);

      final maisRecente = relatorio.diasDetalhe.first;
      expect(maisRecente.dia, DateTime(2026, 2, 9));
      expect(maisRecente.acoes, 1);
      expect(maisRecente.colaboradores, ['Ana Silva']);

      // As validações de comprovativos também contam como dia de trabalho.
      expect(relatorio.diasDetalhe[1].dia, DateTime(2026, 2, 7));
      expect(relatorio.diasDetalhe[1].colaboradores, ['Ana Silva']);
      expect(relatorio.diasDetalhe[2].dia, DateTime(2026, 2, 6));
      expect(relatorio.diasDetalhe[2].colaboradores, ['Bruno Costa']);

      final diaDois = relatorio.diasDetalhe.last;
      expect(diaDois.dia, DateTime(2026, 2, 2));
      expect(diaDois.acoes, 3);
      expect(diaDois.colaboradoresTexto, 'Ana Silva, Bruno Costa, Carla Dias');
    });

    test('clientes detalhados agregam as ações da equipa', () {
      expect(relatorio.clientesDetalhe, hasLength(3));
      final joao = relatorio.clientesDetalhe.first;
      expect(joao.identificacao, 'João (A-1)');
      expect(joao.acoes, 3);
      expect(joao.colaboradoresTexto, 'Ana Silva, Bruno Costa, Carla Dias');
      expect(joao.ultimaAcao, DateTime(2026, 2, 6));
      expect(relatorio.clientesDetalhe.map((cliente) => cliente.nome), [
        'João',
        'Maria',
        'Pedro',
      ]);
      expect(relatorio.clientesDetalhe[1].acoes, 2);
      expect(relatorio.clientesDetalhe.last.acoes, 1);
    });

    test('faturas detalhadas excluem emissões fora do período', () {
      expect(relatorio.totalFaturas, 3);
      expect(relatorio.faturasDetalhe, hasLength(3));
      expect(relatorio.faturasDetalhe.map((fatura) => fatura.numero), [
        'FT-3',
        'FT-2',
        'FT-1',
      ]);

      final maisRecente = relatorio.faturasDetalhe.first;
      expect(maisRecente.data, DateTime(2026, 2, 4));
      expect(maisRecente.colaboradorId, 'adm');
      expect(maisRecente.colaboradorNome, 'Carla Dias');
      expect(maisRecente.cliente, 'João (A-1)');
      expect(maisRecente.valor, 70);
      expect(maisRecente.consumo, 7);
    });

    test('validações detalhadas indicam o estado de cada comprovativo', () {
      expect(relatorio.validacoesDetalhe, hasLength(2));

      final rejeitada = relatorio.validacoesDetalhe.first;
      expect(rejeitada.data, DateTime(2026, 2, 7));
      expect(rejeitada.colaboradorNome, 'Ana Silva');
      expect(rejeitada.aprovado, isFalse);
      expect(rejeitada.rotuloEstado, 'Rejeitado');
      expect(rejeitada.numeroFatura, 'FT-8');
      expect(rejeitada.cliente, 'Maria (B-2)');
      expect(rejeitada.valor, 300);

      final aprovada = relatorio.validacoesDetalhe.last;
      expect(aprovada.aprovado, isTrue);
      expect(aprovada.rotuloEstado, 'Aprovado');
      expect(aprovada.colaboradorNome, 'Bruno Costa');
      expect(aprovada.numeroFatura, 'FT-9');
      expect(aprovada.cliente, 'João (A-1)');
      expect(relatorio.valorValidado, 500);
    });

    test('limiteDetalhes corta as listas sem alterar os totais', () {
      final limitado = calcularRelatorioColaboradores(
        equipa: equipa,
        clientes: clientes,
        inicio: inicio,
        fim: fim,
        limiteDetalhes: 1,
        leituras: leituras,
        faturas: faturas,
        comprovativos: comprovativos,
      );

      expect(limitado.diasDetalhe, hasLength(1));
      expect(limitado.clientesDetalhe, hasLength(1));
      expect(limitado.faturasDetalhe, hasLength(1));
      expect(limitado.validacoesDetalhe, hasLength(1));
      expect(limitado.totalFaturas, relatorio.totalFaturas);
      expect(limitado.valorFaturado, relatorio.valorFaturado);
      expect(limitado.clientesAtendidos, relatorio.clientesAtendidos);
      expect(limitado.diasComAtividade, relatorio.diasComAtividade);
      expect(limitado.totalValidacoes, relatorio.totalValidacoes);
    });

    test('sem atividade as listas de detalhe ficam vazias', () {
      final vazio = calcularRelatorioColaboradores(
        equipa: equipa,
        inicio: inicio,
        fim: fim,
      );

      expect(vazio.diasDetalhe, isEmpty);
      expect(vazio.clientesDetalhe, isEmpty);
      expect(vazio.faturasDetalhe, isEmpty);
      expect(vazio.validacoesDetalhe, isEmpty);
    });
  });
}
