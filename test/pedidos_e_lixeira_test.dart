import 'package:faturacao_agua/pedidos_e_lixeira.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('formatação', () {
    test('formatarDataHora devolve travessão sem data válida', () {
      expect(formatarDataHora(null), '—');
      expect(formatarDataHora('não é uma data'), '—');
    });

    test('formatarDataHora usa dd/MM/yyyy HH:mm', () {
      expect(formatarDataHora(DateTime(2026, 3, 9, 7, 5)), '09/03/2026 07:05');
    });

    test('rótulos legíveis para perfis, entidades e estados', () {
      expect(rotuloPerfil('admin'), 'Administrador');
      expect(rotuloPerfil('Colaborador'), 'Colaborador');
      expect(rotuloPerfil('client'), 'Cliente');
      expect(rotuloPerfil('programador'), 'Programador');
      expect(rotuloPerfil(null), 'Desconhecido');

      expect(rotuloEntidade('faturas'), 'Fatura');
      expect(rotuloEntidade('profiles'), 'Conta');
      expect(rotuloEntidade('empresas'), 'Empresa');
      expect(rotuloEntidade('desconhecida'), 'desconhecida');

      expect(rotuloEstadoPedido('PENDENTE'), 'Pendente');
      expect(rotuloEstadoPedido('aplicado'), 'Aprovado');
      expect(rotuloEstadoPedido('rejeitada'), 'Rejeitado');
      expect(rotuloEstadoPedido('na_lixeira'), 'Na lixeira');
      expect(rotuloEstadoPedido(''), '—');
    });
  });

  group('validade da lixeira', () {
    final agora = DateTime(2026, 12, 2, 10);
    final daquiA10Dias = agora.add(const Duration(days: 10));

    test('o prazo de recuperação é de 30 dias', () {
      expect(validadeLixeira.inDays, 30);
    });

    test('conta os dias restantes', () {
      expect(diasRestantesNaLixeira(daquiA10Dias, agora: agora), 10);
    });

    test('considera expirado o que já passou do prazo', () {
      final expirado = agora.subtract(const Duration(days: 1));

      expect(diasRestantesNaLixeira(expirado, agora: agora), 0);
      expect(lixeiraExpirada(expirado, agora: agora), isTrue);
      expect(lixeiraExpirada(daquiA10Dias, agora: agora), isFalse);
    });

    test('sem data de expiração conta como expirado', () {
      expect(lixeiraExpirada(null), isTrue);
      expect(diasRestantesNaLixeira(null), 0);
      expect(validadeLixeiraTexto(null), '—');
    });

    test('texto da validade conforme os dias que faltam', () {
      expect(
        validadeLixeiraTexto(daquiA10Dias, agora: agora),
        'Expira em 10 dias',
      );
      expect(
        validadeLixeiraTexto(agora.add(const Duration(days: 1)), agora: agora),
        'Expira amanhã',
      );
      expect(validadeLixeiraTexto(agora, agora: agora), 'Prazo terminado');
    });
  });

  group('compararAlteracoes', () {
    test('ignora campos iguais e vazios', () {
      final diferencas = compararAlteracoes(
        {'nome': 'Ana', 'telefone': '84', 'role': 'client'},
        {'nome': 'Ana', 'telefone': '', 'role': 'client', 'endereco': ' '},
      );

      expect(diferencas, isEmpty);
    });

    test('um perfil novo aparece como Desconhecido → Cliente', () {
      final diferencas = compararAlteracoes(
        {'nome': 'Ana'},
        {'nome': 'Ana', 'role': 'client'},
      );

      expect(diferencas.single.key, 'Perfil');
      expect(diferencas.single.value, 'Desconhecido → Cliente');
    });

    test('mostra antes → depois com rótulos', () {
      final diferencas = compararAlteracoes(
        {'nome': 'Ana', 'role': 'client'},
        {'nome': 'Ana Silva', 'role': 'colaborador'},
      );

      expect(diferencas.length, 2);
      expect(diferencas.first.key, 'Nome');
      expect(diferencas.first.value, 'Ana → Ana Silva');
      expect(diferencas.last.key, 'Perfil');
      expect(diferencas.last.value, 'Cliente → Colaborador');
    });

    test('valores antigos ausentes aparecem como travessão', () {
      final diferencas = compararAlteracoes(null, {'endereco': 'Rua 1'});

      expect(diferencas.single.key, 'Endereço');
      expect(diferencas.single.value, '— → Rua 1');
    });

    test('sem dados novos não há diferenças', () {
      expect(compararAlteracoes({'nome': 'Ana'}, null), isEmpty);
      expect(compararAlteracoes({'nome': 'Ana'}, {}), isEmpty);
    });

    test('mostra a alteração da leitura inicial em m³', () {
      final diferencas = compararAlteracoes(
        {'leitura_inicial': 100},
        {'leitura_inicial': 125.5},
      );

      expect(diferencas.single.key, 'Leitura inicial (m³)');
      expect(diferencas.single.value, '100 → 125,5');
    });

    test('leitura inicial em falta aparece como travessão', () {
      final diferencas = compararAlteracoes(null, {'leitura_inicial': 80});

      expect(diferencas.single.key, 'Leitura inicial (m³)');
      expect(diferencas.single.value, '— → 80');
    });
  });

  group('consolidarPedidos', () {
    final adesoes = <Map<String, dynamic>>[
      {
        'id': 'a1',
        'nome': 'Joana',
        'email': 'joana@exemplo.mz',
        'tipo_conta': 'colaborador',
        'estado': 'pendente',
        'created_at': '2026-12-01T09:00:00Z',
      },
    ];
    final edicoes = <Map<String, dynamic>>[
      {
        'id': 'e1',
        'entidade': 'clientes',
        'referencia': 'Cliente 0007',
        'estado': 'aprovado',
        'solicitante_role': 'colaborador',
        'solicitante_nome': 'Rui',
        'solicitante_email': 'rui@exemplo.mz',
        'created_at': '2026-12-02T08:00:00Z',
        'decidido_em': '2026-12-02T09:30:00Z',
        'decidido_por': 'admin-1',
        'dados_antigos': {'nome': 'Ana', 'telefone': '84'},
        'dados_novos': {'nome': 'Ana Silva', 'telefone': '84'},
      },
    ];
    final eliminacoes = <Map<String, dynamic>>[
      {
        'id': 'x1',
        'entidade': 'faturas',
        'referencia': 'Fatura 12/2026',
        'estado': 'rejeitada',
        'solicitante_nome': 'Paulo',
        'created_at': '2026-11-30T08:00:00Z',
      },
    ];

    test('junta os três tipos e ordena do mais recente para o mais antigo', () {
      final pedidos = consolidarPedidos(
        adesoes: adesoes,
        edicoes: edicoes,
        eliminacoes: eliminacoes,
        nomesPorId: {'admin-1': 'Admin Chefe'},
      );

      expect(pedidos.length, 3);
      expect(pedidos.map((pedido) => pedido.categoria).toList(), [
        CategoriaPedido.edicao,
        CategoriaPedido.adesao,
        CategoriaPedido.eliminacao,
      ]);
    });

    test('um pedido de edição aprovado mostra o decisor e as diferenças', () {
      final pedido = consolidarPedidos(
        edicoes: edicoes,
        nomesPorId: {'admin-1': 'Admin Chefe'},
      ).single;

      expect(pedido.pendente, isFalse);
      expect(pedido.entidade, 'pedidos_alteracao');
      expect(pedido.tipoAcao, 'Edição de cliente');
      expect(pedido.perfilSolicitante, 'Colaborador');
      expect(pedido.nomeSolicitante, 'Rui');
      expect(pedido.quemTerminou, 'Admin Chefe');
      expect(pedido.iniciadoTexto, isNot('—'));
      expect(pedido.alteracoesPropostas.single.key, 'Nome');
    });

    test('um pedido de adesão pendente fica por decidir', () {
      final pedido = consolidarPedidos(adesoes: adesoes).single;

      expect(pedido.pendente, isTrue);
      expect(pedido.tipoAcao, 'Adesão de colaborador');
      expect(pedido.referencia, 'Joana');
      expect(pedido.quemTerminou, 'Por decidir');
      expect(pedido.concluidoTexto, 'Por decidir');
      expect(pedido.alteracoesPropostas, isEmpty);
    });

    test('um pedido de cliente que entra por telefone é identificado', () {
      final pedido = consolidarPedidos(
        adesoes: [
          {
            'id': 'a2',
            'nome': 'Carlos',
            'email': '',
            'telefone': '84 123 4567',
            'tipo_conta': 'client',
            'metodo_login': 'telefone',
            'estado': 'pendente',
            'created_at': '2026-12-03T09:00:00Z',
          },
        ],
      ).single;

      expect(pedido.tipoAcao, 'Adesão de cliente · entrada por telefone');
      expect(pedido.referencia, 'Carlos');
    });

    test('a eliminação usa o rótulo da entidade', () {
      final pedido = consolidarPedidos(eliminacoes: eliminacoes).single;

      expect(pedido.categoria, CategoriaPedido.eliminacao);
      expect(pedido.tipoAcao, 'Eliminação de fatura');
      expect(pedido.referencia, 'Fatura 12/2026');
      expect(pedido.estado, 'rejeitada');
    });

    test('sem pedidos devolve uma lista vazia', () {
      expect(consolidarPedidos(), isEmpty);
    });
  });

  group('ItemLixeira', () {
    test('lê uma linha ainda recuperável', () {
      final item = ItemLixeira.deLinha({
        'id': 'l1',
        'entidade': 'faturas',
        'referencia': 'Fatura 12/2026',
        'estado': 'na_lixeira',
        'eliminado_em': '2026-12-01T10:00:00Z',
        'expira_em': '2030-12-31T10:00:00Z',
        'eliminado_por_nome': 'Admin Chefe',
        'motivo': 'Duplicada',
      });

      expect(item.id, 'l1');
      expect(item.tipoTexto, 'Fatura');
      expect(item.naLixeira, isTrue);
      expect(item.podeRestaurar, isTrue);
      expect(item.motivo, 'Duplicada');
      expect(item.eliminadoTexto, contains('Admin Chefe'));
      expect(item.validadeTexto, startsWith('Expira em'));
    });

    test('sem referência usa o rótulo da entidade', () {
      final item = ItemLixeira.deLinha({
        'id': 'l2',
        'entidade': 'leituras',
        'estado': 'na_lixeira',
      });

      expect(item.referencia, 'Leitura');
      expect(item.podeRestaurar, isFalse);
      expect(item.validadeTexto, '—');
    });

    test('um item já restaurado não volta a ser restaurável', () {
      final item = ItemLixeira.deLinha({
        'id': 'l3',
        'entidade': 'clientes',
        'estado': 'restaurado',
        'restaurado_em': '2026-12-02T10:00:00Z',
      });

      expect(item.naLixeira, isFalse);
      expect(item.podeRestaurar, isFalse);
      expect(item.validadeTexto, 'Restaurado');
      expect(item.motivo, isNull);
    });
  });

  group('mensagemErroPedido', () {
    test('explica que falta aplicar a migração', () {
      final mensagem = mensagemErroPedido(
        const PostgrestException(
          message:
              'Could not find the function public.enviar_para_lixeira '
              'in the schema cache',
          code: 'PGRST202',
        ),
      );

      expect(
        mensagem,
        contains('202612021000_pedidos_alteracao_e_lixeira.sql'),
      );
    });

    test('mantém as mensagens de erro do Postgres', () {
      final mensagem = mensagemErroPedido(
        const PostgrestException(
          message: 'Apenas administradores podem apagar registos.',
        ),
      );

      expect(mensagem, 'Apenas administradores podem apagar registos.');
    });

    test('mensagem genérica quando o erro não tem texto', () {
      expect(
        mensagemErroPedido(const PostgrestException(message: '   ')),
        'Não foi possível concluir a operação.',
      );
    });

    test('remove o prefixo Exception de erros comuns', () {
      expect(mensagemErroPedido(Exception('falhou')), 'falhou');
    });
  });
}
