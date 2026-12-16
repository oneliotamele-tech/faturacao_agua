import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/password_policy.dart';

void main() {
  group('validarNovaPassword', () {
    test('aceita maiúsculas, minúsculas, números e símbolos', () {
      expect(validarNovaPassword('Agua@2026'), isNull);
    });

    test('exige o tamanho mínimo', () {
      expect(
        validarNovaPassword('A@1bc'),
        'A password deve ter pelo menos 6 caracteres.',
      );
    });

    test('rejeita quando falta algum tipo de carácter obrigatório', () {
      expect(
        validarNovaPassword('aguas@2026'),
        'Inclua letras maiúsculas e minúsculas, um número e um símbolo.',
      );
      expect(
        validarNovaPassword('AguaDoce@'),
        'Inclua letras maiúsculas e minúsculas, um número e um símbolo.',
      );
      expect(
        validarNovaPassword('AguaDoce2026'),
        'Inclua letras maiúsculas e minúsculas, um número e um símbolo.',
      );
    });

    test('a confirmação tem de coincidir com a password', () {
      expect(
        validarConfirmacaoNovaPassword('Agua@2026', ''),
        'Confirme a nova password.',
      );
      expect(
        validarConfirmacaoNovaPassword('Agua@2026', 'Agua@2027'),
        'As passwords não coincidem.',
      );
      expect(validarConfirmacaoNovaPassword('Agua@2026', 'Agua@2026'), isNull);
    });
  });
}
