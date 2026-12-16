import 'package:faturacao_agua/separadores_faturas.dart';
import 'package:faturacao_agua/tema_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget appComDetalhe(DetalheFatura detalhe) {
    return MaterialApp(
      theme: temaDaApp(),
      home: Scaffold(body: CartaoDetalhesFatura(detalhe: detalhe)),
    );
  }

  DetalheFatura detalheBase({required String estado}) {
    return DetalheFatura(
      numero: 'FT-2026/001',
      estadoRotulo: estado,
      corEstado: CoresApp.sucesso,
      valorFormatado: 'MTn 1.250,00',
      cliente: 'Cliente Teste',
      email: 'cliente@exemplo.mz',
      codigoCliente: 'CLI-001',
      consumo: '25 m³',
      dataReferencia: '13/12/2026 10:00',
      vencimento: '31/12/2026',
      origem: 'Gerada pela leitura do contador',
      fotoContadorDisponivel: true,
      aoVerFotoContador: () {},
      acoes: const [TextButton(onPressed: null, child: Text('Aprovar'))],
    );
  }

  testWidgets('mostra os mesmos detalhes em qualquer estado', (tester) async {
    for (final estado in ['Pendente de aprovação', 'Aprovada', 'Rejeitada']) {
      await tester.pumpWidget(appComDetalhe(detalheBase(estado: estado)));

      expect(find.text('Fatura FT-2026/001'), findsOneWidget);
      expect(find.text(estado.toUpperCase()), findsOneWidget);
      expect(find.text('MTn 1.250,00'), findsOneWidget);
      expect(find.text('Cliente Teste'), findsOneWidget);
      expect(find.text('cliente@exemplo.mz'), findsOneWidget);
      expect(find.text('CLI-001'), findsOneWidget);
      expect(find.text('25 m³'), findsOneWidget);
      expect(find.text('13/12/2026 10:00'), findsOneWidget);
      expect(find.text('31/12/2026'), findsOneWidget);
      expect(find.text('Foto do contador'), findsOneWidget);
      expect(find.text('Aprovar'), findsOneWidget);
    }
  });

  testWidgets('mostra o botão da imagem da fatura quando existe', (
    tester,
  ) async {
    var abriu = false;
    await tester.pumpWidget(
      appComDetalhe(
        DetalheFatura(
          numero: 'A/2026/01',
          estadoRotulo: 'Aprovada',
          corEstado: CoresApp.sucesso,
          valorFormatado: 'MTn 500,00',
          fotoFaturaDisponivel: true,
          aoVerFotoFatura: () => abriu = true,
        ),
      ),
    );

    await tester.tap(find.text('Ver fatura'));
    expect(abriu, isTrue);
  });
}
