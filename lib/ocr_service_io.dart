import 'dart:io';
import 'dart:isolate';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;

import 'ocr_parser.dart';

/// Lê o número do contador na fotografia.
///
/// Primeiro tenta uma versão melhorada da imagem (orientação corrigida, cinza
/// e contraste) e, se não encontrar um número plausível, repete sobre o
/// ficheiro original. A escolha do número é feita por [ocr_parser.dart], que
/// penaliza números de série, datas e caudais e prefere os dígitos do
/// mostrador.
///
/// O trabalho pesado de decodificar, melhorar e voltar a codificar a imagem
/// corre num isolate próprio ([Isolate.run]): feito na thread da interface
/// deixava a aplicação congelada enquanto o utilizador esperava pelo OCR.
Future<String?> extrairNumeroContadorIo(String imagePath) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  File? melhoradaTemp;
  try {
    final original = File(imagePath);
    if (!await original.exists()) return null;

    final preparada = await _prepararImagemEmSegundoPlano(imagePath);
    if (preparada != null) {
      melhoradaTemp = File(
        '${Directory.systemTemp.path}'
        '/ocr_contador_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await melhoradaTemp.writeAsBytes(preparada.bytes, flush: true);
      try {
        final valor = await _reconhecerLinhas(
          recognizer,
          melhoradaTemp.path,
          larguraImagem: preparada.largura,
          alturaImagem: preparada.altura,
        );
        if (valor != null) return valor;
      } catch (_) {
        // Se a versão melhorada falhar, tentamos a fotografia original.
      }
    }

    try {
      return await _reconhecerLinhas(recognizer, imagePath);
    } catch (_) {
      return null;
    }
  } finally {
    recognizer.close();
    if (melhoradaTemp != null) {
      try {
        if (await melhoradaTemp.exists()) await melhoradaTemp.delete();
      } catch (_) {
        // Ficheiro temporário: se não for possível apagar, não bloqueia o OCR.
      }
    }
  }
}

class _ImagemPreparada {
  const _ImagemPreparada({
    required this.bytes,
    required this.largura,
    required this.altura,
  });

  final List<int> bytes;
  final int largura;
  final int altura;
}

/// Corre [_prepararImagem] fora da thread da interface.
///
/// Só o caminho do ficheiro atravessa o isolate; a imagem lida, tratada e
/// recodificada volta como bytes. Se o isolate não estiver disponível, o
/// tratamento é feito na mesma para o OCR não falhar.
Future<_ImagemPreparada?> _prepararImagemEmSegundoPlano(String caminho) async {
  try {
    return await Isolate.run(() => _prepararImagem(File(caminho)));
  } catch (_) {
    return _prepararImagem(File(caminho));
  }
}

Future<_ImagemPreparada?> _prepararImagem(File ficheiro) async {
  try {
    final decodificada = img.decodeImage(await ficheiro.readAsBytes());
    if (decodificada == null) return null;

    var imagem = img.bakeOrientation(decodificada);
    if (imagem.width < 900) {
      imagem = img.copyResize(
        imagem,
        width: 1200,
        interpolation: img.Interpolation.cubic,
      );
    }

    imagem = img.grayscale(imagem);
    imagem = img.adjustColor(imagem, contrast: 1.45, brightness: 1.03);
    final bytes = img.encodeJpg(imagem, quality: 92);
    return _ImagemPreparada(
      bytes: bytes,
      largura: imagem.width,
      altura: imagem.height,
    );
  } catch (_) {
    return null;
  }
}

Future<String?> _reconhecerLinhas(
  TextRecognizer recognizer,
  String caminho, {
  int? larguraImagem,
  int? alturaImagem,
}) async {
  final recognizedText = await recognizer.processImage(
    InputImage.fromFilePath(caminho),
  );

  final linhas = <LinhaOcr>[];
  for (final bloco in recognizedText.blocks) {
    for (final linha in bloco.lines) {
      final caixa = linha.boundingBox;
      linhas.add(
        LinhaOcr(
          linha.text,
          larguraRelativa: larguraImagem == null || larguraImagem == 0
              ? null
              : caixa.width / larguraImagem,
          alturaRelativa: alturaImagem == null || alturaImagem == 0
              ? null
              : caixa.height / alturaImagem,
          centroXRelativo: larguraImagem == null || larguraImagem == 0
              ? null
              : caixa.center.dx / larguraImagem,
          centroYRelativo: alturaImagem == null || alturaImagem == 0
              ? null
              : caixa.center.dy / alturaImagem,
        ),
      );
    }
  }
  return extrairNumeroContadorDeOcr(linhas);
}
