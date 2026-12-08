import 'package:frontend/utils/currency_formatter.dart';
import 'package:flutter/services.dart' show rootBundle, FontLoader;
import 'package:flutter/painting.dart' as flutter;
import 'dart:ui' as ui;

import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'package:frontend/widget/letter_head_widget.dart';

class ExportService {
  static final _khmerPattern = RegExp(r'[\u1780-\u17ff\u19e0-\u19ff]');
  static Future<void>? _khmerFontReady;

  // Flutter shapes Khmer clusters; plain PDF text does not apply the font's
  // OpenType substitutions. Rasterize only Khmer cells at print resolution.
  static Future<pw.Widget> _shapedPdfText(
    String text, {
    required double maxWidth,
    double fontSize = 10,
    bool header = false,
  }) async {
    _khmerFontReady ??= (FontLoader('ReportKhmer')
          ..addFont(rootBundle.load('fonts/NotoSansKhmer.ttf')))
        .load();
    await _khmerFontReady;
    final painter = flutter.TextPainter(
      text: flutter.TextSpan(
        text: text,
        style: flutter.TextStyle(
          fontFamily: 'ReportKhmer',
          fontSize: fontSize,
          color: header ? const ui.Color(0xffffffff) : const ui.Color(0xff000000),
          fontWeight: header ? flutter.FontWeight.bold : flutter.FontWeight.normal,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    const scale = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)..scale(scale);
    painter.paint(canvas, ui.Offset.zero);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (painter.width * scale).ceil().clamp(1, 100000),
      (painter.height * scale).ceil().clamp(1, 100000),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final result = pw.Image(
      pw.MemoryImage(bytes!.buffer.asUint8List()),
      width: painter.width,
      height: painter.height,
    );
    image.dispose();
    picture.dispose();
    painter.dispose();
    return result;
  }

  // ==========================================
  // 1. EXPORT EXCEL
  // ==========================================

  static Future<String?> exportExcel({
    required String title,
    required List<String> headers,
    required List<List<dynamic>> rows,
    List<String> notes = const [],
    LetterHeadData letterhead = defaultLetterHead,
  }) async {
    final excel = buildExcelWorkbook(
      title: title,
      headers: headers,
      rows: rows,
      notes: notes,
      letterhead: letterhead,
    );

    final bytes = excel.save();

    if (bytes == null) {
      throw Exception('Cannot generate Excel file');
    }

    return _saveFile(
      fileName: '${_safeName(title)}.xlsx',
      bytes: Uint8List.fromList(bytes),
      dialogTitle: 'Save Excel Report',
      extension: 'xlsx',
    );
  }

  static Excel buildExcelWorkbook({
    required String title,
    required List<String> headers,
    required List<List<dynamic>> rows,
    List<String> notes = const [],
    LetterHeadData letterhead = defaultLetterHead,
  }) {
    final excel = Excel.createExcel();

    final sheet = excel['Report'];
    // Excel opens the first sheet; drop the empty default sheet after
    // creating Report (delete() no-ops when only one sheet remains).
    excel.delete('Sheet1');

    // Company letterhead
    for (final row in excelLetterHeadRows(letterhead)) {
      sheet.appendRow(row.map(_cellValue).toList());
    }

    // Add title
    sheet.appendRow([TextCellValue(title)]);

    for (final note in notes) {
      sheet.appendRow([TextCellValue(note)]);
    }

    // Add headers
    sheet.appendRow(headers.map((e) => TextCellValue(e)).toList());

    // Add data
    for (final row in rows) {
      final rowIndex = sheet.maxRows;
      sheet.appendRow(row.map(_cellValue).toList());
      for (final (column, value) in row.indexed) {
        if (value is! ExportMoney) continue;
        final symbol = value.symbol.replaceAll('"', r'\"');
        final pattern = value.code == 'KHR' ? '#,##0' : '#,##0.00';
        final index = CellIndex.indexByColumnRow(columnIndex: column, rowIndex: rowIndex);
        sheet.cell(index).cellStyle = CellStyle(
          numberFormat: CustomNumericNumFormat(formatCode: '"$symbol"$pattern'),
        );
      }
    }

    return excel;
  }

  static CellValue _cellValue(dynamic value) {
    if (value is ExportMoney) return DoubleCellValue(value.amount);
    if (value is int) return IntCellValue(value);
    if (value is double) return DoubleCellValue(value);
    return TextCellValue(value?.toString() ?? '');
  }

  // ==========================================
  // 2. GENERATE PDF
  // ==========================================

  static Future<Uint8List> generatePdf({
    required String title,
    required List<String> headers,
    required List<List<dynamic>> rows,
    List<String> notes = const [],
    PdfPageFormat? pageFormat,
    LetterHeadData letterhead = defaultLetterHead,
    double? summaryTotal,
  }) async {
    final hasKhmer = _khmerPattern.hasMatch(
      [title, ...notes, ...headers, ...rows.expand((row) => row)].join(' '),
    );
    final khmerFont = hasKhmer
        ? pw.Font.ttf(await rootBundle.load('fonts/NotoSansKhmer.ttf'))
        : null;
    final pdf = pw.Document(
      theme: khmerFont == null
          ? null
          : pw.ThemeData.withFont(
              base: khmerFont,
              bold: khmerFont,
              italic: khmerFont,
              boldItalic: khmerFont,
            ),
    );
    final letterheadWidget = await buildPdfLetterHead(
      title: title,
      data: letterhead,
    );
    final contentWidth = (pageFormat ?? PdfPageFormat.a4).width - 50;
    final cellWidth = (contentWidth / (headers.isEmpty ? 1 : headers.length) - 16).clamp(20.0, contentWidth);
    final pdfHeaders = <dynamic>[
      for (final header in headers)
        if (_khmerPattern.hasMatch(header))
          await _shapedPdfText(header, maxWidth: cellWidth, header: true)
        else
          header,
    ];
    final pdfRows = <List<dynamic>>[];
    for (final row in rows) {
      final cells = <dynamic>[];
      for (final value in row) {
        final text = _pdfCellText(value);
        cells.add(_khmerPattern.hasMatch(text)
            ? await _shapedPdfText(text, maxWidth: cellWidth)
            : text);
      }
      pdfRows.add(cells);
    }
    final pdfNotes = <pw.Widget>[
      for (final note in notes)
        if (_khmerPattern.hasMatch(note))
          await _shapedPdfText(note, maxWidth: contentWidth, fontSize: 9)
        else
          pw.Text(note, style: const pw.TextStyle(fontSize: 9)),
    ];

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat ?? PdfPageFormat.a4,
        maxPages: 1000,

        margin: const pw.EdgeInsets.all(25),

        // PDF HEADER / LETTERHEAD
        header: (context) => letterheadWidget,

        // PDF FOOTER
        footer: (context) {
          return pw.Container(
            alignment: pw.Alignment.centerRight,
            margin: const pw.EdgeInsets.only(top: 15),
            child: pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          );
        },

        // PDF CONTENT
        build: (context) {
          return [
            for (final note in pdfNotes)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: note,
              ),
            pw.TableHelper.fromTextArray(
              headers: pdfHeaders,

              data: pdfRows,

              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),

              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.blueGrey800,
              ),

              cellStyle: const pw.TextStyle(fontSize: 10),

              cellAlignment: pw.Alignment.centerLeft,

              headerAlignment: pw.Alignment.centerLeft,

              cellPadding: const pw.EdgeInsets.all(8),
            ),
            if (summaryTotal != null) _buildSummary(summaryTotal),
          ];
        },
      ),
    );

    // FIX: RETURN Uint8List
    final bytes = await pdf.save();

    return Uint8List.fromList(bytes);
  }

  static String _pdfCellText(dynamic value) {
    if (value is int) return value.toString();
    if (value is double) return NumberFormat('#,##0.00').format(value);
    return value?.toString() ?? '';
  }

  // ==========================================
  // 3. EXPORT PDF
  // ==========================================

  static Future<String?> exportPdf({
    required String title,
    required List<String> headers,
    required List<List<dynamic>> rows,
    List<String> notes = const [],
    PdfPageFormat? pageFormat,
    double? summaryTotal,
  }) async {
    final bytes = await generatePdf(
      title: title,
      headers: headers,
      rows: rows,
      notes: notes,
      pageFormat: pageFormat,
      summaryTotal: summaryTotal,
    );

    return _saveFile(
      fileName: '${_safeName(title)}.pdf',
      bytes: bytes,
      dialogTitle: 'Save PDF Report',
      extension: 'pdf',
    );
  }

  // ==========================================
  // 4. PRINT PDF
  // ==========================================

  static Future<void> printPdf({
    required String title,
    required List<String> headers,
    required List<List<dynamic>> rows,
  }) async {
    final bytes = await generatePdf(title: title, headers: headers, rows: rows);

    await Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: '${_safeName(title)}.pdf',
    );
  }

  // ==========================================
  // 5. PDF PREVIEW
  // ==========================================

  static Future<void> previewPdf({
    required String title,
    required List<String> headers,
    required List<List<dynamic>> rows,
  }) async {
    final bytes = await generatePdf(title: title, headers: headers, rows: rows);

    await Printing.layoutPdf(
      onLayout: (format) async => bytes,
      name: '${_safeName(title)}.pdf',
    );
  }

  // ==========================================
  // 6. PDF TOTAL SUMMARY
  // ==========================================

  static pw.Widget _buildSummary(double total) {
    return pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Container(
        width: 320,
        margin: const pw.EdgeInsets.only(top: 10),
        child: pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
          columnWidths: const {
            0: pw.FlexColumnWidth(2),
            1: pw.FlexColumnWidth(1.3),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(
                    'Total Amount',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(
                    '\$${NumberFormat('#,##0.00').format(total)}',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // 7. SAVE FILE (desktop uses a Save As dialog)
  // ==========================================

  static Future<String?> _saveFile({
    required String fileName,
    required Uint8List bytes,
    required String dialogTitle,
    required String extension,
  }) async {
    // Mobile: saveFile writes the bytes itself and returns the saved path.
    if (Platform.isAndroid || Platform.isIOS) {
      return FilePicker.platform.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: [extension],
        bytes: bytes,
      );
    }

    // Desktop: saveFile only returns the chosen path, so write it here.
    final path = await FilePicker.platform.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: [extension],
      lockParentWindow: true,
    );
    if (path == null) return null;

    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  // ==========================================
  // 7. SAFE FILE NAME
  // ==========================================

  static String _safeName(String name) {
    return name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_').replaceAll(' ', '_');
  }
}
