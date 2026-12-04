import 'package:flutter/material.dart';

import '../services/report_service.dart';
import '../widgets/common.dart';

/// Reportes de ventas con exportación a PDF y Excel y envío por WhatsApp.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

enum _Period { today, yesterday, week, month, lastMonth, custom }

class _ReportsScreenState extends State<ReportsScreen> {
  _Period _period = _Period.today;
  DateTimeRange? _custom;
  SalesReport? _report;
  bool _loading = true;
  String? _busy; // 'pdf' | 'excel' | 'wa'

  static const _labels = {
    _Period.today: 'Hoy',
    _Period.yesterday: 'Ayer',
    _Period.week: '7 días',
    _Period.month: 'Este mes',
    _Period.lastMonth: 'Mes pasado',
    _Period.custom: 'Elegir fechas',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_period) {
      _Period.today => (today, today),
      _Period.yesterday => (
          today.subtract(const Duration(days: 1)),
          today.subtract(const Duration(days: 1))
        ),
      _Period.week => (today.subtract(const Duration(days: 6)), today),
      _Period.month => (DateTime(now.year, now.month, 1), today),
      _Period.lastMonth => (
          DateTime(now.year, now.month - 1, 1),
          DateTime(now.year, now.month, 0)
        ),
      _Period.custom => (
          _custom?.start ?? today,
          _custom?.end ?? today,
        ),
    };
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final (start, end) = _range;
    final r = await ReportService.load(start, end);
    if (!mounted) return;
    setState(() {
      _report = r;
      _loading = false;
    });
  }

  Future<void> _selectPeriod(_Period p) async {
    if (p == _Period.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 3),
        lastDate: now,
        initialDateRange: _custom,
      );
      if (picked == null) return;
      _custom = picked;
    }
    setState(() => _period = p);
    _load();
  }

  Future<void> _run(String key, Future<void> Function(SalesReport) action) async {
    final r = _report;
    if (r == null) return;
    setState(() => _busy = key);
    try {
      await action(r);
    } catch (e) {
      if (mounted) showSnack(context, 'No se pudo generar: $e', error: true);
    }
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _exportPdf(SalesReport r) async {
    final bytes = await ReportService.buildPdf(r);
    await ReportService.shareFile(
        bytes, 'reporte_ventas_${r.fileSuffix}.pdf', 'application/pdf',
        text: 'Reporte de ventas ${r.periodLabel}');
  }

  Future<void> _exportExcel(SalesReport r) async {
    final bytes = await ReportService.buildExcel(r);
    await ReportService.shareFile(
        bytes,
        'reporte_ventas_${r.fileSuffix}.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        text: 'Reporte de ventas ${r.periodLabel}');
  }

  Future<void> _sendWhatsApp(SalesReport r) async {
    final phone = TextEditingController();
    var withPdf = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Enviar por WhatsApp'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: fieldDecoration('Celular (opcional)',
                  icon: Icons.phone),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: withPdf,
              title: const Text('Adjuntar el PDF'),
              subtitle: const Text(
                  'Se abre el menú para compartir; elige WhatsApp.'),
              onChanged: (v) => setDlg(() => withPdf = v ?? true),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Enviar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final text = ReportService.summaryText(r,
        company: await ReportService.companyName());
    if (withPdf) {
      // WhatsApp solo recibe archivos desde el menú de compartir del sistema.
      await ReportService.shareFile(await ReportService.buildPdf(r),
          'reporte_ventas_${r.fileSuffix}.pdf', 'application/pdf',
          text: text);
    } else {
      await ReportService.sendWhatsAppText(text, phone: phone.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('Reportes')),
      bottomNavigationBar: r == null || _loading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                child: Row(children: [
                  Expanded(child: _actionButton('pdf', 'PDF', Icons.picture_as_pdf, _exportPdf)),
                  const SizedBox(width: 8),
                  Expanded(child: _actionButton('excel', 'Excel', Icons.table_chart, _exportExcel)),
                  const SizedBox(width: 8),
                  Expanded(child: _actionButton('wa', 'WhatsApp', Icons.send, _sendWhatsApp)),
                ]),
              ),
            ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: _Period.values
                .map((p) => ChoiceChip(
                      label: Text(p == _Period.custom && _custom != null
                          ? '${_custom!.start.toIso8601String().substring(5, 10)} → ${_custom!.end.toIso8601String().substring(5, 10)}'
                          : _labels[p]!),
                      selected: _period == p,
                      onSelected: (_) => _selectPeriod(p),
                    ))
                .toList(),
          ),
          const SizedBox(height: 12),
          if (_loading || r == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            Card(
              color: primary,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  Text('Total vendido · ${r.periodLabel}',
                      style: const TextStyle(color: Colors.white70)),
                  const SizedBox(height: 4),
                  Text(money(r.total),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                      '${r.count} comprobantes  ·  promedio '
                      '${money(r.count == 0 ? 0 : r.total / r.count)}',
                      style: const TextStyle(color: Colors.white70)),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            ...r.byType.map((t) => Card(
                  child: ListTile(
                    dense: true,
                    title: Text(t.$1),
                    subtitle: Text('${t.$3} emitidos'),
                    trailing: Text(
                        (t.$2 == '07' ? '- ' : '') + money(t.$4),
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                )),
            Card(
              child: ListTile(
                dense: true,
                leading: Icon(Icons.block, color: Colors.red.shade700),
                title: const Text('Anulados (no suman)'),
                subtitle: Text('${r.voided.length} comprobantes'),
                trailing: Text(money(SalesReport.sumOf(r.voided)),
                    style: TextStyle(
                        color: Colors.red.shade700,
                        fontWeight: FontWeight.bold)),
              ),
            ),
            if (r.byDay.length > 1) ...[
              const SizedBox(height: 8),
              _DayBars(r.byDay),
            ],
            if (r.sales.isEmpty)
              const EmptyState(
                  icon: Icons.bar_chart,
                  message: 'No hay ventas en este período')
            else ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 16, 4, 4),
                child: Text('Comprobantes',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              ...r.sales.take(100).map((s) => ListTile(
                    dense: true,
                    title: Text('${s['number']}  ·  ${s['customer_name']}',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                        '${s['date_of_issue']}  ·  ${s['state_type_description']}'),
                    trailing: Text(money(s['total']),
                        style: TextStyle(
                            decoration: SalesReport.isVoided(s)
                                ? TextDecoration.lineThrough
                                : null)),
                  )),
              if (r.sales.length > 100)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                      'Se muestran 100 de ${r.sales.length}. El PDF y el Excel incluyen todos.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12)),
                ),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _actionButton(String key, String label, IconData icon,
      Future<void> Function(SalesReport) action) {
    final busy = _busy == key;
    return FilledButton.tonalIcon(
      onPressed: _busy != null ? null : () => _run(key, action),
      icon: busy
          ? const SizedBox(
              width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

/// Barras simples de ventas por día.
class _DayBars extends StatelessWidget {
  final Map<String, double> data;
  const _DayBars(this.data);

  @override
  Widget build(BuildContext context) {
    final maxV = data.values.fold(0.0, (a, b) => b > a ? b : a);
    final color = Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Ventas por día',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...data.entries.map((e) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  SizedBox(
                      width: 44,
                      child: Text(e.key.substring(5),
                          style: const TextStyle(fontSize: 12))),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, c) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 14,
                          width: maxV <= 0
                              ? 0
                              : c.maxWidth * (e.value.clamp(0, maxV) / maxV),
                          decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                      width: 84,
                      child: Text(money(e.value),
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 12))),
                ]),
              )),
        ]),
      ),
    );
  }
}

