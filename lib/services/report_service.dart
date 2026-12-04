import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'api_service.dart';

/// Datos de un reporte de ventas ya calculados.
class SalesReport {
  final DateTime start;
  final DateTime end;
  final List<Map> sales; // todas (incluye anuladas)

  SalesReport(this.start, this.end, this.sales);

  static bool isVoided(Map s) =>
      ['11', '13'].contains('${s['state_type_id']}') ||
      '${s['state_type_description']}'.toLowerCase().contains('anula');

  List<Map> get valid => sales.where((s) => !isVoided(s)).toList();
  List<Map> get voided => sales.where(isVoided).toList();

  static double sumOf(Iterable<Map> l) =>
      l.fold(0.0, (t, s) => t + ApiClient.toDouble(s['total']));

  Iterable<Map> ofType(String id) =>
      valid.where((s) => '${s['document_type_id']}' == id);

  /// Total neto: ventas válidas menos notas de crédito.
  double get total =>
      sumOf(valid.where((s) => s['document_type_id'] != '07')) -
      sumOf(ofType('07'));

  int get count => valid.where((s) => s['document_type_id'] != '07').length;

  /// (etiqueta, código, cantidad, total)
  List<(String, String, int, double)> get byType => [
        for (final t in const [
          ('Facturas', '01'),
          ('Boletas', '03'),
          ('Notas de venta', '80'),
          ('Notas de crédito', '07'),
        ])
          (t.$1, t.$2, ofType(t.$2).length, sumOf(ofType(t.$2))),
      ];

  /// Ventas por día (yyyy-mm-dd → total), útil para períodos largos.
  Map<String, double> get byDay {
    final m = <String, double>{};
    for (final s in valid) {
      final d = '${s['date_of_issue']}';
      final sign = s['document_type_id'] == '07' ? -1 : 1;
      m[d] = (m[d] ?? 0) + sign * ApiClient.toDouble(s['total']);
    }
    final keys = m.keys.toList()..sort();
    return {for (final k in keys) k: m[k]!};
  }

  String get periodLabel {
    String f(DateTime d) => d.toIso8601String().substring(0, 10);
    return start == end ? f(start) : '${f(start)} al ${f(end)}';
  }

  String get fileSuffix {
    String f(DateTime d) => d.toIso8601String().substring(0, 10);
    return start == end ? f(start) : '${f(start)}_${f(end)}';
  }
}

