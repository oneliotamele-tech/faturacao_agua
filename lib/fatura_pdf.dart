/// Geração do PDF da fatura, partilhada pelos painéis do administrador,
/// colaborador e cliente.
///
/// Os textos chegam já formatados (moeda, datas, consumo) para o mesmo
/// documento sair igual em qualquer dashboard. O ficheiro é entregue ao
/// utilizador com `file_saver` (download no browser, diálogo de guardar no
/// Android).
library;

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Dados de uma fatura necessários para desenhar o PDF.
class DadosPdfFatura {
  const DadosPdfFatura({
    required this.numero,
    required this.valorFormatado,
    this.cliente,
    this.email,
    this.codigoCliente,
    this.consumo,
    this.dataRotulo = 'Data de emissão',
    this.data,
    this.vencimento,
    this.estado,
    this.origem,
  });

  /// Número da fatura (ex.: `FT-2026/001`).
  final String numero;

  /// Valor já formatado em meticais (ex.: `975,00 MZN`).
  final String valorFormatado;
  final String? cliente;
  final String? email;
  final String? codigoCliente;

  /// Consumo já formatado (ex.: `15 m³`).
  final String? consumo;

  /// Nome do campo de data: `Data de emissão` ou `Data de registo`.
  final String dataRotulo;
  final String? data;
  final String? vencimento;

  /// Estado legível (ex.: `Aprovada`, `Aguarda pagamento`).
  final String? estado;

  /// Origem legível (ex.: `Gerada pela leitura do contador`).
  final String? origem;
}

bool _temTexto(String? valor) => (valor ?? '').trim().isNotEmpty;

/// Desenha o PDF de uma fatura e devolve os bytes prontos a guardar.
Future<Uint8List> construirPdfFatura(DadosPdfFatura dados) async {
  final numero = _temTexto(dados.numero) ? dados.numero.trim() : '—';
  final documento = pw.Document();
  documento.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'FATURA DE ÁGUA',
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text('N.º $numero'),
          pw.Divider(),
          pw.Text('Cliente: ${dados.cliente ?? 'Cliente'}'),
          if (_temTexto(dados.email)) pw.Text('Email: ${dados.email}'),
          if (_temTexto(dados.codigoCliente))
            pw.Text('Código do cliente: ${dados.codigoCliente}'),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: const ['Descrição', 'Consumo', 'Valor'],
            data: [
              [
                'Serviço de abastecimento de água',
                _temTexto(dados.consumo) ? dados.consumo!.trim() : '—',
                dados.valorFormatado,
              ],
            ],
          ),
          pw.SizedBox(height: 20),
          if (dados.data != null) pw.Text('${dados.dataRotulo}: ${dados.data}'),
          if (dados.vencimento != null)
            pw.Text('Data de vencimento: ${dados.vencimento}'),
          if (_temTexto(dados.estado)) pw.Text('Estado: ${dados.estado}'),
          if (_temTexto(dados.origem)) pw.Text('Origem: ${dados.origem}'),
          pw.Spacer(),
          pw.Divider(),
          pw.Text(
            'Documento gerado eletronicamente pela aplicação de faturação de água.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    ),
  );
  return Uint8List.fromList(await documento.save());
}

/// Nome do ficheiro PDF de uma fatura, sem caracteres proibidos.
String nomeFicheiroPdfFatura(String numero) {
  final limpo = numero.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return 'fatura_${limpo.isEmpty ? 'fatura' : limpo}';
}

/// Gera o PDF da fatura e entrega-o ao utilizador.
///
/// Devolve `false` quando o utilizador cancela o diálogo de guardar (Android);
/// nas restantes plataformas o ficheiro é transferido de imediato e devolve
/// `true`.
Future<bool> guardarPdfFatura(DadosPdfFatura dados) async {
  final bytes = await construirPdfFatura(dados);
  final nome = nomeFicheiroPdfFatura(dados.numero);
  final saver = FileSaver.instance;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final caminho = await saver.saveAs(
      name: nome,
      bytes: bytes,
      fileExtension: 'pdf',
      mimeType: MimeType.pdf,
    );
    return caminho != null;
  }

  await saver.saveFile(
    name: nome,
    bytes: bytes,
    fileExtension: 'pdf',
    mimeType: MimeType.pdf,
  );
  return true;
}
