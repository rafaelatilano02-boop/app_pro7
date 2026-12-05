import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../widgets/common.dart';

/// Validador de comprobantes: consulta a SUNAT si un comprobante existe.
class ValidateCpeScreen extends StatefulWidget {
  const ValidateCpeScreen({super.key});

  @override
  State<ValidateCpeScreen> createState() => _ValidateCpeScreenState();
}

class _ValidateCpeScreenState extends State<ValidateCpeScreen> {
  final _ruc = TextEditingController();
  final _series = TextEditingController();
  final _number = TextEditingController();
  final _total = TextEditingController();
  String _type = '03';
  DateTime _date = DateTime.now();
  bool _busy = false;
  Map? _result;

  static const _types = {
    '01': 'Factura',
    '03': 'Boleta',
    '07': 'Nota de crédito',
    '08': 'Nota de débito',
  };

  @override
  void initState() {
    super.initState();
    ApiService.getCompanyInfo(refresh: false).then((info) {
      if (mounted && _ruc.text.isEmpty) {
        setState(() => _ruc.text = '${info['number'] ?? ''}');
      }
    });
  }

  @override
  void dispose() {
    _ruc.dispose();
    _series.dispose();
    _number.dispose();
    _total.dispose();
    super.dispose();
  }

  String get _dateText =>
      '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';

  Future<void> _validate() async {
    if (_ruc.text.trim().length != 11 ||
        _series.text.trim().isEmpty ||
        _number.text.trim().isEmpty ||
        _total.text.trim().isEmpty) {
      showSnack(context, 'Completa RUC, serie, número y total', error: true);
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    final res = await ApiService.validateCpe(
      ruc: _ruc.text,
      documentTypeId: _type,
      series: _series.text,
      number: _number.text,
      date: _dateText,
      total: _total.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final data = res != null && res['data'] is Map ? res['data'] as Map : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Validar comprobante')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Consulta en SUNAT si un comprobante electrónico existe y su estado.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ruc,
            keyboardType: TextInputType.number,
            maxLength: 11,
            decoration: fieldDecoration('RUC del emisor').copyWith(counterText: ''),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: fieldDecoration('Tipo de comprobante'),
            items: _types.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (v) => setState(() => _type = v ?? '03'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _series,
                  textCapitalization: TextCapitalization.characters,
                  decoration: fieldDecoration('Serie (ej. B001)'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _number,
                  keyboardType: TextInputType.number,
                  decoration: fieldDecoration('Número'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Fecha de emisión'),
            subtitle: Text(_dateText),
            trailing: const Icon(Icons.calendar_today),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _date,
                firstDate: DateTime(2015),
                lastDate: DateTime.now(),
              );
              if (d != null) setState(() => _date = d);
            },
          ),
          TextField(
            controller: _total,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: fieldDecoration('Total (S/)'),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _validate,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.verified_outlined),
            label: Text(_busy ? 'Consultando...' : 'VALIDAR EN SUNAT'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          ),
          if (res != null) ...[
            const SizedBox(height: 16),
            Card(
              color: res['success'] == true
                  ? Colors.green.withValues(alpha: 0.12)
                  : Colors.red.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      res['success'] == true
                          ? 'Consulta realizada'
                          : '${res['message'] ?? 'No se pudo consultar a SUNAT'}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (data != null)
                      for (final e in data.entries)
                        if (e.value is! Map && e.value is! List)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('${e.key}: ${e.value}'),
                          ),
                    if (res['success'] != true && res['data'] is Map)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Detalle: ${(res['data'] as Map)['message'] ?? ''}',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
