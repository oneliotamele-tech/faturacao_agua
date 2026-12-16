import 'package:faturacao_agua/ocr_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extrairNumeroContadorDeTexto', () {
    test('prefere a leitura ao número de série e à data', () {
      const texto = '''
HIDRÓMETRO
Nº Série 12345678
Leitura m3 00123,456
Data 12/05/2026
''';

      expect(extrairNumeroContadorDeTexto(texto), '123.456');
    });

    test('corrige confusões comuns do OCR (O, I, S)', () {
      expect(extrairNumeroContadorDeTexto('Leitura: O125,5 m3'), '125.5');
      expect(extrairNumeroContadorDeTexto('CONTADOR l234,5'), '1234.5');
      expect(extrairNumeroContadorDeTexto('Leitura SO28'), '5028');
    });

    test('junta grupos de dígitos separados por espaço', () {
      expect(extrairNumeroContadorDeTexto('Leitura 00123 456'), '123.456');
      expect(extrairNumeroContadorDeTexto('Contador 00123456'), '123456');
    });

    test('normaliza separador de milhares e vírgula decimal', () {
      expect(extrairNumeroContadorDeTexto('Leitura 1.284,5'), '1284.5');
    });

    test('não confunde caudal, data ou série com a leitura', () {
      expect(extrairNumeroContadorDeTexto('Data 12/05/2026'), isNull);
      expect(extrairNumeroContadorDeTexto('Nº série 12345678'), isNull);
      expect(extrairNumeroContadorDeTexto('Q3 2,5 m3/h'), isNull);
    });

    test('aceita um número isolado no mostrador', () {
      expect(extrairNumeroContadorDeTexto('0012845'), '12845');
    });

    test('mantém leituras pequenas com zeros à esquerda', () {
      expect(extrairNumeroContadorDeTexto('Contador 00075'), '75');
      expect(extrairNumeroContadorDeTexto('Leitura 00123'), '123');
    });

    test('usa a geometria para preferir o mostrador central', () {
      const linhas = [
        LinhaOcr(
          '1234',
          alturaRelativa: 0.02,
          centroXRelativo: 0.5,
          centroYRelativo: 0.05,
        ),
        LinhaOcr(
          '00456',
          alturaRelativa: 0.12,
          centroXRelativo: 0.5,
          centroYRelativo: 0.5,
        ),
      ];

      expect(extrairNumeroContadorDeOcr(linhas), '456');
    });
  });
}
