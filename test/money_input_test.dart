import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/money_input.dart';

void main() {
  group('parseMznAmount', () {
    test('accepts integers and decimal commas', () {
      expect(parseMznAmount('100'), 100);
      expect(parseMznAmount('100,50'), 100.5);
    });

    test('accepts common thousands separators and MZN suffix', () {
      expect(parseMznAmount('1.000,50 MZN'), 1000.5);
      expect(parseMznAmount('1,000.50'), 1000.5);
      expect(parseMznAmount('1.000'), 1000);
    });

    test('ignores accidental quote characters around the amount', () {
      expect(parseMznAmount('`100'), 100);
      expect(parseMznAmount("'100'"), 100);
    });

    test('rejects invalid and negative amounts', () {
      expect(parseMznAmount('abc'), isNull);
      expect(parseMznAmount('-100'), isNull);
      expect(parseMznAmount('100,999'), isNull);
    });
  });
}
