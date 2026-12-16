import 'package:faturacao_agua/tarifa_agua.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('calcularLeitura', () {
    test('aplica o preço por m³ da regra do operador (65,00 MZN)', () {
      final calculo = calcularLeitura(leituraAnterior: 10, leituraAtual: 25);

      expect(calculo, isNotNull);
      expect(calculo!.consumo, 15);
      expect(calculo.valorConsumo, 975);
      expect(calculo.valorFatura, 975);
      expect(calculo.minimoAplicado, isFalse);
      expect(calculo.valorFaturaFormatado, '975,00 MZN');
      expect(calculo.consumoFormatado, '15 m³');
    });

    test('usa o valor mínimo quando o consumo dá menos de 365,00 MZN', () {
      final calculo = calcularLeitura(leituraAnterior: 0, leituraAtual: 2);

      expect(calculo!.consumo, 2);
      expect(calculo.valorConsumo, 130);
      expect(calculo.valorFatura, 365);
      expect(calculo.minimoAplicado, isTrue);
      expect(calculo.diferencaDoMinimo, 235);
    });

    test('mantém o valor do consumo quando é igual ao mínimo', () {
      const tarifa = TarifaAgua(precoPorM3: 100, valorMinimo: 365);
      final calculo = calcularLeitura(
        leituraAnterior: 0,
        leituraAtual: 3.65,
        tarifa: tarifa,
      );

      expect(calculo!.valorConsumo, 365);
      expect(calculo.valorFatura, 365);
      expect(calculo.minimoAplicado, isFalse);
    });

    test('cobra o mínimo mesmo sem consumo', () {
      final calculo = calcularLeitura(leituraAnterior: 12, leituraAtual: 12);

      expect(calculo!.consumo, 0);
      expect(calculo.valorConsumo, 0);
      expect(calculo.valorFatura, 365);
      expect(calculo.minimoAplicado, isTrue);
    });

    test('arredonda o consumo e o valor aos cêntimos', () {
      final calculo = calcularLeitura(leituraAnterior: 10, leituraAtual: 10.33);

      expect(calculo!.consumo, 0.33);
      expect(calculo.valorConsumo, 21.45);
      expect(calculo.valorFatura, 365);
    });

    test('aceita uma tarifa diferente da padrão', () {
      const tarifa = TarifaAgua(precoPorM3: 70, valorMinimo: 400);
      final calculo = calcularLeitura(
        leituraAnterior: 100,
        leituraAtual: 110,
        tarifa: tarifa,
      );

      expect(calculo!.consumo, 10);
      expect(calculo.valorConsumo, 700);
      expect(calculo.valorFatura, 700);
    });

    test('recusa leituras inválidas', () {
      expect(calcularLeitura(leituraAnterior: 25, leituraAtual: 10), isNull);
      expect(calcularLeitura(leituraAnterior: 0, leituraAtual: -1), isNull);
      expect(calcularLeitura(leituraAnterior: -5, leituraAtual: 0), isNull);
      expect(
        calcularLeitura(leituraAnterior: 0, leituraAtual: double.nan),
        isNull,
      );
    });
  });

  group('validarLeituras', () {
    test('avisa quando a leitura atual é inferior à anterior', () {
      final erro = validarLeituras(leituraAnterior: 25, leituraAtual: 10);

      expect(erro, contains('não pode ser inferior'));
      expect(erro, contains('10 m³'));
      expect(erro, contains('25 m³'));
    });

    test('aceita leituras válidas e a ausência de leitura anterior', () {
      expect(validarLeituras(leituraAnterior: 10, leituraAtual: 25), isNull);
      expect(validarLeituras(leituraAnterior: null, leituraAtual: 25), isNull);
      expect(validarLeituras(leituraAnterior: 10, leituraAtual: null), isNull);
    });

    test('recusa leituras negativas', () {
      expect(
        validarLeituras(leituraAnterior: 0, leituraAtual: -3),
        'A leitura não pode ser negativa.',
      );
    });
  });

  group('TarifaAgua', () {
    test('a tarifa padrão é 65,00 MZN por m³ com mínimo de 365,00 MZN', () {
      expect(TarifaAgua.padrao.precoPorM3, 65);
      expect(TarifaAgua.padrao.valorMinimo, 365);
      expect(TarifaAgua.padrao.precoFormatado, '65,00 MZN');
      expect(TarifaAgua.padrao.minimoFormatado, '365,00 MZN');
      expect(TarifaAgua.padrao.configurada, isFalse);
    });

    test('lê a resposta da RPC com números em texto', () {
      final tarifa = TarifaAgua.deResposta({
        'id': 'abc',
        'nome': 'Tarifa 2026',
        'preco_por_m3': '65.50',
        'valor_minimo': '365.00',
        'vigente_desde': '2026-01-01',
        'configurada': true,
      });

      expect(tarifa.id, 'abc');
      expect(tarifa.nome, 'Tarifa 2026');
      expect(tarifa.precoPorM3, 65.5);
      expect(tarifa.valorMinimo, 365);
      expect(tarifa.vigenteDesde?.year, 2026);
      expect(tarifa.configurada, isTrue);
    });

    test('usa o mínimo padrão quando a coluna ainda não existe', () {
      final tarifa = TarifaAgua.deResposta({
        'nome': 'Tarifa antiga',
        'preco_por_m3': 65,
      });

      expect(tarifa.valorMinimo, 365);
      expect(tarifa.configurada, isFalse);
    });
  });

  group('formatação', () {
    test('formata meticais com vírgula decimal', () {
      expect(formatarMzn(975), '975,00 MZN');
      expect(formatarMzn(65.5), '65,50 MZN');
      expect(formatarMzn(0), '0,00 MZN');
    });

    test('formata leituras em m³ sem zeros desnecessários', () {
      expect(formatarMetrosCubicos(15), '15 m³');
      expect(formatarMetrosCubicos(12.5), '12,5 m³');
      expect(formatarMetrosCubicos(12.05), '12,05 m³');
      expect(formatarMetrosCubicos(0), '0 m³');
    });
  });
}
