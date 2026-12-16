/// Interpretação do texto reconhecido nas fotografias do contador.
///
/// O ML Kit devolve linhas de texto que podem incluir números de série, datas,
/// caudais, unidades e o valor do contador. Este módulo é puro para poder ser
/// testado sem câmara nem OCR nativo.
library;

/// Uma linha reconhecida pelo OCR, com a posição relativa na imagem (0 a 1).
///
/// A geometria é opcional; quando existe ajuda a preferir os números grandes
/// que aparecem na zona central do mostrador.
class LinhaOcr {
  const LinhaOcr(
    this.texto, {
    this.larguraRelativa,
    this.alturaRelativa,
    this.centroXRelativo,
    this.centroYRelativo,
  });

  final String texto;
  final double? larguraRelativa;
  final double? alturaRelativa;
  final double? centroXRelativo;
  final double? centroYRelativo;
}

/// Extrai o número do contador a partir de texto simples (uma ou várias linhas).
String? extrairNumeroContadorDeTexto(String texto) {
  final linhas = texto
      .split(RegExp(r'[\r\n]+'))
      .map((linha) => linha.trim())
      .where((linha) => linha.isNotEmpty)
      .map(LinhaOcr.new);
  return extrairNumeroContadorDeOcr(linhas);
}

/// Extrai o número mais provável do contador a partir de linhas do OCR.
String? extrairNumeroContadorDeOcr(Iterable<LinhaOcr> linhas) {
  final melhores = <String, _Candidato>{};

  for (final linha in linhas) {
    final normalizada = _normalizarLinha(linha.texto);
    if (normalizada.isEmpty) continue;

    // O contexto é lido no texto original: a normalização transforma letras
    // confundidas pelo OCR em dígitos (Q3 → 03, m3/h → 3) e apagava as
    // palavras-chave («Leitura», «Série», «m3/h») que distinguem a leitura do
    // contador de uma data, de um caudal ou de um número de série.
    final contexto = _analisarContexto(linha.texto);
    final brutos = <String>{
      ..._numerosIndividuais(normalizada),
      ..._numerosAgrupados(normalizada),
    };

    for (final bruto in brutos) {
      final numero = _interpretarNumero(bruto);
      if (numero == null) continue;
      final pontuacao = _pontuar(numero, bruto, linha, contexto);
      if (pontuacao < pontuacaoMinimaNumeroContador) continue;

      final anterior = melhores[numero.valor];
      if (anterior == null || pontuacao > anterior.pontuacao) {
        melhores[numero.valor] = _Candidato(numero.valor, pontuacao);
      }
    }
  }

  if (melhores.isEmpty) return null;

  final ordenados = melhores.values.toList()
    ..sort((a, b) {
      final porPontuacao = b.pontuacao.compareTo(a.pontuacao);
      if (porPontuacao != 0) return porPontuacao;
      return b.valor.length.compareTo(a.valor.length);
    });
  return ordenados.first.valor;
}

/// Pontuação mínima para aceitar um número como leitura do contador.
const int pontuacaoMinimaNumeroContador = 14;

class _Candidato {
  const _Candidato(this.valor, this.pontuacao);

  final String valor;
  final int pontuacao;
}

class _NumeroInterpretado {
  const _NumeroInterpretado({
    required this.valor,
    required this.inteiroOriginal,
    required this.inteiroSignificativo,
    required this.fracao,
  });

  final String valor;
  final String inteiroOriginal;
  final String inteiroSignificativo;
  final String? fracao;

  int get totalDigitosSignificativos {
    final significativos = inteiroSignificativo.length + (fracao?.length ?? 0);
    final originais = inteiroOriginal.length + (fracao?.length ?? 0);
    // Nos contadores mecânicos os zeros à esquerda fazem parte do mostrador
    // (ex.: `00075` é uma leitura válida de 75 m³).
    if (temZerosIniciais && originais <= 8 && originais > significativos) {
      return originais;
    }
    return significativos;
  }

  bool get temZerosIniciais =>
      inteiroOriginal.length > inteiroSignificativo.length;

  bool get tudoZero =>
      inteiroSignificativo == '0' &&
      (fracao == null || RegExp(r'^0+$').hasMatch(fracao!));
}

class _ContextoLinha {
  const _ContextoLinha({
    required this.leitura,
    required this.serial,
    required this.fluxoOuCalibre,
    required this.data,
  });

  final bool leitura;
  final bool serial;
  final bool fluxoOuCalibre;
  final bool data;
}

