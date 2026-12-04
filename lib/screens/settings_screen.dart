import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';
import '../services/theme_service.dart';
import '../widgets/common.dart';
import 'login_screen.dart';
import 'printer_settings_screen.dart';

/// Configuración general: apariencia, ticketera, ventas, cuenta y datos.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const appVersion = '1.0.0';

  PrinterSettings _printer = const PrinterSettings();
  String _docType = '03';
  bool _confirm = false;
  Map _session = {};
  String _subdomain = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final printer = await PrinterService.load();
    final docType = await SalesSettings.defaultDocType();
    final confirm = await SalesSettings.confirmBeforeEmit();
    Map session = {};
    try {
      final raw = prefs.getString('session_data');
      if (raw != null) session = jsonDecode(raw) as Map;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _printer = printer;
      _docType = docType;
      _confirm = confirm;
      _session = session;
      _subdomain = prefs.getString('subdomain') ?? '';
    });
  }

  Future<void> _logout() async {
    final ok = await _confirmDialog(
        '¿Cerrar sesión?', 'Tendrás que ingresar de nuevo tu correo y contraseña.');
    if (ok != true) return;
    await ApiService.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
  }

  Future<void> _clearSummaries() async {
    final ok = await _confirmDialog('¿Borrar historial local?',
        'Se borra la lista de bajas y resúmenes guardada en este equipo. '
        'No afecta a SUNAT ni a tu sistema.');
    if (ok != true) return;
    await SalesSettings.clearLocalSummaries();
    if (mounted) showSnack(context, 'Historial local borrado');
  }

  Future<bool?> _confirmDialog(String title, String body) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Aceptar')),
          ],
        ),
      );

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
        child: Text(title.toUpperCase(),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
                color: Theme.of(context).colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    final company = _session['company'] is Map ? _session['company'] : {};
    final companyName =
        '${company['trade_name'] ?? company['name'] ?? 'Empresa'}';
    final ruc = '${company['number'] ?? company['ruc'] ?? '-'}';
    final user = '${_session['name'] ?? '-'}';
    final email = '${_session['email'] ?? ''}';

    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: ListView(children: [
        // ── Apariencia
        _section('Apariencia'),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeService.themeMode,
          builder: (_, mode, _) => SwitchListTile(
            secondary: const Icon(Icons.dark_mode_outlined),
            title: const Text('Modo oscuro'),
            value: mode == ThemeMode.dark,
            onChanged: ThemeService.setDarkMode,
          ),
        ),
        ValueListenableBuilder<int>(
          valueListenable: ThemeService.colorIndex,
          builder: (_, idx, _) => ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Color principal'),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                children: List.generate(ThemeService.presets.length, (i) {
                  final p = ThemeService.presets[i];
                  final selected = i == idx;
                  return Tooltip(
                    message: '${p['name']}',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => ThemeService.setColorIndex(i),
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: p['color'] as Color,
                        child: selected
                            ? const Icon(Icons.check, color: Colors.white)
                            : null,
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),

        // ── Ticketera
        _section('Ticketera'),
        ListTile(
          leading: Icon(_printer.type == PrinterType.bluetooth
              ? Icons.bluetooth
              : _printer.type == PrinterType.network
                  ? Icons.wifi
                  : Icons.print_disabled),
          title: const Text('Impresora de tickets'),
          subtitle: Text(_printer.isConfigured
              ? '${_printer.description} · ${_printer.paper58 ? '58' : '80'} mm'
                  '${_printer.autoPrint ? ' · imprime al vender' : ''}'
              : 'Sin configurar'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const PrinterSettingsScreen()));
            _load();
          },
        ),

        // ── Ventas
        _section('Ventas'),
        ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title: const Text('Comprobante por defecto'),
          subtitle: const Text('El que aparece elegido al abrir Nueva Venta'),
          trailing: DropdownButton<String>(
            value: _docType,
            underline: const SizedBox(),
            items: SalesSettings.docTypes.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (v) async {
              if (v == null) return;
              await SalesSettings.setDefaultDocType(v);
              setState(() => _docType = v);
            },
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.verified_outlined),
          title: const Text('Confirmar antes de emitir'),
          subtitle:
              const Text('Muestra el resumen y pide confirmación antes de enviar a SUNAT'),
          value: _confirm,
          onChanged: (v) async {
            await SalesSettings.setConfirmBeforeEmit(v);
            setState(() => _confirm = v);
          },
        ),

        // ── Cuenta
        _section('Cuenta'),
        ListTile(
          leading: const Icon(Icons.business_outlined),
          title: Text(companyName),
          subtitle: Text('RUC $ruc'),
        ),
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(user),
          subtitle: Text([
            if (email.isNotEmpty) email,
            if (_subdomain.isNotEmpty) '$_subdomain.${ApiService.baseDomain}',
          ].join('\n')),
        ),
        ListTile(
          leading: Icon(Icons.logout, color: Colors.red.shade700),
          title: Text('Cerrar sesión',
              style: TextStyle(color: Colors.red.shade700)),
          onTap: _logout,
        ),

        // ── Datos
        _section('Datos del equipo'),
        ListTile(
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const Text('Borrar historial local de bajas y resúmenes'),
          onTap: _clearSummaries,
        ),
        const AboutListTile(
          icon: Icon(Icons.info_outline),
          applicationName: 'Quipu Pro',
          applicationVersion: appVersion,
          applicationLegalese: 'Punto de venta conectado a tu facturador electrónico.',
          child: Text('Acerca de Quipu Pro ($appVersion)'),
        ),
        const SizedBox(height: 24),
      ]),
    );
  }
}
