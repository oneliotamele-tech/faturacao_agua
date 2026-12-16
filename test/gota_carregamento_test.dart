import 'package:faturacao_agua/gota_carregamento.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('desenha a gota e a mensagem em vez do spinner redondo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: GotaCarregamento(mensagem: 'A carregar faturas...'),
          ),
        ),
      ),
    );

    expect(find.byType(GotaCarregamento), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('A carregar faturas...'), findsOneWidget);

    // A animação enche e esvazia em ciclo; deixar correr uns frames garante
    // que o CustomPainter não rebenta em nenhum nível da gota.
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 900));

    // Remove a gota do ecrã para parar o AnimationController (ticker) antes
    // de o teste terminar.
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  });

  testWidgets('funciona sem mensagem e com um tamanho personalizado', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: GotaCarregamento(tamanho: 40))),
      ),
    );

    final gota = tester.getSize(find.byType(GotaCarregamento));
    expect(gota.height, 40);
    expect(gota.width, closeTo(40 * 5 / 6, 0.01));
    expect(find.byType(Text), findsNothing);

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
  });
}