_ContextoLinha _analisarContexto(String linha) {
  final texto = _semAcentos(linha.toLowerCase());
  final fluxoOuCalibre =
      texto.contains('m3/h') ||
      texto.contains('m3h') ||
      texto.contains('l/h') ||
      texto.contains('lh');
  final leitura =
      texto.contains('leitura') ||
      texto.contains('contador') ||
      texto.contains('medidor') ||
      texto.contains('consumo') ||
      // `m3` dentro de `m3/h` é caudal, não leitura.
      (!fluxoOuCalibre && texto.contains('m3')) ||
      texto.contains('agua') ||
      texto.contains('hidrometro');
  final serial =
      texto.contains('serie') ||
      texto.contains('serial') ||
      texto.contains('fabric') ||
      texto.contains('modelo') ||
      texto.contains('qmax') ||
      texto.contains('q3') ||
      texto.contains('q 3') ||
      RegExp(r'\bdn\s*\d').hasMatch(texto) ||
      texto.contains('calibre');
  final data =
      texto.contains('data') ||
      texto.contains('hora') ||
      RegExp(r'\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}').hasMatch(texto);
  return _ContextoLinha(
    leitura: leitura,
    serial: serial,
    fluxoOuCalibre: fluxoOuCalibre,
    data: data,
  );
}

/// Normaliza confusões típicas do OCR apenas em tokens com aspeto numérico.
String _normalizarLinha(String linha) {
  final tokens = linha.trim().split(RegExp(r'\s+'));
  final normalizados = <String>[];
  for (final tokenOriginal in tokens) {
    if (tokenOriginal.isEmpty) continue;
    var token = _limparPontuacaoNasPontas(tokenOriginal);
    if (token.isEmpty) continue;

    final temDigito = RegExp(r'\d').hasMatch(token);
    final soConfusoes = token.split('').every(_mapaConfusoes.containsKey);
    if (temDigito || (soConfusoes && token.length >= 3)) {
      token = token.split('').map((c) => _mapaConfusoes[c] ?? c).join();
    }
    normalizados.add(token);
  }
  return normalizados.join(' ').trim();
}

String _limparPontuacaoNasPontas(String token) {
  final inicio = RegExp(r'^[^\dOoQDIl|!SsBbZzg°]+').firstMatch(token)?.end ?? 0;
  final fim =
      RegExp(r'[^\dOoQDIl|!SsBbZzg°]+$').firstMatch(token)?.start ??
      token.length;
  if (inicio >= fim) return '';
  return token.substring(inicio, fim);
}

const Map<String, String> _mapaConfusoes = {
  'O': '0',
  'o': '0',
  'Q': '0',
  'D': '0',
  '°': '0',
  'I': '1',
  'l': '1',
  '|': '1',
  '!': '1',
  'S': '5',
  's': '5',
  'B': '8',
  'Z': '2',
  'z': '2',
  'g': '9',
};

Iterable<String> _numerosIndividuais(String linha) sync* {
  final regex = RegExp(r'\d+(?:[.,]\d+)*');
  for (final match in regex.allMatches(linha)) {
    final valor = match.group(0);
    if (valor != null && valor.isNotEmpty) yield valor;
  }
}

/// Junta grupos de dígitos separados apenas por espaços, por exemplo
/// `00123 456`, que em contadores mecânicos costuma representar `123,456`.
Iterable<String> _numerosAgrupados(String linha) sync* {
  final regex = RegExp(
    r'(?<![\d.,])(\d{1,5}(?:[ \t]+\d{1,4}){1,2})(?:[.,](\d{1,3}))?(?![\d.,])',
  );
  for (final match in regex.allMatches(linha)) {
    final grupos = match.group(1);
    if (grupos == null) continue;
    final fracao = match.group(2);
    final partes = grupos.split(RegExp(r'[ \t]+'));
    if (partes.length < 2) continue;

    final soDigitos = partes.every((parte) => RegExp(r'^\d+$').hasMatch(parte));
    if (!soDigitos) continue;

    if (fracao != null) {
      yield '${partes.join()},$fracao';
      continue;
    }

    // Ex.: 00123 456 → 00123,456 (5 dígitos inteiros + 3 casas fraccionárias).
    final ultima = partes.last;
    final anteriores = partes.sublist(0, partes.length - 1).join();
    final total = anteriores.length + ultima.length;
    if (ultima.isNotEmpty &&
        ultima.length <= 3 &&
        anteriores.length >= 4 &&
        anteriores.length <= 5 &&
        total >= 6) {
      yield '$anteriores,$ultima';
    } else {
      yield partes.join();
    }
  }
}

_NumeroInterpretado? _interpretarNumero(String bruto) {
  var texto = bruto.trim();
  if (texto.isEmpty) return null;

  // Remove espaços entre grupos (ex.: "00123 456").
  if (texto.contains(RegExp(r'\s'))) {
    final partes = texto.split(RegExp(r'\s+'));
    final ultima = partes.last;
    final temSeparadorNaUltima = ultima.contains(',') || ultima.contains('.');
    if (temSeparadorNaUltima) {
      texto = partes.join();
    } else {
      final todasNumericas = partes.every(
        (parte) => RegExp(r'^\d+$').hasMatch(parte),
      );
      if (!todasNumericas) return null;
      final ultimaParte = partes.last;
      final anteriores = partes.sublist(0, partes.length - 1).join();
      final total = anteriores.length + ultimaParte.length;
      if (partes.length >= 2 &&
          ultimaParte.isNotEmpty &&
          ultimaParte.length <= 3 &&
          anteriores.length >= 4 &&
          anteriores.length <= 5 &&
          total >= 6) {
        return _construirNumero(anteriores, ultimaParte);
      }
      texto = partes.join();
    }
  }

  final separadores = RegExp(r'[.,]');
  final correspondencias = separadores.allMatches(texto).toList();
  if (correspondencias.isEmpty) {
    if (!RegExp(r'^\d+$').hasMatch(texto)) return null;
    return _construirNumero(texto, null);
  }

  // Se houver vários separadores, tratamos o último como decimal e os
  // anteriores como separadores de milhares (ou ruído do OCR).
  final posUltimo = correspondencias.last.start;
  final inteiro = texto
      .substring(0, posUltimo)
      .replaceAll(RegExp(r'[.,\s]'), '');
  final fracao = texto
      .substring(posUltimo + 1)
      .replaceAll(RegExp(r'[.,\s]'), '');
  if (inteiro.isEmpty || fracao.isEmpty) return null;
  if (inteiro.length > 8 || fracao.length > 3) return null;
  return _construirNumero(inteiro, fracao);
}

