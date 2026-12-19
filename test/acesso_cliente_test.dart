import 'package:faturacao_agua/acesso_cliente.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizarTelefoneLogin', () {
    test('mantém apenas os dígitos', () {
      expect(normalizarTelefoneLogin('84 123 4567'), '841234567');
      expect(normalizarTelefoneLogin('84-123-4567'), '841234567');
      expect(normalizarTelefoneLogin(' (84) 123.4567 '), '841234567');
    });

    test('remove o indicativo do país', () {
      expect(normalizarTelefoneLogin('+258 84 123 4567'), '841234567');
      expect(normalizarTelefoneLogin('00258 84 123 4567'), '841234567');
      expect(normalizarTelefoneLogin('258841234567'), '841234567');
    });

    test('não remove dígitos que façam parte do número', () {
      expect(normalizarTelefoneLogin('258123456'), '258123456');
      expect(normalizarTelefoneLogin('841234567'), '841234567');
    });

    test('devolve vazio para texto sem dígitos', () {
      expect(normalizarTelefoneLogin(null), '');
      expect(normalizarTelefoneLogin(''), '');
      expect(normalizarTelefoneLogin('abc'), '');
    });
  });

  group('validarTelefoneLogin', () {
    test('aceita números com pelo menos 9 dígitos', () {
      expect(validarTelefoneLogin('84 123 4567'), isNull);
      expect(validarTelefoneLogin('+258 84 123 4567'), isNull);
    });

    test('rejeita vazio e números curtos', () {
      expect(validarTelefoneLogin(''), isNotNull);
      expect(validarTelefoneLogin(null), isNotNull);
      expect(validarTelefoneLogin('12345'), isNotNull);
    });

    test('rejeita números com mais de 15 dígitos', () {
      expect(validarTelefoneLogin('1234567890123456'), isNotNull);
    });
  });

  group('email interno de telefone', () {
    test('constrói o email técnico a partir dos dígitos', () {
      expect(
        emailInternoTelefone('+258 84 123 4567'),
        'tel.841234567@$dominioEmailTelefone',
      );
      expect(
        emailInternoTelefone('84 123 4567'),
        'tel.841234567@telefone.faturacaoagua.mz',
      );
    });

    test('rejeita número sem dígitos', () {
      expect(() => emailInternoTelefone(''), throwsFormatException);
    });

    test('não confunde com um email', () {
      expect(pareceEmail(emailInternoTelefone('841234567')), isTrue);
    });
  });

  group('emailLoginCliente', () {
    test('mantém o email em minúsculas', () {
      expect(emailLoginCliente(' Cliente@Exemplo.MZ '), 'cliente@exemplo.mz');
    });

    test('traduz o número de telefone no email interno', () {
      expect(
        emailLoginCliente('+258 84 123 4567'),
        'tel.841234567@$dominioEmailTelefone',
      );
    });
  });

  group('pareceEmail', () {
    test('distingue email de telefone', () {
      expect(pareceEmail('cliente@exemplo.mz'), isTrue);
      expect(pareceEmail('841234567'), isFalse);
      expect(pareceEmail('+258 84 123 4567'), isFalse);
    });
  });

  group('interpretarEstadoEntradaCliente', () {
    test('lê uma conta de telefone com autorização ativa', () {
      final estado = interpretarEstadoEntradaCliente({
        'existe': true,
        'metodo_login': 'telefone',
        'alterar_password': true,
        'expira_em': '2026-12-14T10:10:00+00:00',
        'pausado': false,
      });

      expect(estado.existe, isTrue);
      expect(estado.entradaPorTelefone, isTrue);
      expect(estado.alterarPassword, isTrue);
      expect(estado.pausado, isFalse);
      expect(
        estado.expiraEm?.toUtc(),
        DateTime.utc(2026, 12, 14, 10, 10),
      );
    });

    test('trata ausência de conta como inexistente', () {
      expect(interpretarEstadoEntradaCliente({'existe': false}).existe, isFalse);
      expect(interpretarEstadoEntradaCliente(null).existe, isFalse);
      expect(interpretarEstadoEntradaCliente('erro').existe, isFalse);
    });

    test('usa valores por omissão quando faltam campos', () {
      final estado = interpretarEstadoEntradaCliente({'existe': true});
      expect(estado.existe, isTrue);
      expect(estado.metodoLogin, 'email');
      expect(estado.alterarPassword, isFalse);
      expect(estado.expiraEm, isNull);
    });
  });

  group('lerDataHoraResposta', () {
    test('lê ISO 8601 e devolve no fuso local', () {
      final lido = lerDataHoraResposta('2026-12-14T10:10:00+00:00');
      expect(lido, isNotNull);
      expect(lido!.toUtc(), DateTime.utc(2026, 12, 14, 10, 10));
    });

    test('devolve null para valores inválidos', () {
      expect(lerDataHoraResposta(null), isNull);
      expect(lerDataHoraResposta(''), isNull);
      expect(lerDataHoraResposta('ontem'), isNull);
    });
  });

  group('janela de alteração de password', () {
    final solicitada = DateTime(2026, 12, 14, 10, 0);

    test('vale 10 minutos', () {
      expect(duracaoAutorizacaoAlteracaoPassword, const Duration(minutes: 10));
      expect(
        expiraAlteracaoPasswordEm(solicitada),
        DateTime(2026, 12, 14, 10, 10),
      );
      expect(expiraAlteracaoPasswordEm(null), isNull);
    });

    test('está ativa antes de expirar', () {
      expect(
        alteracaoPasswordAtiva(
          solicitada,
          agora: DateTime(2026, 12, 14, 10, 9, 59),
        ),
        isTrue,
      );
    });

    test('deixa de estar ativa ao fim dos 10 minutos', () {
      expect(
        alteracaoPasswordAtiva(
          solicitada,
          agora: DateTime(2026, 12, 14, 10, 10),
        ),
        isFalse,
      );
      expect(
        alteracaoPasswordAtiva(
          solicitada,
          agora: DateTime(2026, 12, 14, 10, 30),
        ),
        isFalse,
      );
    });

    test('sem autorização nunca está ativa', () {
      expect(alteracaoPasswordAtiva(null), isFalse);
    });
  });
}
