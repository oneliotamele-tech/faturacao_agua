import 'package:faturacao_agua/fatura_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('nomeFicheiroPdfFatura', () {
    test('troca os caracteres proibidos por underscore', () {
      expect(nomeFicheiroPdfFatura('FT-2026/001'), 'fatura_FT-2026_001');
    });

    test('usa o nome genérico quando a fatura não tem número', () {
      expect(nomeFicheiroPdfFatura('  '), 'fatura_fatura');
    });
  });

  group('construirPdfFatura', () {
    test('gera um PDF com os dados da fatura', () async {
      final bytes = await construirPdfFatura(
        const DadosPdfFatura(
          numero: 'FT-2026/001',
          cliente: 'Cliente Teste',
          email: 'cliente@exemplo.mz',
          codigoCliente: 'CLI-001',
          consumo: '15 m³',
          valorFormatado: '975,00 MZN',
          data: '13/12/2026 10:00',
          vencimento: '31/12/2026',
          estado: 'Aguarda pagamento',
          origem: 'Gerada pela leitura do contador',
        ),
      );

      expect(bytes.length, greaterThan(100));
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });
}