/// Reportes: cálculo, exportación a PDF/Excel y envío por WhatsApp.
class ReportService {
  static String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);
  static String _m(double v) => 'S/ ${v.toStringAsFixed(2)}';

  static Future<SalesReport> load(DateTime start, DateTime end) async {
    final list = await ApiService.getSalesHistory(
        startDate: _ymd(start), endDate: _ymd(end));
    return SalesReport(
        start, end, (list is List ? list : []).whereType<Map>().toList());
  }

  static Future<Map> _company() async {
    final raw =
        (await SharedPreferences.getInstance()).getString('session_data');
    try {
      final c = raw == null ? null : (jsonDecode(raw) as Map)['company'];
      return c is Map ? c : {};
    } catch (_) {
      return {};
    }
  }

  /// Resumen corto en texto para WhatsApp.
  static String summaryText(SalesReport r, {String company = ''}) {
    final b = StringBuffer()
      ..writeln('*Reporte de ventas${company.isEmpty ? '' : ' - $company'}*')
      ..writeln('Periodo: ${r.periodLabel}')
      ..writeln('')
      ..writeln('*Total vendido: ${_m(r.total)}*')
      ..writeln('Comprobantes: ${r.count}');
    for (final t in r.byType) {
      if (t.$3 > 0) b.writeln('• ${t.$1}: ${t.$3} = ${_m(t.$4)}');
    }
    if (r.voided.isNotEmpty) {
      b.writeln('• Anulados: ${r.voided.length} (${_m(SalesReport.sumOf(r.voided))})');
    }
    return b.toString();
  }

  static Future<Uint8List> buildPdf(SalesReport r) async {
    final c = await _company();
    final name = '${c['trade_name'] ?? c['name'] ?? ''}';
    final ruc = '${c['number'] ?? c['ruc'] ?? ''}';
    final doc = pw.Document();
    final small = const pw.TextStyle(fontSize: 8);
    final bold = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      header: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(name.isEmpty ? 'Reporte de ventas' : name,
              style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          if (ruc.isNotEmpty) pw.Text('RUC $ruc', style: small),
          pw.SizedBox(height: 4),
          pw.Text('Reporte de ventas  ·  ${r.periodLabel}',
              style: const pw.TextStyle(fontSize: 11)),
          pw.Divider(),
        ],
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
            'Generado ${DateTime.now().toString().substring(0, 16)}  ·  '
            'Página ${ctx.pageNumber} de ${ctx.pagesCount}',
            style: small),
      ),
      build: (_) => [
        pw.Row(children: [
          _pdfBox('Total vendido', _m(r.total)),
          pw.SizedBox(width: 8),
          _pdfBox('Comprobantes', '${r.count}'),
          pw.SizedBox(width: 8),
          _pdfBox('Anulados', '${r.voided.length}'),
        ]),
        pw.SizedBox(height: 12),
        pw.Text('Resumen por tipo', style: bold),
        pw.SizedBox(height: 4),
        pw.TableHelper.fromTextArray(
          headers: ['Tipo', 'Cantidad', 'Total'],
          data: [
            for (final t in r.byType) [t.$1, '${t.$3}', _m(t.$4)],
          ],
          headerStyle: bold,
          cellStyle: small,
          cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight},
        ),
        if (r.byDay.length > 1) ...[
          pw.SizedBox(height: 12),
          pw.Text('Ventas por día', style: bold),
          pw.SizedBox(height: 4),
          pw.TableHelper.fromTextArray(
            headers: ['Fecha', 'Total'],
            data: [for (final e in r.byDay.entries) [e.key, _m(e.value)]],
            headerStyle: bold,
            cellStyle: small,
            cellAlignments: {1: pw.Alignment.centerRight},
          ),
        ],
        pw.SizedBox(height: 12),
        pw.Text('Detalle de comprobantes', style: bold),
        pw.SizedBox(height: 4),
        pw.TableHelper.fromTextArray(
          headers: ['Fecha', 'Tipo', 'Número', 'Cliente', 'Estado', 'Total'],
          data: [
            for (final s in r.sales)
              [
                '${s['date_of_issue']}',
                '${s['type_label']}',
                '${s['number']}',
                '${s['customer_name']}',
                '${s['state_type_description']}',
                _m(ApiClient.toDouble(s['total'])),
              ],
          ],
          headerStyle: bold,
          cellStyle: small,
          columnWidths: {
            3: const pw.FlexColumnWidth(3),
            4: const pw.FlexColumnWidth(1.6),
          },
          cellAlignments: {5: pw.Alignment.centerRight},
        ),
      ],
    ));
    return doc.save();
  }

  static pw.Widget _pdfBox(String label, String value) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey400),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(label, style: const pw.TextStyle(fontSize: 8)),
              pw.Text(value,
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold)),
            ],
          ),
        ),
      );

  static Future<Uint8List> buildExcel(SalesReport r) async {
    final book = xl.Excel.createExcel();
    const detail = 'Comprobantes';
    const summary = 'Resumen';
    book.rename('Sheet1', detail);

    xl.TextCellValue t(String v) => xl.TextCellValue(v);
    xl.DoubleCellValue d(double v) =>
        xl.DoubleCellValue(double.parse(v.toStringAsFixed(2)));

    book.appendRow(detail, [
      t('Fecha'), t('Hora'), t('Tipo'), t('Número'), t('Cliente'),
      t('Doc. cliente'), t('Estado'), t('Total'),
    ]);
    for (final s in r.sales) {
      book.appendRow(detail, [
        t('${s['date_of_issue']}'),
        t('${s['time_of_issue']}'),
        t('${s['type_label']}'),
        t('${s['number']}'),
        t('${s['customer_name']}'),
        t('${s['customer_number']}'),
        t('${s['state_type_description']}'),
        d(ApiClient.toDouble(s['total'])),
      ]);
    }

    book.appendRow(summary, [t('Periodo'), t(r.periodLabel)]);
    book.appendRow(summary, [t('Total vendido'), d(r.total)]);
    book.appendRow(summary, [t('Comprobantes'), d(r.count.toDouble())]);
    book.appendRow(summary, [t('Anulados'), d(r.voided.length.toDouble())]);
    book.appendRow(summary, []);
    book.appendRow(summary, [t('Tipo'), t('Cantidad'), t('Total')]);
    for (final x in r.byType) {
      book.appendRow(summary, [t(x.$1), d(x.$3.toDouble()), d(x.$4)]);
    }
    book.appendRow(summary, []);
    book.appendRow(summary, [t('Fecha'), t('Total del día')]);
    for (final e in r.byDay.entries) {
      book.appendRow(summary, [t(e.key), d(e.value)]);
    }
    book.setDefaultSheet(summary);
    return Uint8List.fromList(book.encode() ?? []);
  }

  /// Comparte el archivo con el menú del sistema (WhatsApp, correo, etc.).
  /// En el navegador lo descarga.
  static Future<void> shareFile(
      Uint8List bytes, String fileName, String mime,
      {String text = ''}) async {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes, name: fileName, mimeType: mime)],
      fileNameOverrides: [fileName],
      text: text,
    ));
  }

  static Future<void> sendWhatsAppText(String text, {String phone = ''}) async {
    var clean = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length == 9) clean = '51$clean';
    final encoded = Uri.encodeComponent(text);
    await launchUrl(
      Uri.parse(clean.isEmpty
          ? 'https://wa.me/?text=$encoded'
          : 'https://wa.me/$clean?text=$encoded'),
      mode: LaunchMode.externalApplication,
    );
  }

  static Future<String> companyName() async {
    final c = await _company();
    return '${c['trade_name'] ?? c['name'] ?? ''}';
  }
}
