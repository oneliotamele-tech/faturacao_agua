import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/auth_recuperacao_pendente.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('recuperação de password pendente', () {
    test('começa sem pedido e guarda o email', () async {
      SharedPreferences.setMockInitialValues({});

      expect(await emailRecuperacaoPendente(), isNull);

      await guardarRecuperacaoPendente('  cliente@exemplo.mz  ');

      expect(await emailRecuperacaoPendente(), 'cliente@exemplo.mz');
    });

    test('é esquecida depois de limpar', () async {
      SharedPreferences.setMockInitialValues({});

      await guardarRecuperacaoPendente('cliente@exemplo.mz');
      await limparRecuperacaoPendente();

      expect(await emailRecuperacaoPendente(), isNull);
    });

    test('expira para não mostrar um código que já não serve', () async {
      final antigo = DateTime.now()
          .subtract(validadeRecuperacaoPendente + const Duration(minutes: 1))
          .toIso8601String();
      SharedPreferences.setMockInitialValues({
        'auth.recuperacao_email': 'cliente@exemplo.mz',
        'auth.recuperacao_inicio': antigo,
      });

      expect(await emailRecuperacaoPendente(), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth.recuperacao_email'), isNull);
      expect(prefs.getString('auth.recuperacao_inicio'), isNull);
    });

    test('ignora registos incompletos ou com datas inválidas', () async {
      SharedPreferences.setMockInitialValues({
        'auth.recuperacao_email': 'cliente@exemplo.mz',
        'auth.recuperacao_inicio': 'sem-data',
      });
      expect(await emailRecuperacaoPendente(), isNull);

      SharedPreferences.setMockInitialValues({
        'auth.recuperacao_inicio': DateTime.now().toIso8601String(),
      });
      expect(await emailRecuperacaoPendente(), isNull);
    });
  });
}
