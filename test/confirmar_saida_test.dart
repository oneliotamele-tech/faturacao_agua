import 'package:faturacao_agua/confirmar_saida.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('pede confirmação e devolve true apenas ao escolher Sair', (
    tester,
  ) async {
    bool? resultado;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  resultado = await confirmarSaida(context);
                },
                child: const Text('Terminar'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Terminar'));
    await tester.pumpAndSettle();
    expect(find.text('Terminar sessão?'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(resultado, isFalse);

    await tester.tap(find.text('Terminar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair'));
    await tester.pumpAndSettle();
    expect(resultado, isTrue);
  });
}
