import 'package:flutter/foundation.dart';

import 'ocr_service_io.dart'
    if (dart.library.io) 'ocr_service_io.dart'
    if (dart.library.js_interop) 'ocr_service_web.dart';

Future<String?> extrairNumeroContador(String imagePath) {
  if (kIsWeb) {
    return Future.value(null);
  }
  return extrairNumeroContadorIo(imagePath);
}
