import 'package:faturacao_agua/emails_login_guardados.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('emails de login guardados', () {
    test('começa vazio e guarda o email normalizado', () async {
      SharedPreferences.setMockInitialValues({});

      expect(await emailsLoginGuardados(), isEmpty);

      await guardarEmailLogin('  Cliente@Exemplo.MZ  ');

      expect(await emailsLoginGuardados(), ['cliente@exemplo.mz']);
    });

    test('coloca o último email no início e remove duplicados', () async {
      SharedPreferences.setMockInitialValues({});

      await guardarEmailLogin('primeiro@exemplo.mz');
      await guardarEmailLogin('segundo@exemplo.mz');
      await guardarEmailLogin('PRIMEIRO@exemplo.mz');

      expect(await emailsLoginGuardados(), [
        'primeiro@exemplo.mz',
        'segundo@exemplo.mz',
      ]);
    });

    test('mantém apenas os cinco emails mais recentes', () async {
      SharedPreferences.setMockInitialValues({});

      for (var i = 1; i <= 7; i++) {
        await guardarEmailLogin('conta$i@exemplo.mz');
      }

      expect(await emailsLoginGuardados(), [
        'conta7@exemplo.mz',
        'conta6@exemplo.mz',
        'conta5@exemplo.mz',
        'conta4@exemplo.mz',
        'conta3@exemplo.mz',
      ]);
      expect(await emailsLoginGuardados(), hasLength(maxEmailsLoginGuardados));
    });

    test('ignora valores vazios', () async {
      SharedPreferences.setMockInitialValues({
        'auth.emails_login_guardados': ['  ', 'cliente@exemplo.mz', ''],
      });

      expect(await emailsLoginGuardados(), ['cliente@exemplo.mz']);
    });
  });

  group('emailAutocompletado', () {
    const guardados = ['cliente@exemplo.mz', 'admin@exemplo.mz'];

    test('completa o email guardado enquanto se escreve', () {
      expect(emailAutocompletado('cli', guardados), 'cliente@exemplo.mz');
      expect(emailAutocompletado('admin@', guardados), 'admin@exemplo.mz');
      expect(emailAutocompletado('CLI', guardados), 'cliente@exemplo.mz');
    });

    test('não sugere quando o texto está vazio ou já completo', () {
      expect(emailAutocompletado('', guardados), isNull);
      expect(emailAutocompletado('   ', guardados), isNull);
      expect(emailAutocompletado('cliente@exemplo.mz', guardados), isNull);
    });

    test('não sugere nada quando nenhum email começa pelo texto', () {
      expect(emailAutocompletado('outro@', guardados), isNull);
      expect(emailAutocompletado('x', guardados), isNull);
    });
  });
}
