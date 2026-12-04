import 'dart:convert';
import 'dart:io';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cómo está conectada la ticketera.
enum PrinterType { none, bluetooth, network }

class PrinterSettings {
  final PrinterType type;
  final String btMac;
  final String btName;
  final String ip;
  final int port;
  final bool paper58;
  final bool autoPrint;

  const PrinterSettings({
    this.type = PrinterType.none,
    this.btMac = '',
    this.btName = '',
    this.ip = '',
    this.port = 9100,
    this.paper58 = false,
    this.autoPrint = false,
  });

  bool get isConfigured =>
      (type == PrinterType.bluetooth && btMac.isNotEmpty) ||
      (type == PrinterType.network && ip.isNotEmpty);

  String get description => switch (type) {
        PrinterType.bluetooth => 'Bluetooth: ${btName.isEmpty ? btMac : btName}',
        PrinterType.network => 'Red WiFi: $ip:$port',
        PrinterType.none => 'Sin ticketera',
      };

  PrinterSettings copyWith({
    PrinterType? type,
    String? btMac,
    String? btName,
    String? ip,
    int? port,
    bool? paper58,
    bool? autoPrint,
  }) =>
      PrinterSettings(
        type: type ?? this.type,
        btMac: btMac ?? this.btMac,
        btName: btName ?? this.btName,
        ip: ip ?? this.ip,
        port: port ?? this.port,
        paper58: paper58 ?? this.paper58,
        autoPrint: autoPrint ?? this.autoPrint,
      );

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'btMac': btMac,
        'btName': btName,
        'ip': ip,
        'port': port,
        'paper58': paper58,
        'autoPrint': autoPrint,
      };

  factory PrinterSettings.fromJson(Map j) => PrinterSettings(
        type: PrinterType.values.firstWhere((t) => t.name == j['type'],
            orElse: () => PrinterType.none),
        btMac: '${j['btMac'] ?? ''}',
        btName: '${j['btName'] ?? ''}',
        ip: '${j['ip'] ?? ''}',
        port: int.tryParse('${j['port']}') ?? 9100,
        paper58: j['paper58'] == true,
        autoPrint: j['autoPrint'] == true,
      );
}

class TicketLine {
  final String name;
  final double quantity;
  final double price;
  const TicketLine(this.name, this.quantity, this.price);
  double get total => quantity * price;
}

/// Datos de un comprobante para imprimir.
class TicketData {
  final String docTypeId; // 01, 03, 80
  final String number; // F001-123
  final DateTime date;
  final String customerDocTypeId;
  final String customerNumber;
  final String customerName;
  final List<TicketLine> lines;
  final double totalTaxed;
  final double totalExonerated;
  final double totalIgv;
  final double total;
  final String paymentLabel;
  final String hash;

  const TicketData({
    required this.docTypeId,
    required this.number,
    required this.date,
    required this.customerDocTypeId,
    required this.customerNumber,
    required this.customerName,
    required this.lines,
    required this.totalTaxed,
    required this.totalExonerated,
    required this.totalIgv,
    required this.total,
    this.paymentLabel = '',
    this.hash = '',
  });

  String get typeLabel => switch (docTypeId) {
        '01' => 'FACTURA ELECTRONICA',
        '03' => 'BOLETA DE VENTA ELECTRONICA',
        '07' => 'NOTA DE CREDITO ELECTRONICA',
        _ => 'NOTA DE VENTA',
      };

  bool get isElectronic => docTypeId != '80';
}

/// Impresión directa en ticketeras térmicas ESC/POS por Bluetooth o por red.
class PrinterService {
  static const _prefsKey = 'qpos_printer_settings_v1';

