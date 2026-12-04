import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import 'reports_screen.dart';

class SalesHistoryScreen extends StatefulWidget {
  const SalesHistoryScreen({super.key});

  @override
  State<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends State<SalesHistoryScreen> {
  // Por defecto se muestra todo el mes actual.
  DateTime _startDate = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _endDate = DateTime.now();
  String _selectedType =
      'ALL'; // ALL, 03 (Boleta), 01 (Factura), 07 (NC), 80 (Nota)
  final TextEditingController _searchCtrl = TextEditingController();

  List _allSales = [];
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _fetchSales();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatDate(DateTime d) {
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  String _normalizeToIsoDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return '';
    if (s.contains('/')) {
      final parts = s.split('/');
      if (parts.length == 3) {
        final dd = parts[0].padLeft(2, '0');
        final mm = parts[1].padLeft(2, '0');
        final yyyy = parts[2].length >= 4 ? parts[2].substring(0, 4) : parts[2];
        return '$yyyy-$mm-$dd';
      }
    }
    return s.length >= 10 ? s.substring(0, 10) : s;
  }

  /// Comprobantes "Por anular" que el usuario quitó de la lista de bajas.
  Set<String> _hiddenVoided = {};

  List _getVoidedModalItems(List cachedList, String dateStr) {
    final docIds = _allSales
        .whereType<Map>()
        .map((e) => (e['external_id'] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toSet();
    // Registros viejos guardados con el código del comprobante en vez del de
    // la baja: no se pueden consultar, así que no se muestran.
    final List combined = cachedList
        .where(
          (c) =>
              c is! Map ||
              !docIds.contains((c['external_id'] ?? '').toString()),
        )
        .toList();
    final targetIso = _normalizeToIsoDate(dateStr);

    for (final item in _allSales) {
      if (item is! Map) continue;
      final stateId = (item['state_type_id'] ?? '').toString();
      final stateDesc =
          (item['state_type_description'] ?? item['state_type'] ?? '')
              .toString()
              .toLowerCase();
      final isPorAnular = stateId == '13' || stateDesc.contains('por anular');
      if (!isPorAnular) continue;

      final issueIso = _normalizeToIsoDate(
        (item['date_of_issue'] ?? '').toString(),
      );
      if (targetIso.isNotEmpty &&
          issueIso.isNotEmpty &&
          issueIso != targetIso) {
        continue;
      }

      final extId = (item['external_id'] ?? '').toString().trim();
      final docNumber = (item['number_full'] ?? item['number'] ?? 'Comprobante')
          .toString();

      if (_hiddenVoided.contains(extId)) continue;

      final alreadyExists = combined.any((c) {
        if (c is! Map) return false;
        final cExt = (c['external_id'] ?? '').toString().trim();
        final cIdent = (c['identifier'] ?? '').toString();
        final cDoc = (c['document_external_id'] ?? '').toString().trim();
        return (extId.isNotEmpty && (cExt == extId || cDoc == extId)) ||
            cIdent.contains(docNumber);
      });

      if (!alreadyExists) {
        combined.add({
          'id': item['id'] ?? docNumber,
          'type': 'voided',
          'date': issueIso.isNotEmpty ? issueIso : targetIso,
          'identifier': 'Baja $docNumber',
          // Viene del historial (comprobante "Por anular"), no de una baja
          // enviada desde esta app: no tiene el código de la baja.
          'synthetic': true,
          'external_id': extId,
          'ticket': (item['ticket'] ?? '').toString(),
          'state_type_description':
              (item['state_type_description'] ?? 'Por anular').toString(),
        });
      }
    }

    return combined;
  }

  /// Pide el ticket de SUNAT de una baja o resumen ya enviado (se ve en el
  /// sistema web, en Anulaciones o Resúmenes).
  Future<String?> _askTicket(bool isVoided) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          isVoided
              ? 'Consultar baja por ticket'
              : 'Consultar resumen por ticket',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Copia el ticket desde el sistema web '
              '(${isVoided ? 'Comprobantes > Anulaciones' : 'Resúmenes'}). '
              'Es un número largo, por ejemplo 1732912345678.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Ticket',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (v) => Navigator.pop(c, v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim()),
            child: const Text('Consultar'),
          ),
        ],
      ),
    );
  }

  Future _fetchSales() async {
    setState(() => _isLoading = true);
    final res = await ApiService.getSalesHistory(
      startDate: _formatDate(_startDate),
      endDate: _formatDate(_endDate),
    );
    if (mounted) {
      setState(() {
        _allSales = res is List ? res : [];
        _isLoading = false;
      });
    }
  }

  Future _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime(2030),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
    );
    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
      });
      _fetchSales();
    }
  }

  List get _filteredSales {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _allSales.where((sale) {
      if (_selectedType != 'ALL' &&
          sale['document_type_id'].toString() != _selectedType) {
        return false;
      }
      if (q.isNotEmpty) {
        final numStr = sale['number'].toString().toLowerCase();
        final nameStr = sale['customer_name'].toString().toLowerCase();
        final docStr = sale['customer_number'].toString().toLowerCase();
        if (!numStr.contains(q) &&
            !nameStr.contains(q) &&
            !docStr.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  double get _totalFiltered {
    double sum = 0.0;
    for (var s in _filteredSales) {
      // No sumar documentos anulados (state_type_id == '11') ni Notas de Crédito ('07')
      if (s['state_type_id'].toString() != '11' &&
          s['document_type_id'].toString() != '07') {
        sum += (s['total'] as double);
      }
    }
    return sum;
  }

  void _openSaleActionsModal(Map sale) async {
    final externalId = (sale['external_id'] ?? '').toString();
    final isSaleNote = sale['is_sale_note'] == true;
    final docNumber = sale['number'].toString();
    final total = sale['total'] as double;

    if (externalId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Este comprobante no tiene código PDF disponible'),
        ),
      );
      return;
    }

    final urls = await ApiService.buildPdfUrls(
      externalId: externalId,
      isSaleNote: isSaleNote,
    );
    final ticketUrl = (urls['ticket'] ?? '').toString();
    final a4Url = (urls['a4'] ?? '').toString();
    final phoneCtrl = TextEditingController(
      text: (sale['customer_phone'] ?? '').toString(),
    );
    String selectedFormat = 'ticket';

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${sale['type_label']} $docNumber',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                '${sale['customer_name']} • Total: S/ ${total.toStringAsFixed(2)}',
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => ApiService.openPdfUrl(ticketUrl),
                      icon: const Icon(Icons.receipt_long),
                      label: const Text('Ticket 80mm'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E3A8A),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => ApiService.openPdfUrl(a4Url),
                      icon: const Icon(Icons.picture_as_pdf),
                      label: const Text('Formato A4'),
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Celular WhatsApp',
                        prefixText: '+51 ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      initialValue: selectedFormat,
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Formato',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'ticket', child: Text('80mm')),
                        DropdownMenuItem(value: 'a4', child: Text('A4')),
                      ],
                      onChanged: (v) =>
                          setModalState(() => selectedFormat = v ?? 'ticket'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () {
                  final chosen = selectedFormat == 'a4' ? a4Url : ticketUrl;
                  ApiService.sendWhatsAppLink(
                    phone: phoneCtrl.text.trim(),
                    docNumber: docNumber,
                    total: total,
                    pdfUrl: chosen,
                  );
                },
                icon: const Icon(Icons.send),
                label: const Text('Enviar Link por WhatsApp'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  final chosen = selectedFormat == 'a4' ? a4Url : ticketUrl;
                  ApiService.sharePdfFile(
                    pdfUrl: chosen,
                    fileName: docNumber,
                    text: 'Comprobante $docNumber',
                  );
                },
                icon: const Icon(Icons.attach_file),
                label: const Text('Compartir archivo PDF directo'),
              ),
              if (!isSaleNote &&
                  ['01', '03'].contains(sale['state_type_id'].toString())) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _resendToSunat(sale);
                  },
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Reenviar a SUNAT'),
                ),
              ],
              if (sale['state_type_id'].toString() != '11' &&
                  sale['document_type_id'].toString() != '07') ...[
                const Divider(height: 24),
                Row(
                  children: [
                    if (!isSaleNote)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showCreditNoteDialog(sale);
                          },
                          icon: const Icon(
                            Icons.assignment_return_outlined,
                            size: 18,
                          ),
                          label: const Text('Nota Crédito'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.orange.shade800,
                            side: BorderSide(color: Colors.orange.shade800),
                          ),
                        ),
                      ),
                    if (!isSaleNote) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showVoidDialog(sale);
                        },
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('Anular'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red.shade700,
                          side: BorderSide(color: Colors.red.shade700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openSummariesModal() async {
    String activeTab =
        'voided'; // 'voided' = Anulaciones, 'summaries' = Boletas
    String summaryDate = _formatDate(_startDate);
    List records = [];
    bool loading = true;
    bool firstLoadStarted = false;
    String? busyId;

    Future<void> loadRecords(StateSetter setModalState) async {
      // No llamar a setModalState durante el primer build.
      if (firstLoadStarted) {
        setModalState(() => loading = true);
      } else {
        loading = true;
      }
      firstLoadStarted = true;
      _hiddenVoided = await ApiService.getHiddenVoidedDocs();
      final list = await ApiService.getSummaries(
        type: activeTab,
        date: summaryDate,
      );
      final finalList = activeTab == 'voided'
          ? _getVoidedModalItems(list, summaryDate)
          : list;
      setModalState(() {
        records = finalList;
        loading = false;
      });
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          // Carga una sola vez al abrir. Antes se llamaba en cada rebuild
          // mientras la lista estaba vacía, y la hoja parpadeaba sin parar.
          if (!firstLoadStarted) {
            loadRecords(setModalState);
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.72,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, scrollController) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Resúmenes SUNAT',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Fecha: $summaryDate',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Anulaciones (Bajas)'),
                          selected: activeTab == 'voided',
                          onSelected: (sel) {
                            if (!sel) return;
                            activeTab = 'voided';
                            records = [];
                            loadRecords(setModalState);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Text('Resumen Boletas'),
                          selected: activeTab == 'summaries',
                          onSelected: (sel) {
                            if (!sel) return;
                            activeTab = 'summaries';
                            records = [];
                            loadRecords(setModalState);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate:
                                  DateTime.tryParse(summaryDate) ??
                                  DateTime.now(),
                              firstDate: DateTime(2023),
                              lastDate: DateTime(2030),
                            );
                            if (picked != null) {
                              summaryDate = _formatDate(picked);
                              records = [];
                              loadRecords(setModalState);
                            }
                          },
                          icon: const Icon(Icons.calendar_today, size: 16),
                          label: Text(summaryDate),
                        ),
                      ),
                      if (activeTab == 'summaries') ...[
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: busyId != null
                              ? null
                              : () async {
                                  setModalState(() => busyId = 'new');
                                  final res =
                                      await ApiService.createAndSendDailySummary(
                                        summaryDate,
                                      );
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(this.context)
                                      .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            (res is Map ? res['message'] : null)
                                                    ?.toString() ??
                                                'Resumen de boletas procesado',
                                          ),
                                        ),
                                      );
                                  busyId = null;
                                  await loadRecords(setModalState);
                                  _fetchSales();
                                },
                          icon: const Icon(Icons.upload_rounded, size: 16),
                          label: const Text('Generar Resumen'),
                        ),
                      ],
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: busyId != null
                            ? null
                            : () async {
                                final ticket = await _askTicket(
                                  activeTab == 'voided',
                                );
                                if (ticket == null || ticket.isEmpty) return;
                                setModalState(() => busyId = 'ticket');
                                final res = await ApiService.checkSummaryStatus(
                                  type: activeTab,
                                  ticket: ticket,
                                  dateStr: summaryDate,
                                );
                                if (!mounted) return;
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      res is Map && res['success'] == true
                                          ? 'Estado consultado y guardado en la lista'
                                          : '${res is Map ? res['message'] : 'No se pudo consultar'}',
                                    ),
                                  ),
                                );
                                busyId = null;
                                await loadRecords(setModalState);
                                _fetchSales();
                              },
                        icon: const Icon(
                          Icons.confirmation_number_outlined,
                          size: 18,
                        ),
                        label: const Text('Consultar por ticket'),
                      ),
                      if (activeTab == 'voided' && _hiddenVoided.isNotEmpty)
                        TextButton.icon(
                          onPressed: () async {
                            await ApiService.clearHiddenVoidedDocs();
                            await loadRecords(setModalState);
                          },
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          label: Text(
                            'Mostrar ocultos (${_hiddenVoided.length})',
                          ),
                        ),
                    ],
                  ),
                  const Divider(height: 18),
                  Expanded(
                    child: loading
                        ? const Center(child: CircularProgressIndicator())
                        : records.isEmpty
                        ? const Center(
                            child: Text(
                              'No hay resúmenes registrados para esta fecha',
                            ),
                          )
                        : ListView.separated(
                            controller: scrollController,
                            itemCount: records.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final r = records[i] as Map;
                              final idStr = (r['id'] ?? i).toString();
                              final identifier =
                                  (r['identifier'] ??
                                          r['number'] ??
                                          'Resumen #$idStr')
                                      .toString();
                              final ticket = (r['ticket'] ?? '').toString();
                              final stateDesc =
                                  (r['state_type_description'] ??
                                          r['state_type_id'] ??
                                          'Pendiente')
                                      .toString();
                              final isBusy = busyId == idStr;

                              return ListTile(
                                title: Text(
                                  identifier,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  ticket.isNotEmpty
                                      ? 'Ticket: $ticket • Estado: $stateDesc'
                                      : 'Estado: $stateDesc',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Quitar de esta lista',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () async {
                                        final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (c) => AlertDialog(
                                            title: const Text(
                                              '¿Quitar de la lista?',
                                            ),
                                            content: const Text(
                                              'Solo se borra de este equipo. No cambia nada en SUNAT ni en tu sistema.',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(c, false),
                                                child: const Text('Cancelar'),
                                              ),
                                              FilledButton(
                                                onPressed: () =>
                                                    Navigator.pop(c, true),
                                                child: const Text('Quitar'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (ok != true) return;
                                        if (r['synthetic'] == true) {
                                          await ApiService.hideVoidedDoc(
                                            (r['external_id'] ?? '').toString(),
                                          );
                                        } else {
                                          await ApiService.deleteSummaryRecord(
                                            idStr,
                                          );
                                        }
                                        await loadRecords(setModalState);
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Consultar estado SUNAT',
                                      onPressed: isBusy
                                          ? null
                                          : () async {
                                              if (r['synthetic'] == true) {
                                                // Sin ticket: al menos se
                                                // revisa el estado actual.
                                                setModalState(
                                                  () => busyId = idStr,
                                                );
                                                final doc = await ApiService
                                                    .documentState(
                                                  (r['external_id'] ?? '')
                                                      .toString(),
                                                  (r['date'] ?? summaryDate)
                                                      .toString(),
                                                );
                                                if (!mounted) return;
                                                final st =
                                                    '${doc?['state_type_id'] ?? ''}';
                                                ScaffoldMessenger.of(
                                                  this.context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(st == '11'
                                                        ? 'SUNAT ya aceptó la baja: el comprobante está Anulado.'
                                                        : 'Sigue "Por anular". Esta baja no se envió desde la app, así que no tengo su ticket; revisa el estado en el sistema web.'),
                                                  ),
                                                );
                                                busyId = null;
                                                await _fetchSales();
                                                await loadRecords(
                                                    setModalState);
                                                return;
                                              }
                                              setModalState(
                                                () => busyId = idStr,
                                              );
                                              final res =
                                                  await ApiService.checkSummaryStatus(
                                                    type: activeTab,
                                                    recordId: idStr,
                                                    externalId: r['external_id']
                                                        ?.toString(),
                                                    ticket: r['ticket']
                                                        ?.toString(),
                                                    dateStr: summaryDate,
                                                    documentExternalId:
                                                        r['document_external_id']
                                                            ?.toString(),
                                                    segment: r['segment']
                                                        ?.toString(),
                                                  );
                                              if (!mounted) return;
                                              ScaffoldMessenger.of(
                                                this.context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    (res is Map
                                                                ? res['message']
                                                                : null)
                                                            ?.toString() ??
                                                        'Estado consultado',
                                                  ),
                                                ),
                                              );
                                              busyId = null;
                                              await loadRecords(setModalState);
                                              _fetchSales();
                                            },
                                      icon: const Icon(Icons.sync),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _resendToSunat(Map sale) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Enviando ${sale['number']} a SUNAT...')),
    );
    final res = await ApiService.resendDocument(
      id: sale['id'],
      externalId: (sale['external_id'] ?? '').toString(),
    );
    if (!mounted) return;
    final ok = res['success'] == true;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: ok ? Colors.green.shade700 : Colors.red.shade700,
        content: Text(
          ok
              ? '${sale['number']} enviado. ${res['message'] ?? ''}'
              : 'No se pudo enviar: ${res['message'] ?? 'error desconocido'}',
        ),
      ),
    );
    _fetchSales();
  }

  Future<void> _showVoidDialog(Map sale) async {
    final reasonCtrl = TextEditingController(text: 'Error de emisión');
    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Anular ${sale['number']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Se enviará la comunicación de baja / anulación al sistema.',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Motivo de anulación',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: submitting
                  ? null
                  : () async {
                      if (reasonCtrl.text.trim().isEmpty) return;
                      setDialogState(() => submitting = true);
                      final docNum =
                          (sale['number_full'] ?? sale['number'] ?? '')
                              .toString()
                              .trim();
                      final res = await ApiService.voidDocument(
                        id: sale['id'],
                        externalId: (sale['external_id'] ?? '').toString(),
                        isSaleNote: sale['is_sale_note'] == true,
                        description: reasonCtrl.text,
                        dateOfIssue: sale['date_of_issue']?.toString(),
                        fallbackLabel: docNum.isNotEmpty
                            ? 'Baja $docNum'
                            : null,
                        documentTypeId:
                            (sale['document_type_id'] ?? '').toString(),
                        number: docNum,
                      );
                      if (!mounted || !dialogCtx.mounted) return;
                      Navigator.pop(dialogCtx);
                      final ok = res is Map && res['success'] == true;
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          backgroundColor: ok ? Colors.green : Colors.red,
                          content: Text(
                            (res is Map ? res['message'] : null)?.toString() ??
                                (ok
                                    ? 'Comprobante anulado correctamente'
                                    : 'No se pudo anular el comprobante'),
                          ),
                        ),
                      );
                      if (ok) _fetchSales();
                    },
              child: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Confirmar Anulación'),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _askCreditNoteSeries(String prefix) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'qpos_nc_series_$prefix';
    final ctrl = TextEditingController(
      text: prefs.getString(key) ?? '${prefix}C01',
    );
    if (!mounted) return null;
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Serie de Nota de Crédito'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tu servidor no envía las series de Nota de Crédito a la app. '
              'Escribe la serie tal como está creada en el sistema web '
              '(Establecimientos > Series), por ejemplo ${prefix}C01. '
              'Para ${prefix == 'F' ? 'facturas' : 'boletas'} debe empezar con $prefix.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              maxLength: 4,
              decoration: const InputDecoration(
                labelText: 'Serie',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim().toUpperCase()),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (value == null || value.isEmpty) return null;
    if (!value.startsWith(prefix) || value.length != 4) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'La serie debe tener 4 caracteres y empezar con $prefix.',
            ),
          ),
        );
      }
      return null;
    }
    await prefs.setString(key, value);
    return value;
  }

  Future<void> _showCreditNoteDialog(Map sale) async {
    final allSeries = await ApiService.getSeries();
    final affectedType = sale['document_type_id'].toString(); // '01' o '03'
    final expectedPrefix = affectedType == '01' ? 'F' : 'B';

    // Filtrar series de Nota de Crédito ('07') compatibles con Factura (FCxx) o Boleta (BCxx)
    final ncSeries = (allSeries is List ? allSeries : []).where((s) {
      final docType = (s['document_type_id'] ?? '').toString();
      final num = (s['number'] ?? '').toString().toUpperCase();
      return docType == '07' && num.startsWith(expectedPrefix);
    }).toList();

    if (!mounted) return;

    if (ncSeries.isEmpty) {
      // La ruta 'company' sí trae todas las series del usuario, incluidas
      // las de Nota de Crédito.
      final info = await ApiService.getCompanyInfo();
      for (final s in (info['series'] as List? ?? const [])) {
        if (s is! Map) continue;
        final num = (s['number'] ?? '').toString().toUpperCase();
        if ('${s['document_type_id']}' == '07' &&
            num.startsWith(expectedPrefix)) {
          ncSeries.add(s);
        }
      }
    }
    if (!mounted) return;
    if (ncSeries.isEmpty) {
      // La ruta de series del servidor no incluye las de Nota de Crédito (07),
      // así que se pide la serie y se recuerda para la próxima vez.
      final manual = await _askCreditNoteSeries(expectedPrefix);
      if (manual == null || manual.isEmpty || !mounted) return;
      ncSeries.add({'number': manual, 'document_type_id': '07'});
    }

    String selectedSeriesNumber = ncSeries.first['number'].toString();
    String selectedReasonCode = '01';
    final descCtrl = TextEditingController(text: 'Anulación de la operación');
    bool submitting = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Nota de Crédito a ${sale['number']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedSeriesNumber,
                  decoration: const InputDecoration(
                    labelText: 'Serie Nota de Crédito',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ncSeries
                      .map(
                        (s) => DropdownMenuItem<String>(
                          value: s['number'].toString(),
                          child: Text(s['number'].toString()),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDialogState(() => selectedSeriesNumber = v);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedReasonCode,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de Nota (SUNAT)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: '01',
                      child: Text('01 - Anulación de la operación'),
                    ),
                    DropdownMenuItem(
                      value: '02',
                      child: Text('02 - Anulación por error en RUC'),
                    ),
                    DropdownMenuItem(
                      value: '06',
                      child: Text('06 - Devolución total'),
                    ),
                    DropdownMenuItem(
                      value: '07',
                      child: Text('07 - Devolución por ítem'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setDialogState(() => selectedReasonCode = v);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sustento / Motivo',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(dialogCtx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
                foregroundColor: Colors.white,
              ),
              onPressed: submitting
                  ? null
                  : () async {
                      if (descCtrl.text.trim().isEmpty) return;
                      setDialogState(() => submitting = true);
                      final res = await ApiService.createCreditNote(
                        originalSale: sale,
                        seriesNumber: selectedSeriesNumber,
                        noteCreditTypeId: selectedReasonCode,
                        noteDescription: descCtrl.text,
                      );
                      if (!mounted || !dialogCtx.mounted) return;
                      Navigator.pop(dialogCtx);
                      final ok = res is Map && res['success'] == true;
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        SnackBar(
                          backgroundColor: ok ? Colors.green : Colors.red,
                          content: Text(
                            (res is Map ? res['message'] : null)?.toString() ??
                                (ok
                                    ? 'Nota de Crédito emitida correctamente'
                                    : 'Error al emitir Nota de Crédito'),
                          ),
                        ),
                      );
                      if (ok) _fetchSales();
                    },
              child: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Emitir NC'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sales = _filteredSales;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Listado de Comprobantes'),
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ReportsScreen()),
            ),
            icon: const Icon(Icons.bar_chart),
            tooltip: 'Reporte de ventas',
          ),
          IconButton(
            onPressed: _fetchSales,
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar',
          ),
          IconButton(
            onPressed: _openSummariesModal,
            icon: const Icon(Icons.summarize_outlined),
            tooltip: 'Resúmenes de Anulaciones y Boletas',
          ),
        ],
      ),
      body: Column(
        children: [
          // Panel de filtros
          Container(
            padding: const EdgeInsets.all(10),
            color: const Color(0xFFEFF6FF),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: OutlinedButton.icon(
                        onPressed: _pickDateRange,
                        icon: const Icon(Icons.date_range, size: 18),
                        label: Text(
                          '${_formatDate(_startDate)}  al  ${_formatDate(_endDate)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedType,
                        isDense: true,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'ALL', child: Text('Todos')),
                          DropdownMenuItem(value: '03', child: Text('Boletas')),
                          DropdownMenuItem(
                            value: '01',
                            child: Text('Facturas'),
                          ),
                          DropdownMenuItem(
                            value: '07',
                            child: Text('Notas Crédito'),
                          ),
                          DropdownMenuItem(
                            value: '80',
                            child: Text('Notas Venta'),
                          ),
                        ],
                        onChanged: (v) =>
                            setState(() => _selectedType = v ?? 'ALL'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Filtrar por serie-número, DNI/RUC o cliente...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),

          // Barra resumen del filtro
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Colors.grey.shade100,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${sales.length} comprobantes',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  'Total: S/ ${_totalFiltered.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E3A8A),
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),

          // Lista de ventas
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : sales.isEmpty
                ? const Center(
                    child: Text('No hay ventas en el rango seleccionado'),
                  )
                : ListView.separated(
                    itemCount: sales.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final sale = sales[index];
                      final stateId = sale['state_type_id'].toString();
                      final stateDesc =
                          (sale['state_type_description'] ?? 'Registrado')
                              .toString();
                      final isVoided = stateId == '11';
                      final isPendingVoid = stateId == '13';
                      final isAccepted = stateId == '05';
                      final docType = sale['document_type_id'].toString();

                      Color badgeColor = Colors.blue.shade700;
                      if (docType == '01') badgeColor = Colors.indigo;
                      if (docType == '80') badgeColor = Colors.teal;
                      if (docType == '07') badgeColor = Colors.orange.shade800;

                      Color statusColor = Colors.blueGrey.shade700;
                      if (isAccepted) statusColor = Colors.green.shade700;
                      if (isPendingVoid) statusColor = Colors.amber.shade900;
                      if (isVoided) statusColor = Colors.red.shade700;

                      return ListTile(
                        onTap: () => _openSaleActionsModal(sale),
                        leading: CircleAvatar(
                          backgroundColor:
                              (isVoided || isPendingVoid
                                      ? statusColor
                                      : badgeColor)
                                  .withValues(alpha: 0.12),
                          child: Icon(
                            docType == '80'
                                ? Icons.description
                                : Icons.receipt_long,
                            color: isVoided || isPendingVoid
                                ? statusColor
                                : badgeColor,
                          ),
                        ),
                        title: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Text(
                              sale['number'],
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                decoration: (isVoided || isPendingVoid)
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                sale['type_label'],
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: badgeColor,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                stateDesc.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: statusColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          '${sale['customer_name']}\n${sale['date_of_issue']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'S/ ${(sale['total'] as double).toStringAsFixed(2)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: (isVoided || isPendingVoid)
                                    ? statusColor
                                    : Colors.black87,
                              ),
                            ),
                            const Icon(
                              Icons.more_horiz,
                              size: 18,
                              color: Colors.grey,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
