import 'package:faturacao_agua/faturas_cliente.dart';
import 'package:faturacao_agua/separadores_faturas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('gruposSeparadoresFaturas', () {
    test('usa a mesma ordem em todos os dashboards', () {
      expect(gruposSeparadoresFaturas, [
        GrupoFatura.pendente,
        GrupoFatura.aprovada,
        GrupoFatura.rejeitada,
      ]);
    });
  });

  group('tituloSeparadorFaturas', () {
    test('mostra a contagem quando há faturas', () {
      expect(tituloSeparadorFaturas('Pendentes', 3), 'Pendentes (3)');
      expect(tituloSeparadorFaturas('Aprovadas', 1), 'Aprovadas (1)');
    });

    test('esconde a contagem quando o separador está vazio', () {
      expect(tituloSeparadorFaturas('Rejeitadas', 0), 'Rejeitadas');
    });
  });
}
