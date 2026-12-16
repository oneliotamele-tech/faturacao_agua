import 'package:flutter_test/flutter_test.dart';
import 'package:faturacao_agua/editar_registo_dialog.dart';

void main() {
  group('AlteracaoDados', () {
    test('só inclui a leitura inicial quando solicitado', () {
      const dados = AlteracaoDados(
        nome: 'Ana',
        email: 'ana@exemplo.mz',
        telefone: '',
        endereco: '',
        motivo: '',
        leituraInicial: 125.5,
      );

      expect(dados.paraMapa(), isNot(contains('leitura_inicial')));
      expect(
        dados.paraMapa(incluirLeituraInicial: true),
        containsPair('leitura_inicial', 125.5),
      );
    });

    test('não inclui leitura inicial quando não foi alterada', () {
      const dados = AlteracaoDados(
        nome: 'Ana',
        email: 'ana@exemplo.mz',
        telefone: '',
        endereco: '',
        motivo: '',
      );

      expect(
        dados.paraMapa(incluirLeituraInicial: true),
        isNot(contains('leitura_inicial')),
      );
    });
  });
}
