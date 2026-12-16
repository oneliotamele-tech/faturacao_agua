import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const _allowedImageExtensions = <String>{
  'jpg',
  'jpeg',
  'png',
  'heic',
  'heif',
  'webp',
};

/// Extensão segura para objetos de imagem enviados para o Storage.
///
/// O nome original pode não ter extensão (ex.: câmara web / blob), por isso
/// usamos `jpg` como fallback em vez de criar caminhos sem extensão.
String imageFileExtension(String originalName) {
  final ponto = originalName.lastIndexOf('.');
  if (ponto < 0 || ponto == originalName.length - 1) return 'jpg';

  final extensao = originalName.substring(ponto + 1).toLowerCase();
  return _allowedImageExtensions.contains(extensao) ? extensao : 'jpg';
}

/// MIME type alinhado com as restrições de `allowed_mime_types` dos buckets.
String imageMimeType(String originalName) {
  return switch (imageFileExtension(originalName)) {
    'png' => 'image/png',
    'heic' => 'image/heic',
    'heif' => 'image/heif',
    'webp' => 'image/webp',
    _ => 'image/jpeg',
  };
}

const maxOperationalImageBytes = 50 * 1024 * 1024;

Future<int> tamanhoImagemBytes(XFile image) async {
  if (kIsWeb) return (await image.readAsBytes()).length;
  return File(image.path).length();
}

Future<void> validarUploadOperacional(String bucket, int tamanhoBytes) async {
  await Supabase.instance.client.rpc(
    'validar_upload_operacional',
    params: {'p_bucket': bucket, 'p_tamanho_bytes': tamanhoBytes},
  );
}

String mensagemErroUpload(Object error) {
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' ||
        error.message.contains('Could not find the function')) {
      return 'Aplique a migração 202612104000_validate_operational_upload.sql '
          'no Supabase e tente novamente.';
    }
    return error.message;
  }

  final detalhe = error.toString();
  if (detalhe.contains('PGRST202') ||
      detalhe.contains('Could not find the function')) {
    return 'Aplique a migração 202612104000_validate_operational_upload.sql '
        'no Supabase e tente novamente.';
  }
  if (detalhe.contains('P0001') || detalhe.contains('DatabaseError')) {
    return 'O servidor recusou o ficheiro. Confirme se a empresa está ativa, '
        'se ainda tem espaço no limite de 1 GB e se a imagem não excede 50 MB. '
        'Detalhe técnico: $detalhe';
  }
  return detalhe;
}

FileOptions imageUploadOptions(String originalName) {
  return FileOptions(contentType: imageMimeType(originalName), upsert: false);
}

/// Recupera uma fotografia cujo resultado se perdeu enquanto a câmara estava
/// aberta.
///
/// No Android, quando o sistema destrói a atividade para libertar memória
/// (telemóveis com pouca RAM), a app reinicia e o `pickImage` nunca devolve a
/// foto. O `image_picker` guarda-a temporariamente e permite recuperá-la aqui;
/// deve ser chamado ao abrir os ecrãs que tiram fotografias.
Future<XFile?> recuperarFotoPerdida(ImagePicker picker) async {
  if (kIsWeb) return null;
  try {
    final perdida = await picker.retrieveLostData();
    if (perdida.isEmpty) return null;
    final ficheiros = perdida.files;
    if (ficheiros != null && ficheiros.isNotEmpty) return ficheiros.first;
    return perdida.file;
  } catch (_) {
    // Sem dados perdidos (ou plataforma sem suporte): não é um erro para o
    // utilizador, que pode simplesmente tirar outra fotografia.
    return null;
  }
}

/// Envia um documento de adesão (BI ou contrato) para o bucket `documentos`.
///
/// O caminho segue a convenção já usada pelo formulário público
/// (`adesoes/<uuid>.<ext>`), que é a única pasta onde a policy
/// `documentos_insert_adesao` permite escrita de `anon`/`authenticated`.
///
/// Devolve o caminho a gravar em `solicitacoes_adesao.documento_url`.
Future<String> uploadDocumentoAdesao(XFile documento) async {
  final supabase = Supabase.instance.client;
  final caminho =
      'adesoes/${const Uuid().v4()}.${imageFileExtension(documento.name)}';
  final opcoes = imageUploadOptions(documento.name);

  if (kIsWeb) {
    final bytes = await documento.readAsBytes();
    await supabase.storage
        .from('documentos')
        .uploadBinary(caminho, bytes, fileOptions: opcoes);
  } else {
    await supabase.storage
        .from('documentos')
        .upload(caminho, File(documento.path), fileOptions: opcoes);
  }

  return caminho;
}
