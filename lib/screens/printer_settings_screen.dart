import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../services/printer_service.dart';
import '../widgets/common.dart';

/// Configuración de la ticketera: Bluetooth o red (WiFi/LAN, puerto 9100).
class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  PrinterSettings _s = const PrinterSettings();
  final _ip = TextEditingController();
  final _port = TextEditingController(text: '9100');
  List<BluetoothInfo> _paired = [];
  bool _loading = true;
  bool _searching = false;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    PrinterService.load().then((s) {
      if (!mounted) return;
      setState(() {
        _s = s;
        _ip.text = s.ip;
        _port.text = '${s.port}';
        _loading = false;
      });
    });
  }

  PrinterSettings get _current => _s.copyWith(
        ip: _ip.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 9100,
      );

  Future<void> _searchBluetooth() async {
    setState(() => _searching = true);
    try {
      final list = await PrinterService.pairedPrinters();
      if (!mounted) return;
      setState(() => _paired = list);
      if (list.isEmpty) {
        showSnack(context,
            'No hay impresoras emparejadas. Empareja la ticketera en los ajustes de Bluetooth del teléfono.');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Error buscando: $e', error: true);
    }
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _save() async {
    await PrinterService.save(_current);
    if (!mounted) return;
    showSnack(context, 'Ticketera guardada');
    Navigator.pop(context);
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    final s = _current;
    final err = await PrinterService.send(
        await PrinterService.buildTestTicket(s), s);
    if (!mounted) return;
    setState(() => _testing = false);
    showSnack(context, err ?? 'Prueba enviada a la ticketera', error: err != null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ticketera')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (kIsWeb)
                Card(
                  color: Colors.orange.shade50,
                  child: const ListTile(
                    leading: Icon(Icons.info_outline, color: Colors.orange),
                    title: Text(
                        'En el navegador no se puede imprimir directo. '
                        'Puedes dejarla configurada y probarla en el celular.'),
                  ),
                ),
              SegmentedButton<PrinterType>(
                segments: const [
                  ButtonSegment(
                      value: PrinterType.none,
                      label: Text('Ninguna'),
                      icon: Icon(Icons.print_disabled)),
                  ButtonSegment(
                      value: PrinterType.bluetooth,
                      label: Text('Bluetooth'),
                      icon: Icon(Icons.bluetooth)),
                  ButtonSegment(
                      value: PrinterType.network,
                      label: Text('WiFi / Red'),
                      icon: Icon(Icons.wifi)),
                ],
                selected: {_s.type},
                onSelectionChanged: (v) =>
                    setState(() => _s = _s.copyWith(type: v.first)),
              ),
              const SizedBox(height: 16),
              if (_s.type == PrinterType.bluetooth) ..._bluetoothSection(),
              if (_s.type == PrinterType.network) ..._networkSection(),
              if (_s.type != PrinterType.none) ...[
                const Divider(height: 32),
                SwitchListTile(
                  title: const Text('Papel de 58 mm'),
                  subtitle: const Text('Desactivado = 80 mm'),
                  value: _s.paper58,
                  onChanged: (v) => setState(() => _s = _s.copyWith(paper58: v)),
                ),
                SwitchListTile(
                  title: const Text('Imprimir automáticamente al vender'),
                  value: _s.autoPrint,
                  onChanged: (v) =>
                      setState(() => _s = _s.copyWith(autoPrint: v)),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _testing ? null : _test,
                  icon: _testing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.print),
                  label: const Text('Imprimir prueba'),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save),
                label: const Text('Guardar'),
              ),
            ]),
    );
  }

  List<Widget> _bluetoothSection() => [
        Card(
          child: ListTile(
            leading: const Icon(Icons.print),
            title: Text(_s.btMac.isEmpty
                ? 'Ninguna ticketera elegida'
                : (_s.btName.isEmpty ? _s.btMac : _s.btName)),
            subtitle: _s.btMac.isEmpty ? null : Text(_s.btMac),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _searching ? null : _searchBluetooth,
          icon: _searching
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.bluetooth_searching),
          label: const Text('Buscar impresoras emparejadas'),
        ),
        ..._paired.map((p) => RadioListTile<String>(
              value: p.macAdress,
              groupValue: _s.btMac,
              title: Text(p.name),
              subtitle: Text(p.macAdress),
              onChanged: (_) => setState(() =>
                  _s = _s.copyWith(btMac: p.macAdress, btName: p.name)),
            )),
      ];

  List<Widget> _networkSection() => [
        TextField(
          controller: _ip,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: fieldDecoration('IP de la ticketera (ej. 192.168.1.100)',
              icon: Icons.lan),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _port,
          keyboardType: TextInputType.number,
          decoration: fieldDecoration('Puerto', icon: Icons.numbers),
        ),
        const SizedBox(height: 8),
        Text(
          'La ticketera y el celular deben estar en la misma red WiFi. '
          'Casi todas usan el puerto 9100; la IP sale en la hoja de '
          'autoprueba de la ticketera.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
      ];
}