_NumeroInterpretado? _construirNumero(String inteiro, String? fracao) {
  if (inteiro.isEmpty || !RegExp(r'^\d+$').hasMatch(inteiro)) return null;
  if (fracao != null && !RegExp(r'^\d+$').hasMatch(fracao)) return null;

  final significativo = inteiro.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final fracaoLimpa = fracao?.replaceFirst(RegExp(r'0+$'), '').trim();
  final fracaoFinal = fracaoLimpa == null || fracaoLimpa.isEmpty
      ? null
      : fracaoLimpa;

  final valor = fracaoFinal == null
      ? significativo
      : '$significativo.$fracaoFinal';
  return _NumeroInterpretado(
    valor: valor,
    inteiroOriginal: inteiro,
    inteiroSignificativo: significativo,
    fracao: fracaoFinal,
  );
}

int _pontuar(
  _NumeroInterpretado numero,
  String bruto,
  LinhaOcr linha,
  _ContextoLinha contexto,
) {
  final total = numero.totalDigitosSignificativos;
  final inteiro = numero.inteiroSignificativo.length;
  final fracao = numero.fracao?.length ?? 0;

  if (total < 3 || total > 10) return -100;
  if (inteiro < 1 || inteiro > 8) return -100;

  var inteiroParaPontuar = inteiro;
  if (numero.temZerosIniciais &&
      inteiro < 4 &&
      numero.inteiroOriginal.length <= 6) {
    inteiroParaPontuar = numero.inteiroOriginal.length;
  }

  var pontuacao = 0;

  if (total >= 4 && total <= 8) {
    pontuacao += 24;
  } else if (total == 3) {
    pontuacao += 10;
  } else if (total > 8) {
    pontuacao -= (total - 8) * 12;
  }

  if (inteiroParaPontuar >= 4 && inteiroParaPontuar <= 6) {
    pontuacao += 18;
  } else if (inteiroParaPontuar == 3) {
    pontuacao += 8;
  } else if (inteiroParaPontuar == 7) {
    pontuacao += 4;
  } else if (inteiroParaPontuar > 7) {
    pontuacao -= 25;
  } else {
    pontuacao -= 8;
  }

  if (fracao > 0) pontuacao += 3;
  if (numero.temZerosIniciais && numero.inteiroOriginal.length <= 8) {
    pontuacao += 4;
  }
  if (numero.tudoZero) pontuacao -= 18;

  if (contexto.leitura) pontuacao += 26;
  if (contexto.serial) pontuacao -= 65;
  if (contexto.fluxoOuCalibre) pontuacao -= 70;
  if (contexto.data) pontuacao -= 40;

  // Um ano no meio de uma data não é a leitura do contador.
  final ano = int.tryParse(bruto.replaceAll(RegExp(r'[^\d]'), ''));
  if (contexto.data && ano != null && ano >= 1900 && ano <= 2100) {
    pontuacao -= 70;
  }
  if (RegExp('/${RegExp.escape(bruto)}\\b').hasMatch(linha.texto)) {
    pontuacao -= 60;
  }

  if (linha.centroYRelativo != null) {
    final cy = linha.centroYRelativo!;
    pontuacao += cy >= 0.18 && cy <= 0.88 ? 8 : -8;
  }
  if (linha.centroXRelativo != null) {
    final cx = linha.centroXRelativo!;
    pontuacao += cx >= 0.12 && cx <= 0.88 ? 3 : -3;
  }
  if (linha.alturaRelativa != null) {
    final altura = linha.alturaRelativa!.clamp(0.0, 0.25);
    pontuacao += (altura * 140).round().clamp(0, 28);
  }

  // Um número isolado na linha, sem letras à volta, é mais provável ser a
  // leitura do que um número no meio de uma frase.
  if (RegExp(r'^[\d\s.,]+$').hasMatch(linha.texto.trim())) pontuacao += 5;

  return pontuacao;
}

String _semAcentos(String texto) {
  const mapa = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
  };
  final buffer = StringBuffer();
  for (final caractere in texto.split('')) {
    buffer.write(mapa[caractere] ?? caractere);
  }
  return buffer.toString();
}
