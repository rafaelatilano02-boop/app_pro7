import 'package:flutter/material.dart';
import '../services/api_service.dart';

class CashScreen extends StatefulWidget {
  const CashScreen({super.key});

  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  List _records = [];
  Map? _openCash;
  bool _isLoading = true;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _loadCashData();
  }

  Future _loadCashData() async {
    setState(() => _isLoading = true);
    final list = await ApiService.getCashRecords();
    Map? active;
    if (list is List) {
      for (var item in list) {
        if (item is Map && (item['state'] == true || item['state'] == 1)) {
          active = Map.from(item);
          break;
        }
      }
    }
    if (mounted) {
      setState(() {
        _records = list is List ? list : [];
        _openCash = active;
        _isLoading = false;
      });
    }
  }

  void _showOpenCashDialog() {
    final amountCtrl = TextEditingController(text: '0.00');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.lock_open, color: Colors.green),
            SizedBox(width: 8),
            Text('Aperturar Caja'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ingresa el saldo inicial en efectivo para este turno:'),
            const SizedBox(height: 12),
            TextField(
              controller: amountCtrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Saldo Inicial (S/)',
                prefixText: 'S/ ',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () async {
              final val =
                  double.tryParse(amountCtrl.text.trim().replaceAll(',', '.'));
              if (val == null || val < 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Ingresa un monto válido')),
                );
                return;
              }
              Navigator.pop(ctx);
              setState(() => _isProcessing = true);
              final res = await ApiService.openCash(val);
              setState(() => _isProcessing = false);

              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text((res is Map ? res['message'] : null) ??
                      'Operación completada'),
                  backgroundColor: (res is Map && res['success'] == true)
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              );
              _loadCashData();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade700,
              foregroundColor: Colors.white,
            ),
            child: const Text('ABRIR CAJA'),
          ),
        ],
      ),
    );
  }

  void _confirmCloseCash(Map cash) {
    final cashId = cash['id'];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.lock, color: Colors.red),
            SizedBox(width: 8),
            Text('Cerrar Caja'),
          ],
        ),
        content: Text(
          '¿Confirmas el cierre de la caja aperturada el ${cash['date_opening'] ?? ''} (${cash['time_opening'] ?? ''})?\n\nSe calculará el saldo final con todas las ventas del turno.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              setState(() => _isProcessing = true);
              final res = await ApiService.closeCash(cashId);
              setState(() => _isProcessing = false);

              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text((res is Map ? res['message'] : null) ??
                      'Caja cerrada correctamente'),
                  backgroundColor: (res is Map && res['success'] == true)
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              );
              _loadCashData();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            child: const Text('CERRAR TURNO'),
          ),
        ],
      ),
    );
  }

  void _openReportModal(Map cash) async {
    final cashId = cash['id'];
    final urls = await ApiService.buildCashReportUrls(cashId);
    final ticketUrl = (urls['ticket'] ?? '').toString();
    final a4Url = (urls['a4'] ?? '').toString();

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Reporte de Caja #$cashId',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text(
              'Apertura: ${cash['date_opening'] ?? '-'} ${cash['time_opening'] ?? ''}',
              style: const TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => ApiService.openPdfUrl(ticketUrl),
              icon: const Icon(Icons.receipt_long),
              label: const Text('Reporte Ticket (80mm)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E3A8A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => ApiService.openPdfUrl(a4Url),
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('Reporte Formato A4'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Caja Chica / Turnos POS'),
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _loadCashData,
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_isProcessing) const LinearProgressIndicator(),
                // Tarjeta de estado actual de caja
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _openCash != null
                        ? Colors.green.shade50
                        : Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _openCash != null ? Colors.green : Colors.orange,
                      width: 1.5,
                    ),
                  ),
                  child: _openCash != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.check_circle,
                                    color: Colors.green, size: 28),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'CAJA ABIERTA (#${_openCash!['id']})',
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.green,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                                'Apertura: ${_openCash!['date_opening'] ?? ''} • ${_openCash!['time_opening'] ?? ''}'),
                            Text(
                              'Saldo Inicial: S/ ${double.tryParse((_openCash!['beginning_balance'] ?? '0').toString())?.toStringAsFixed(2) ?? '0.00'}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: _isProcessing
                                        ? null
                                        : () => _confirmCloseCash(_openCash!),
                                    icon: const Icon(Icons.lock),
                                    label: const Text('CERRAR CAJA'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red.shade700,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 12),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton.icon(
                                  onPressed: () => _openReportModal(_openCash!),
                                  icon: const Icon(Icons.print),
                                  label: const Text('Reporte'),
                                ),
                              ],
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.lock_outline,
                                    color: Colors.orange, size: 28),
                                SizedBox(width: 8),
                                Text(
                                  'NO HAY CAJA ABIERTA',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.deepOrange,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Abre un turno de caja antes de registrar ventas en el POS.',
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed:
                                  _isProcessing ? null : _showOpenCashDialog,
                              icon: const Icon(Icons.lock_open),
                              label: const Text('APERTURAR CAJA'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green.shade700,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                              ),
                            ),
                          ],
                        ),
                ),

                // Encabezado del historial de turnos
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Row(
                    children: [
                      const Text(
                        'Historial de Cajas',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      Text('${_records.length} registros',
                          style: const TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
                const Divider(height: 1),

                // Lista de cajas anteriores
                Expanded(
                  child: _records.isEmpty
                      ? const Center(
                          child: Text('No hay registros de caja todavía'))
                      : ListView.separated(
                          itemCount: _records.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final item = _records[index];
                            final isOpen =
                                item['state'] == true || item['state'] == 1;
                            final initialBal = double.tryParse(
                                    (item['beginning_balance'] ?? '0')
                                        .toString()) ??
                                0.0;
                            final finalBal = double.tryParse(
                                    (item['final_balance'] ?? '0')
                                        .toString()) ??
                                0.0;

                            return ListTile(
                              onTap: () => _openReportModal(item),
                              leading: CircleAvatar(
                                backgroundColor: isOpen
                                    ? Colors.green.withValues(alpha: 0.15)
                                    : Colors.grey.withValues(alpha: 0.15),
                                child: Icon(
                                  isOpen ? Icons.lock_open : Icons.lock,
                                  color: isOpen ? Colors.green : Colors.grey,
                                ),
                              ),
                              title: Text(
                                'Turno #${item['id']} • ${isOpen ? "ABIERTA" : "CERRADA"}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: isOpen ? Colors.green : Colors.black87,
                                ),
                              ),
                              subtitle: Text(
                                'Apertura: ${item['date_opening'] ?? '-'} ${item['time_opening'] ?? ''}\n'
                                '${isOpen ? "En curso" : "Cierre: ${item['date_closed'] ?? '-'} ${item['time_closed'] ?? ''}"}',
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    isOpen
                                        ? 'Ini: S/ ${initialBal.toStringAsFixed(2)}'
                                        : 'Fin: S/ ${finalBal.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                  const Icon(Icons.picture_as_pdf,
                                      size: 16, color: Color(0xFF1E3A8A)),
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