  static Future<PrinterSettings> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
    if (raw == null) return const PrinterSettings();
    try {
      return PrinterSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      return const PrinterSettings();
    }
  }

  static Future<void> save(PrinterSettings s) async =>
      (await SharedPreferences.getInstance())
          .setString(_prefsKey, jsonEncode(s.toJson()));

  /// Impresoras Bluetooth ya emparejadas en el teléfono.
  static Future<List<BluetoothInfo>> pairedPrinters() async {
    if (kIsWeb) return [];
    await PrintBluetoothThermal.isPermissionBluetoothGranted;
    return PrintBluetoothThermal.pairedBluetooths;
  }

  /// Envía los bytes a la ticketera configurada. Devuelve null si salió bien,
  /// o el mensaje de error.
  static Future<String?> send(List<int> bytes, [PrinterSettings? s]) async {
    s ??= await load();
    if (kIsWeb) {
      return 'La impresión directa funciona en el celular o en la app de '
          'escritorio, no en el navegador.';
    }
    if (!s.isConfigured) return 'Configura la ticketera primero.';
    try {
      if (s.type == PrinterType.network) {
        final socket = await Socket.connect(s.ip, s.port,
            timeout: const Duration(seconds: 5));
        socket.add(bytes);
        await socket.flush();
        await socket.close();
        return null;
      }
      if (!await PrintBluetoothThermal.bluetoothEnabled) {
        return 'Activa el Bluetooth del teléfono.';
      }
      if (!await PrintBluetoothThermal.connectionStatus) {
        final ok = await PrintBluetoothThermal.connect(
            macPrinterAddress: s.btMac);
        if (!ok) return 'No se pudo conectar con ${s.btName}.';
      }
      final ok = await PrintBluetoothThermal.writeBytes(bytes);
      return ok ? null : 'La ticketera no recibió los datos.';
    } on SocketException catch (e) {
      return 'No se pudo conectar con ${s.ip}:${s.port} (${e.message}).';
    } catch (e) {
      return 'Error al imprimir: $e';
    }
  }

  static Future<Generator> _generator(PrinterSettings s) async {
    final profile = await CapabilityProfile.load();
    return Generator(s.paper58 ? PaperSize.mm58 : PaperSize.mm80, profile);
  }

  /// Datos de la empresa guardados al iniciar sesión.
  static Future<Map> _company() async {
    final prefs = await SharedPreferences.getInstance();
    // Preferir los datos de la ruta 'company' (nombre, RUC y dirección reales).
    try {
      final info = prefs.getString('qpos_company_info');
      if (info != null) {
        final m = jsonDecode(info) as Map;
        if ('${m['name']}'.isNotEmpty) return m;
      }
    } catch (_) {}
    final raw = prefs.getString('session_data');
    if (raw == null) return {};
    try {
      final data = jsonDecode(raw);
      final c = data is Map ? data['company'] : null;
      return c is Map ? c : {};
    } catch (_) {
      return {};
    }
  }

  /// Quita tildes y ñ, que muchas ticketeras imprimen mal.
  static String _plain(String s) {
    const from = 'áéíóúÁÉÍÓÚñÑüÜ°';
    const to = 'aeiouAEIOUnNuUo';
    final buf = StringBuffer();
    for (final ch in s.characters()) {
      final i = from.indexOf(ch);
      buf.write(i >= 0 ? to[i] : ch);
    }
    return buf.toString().replaceAll(RegExp(r'[^\x20-\x7E]'), '');
  }

  static String _m(double v) => v.toStringAsFixed(2);

  static Future<List<int>> buildTicket(TicketData t,
      [PrinterSettings? settings]) async {
    final s = settings ?? await load();
    final g = await _generator(s);
    final c = await _company();
    final ruc = '${c['number'] ?? c['ruc'] ?? ''}';
    final name = '${c['trade_name'] ?? c['name'] ?? ''}';
    final legalName = '${c['name'] ?? ''}';
    final address = '${c['address'] ?? ''}';
    const center = PosStyles(align: PosAlign.center);
    const right = PosStyles(align: PosAlign.right);
    final ymd = t.date.toIso8601String().substring(0, 10);
    final hms = t.date.toIso8601String().substring(11, 19);

    List<int> b = [];
    b += g.reset();
    if (name.isNotEmpty) {
      b += g.text(_plain(name),
          styles: const PosStyles(
              align: PosAlign.center,
              bold: true,
              height: PosTextSize.size2,
              width: PosTextSize.size1));
    }
    if (legalName.isNotEmpty && legalName != name) {
      b += g.text(_plain(legalName), styles: center);
    }
    if (ruc.isNotEmpty) b += g.text('RUC: $ruc', styles: center);
    if (address.isNotEmpty) b += g.text(_plain(address), styles: center);
    b += g.hr();
    b += g.text(t.typeLabel,
        styles: const PosStyles(align: PosAlign.center, bold: true));
    b += g.text(t.number,
        styles: const PosStyles(align: PosAlign.center, bold: true));
    b += g.hr();
    b += g.text('Fecha: $ymd  $hms');
    final docLabel = switch (t.customerDocTypeId) {
      '6' => 'RUC',
      '1' => 'DNI',
      _ => 'DOC',
    };
    b += g.text(_plain('Cliente: ${t.customerName}'));
    if (t.customerNumber.isNotEmpty) {
      b += g.text('$docLabel: ${t.customerNumber}');
    }
    b += g.hr();
    b += g.row([
      PosColumn(text: 'CANT', width: 2),
      PosColumn(text: 'DESCRIPCION', width: 6),
      PosColumn(text: 'TOTAL', width: 4, styles: right),
    ]);
    for (final l in t.lines) {
      final qty = l.quantity == l.quantity.roundToDouble()
          ? l.quantity.toStringAsFixed(0)
          : l.quantity.toStringAsFixed(2);
      b += g.row([
        PosColumn(text: qty, width: 2),
        PosColumn(text: _plain(l.name), width: 6),
        PosColumn(text: _m(l.total), width: 4, styles: right),
      ]);
      b += g.text('   P.U. ${_m(l.price)}');
    }
    b += g.hr();
    if (t.isElectronic) {
      if (t.totalTaxed > 0) b += _total(g, 'OP. GRAVADA', t.totalTaxed);
      if (t.totalExonerated > 0) {
        b += _total(g, 'OP. EXONERADA', t.totalExonerated);
      }
      b += _total(g, 'IGV 18%', t.totalIgv);
    }
    b += g.row([
      PosColumn(
          text: 'TOTAL S/',
          width: 6,
          styles: const PosStyles(bold: true, height: PosTextSize.size2)),
      PosColumn(
          text: _m(t.total),
          width: 6,
          styles: const PosStyles(
              align: PosAlign.right, bold: true, height: PosTextSize.size2)),
    ]);
    if (t.paymentLabel.isNotEmpty) {
      b += g.text(_plain('Pago: ${t.paymentLabel}'));
    }
    b += g.hr();

    if (t.isElectronic) {
      final parts = t.number.split('-');
      final qr = [
        ruc,
        t.docTypeId,
        parts.first,
        parts.length > 1 ? parts.sublist(1).join('-') : '',
        _m(t.totalIgv),
        _m(t.total),
        ymd,
        t.customerDocTypeId,
        t.customerNumber,
        t.hash,
        '',
      ].join('|');
      b += g.qrcode(qr, size: s.paper58 ? QRSize.size4 : QRSize.size5);
      if (t.hash.isNotEmpty) b += g.text('Hash: ${t.hash}', styles: center);
      b += g.text('Representacion impresa de la', styles: center);
      b += g.text(_plain(t.typeLabel.toLowerCase()), styles: center);
    }
    b += g.text('Gracias por su compra', styles: center);
    b += g.feed(3);
    b += g.cut();
    return b;
  }

  static List<int> _total(Generator g, String label, double v) => g.row([
        PosColumn(text: label, width: 8),
        PosColumn(
            text: _m(v), width: 4, styles: const PosStyles(align: PosAlign.right)),
      ]);

  static Future<List<int>> buildTestTicket(PrinterSettings s) async {
    final g = await _generator(s);
    return [
      ...g.reset(),
      ...g.text('Quipu',
          styles: const PosStyles(
              align: PosAlign.center, bold: true, height: PosTextSize.size2)),
      ...g.text('Prueba de impresion', styles: const PosStyles(align: PosAlign.center)),
      ...g.text(s.description, styles: const PosStyles(align: PosAlign.center)),
      ...g.text(DateTime.now().toString().substring(0, 19),
          styles: const PosStyles(align: PosAlign.center)),
      ...g.feed(3),
      ...g.cut(),
    ];
  }

  /// Arma el ticket y lo envía. Devuelve null si salió bien.
  static Future<String?> printTicket(TicketData t) async {
    final s = await load();
    if (!s.isConfigured) return 'Configura la ticketera primero.';
    try {
      return await send(await buildTicket(t, s), s);
    } catch (e) {
      return 'Error al preparar el ticket: $e';
    }
  }
}

extension on String {
  Iterable<String> characters() => runes.map(String.fromCharCode);
}
