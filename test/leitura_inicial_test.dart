import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/leitura_inicial.dart';

void main() {
  group('interpretarLeituraInicial', () {
    test('aceita inteiros e vírgula decimal', () {
      expect(interpretarLeituraInicial('120'), 120);
      expect(interpretarLeituraInicial(' 120,5 '), 120.5);
      expect(interpretarLeituraInicial('0'), 0);
    });

    test('devolve null para campo vazio ou valor inválido', () {
      expect(interpretarLeituraInicial(null), isNull);
      expect(interpretarLeituraInicial('   '), isNull);
      expect(interpretarLeituraInicial('abc'), isNull);
      expect(interpretarLeituraInicial('-5'), isNull);
      expect(interpretarLeituraInicial('1.2.3'), isNull);
    });
  });

  group('validarLeituraInicial', () {
    test('campo opcional aceita ficar vazio', () {
      expect(validarLeituraInicial(''), isNull);
      expect(validarLeituraInicial(null), isNull);
    });

    test('campo obrigatório exige um valor', () {
      expect(validarLeituraInicial('', obrigatoria: true), isNotNull);
      expect(validarLeituraInicial('   ', obrigatoria: true), isNotNull);
      expect(validarLeituraInicial('0', obrigatoria: true), isNull);
    });

    test('rejeita valores inválidos mesmo quando opcional', () {
      expect(validarLeituraInicial('abc'), isNotNull);
      expect(validarLeituraInicial('-1'), isNotNull);
    });
  });

  group('lerLeituraInicial', () {
    test('aceita números e texto com vírgula', () {
      expect(lerLeituraInicial(120), 120);
      expect(lerLeituraInicial(120.5), 120.5);
      expect(lerLeituraInicial('120,5'), 120.5);
      expect(lerLeituraInicial('0'), 0);
    });

    test('devolve null para valores ausentes ou inválidos', () {
      expect(lerLeituraInicial(null), isNull);
      expect(lerLeituraInicial(''), isNull);
      expect(lerLeituraInicial(-1), isNull);
      expect(lerLeituraInicial(double.nan), isNull);
    });
  });

  group('formatarLeituraInicial', () {
    test('remove zeros decimais desnecessários', () {
      expect(formatarLeituraInicial(null), '');
      expect(formatarLeituraInicial(120), '120');
      expect(formatarLeituraInicial(120.5), '120,5');
      expect(formatarLeituraInicial(120.05), '120,05');
    });
  });
}
