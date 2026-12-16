import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/auth_dois_passos.dart';
import 'package:faturacao_agua/auth_recovery.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('verificação de acesso pendente', () {
    test('começa desligada e liga-se ao marcar', () async {
      SharedPreferences.setMockInitialValues({});

      expect(await existeVerificacaoPendente(), isFalse);

      await marcarVerificacaoPendente();

      expect(await existeVerificacaoPendente(), isTrue);
    });

    test('é esquecida depois de limpar', () async {
      SharedPreferences.setMockInitialValues({});

      await marcarVerificacaoPendente();
      await limparVerificacaoPendente();

      expect(await existeVerificacaoPendente(), isFalse);
    });

    test('expira para não bloquear logins futuros com password', () async {
      final antigo = DateTime.now()
          .subtract(validadeVerificacaoPendente + const Duration(minutes: 1))
          .toIso8601String();
      SharedPreferences.setMockInitialValues({
        'auth.verificacao_pendente': antigo,
      });

      expect(await existeVerificacaoPendente(), isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth.verificacao_pendente'), isNull);
    });

    test('ignora datas inválidas guardadas no dispositivo', () async {
      SharedPreferences.setMockInitialValues({
        'auth.verificacao_pendente': 'sem-data',
      });

      expect(await existeVerificacaoPendente(), isFalse);
    });
  });

  group('verificarCodigoDeAcesso', () {
    test('rejeita texto vazio antes de contactar o Supabase', () {
      expect(
        () => verificarCodigoDeAcesso(email: 'a@b.com', texto: '   '),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'mensagem',
            contains('6 dígitos'),
          ),
        ),
      );
    });

    test('o link do email de confirmação é reconhecido como magiclink', () {
      final dados = lerDadosRecuperacao(
        'https://projeto.supabase.co/auth/v1/verify?token=abc123'
        '&type=magiclink&redirect_to=io.supabase.faturacaoagua%3A%2F%2F'
        'login-callback%2F',
      );

      expect(dados, isNotNull);
      expect(dados!.tipo, OtpType.magiclink);
      expect(dados.temDados, isTrue);
    });
  });
}
