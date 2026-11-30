import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

Future<String?> extrairNumeroContadorIo(String imagePath) async {
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final recognizedText = await recognizer.processImage(
      InputImage.fromFilePath(imagePath),
    );
    final matches = <String>[];

    for (final block in recognizedText.blocks) {
      final numericos = RegExp(r'[\d.,]+').allMatches(block.text);
      for (final match in numericos) {
        final valor = match.group(0)!.replaceAll(',', '.');
        if (RegExp(r'^\d{3,8}(?:\.\d)?$').hasMatch(valor)) {
          matches.add(valor);
        }
      }
    }

    if (matches.isEmpty) return null;
    matches.sort(
      (a, b) =>
          b.replaceAll('.', '').length.compareTo(a.replaceAll('.', '').length),
    );
    return matches.first;
  } finally {
    recognizer.close();
  }
}
