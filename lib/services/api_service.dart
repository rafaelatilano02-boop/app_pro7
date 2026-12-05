import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';

/// Operaciones de venta: login, POS, historial, caja, anulaciones y SUNAT.
/// La conexión base (cabeceras, GET/POST, errores) vive en [ApiClient].
class ApiService {
  static const String baseDomain = ApiClient.baseDomain;

  // ───────────────────────── Sesión ─────────────────────────

  static Future login({
    required String subdomain,
    required String email,
    required String password,
  }) async {
    final cleanSubdomain = subdomain.trim().toLowerCase();
    final baseUrl = 'https://$cleanSubdomain.$baseDomain/api';
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/login'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'email': email.trim(), 'password': password}),
      );
      final data = jsonDecode(response.body);
      if (response.statusCode == 200 && data['success'] == true) {
        await ApiClient.saveSession(
          subdomain: cleanSubdomain,
          baseUrl: baseUrl,
          data: data,
        );
      }
      return data;
    } catch (e) {
      return {
        'success': false,
        'message': 'No se pudo conectar con $cleanSubdomain.$baseDomain ($e)',
      };
    }
  }

  static Future<void> logout() => ApiClient.clearSession();

  static Future getAuthHeaders() => ApiClient.headers();
  static Future getBaseUrl() => ApiClient.baseUrl();
  static Future getTenantRootUrl() => ApiClient.tenantRootUrl();

  // ───────────────────────── Datos del POS ─────────────────────────

  /// Series del establecimiento. En PRO7 `document/series` solo trae
  /// facturas/boletas/guías; las de Nota de Venta (80) vienen de
  /// `sale-note/series`, así que se juntan ambas.
  static Future getSeries() async {
    final docs = await ApiClient.getJson('/document/series');
    final notes = await ApiClient.getJson('/sale-note/series');
    final all = <dynamic>[];
    final seen = <String>{};
    for (final s in [
      ...ApiClient.extractList(docs),
      ...ApiClient.extractList(notes),
    ]) {
      if (s is! Map) continue;
      final key = '${s['id'] ?? ''}-${s['document_type_id']}-${s['number']}';
      if (seen.add(key)) all.add(s);
    }
    return all;
  }

  /// Métodos de pago y destinos (Caja/Bancos) del sistema
  static Future getPaymentMethods() async {
    final data = await ApiClient.getJson('/document/paymentmethod');
    return {
      'methods': ApiClient.extractList(data, 'payment_method_type'),
      'destinations': ApiClient.extractList(data, 'payment_destinations'),
    };
  }

  /// Buscar productos con `document/search-items` de PRO7. Con el texto
  /// vacío el servidor devuelve todos los productos activos.
  static Future searchItems(String query, {bool byBarcode = false}) async {
    final q = query.trim();
    final data = await ApiClient.getJson(
      '/document/search-items?input=${Uri.encodeComponent(q)}'
      '${byBarcode ? '&search_by_barcode=1' : ''}',
    );
    return ApiClient.extractList(data, 'items');
  }

  /// Código interno que se envía a SUNAT/PRO7 para un producto del carrito.
  /// PRO7 ubica el producto por `codigo_interno`; si no lo encuentra crea
  /// uno nuevo, así que debe ser el internal_id real y no el id.
  static String internalCodeOf(Map item) {
    final code = '${item['internal_id'] ?? ''}'.trim();
    return code.isNotEmpty && code != 'null' ? code : '${item['id']}';
  }

  /// Buscar producto exacto por código de barras o código interno
  static Future findItemByBarcode(String code) async {
    final clean = code.trim();
    if (clean.isEmpty) return null;
    final byBarcode = await searchItems(clean, byBarcode: true);
    if (byBarcode is List && byBarcode.isNotEmpty) return byBarcode.first;
    final items = await searchItems(clean);
    if (items is! List || items.isEmpty) return null;
    for (var item in items) {
      final barcode = (item['barcode'] ?? '').toString().trim();
      final internalId = (item['internal_id'] ?? '').toString().trim();
      if (barcode == clean || internalId == clean) return item;
    }
    return items.length == 1 ? items.first : null;
  }

  static Future searchCustomers(String query, {String docType = '03'}) async {
    final data = await ApiClient.getJson(
      '/document/search-customers?input=${Uri.encodeComponent(query.trim())}&document_type_id=$docType',
    );
    return ApiClient.extractList(data, 'customers');
  }

  /// Consultar DNI (8 dígitos) o RUC (11 dígitos) vía ApiPeruDev de PRO7
  static Future consultDocument(String number) async {
    final clean = number.trim();
    final type = clean.length == 11 ? 'ruc' : 'dni';
    final data = await ApiClient.getJson('/service/$type/$clean');
    return data ?? {'success': false, 'message': 'Error consultando $type'};
  }

  /// Crear nuevo cliente en el sistema
  static Future createCustomer({
    required String identityDocTypeId,
    required String number,
    required String name,
    String address = '-',
    String email = '',
    String telephone = '',
  }) async {
    // Si el documento ya existe, no se intenta crear de nuevo.
    final doc = number.trim();
    if (doc.isNotEmpty && doc != '99999999') {
      try {
        final found = await searchCustomers(
          doc,
          docType: doc.length == 11 ? '01' : '03',
        );
        final exists = found.any(
          (c) => c is Map && '${c['number']}'.trim() == doc,
        );
        if (exists) {
          return {
            'success': false,
            'duplicate': true,
            'message': 'Cliente ya ha sido registrado',
          };
        }
      } catch (_) {}
    }
    return ApiClient.postJson('/person', {
      'type': 'customers',
      'identity_document_type_id': identityDocTypeId,
      'number': number.trim(),
      'name': name.trim(),
      'country_id': 'PE',
      'address': address.trim().isEmpty ? '-' : address.trim(),
      'email': email.trim(),
      'telephone': telephone.trim(),
    }, errorPrefix: 'Error al guardar cliente');
  }

  // ───────────────────────── Emisión ─────────────────────────

  /// Emitir Boleta (03) o Factura (01)
  static Future createDocument(Map payload) =>
      ApiClient.postJson('/documents', payload, errorPrefix: 'Error de red');

  /// Nota de venta. La pantalla arma el pedido con el mismo formato de
  /// boletas/facturas; PRO7 (`api/sale-note`) usa su formato interno
  /// (series_id, customer_id, items con item_id...), así que se convierte.
  static Future createSaleNote(Map payload) async {
    try {
      final seriesNumber = '${payload['serie_documento'] ?? ''}';
      final seriesId = await _saleNoteSeriesId(seriesNumber);
      if (seriesId == null) {
        return {
          'success': false,
          'message':
              'No se encontró la serie de Nota de Venta '
              '"$seriesNumber" en este establecimiento. Créala en PRO7.',
        };
      }
      final client = payload['datos_del_cliente_o_receptor'] is Map
          ? payload['datos_del_cliente_o_receptor'] as Map
          : const {};
      final customerId = await _resolveCustomerId(
        payload['customer_id'],
        client,
      );
      if (customerId == null) {
        return {
          'success': false,
          'message': 'No se pudo identificar al cliente en PRO7.',
        };
      }

      final date = '${payload['fecha_de_emision'] ?? ApiClient.today()}';
      final time = '${payload['hora_de_emision'] ?? ApiClient.nowTime()}';
      final currency = '${payload['codigo_tipo_moneda'] ?? 'PEN'}';
      final num = ApiClient.toDouble;

      final items = (payload['items'] as List? ?? []).whereType<Map>().map((r) {
        final itemId = r['item_id'];
        return {
          'item_id': itemId,
          'item': {
            'id': itemId,
            'item_id': itemId,
            'description': '${r['descripcion'] ?? ''}',
            'internal_id': '${r['codigo_interno'] ?? ''}',
            'unit_type_id': '${r['unidad_de_medida'] ?? 'NIU'}',
            'currency_type_id': currency,
            'sale_unit_price': num(r['precio_unitario']),
            'sale_affectation_igv_type_id':
                '${r['codigo_tipo_afectacion_igv'] ?? '10'}',
            'presentation': null,
            'lots': [],
          },
          'quantity': num(r['cantidad'], 1),
          'unit_value': num(r['valor_unitario']),
          'affectation_igv_type_id':
              '${r['codigo_tipo_afectacion_igv'] ?? '10'}',
          'total_base_igv': num(r['total_base_igv']),
          'percentage_igv': num(r['porcentaje_igv']),
          'total_igv': num(r['total_igv']),
          'total_taxes': num(r['total_impuestos']),
          'price_type_id': '${r['codigo_tipo_precio'] ?? '01'}',
          'unit_price': num(r['precio_unitario']),
          'total_value': num(r['total_valor_item']),
          'total_discount': 0,
          'total_charge': 0,
          'total': num(r['total_item']),
          'attributes': [],
          'charges': [],
          'discounts': [],
        };
      }).toList();

      final payments = (payload['pagos'] as List? ?? [])
          .whereType<Map>()
          .map(
            (p) => {
              'id': null,
              'date_of_payment': date,
              'payment_method_type_id': '${p['codigo_metodo_pago'] ?? '01'}',
              'payment_destination_id': p['codigo_destino_pago'] ?? 'cash',
              'reference': p['referencia'],
              'payment': num(p['monto']),
            },
          )
          .toList();

      final totals = payload['totales'] is Map ? payload['totales'] as Map : {};
      final total = num(totals['total_venta']);
      final totalIgv = num(totals['total_igv']);

      return await ApiClient.postJson('/sale-note', {
        'id': null,
        'series_id': seriesId,
        'number': '#',
        'prefix': 'NV',
        'establishment_id': null,
        'date_of_issue': date,
        'time_of_issue': time,
        'due_date': date,
        'customer_id': customerId,
        'currency_type_id': currency,
        'exchange_rate_sale': 1,
        'type_period': null,
        'quantity_period': 0,
        'payment_method_type_id': payments.isNotEmpty
            ? payments.first['payment_method_type_id']
            : '01',
        'total_prepayment': 0,
        'total_charge': 0,
        'total_discount': 0,
        'total_exportation': 0,
        'total_free': 0,
        'total_taxed': num(totals['total_operaciones_gravadas']),
        'total_unaffected': num(totals['total_operaciones_inafectas']),
        'total_exonerated': num(totals['total_operaciones_exoneradas']),
        'total_igv': totalIgv,
        'total_base_isc': 0,
        'total_isc': 0,
        'total_base_other_taxes': 0,
        'total_other_taxes': 0,
        'total_plastic_bag_taxes': 0,
        'total_taxes': num(totals['total_impuestos'], totalIgv),
        'total_value': num(totals['total_valor']),
        'subtotal': total,
        'total': total,
        'items': items,
        'payments': payments,
        'paid': payments.isNotEmpty,
        'observation': null,
      }, errorPrefix: 'Error de red');
    } catch (e) {
      return {'success': false, 'message': 'Error al crear nota de venta: $e'};
    }
  }

  /// id de la serie de Nota de Venta con ese número (ej. NV01).
  static Future<dynamic> _saleNoteSeriesId(String number) async {
    final list = ApiClient.extractList(
      await ApiClient.getJson('/sale-note/series'),
    );
    Map? first;
    for (final s in list.whereType<Map>()) {
      first ??= s;
      if ('${s['number']}' == number) return s['id'];
    }
    return first?['id'];
  }

  /// id del cliente en PRO7: el elegido en pantalla, o se busca por número
  /// (CLIENTES VARIOS sale de `persons/default-customer/80`); si no existe
  /// se registra.
  static Future<dynamic> _resolveCustomerId(dynamic id, Map client) async {
    if (id != null && '$id'.isNotEmpty && '$id' != 'null') return id;
    final number = '${client['numero_documento'] ?? ''}'.trim();
    if (number.isEmpty || number == '99999999' || number == '00000000') {
      final def = await ApiClient.getJson('/persons/default-customer/80');
      if (def is Map && def['data'] is Map && def['data']['id'] != null) {
        return def['data']['id'];
      }
    }
    if (number.isNotEmpty) {
      final found = await ApiClient.getJson(
        '/document/search-customers?input=${Uri.encodeComponent(number)}',
      );
      for (final c in ApiClient.extractList(
        found,
        'customers',
      ).whereType<Map>()) {
        if ('${c['number']}' == number) return c['id'];
      }
    }
    final created = await createCustomer(
      identityDocTypeId: '${client['codigo_tipo_documento_identidad'] ?? '0'}',
      number: number.isEmpty ? '99999999' : number,
      name:
          '${client['apellidos_y_nombres_o_razon_social'] ?? 'CLIENTES VARIOS'}',
      address: '${client['direccion'] ?? '-'}',
    );
    if (created['success'] == true) {
      return created['id'] ??
          (created['data'] is Map ? created['data']['id'] : null);
    }
    return null;
  }

  /// URLs de impresión/descarga PDF (80mm y A4)
  static Future buildPdfUrls({
    required String externalId,
    required bool isSaleNote,
  }) async {
    final root = await ApiClient.tenantRootUrl();
    final prefix = isSaleNote
        ? '$root/sale-notes/print'
        : '$root/print/document';
    return {
      'ticket': '$prefix/$externalId/ticket',
      'a4': '$prefix/$externalId/a4',
    };
  }

  // ───────────────────────── PDF y WhatsApp ─────────────────────────

  static Future openPdfUrl(String pdfUrl) =>
      launchUrl(Uri.parse(pdfUrl), mode: LaunchMode.externalApplication);

  /// Compartir archivo PDF físico en móvil o abrir descarga en Web
  static Future sharePdfFile({
    required String pdfUrl,
    required String fileName,
    String text = '',
  }) async {
    if (kIsWeb) {
      await openPdfUrl(pdfUrl);
      return;
    }
    final res = await http.get(Uri.parse(pdfUrl));
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName.pdf');
    await file.writeAsBytes(res.bodyBytes);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], text: text),
    );
  }

  static Future sendWhatsAppLink({
    required String phone,
    required String docNumber,
    required double total,
    required String pdfUrl,
    String docLabel = 'comprobante electrónico',
  }) async {
    var cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPhone.length == 9) cleanPhone = '51$cleanPhone';
    final message =
        'Hola, adjuntamos su $docLabel *$docNumber* por *S/ ${total.toStringAsFixed(2)}*.\n\nDescargue su PDF aquí:\n$pdfUrl';
    final encoded = Uri.encodeComponent(message);
    final waUri = Uri.parse(
      cleanPhone.isNotEmpty
          ? 'https://wa.me/$cleanPhone?text=$encoded'
          : 'https://wa.me/?text=$encoded',
    );
    await launchUrl(waUri, mode: LaunchMode.externalApplication);
  }

  // ───────────────────────── Historial ─────────────────────────

  /// Historial unificado de Boletas, Facturas, NC y Notas de Venta
  static Future getSalesHistory({
    required String startDate,
    required String endDate,
  }) async {
    final List combined = [];

    try {
      final res = await ApiClient.get('/documents/lists/$startDate/$endDate');
      if (res.statusCode == 200) {
        for (var d in ApiClient.extractList(jsonDecode(res.body))) {
          combined.add(_mapDocument(d));
        }
      }
    } catch (_) {}

    try {
      final res = await ApiClient.get(
        '/sale-note/lists?startDate=$startDate&endDate=$endDate',
      );
      if (res.statusCode == 200) {
        // PRO7 ignora las fechas en sale-note/lists (devuelve las últimas),
        // así que se filtran aquí.
        for (var s in ApiClient.extractList(jsonDecode(res.body))) {
          final d = '${s is Map ? s['date_of_issue'] ?? '' : ''}';
          final day = d.length >= 10 ? d.substring(0, 10) : d;
          if (day.isNotEmpty &&
              (day.compareTo(startDate) < 0 || day.compareTo(endDate) > 0)) {
            continue;
          }
          combined.add(_mapSaleNote(s));
        }
      }
    } catch (_) {}

    // Del más reciente al más antiguo
    combined.sort((a, b) {
      final cmpDate = b['date_of_issue'].toString().compareTo(
        a['date_of_issue'].toString(),
      );
      if (cmpDate != 0) return cmpDate;
      // Mismo día: por hora real de emisión (HH:mm:ss), más reciente primero.
      final cmpTime = b['time_of_issue'].toString().compareTo(
        a['time_of_issue'].toString(),
      );
      if (cmpTime != 0) return cmpTime;
      return b['number'].toString().compareTo(a['number'].toString());
    });
    return combined;
  }

  static Map _mapDocument(dynamic d) {
    final customer = d['customer'] is Map ? d['customer'] : {};
    final stateObj = d['state_type'] is Map ? d['state_type'] : {};
    final docTypeId = (d['document_type_id'] ?? '03').toString();

    // Número completo SERIE-NUMERO (ej: F001-12 o B001-90)
    final seriesObj = d['series'] is Map
        ? d['series']
        : (d['document_series'] is Map ? d['document_series'] : {});
    final rawFull = (d['full_number'] ?? d['number_full'] ?? '')
        .toString()
        .trim();
    final seriesStr =
        (d['series'] is String ? d['series'] : null) ??
        (d['serie_documento'] ??
                d['series_number'] ??
                seriesObj['number'] ??
                seriesObj['series'] ??
                '')
            .toString()
            .trim();
    final numStr = (d['number'] ?? d['numero_documento'] ?? '')
        .toString()
        .trim();

    String number = numStr;
    if (rawFull.isNotEmpty) {
      number = rawFull;
    } else if (seriesStr.isNotEmpty && numStr.isNotEmpty) {
      number = numStr.startsWith('$seriesStr-') ? numStr : '$seriesStr-$numStr';
    }

    // Estado (05 = Aceptado, 11 = Anulado, 13 = Por anular, 01 = Registrado)
    final stateId =
        (d['state_type_id'] ??
                stateObj['id'] ??
                d['state_type_code'] ??
                (d['voided'] == true ? '13' : '01'))
            .toString();
    var stateDesc =
        (d['state_type_description'] ??
                stateObj['description'] ??
                d['state_description'] ??
                '')
            .toString()
            .trim();
    if (stateDesc.isEmpty) {
      stateDesc =
          const {
            '11': 'Anulado',
            '13': 'Por anular',
            '05': 'Aceptado',
          }[stateId] ??
          'Registrado';
    }

    final typeLabel =
        const {'01': 'FACTURA', '07': 'NOTA CRÉDITO'}[docTypeId] ?? 'BOLETA';

    return {
      'id': d['id'],
      'is_sale_note': false,
      'document_type_id': docTypeId,
      'type_label': typeLabel,
      'number': number,
      'date_of_issue': (d['date_of_issue'] ?? '').toString(),
      'time_of_issue': (d['time_of_issue'] ?? '').toString(),
      'customer_name':
          (d['customer_name'] ?? customer['name'] ?? 'CLIENTES VARIOS')
              .toString(),
      'customer_number': (d['customer_number'] ?? customer['number'] ?? '')
          .toString(),
      'customer_phone': (customer['telephone'] ?? '').toString(),
      'total': ApiClient.toDouble(d['total']),
      'state_type_description': stateDesc,
      'state_type_id': stateId,
      'external_id': (d['external_id'] ?? '').toString(),
    };
  }

  static Map _mapSaleNote(dynamic s) {
    final customer = s['customer'] is Map ? s['customer'] : {};
    final stateObj = s['state_type'] is Map ? s['state_type'] : {};
    final stateId = (s['state_type_id'] ?? stateObj['id'] ?? '01').toString();
    final stateDesc =
        (s['state_type_description'] ??
                stateObj['description'] ??
                (stateId == '11' ? 'Anulado' : 'Registrado'))
            .toString();
    final fullNumber =
        s['full_number'] ??
        (s['number'].toString().contains('-')
            ? s['number']
            : '${s['series']}-${s['number']}');

    return {
      'id': s['id'],
      'is_sale_note': true,
      'document_type_id': '80',
      'type_label': 'NOTA DE VENTA',
      'number': fullNumber.toString(),
      'date_of_issue': (s['date_of_issue'] ?? '').toString(),
      'time_of_issue': (s['time_of_issue'] ?? '').toString(),
      'customer_name':
          (s['customer_name'] ?? customer['name'] ?? 'CLIENTES VARIOS')
              .toString(),
      'customer_number': (s['customer_number'] ?? customer['number'] ?? '')
          .toString(),
      'customer_phone': (customer['telephone'] ?? '').toString(),
      'total': ApiClient.toDouble(s['total']),
      'state_type_description': stateDesc,
      'state_type_id': stateId,
      'external_id': (s['external_id'] ?? '').toString(),
    };
  }

  /// Reenvía a SUNAT un comprobante que quedó "Registrado".
  /// El VPS tiene GET documents/send/{id}; el POST documents/send con
  /// external_id queda como respaldo.
  static Future<Map> resendDocument({
    required dynamic id,
    required String externalId,
  }) async {
    // PRO7 solo expone POST api/documents/send con external_id
    // (GET documents/send/{id} es una ruta web que pide sesión).
    if (externalId.isEmpty) {
      return {
        'success': false,
        'message': 'Este comprobante no tiene código externo para reenviarlo.',
      };
    }
    return ApiClient.postJson('/documents/send', {'external_id': externalId});
  }

  /// Datos de la empresa conectada desde la ruta `company`:
  /// {name, trade_name, number, address, establishment, series}.
  /// Se guarda en el equipo para mostrarlo sin esperar a la red.
  static Future<Map> getCompanyInfo({bool refresh = true}) async {
    final prefs = await SharedPreferences.getInstance();
    Map cached = {};
    try {
      final raw = prefs.getString('qpos_company_info');
      if (raw != null) cached = jsonDecode(raw) as Map;
    } catch (_) {}
    if (!refresh && cached.isNotEmpty) return cached;

    final data = await ApiClient.getJson('/company');
    if (data is! Map) return cached;
    final company = data['company'] is Map ? data['company'] as Map : {};
    final estList = data['establishments'] is List
        ? data['establishments'] as List
        : const [];
    final est = estList.isNotEmpty && estList.first is Map
        ? estList.first as Map
        : {};
    final info = {
      'name': '${company['name'] ?? ''}',
      // Si no hay nombre comercial se usa la razón social.
      'trade_name': '${company['trade_name'] ?? ''}'.trim().isEmpty
          ? '${company['name'] ?? ''}'
          : '${company['trade_name']}',
      'number': '${company['number'] ?? ''}',
      'address': '${est['address'] ?? company['address'] ?? ''}',
      'establishment': '${est['description'] ?? ''}',
      'telephone': '${est['telephone'] ?? company['telephone'] ?? ''}',
      'email': '${est['email'] ?? company['email'] ?? ''}',
      'series': data['series'] is List ? data['series'] : const [],
    };
    await prefs.setString('qpos_company_info', jsonEncode(info));
    await _rememberCompanyName(prefs, '${info['trade_name']}');
    return info;
  }

  static const String _knownCompaniesKey = 'qpos_known_companies_v1';

  /// Guarda el nombre comercial de cada subdominio usado en este equipo
  /// para saludar con "Bienvenido, Empresa" en el login (no se borra al
  /// cerrar sesión).
  static Future<void> _rememberCompanyName(
    SharedPreferences prefs,
    String name,
  ) async {
    final sub = prefs.getString('subdomain') ?? '';
    if (sub.isEmpty || name.trim().isEmpty) return;
    final known = await knownCompanies();
    known[sub] = name.trim();
    await prefs.setString(_knownCompaniesKey, jsonEncode(known));
  }

  static final Map<String, String> _lookupCache = {};

  /// Busca el nombre comercial de una empresa antes de iniciar sesión,
  /// leyendo la página pública de login del subdominio. Devuelve '' si no
  /// lo encuentra (subdominio inexistente, sin conexión, etc.).
  static Future<String> lookupCompanyName(String subdomain) async {
    final sub = subdomain.trim().toLowerCase();
    if (sub.length < 2 || !RegExp(r'^[a-z0-9-]+$').hasMatch(sub)) return '';
    final cached = _lookupCache[sub];
    if (cached != null) return cached;
    try {
      final res = await http
          .get(
            Uri.parse('https://$sub.$baseDomain/login'),
            headers: {'Accept': 'text/html'},
          )
          .timeout(const Duration(seconds: 6));
      var name = '';
      if (res.statusCode == 200) {
        final html = utf8.decode(res.bodyBytes, allowMalformed: true);
        // Login del facturador: <h1 class="auth__title">Bienvenido a<br>EMPRESA</h1>
        final patterns = [
          RegExp(
            r'Bienvenido a\s*(?:</span>)?\s*(?:<br\s*/?>)?\s*(?:<b>)?\s*([^<]+)<',
          ),
          RegExp(r'sl-ticket__brand[^>]*>([^<]+)<'),
          RegExp(r'Ingresa a ([^<]+)</h1>'),
        ];
        for (final p in patterns) {
          final m = p.firstMatch(html);
          if (m != null) {
            name = _decodeHtml(m.group(1)!.trim());
            if (name.isNotEmpty) break;
          }
        }
      }
      _lookupCache[sub] = name;
      return name;
    } catch (_) {
      return '';
    }
  }

  static String _decodeHtml(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&rsquo;', '’')
      .replaceAll('&lsquo;', '‘')
      .replaceAll('&aacute;', 'á')
      .replaceAll('&eacute;', 'é')
      .replaceAll('&iacute;', 'í')
      .replaceAll('&oacute;', 'ó')
      .replaceAll('&uacute;', 'ú')
      .replaceAll('&ntilde;', 'ñ')
      .replaceAll('&Ntilde;', 'Ñ')
      .replaceAllMapped(
        RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.parse(m.group(1)!)),
      )
      .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static Future<Map<String, String>> knownCompanies() async {
    final raw = (await SharedPreferences.getInstance()).getString(
      _knownCompaniesKey,
    );
    try {
      if (raw != null) {
        return (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v'));
      }
    } catch (_) {}
    return {};
  }

  /// Detalle completo de un comprobante (/documents/record/{id})
  static Future getDocumentRecord(dynamic documentId) async {
    try {
      final res = await ApiClient.get('/documents/record/$documentId');
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        return decoded is Map && decoded['data'] is Map
            ? decoded['data']
            : decoded;
      }
    } catch (_) {}
    return null;
  }

  // ───────────────────────── Caja chica ─────────────────────────

  static Future checkCashStatus() async {
    try {
      // PRO7: success=true significa que YA hay una caja abierta.
      final res = await ApiClient.get('/cash/check-open-cash');
      if (res.statusCode == 200) return jsonDecode(res.body);
    } catch (_) {}
    return {'success': false};
  }

  /// Devuelve la caja abierta del usuario, o null si no hay ninguna.
  /// Usa la misma regla que la pantalla de Caja (state = true/1).
  static Future<Map?> getOpenCash() async {
    final list = await getCashRecords();
    for (final item in (list is List ? list : [])) {
      if (item is Map && (item['state'] == true || item['state'] == 1)) {
        return Map.from(item);
      }
    }
    return null;
  }

  static Future getCashRecords() async {
    try {
      final res = await ApiClient.get('/cash/records');
      if (res.statusCode == 200) {
        return ApiClient.extractList(jsonDecode(res.body));
      }
    } catch (_) {}
    return [];
  }

  /// Abre caja chica con POST api/cash (PRO7 asigna el usuario de la sesión).
  static Future openCash(double beginningBalance) async {
    if (await getOpenCash() != null) {
      return {
        'success': false,
        'message': 'Ya tienes una caja abierta. Ciérrala antes de abrir otra.',
      };
    }
    final body = {
      'id': null,
      'user_id': null,
      'beginning_balance': beginningBalance,
      'final_balance': 0,
      'income': 0,
      'state': true,
      'reference_number': null,
    };
    final res = await ApiClient.postJson('/cash', body);
    // Respaldo: api/cash/open (routes/api.php) hace lo mismo.
    if (res['success'] != true &&
        '${res['message']}'.contains('no tiene la ruta')) {
      return ApiClient.postJson('/cash/open', body);
    }
    return res;
  }

  static Future closeCash(dynamic cashId) async {
    final data = await ApiClient.getJson('/cash/close/$cashId');
    return data ?? {'success': false, 'message': 'Error de conexión'};
  }

  /// Vincula un comprobante recién emitido (y sus pagos) a la caja abierta,
  /// igual que hace el POS web. Sin esto el reporte de caja muestra los
  /// métodos de pago y el total de ventas en 0.
  static Future<bool> linkSaleToCash({
    dynamic documentId,
    dynamic saleNoteId,
  }) async {
    if (documentId == null && saleNoteId == null) return false;
    try {
      final res = await ApiClient.post('/cash/store-cash-document', {
        if (documentId != null) 'document_id': documentId,
        if (saleNoteId != null) 'sale_note_id': saleNoteId,
      });
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future buildCashReportUrls(dynamic cashId) async {
    // Reporte general de caja del módulo MobileApp de PRO7 (no pide token).
    final baseUrl = await ApiClient.baseUrl();
    return {
      'ticket': '$baseUrl/cash/general-report/$cashId/ticket',
      'a4': '$baseUrl/cash/general-report/$cashId/a4',
    };
  }

  // ───────────────────────── Anulaciones y resúmenes SUNAT ─────────────────────────

  static const String _summariesCacheKey = 'qpos_sunat_summaries_v1';

  /// Busca una clave en la respuesta, también dentro de objetos anidados
  /// (cada servidor arma la respuesta de /voided un poco distinto).
  static String _findValue(dynamic data, String key) {
    if (data is Map) {
      final v = data[key];
      if (v != null && '$v'.trim().isNotEmpty && '$v' != 'null') {
        return '$v'.trim();
      }
      for (final child in data.values) {
        final found = _findValue(child, key);
        if (found.isNotEmpty) return found;
      }
    } else if (data is List) {
      for (final child in data) {
        final found = _findValue(child, key);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  static Future<List> _readSummaries() async {
    final raw = (await SharedPreferences.getInstance()).getString(
      _summariesCacheKey,
    );
    try {
      return raw != null ? (jsonDecode(raw) as List) : [];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _writeSummaries(List list) async =>
      (await SharedPreferences.getInstance()).setString(
        _summariesCacheKey,
        jsonEncode(list),
      );

  /// Guarda o actualiza localmente una baja o resumen para consultar su
  /// estado después. Si ya existía, conserva los datos que la nueva
  /// respuesta no trae (nombre, código externo, ticket).
  static Future<void> _saveSummaryRecord({
    required String type, // 'voided' o 'summaries'
    required String dateStr,
    String? recordId,
    String externalId = '',
    String ticket = '',
    String? label,
    String? stateDesc,
    String documentExternalId = '',
    String segment = '', // ruta usada: 'voided' o 'summaries'
  }) async {
    try {
      final list = await _readSummaries();
      final idx = list.indexWhere(
        (item) =>
            item is Map &&
            ((recordId != null && '${item['id']}' == recordId) ||
                (externalId.isNotEmpty && item['external_id'] == externalId) ||
                (ticket.isNotEmpty && item['ticket'] == ticket)),
      );
      final Map old = idx >= 0 ? Map.from(list[idx]) : {};
      String keep(String v, String key, [String fallback = '']) {
        if (v.isNotEmpty) return v;
        final o = '${old[key] ?? ''}';
        return o.isNotEmpty && o != 'null' ? o : fallback;
      }

      final entry = {
        'id':
            recordId ?? old['id'] ?? '${DateTime.now().millisecondsSinceEpoch}',
        'type': type,
        'date': dateStr,
        'identifier': keep(
          label ?? '',
          'identifier',
          ticket.isNotEmpty ? 'Ticket $ticket' : 'Resumen',
        ),
        'external_id': keep(externalId, 'external_id'),
        'ticket': keep(ticket, 'ticket'),
        'document_external_id': keep(
          documentExternalId,
          'document_external_id',
        ),
        'segment': keep(segment, 'segment'),
        'state_type_description': keep(
          stateDesc ?? '',
          'state_type_description',
          'Enviado / Pendiente',
        ),
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (idx >= 0) list.removeAt(idx);
      list.insert(0, entry);
      await _writeSummaries(list);
    } catch (_) {}
  }

  static const String _hiddenVoidedKey = 'qpos_hidden_voided_docs_v1';

  /// Comprobantes "Por anular" que el usuario quitó de la lista de bajas.
  static Future<Set<String>> getHiddenVoidedDocs() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_hiddenVoidedKey) ?? []).toSet();
  }

  static Future<void> hideVoidedDoc(String documentExternalId) async {
    if (documentExternalId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final set = (prefs.getStringList(_hiddenVoidedKey) ?? []).toSet()
      ..add(documentExternalId);
    await prefs.setStringList(_hiddenVoidedKey, set.toList());
  }

  static Future<void> clearHiddenVoidedDocs() async =>
      (await SharedPreferences.getInstance()).remove(_hiddenVoidedKey);

  /// Quita una baja o resumen de la lista local.
  static Future<void> deleteSummaryRecord(String id) async {
    final list = await _readSummaries();
    list.removeWhere((item) => item is Map && '${item['id']}' == id);
    await _writeSummaries(list);
  }

  /// Las boletas (y sus notas, serie B...) se anulan con un Resumen diario
  /// tipo 3; las facturas con Comunicación de baja (/voided).
  static bool isBoletaGroup(String documentTypeId, String number) =>
      documentTypeId == '03' ||
      (['07', '08'].contains(documentTypeId) &&
          number.trim().toUpperCase().startsWith('B'));

  /// Anular Boleta/Factura o Nota de Venta (/sale-notes/anulate/{id})
  static Future voidDocument({
    required dynamic id,
    required String externalId,
    required bool isSaleNote,
    required String description,
    String? dateOfIssue,
    String? fallbackLabel,
    String documentTypeId = '',
    String number = '',
  }) async {
    try {
      if (isSaleNote) {
        // PRO7 no tiene ruta API para anular notas de venta
        // (sale-notes/anulate/{id} es web y pide sesión). Se intenta por si
        // el servidor la agrega en api.php; si no, se avisa.
        final r = await ApiClient.getFirstJson([
          '/sale-notes/anulate/$id',
          '/sale-note/anulate/$id',
        ]);
        if (r['success'] == true) return r;
        return {
          'success': false,
          'message':
              'PRO7 no permite anular notas de venta desde la app. '
              'Anúlala desde el sistema web.',
        };
      }

      final boleta = isBoletaGroup(documentTypeId, number);
      // Para boletas el servidor busca la fecha como yyyy-mm-dd.
      final cleanDate = boleta
          ? _isoDate(dateOfIssue ?? ApiClient.today())
          : _normalizeDate(dateOfIssue ?? ApiClient.today());
      final segment = boleta ? 'summaries' : 'voided';
      final documentos = [
        {'external_id': externalId, 'motivo_anulacion': description.trim()},
      ];
      final res = await ApiClient.post(
        '/$segment',
        boleta
            ? {
                'fecha_de_emision_de_documentos': cleanDate,
                'codigo_tipo_proceso': '3',
                'documentos': documentos,
              }
            : {
                'fecha_de_emision_de_documentos': cleanDate,
                'documentos': documentos,
              },
      );
      final raw = jsonDecode(res.body);
      final decoded = raw is Map ? ApiClient.normalizeErrors(raw) : raw;
      if (decoded is Map && decoded['success'] == true) {
        // El código externo de la BAJA no es el del comprobante: si la
        // respuesta devuelve el mismo, no sirve para consultar el estado.
        var voidedId = _findValue(decoded, 'external_id');
        if (voidedId == externalId) voidedId = '';
        final ticket = _findValue(decoded, 'ticket');
        await _saveSummaryRecord(
          type: 'voided',
          dateStr: _isoDate(cleanDate),
          externalId: voidedId,
          ticket: ticket,
          documentExternalId: externalId,
          segment: segment,
          label: (fallbackLabel?.trim().isNotEmpty ?? false)
              ? fallbackLabel!.trim()
              : 'Baja $externalId',
          stateDesc: voidedId.isEmpty && ticket.isEmpty
              ? 'Enviada. El servidor no devolvió ticket; revisa el estado en el sistema web.'
              : 'Enviada a SUNAT. Consulta el estado en unos minutos.',
        );
      }
      return decoded;
    } catch (e) {
      return {'success': false, 'message': 'Error al anular: $e'};
    }
  }

  /// Convierte dd/mm/yyyy o fechas con hora a yyyy-mm-dd
  static String _normalizeDate(String raw) {
    var date = raw.trim();
    if (date.contains('/')) {
      final parts = date.split('/');
      if (parts.length == 3) date = '${parts[2]}-${parts[1]}-${parts[0]}';
    }
    return date.length >= 10 ? date.substring(0, 10) : date;
  }

  /// Igual que [_normalizeDate] pero también convierte dd-mm-yyyy.
  static String _isoDate(String raw) {
    final d = _normalizeDate(raw);
    final m = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$').firstMatch(d);
    return m == null ? d : '${m.group(3)}-${m.group(2)}-${m.group(1)}';
  }

  /// Resúmenes/anulaciones guardados para la fecha seleccionada
  static Future<List> getSummaries({required String type, String? date}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_summariesCacheKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List).where((item) {
        if (item is! Map || (item['type'] ?? '').toString() != type) {
          return false;
        }
        if (date != null && date.isNotEmpty) {
          return (item['date'] ?? '').toString() == date;
        }
        return true;
      }).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<Map?> documentState(String documentExternalId, String date) =>
      _findDocumentState(documentExternalId, date);

  /// Busca el estado actual de un comprobante (por su código externo) en el
  /// listado del día. Devuelve el comprobante o null.
  static Future<Map?> _findDocumentState(
    String documentExternalId,
    String date,
  ) async {
    if (documentExternalId.isEmpty || date.isEmpty) return null;
    final iso = _isoDate(date);
    final list = await getSalesHistory(startDate: iso, endDate: iso);
    for (final d in list) {
      if (d is Map && '${d['external_id']}' == documentExternalId) return d;
    }
    return null;
  }

  /// Consultar estado en SUNAT (/voided/status o /summaries/status).
  ///
  /// Usa la ruta con la que se envió la baja (facturas → /voided, boletas →
  /// /summaries). Algunos servidores consultan bien a SUNAT pero fallan al
  /// armar la respuesta ("Route [...] not defined"); por eso, al final se
  /// revisa el estado real del comprobante (Anulado / Por anular).
  static Future checkSummaryStatus({
    required String type,
    String? recordId,
    String? externalId,
    String? ticket,
    String? dateStr,
    String? documentExternalId,
    String? segment,
  }) async {
    final ext = (externalId ?? '').trim();
    final tk = (ticket ?? '').trim();
    if (ext.isEmpty && tk.isEmpty) {
      return {
        'success': false,
        'message':
            'Esta baja no tiene ticket ni código del servidor. '
            'Revisa su estado en el sistema web y bórrala de esta lista.',
      };
    }

    final primary = (segment != null && segment.isNotEmpty)
        ? segment
        : (type == 'summaries' ? 'summaries' : 'voided');
    final secondary = primary == 'voided' ? 'summaries' : 'voided';
    final attempts = <(String, Map<String, String>)>[
      if (ext.isNotEmpty) ('/$primary/status', {'external_id': ext}),
      if (tk.isNotEmpty) ('/$primary/status', {'ticket': tk}),
      // Respaldo para bajas guardadas antes de recordar la ruta usada.
      if (type == 'voided' && (segment == null || segment.isEmpty)) ...[
        if (ext.isNotEmpty) ('/$secondary/status', {'external_id': ext}),
        if (tk.isNotEmpty) ('/$secondary/status', {'ticket': tk}),
      ],
    ];

    bool isNotFound(Map m) => '${m['message'] ?? ''}'.contains('no se encontr');
    bool serverOnlyFailedAfterQuery(Map m) =>
        '${m['message'] ?? ''}'.contains('Route [');

    Map? ok;
    Map? best; // el error más útil (no el "no se encontró" del respaldo)
    bool queried = false;
    for (final (path, body) in attempts) {
      Map r;
      try {
        final res = await ApiClient.post(path, body);
        final decoded = jsonDecode(res.body);
        r = decoded is Map
            ? ApiClient.normalizeErrors(decoded)
            : {'success': false, 'message': '$decoded'};
      } catch (e) {
        r = {'success': false, 'message': 'Error consultando estado: $e'};
      }
      if (r['success'] == true) {
        ok = r;
        break;
      }
      if (serverOnlyFailedAfterQuery(r)) {
        queried = true;
        break;
      }
      if (best == null || (isNotFound(best) && !isNotFound(r))) best = r;
    }

    // Estado real del comprobante en el sistema.
    String docState = '';
    String docStateId = '';
    final docExt = (documentExternalId ?? '').trim();
    if (docExt.isNotEmpty && (dateStr ?? '').isNotEmpty) {
      try {
        final doc = await _findDocumentState(docExt, dateStr!);
        if (doc != null) {
          docStateId = '${doc['state_type_id']}';
          docState = '${doc['state_type_description']}';
        }
      } catch (_) {}
    }

    late Map result;
    late String stateDesc;
    if (docStateId == '11') {
      result = {
        'success': true,
        'message':
            'Anulación aceptada por SUNAT. El comprobante figura como Anulado.',
      };
      stateDesc = 'Aceptada: comprobante anulado';
    } else if (ok != null) {
      final response = ok['response'] is Map ? ok['response'] as Map : {};
      final desc =
          '${response['description'] ?? ok['message'] ?? 'Consultado'}';
      result = {...ok, 'message': desc};
      stateDesc = docStateId == '13'
          ? '$desc (el comprobante sigue "Por anular")'
          : desc;
    } else if (queried) {
      result = {
        'success': true,
        'message': docStateId == '13'
            ? 'Consulta enviada a SUNAT. Aún figura "Por anular": SUNAT sigue procesando, vuelve a consultar en unos minutos.'
            : 'Consulta enviada a SUNAT.${docState.isEmpty ? '' : ' Estado del comprobante: $docState.'}',
      };
      stateDesc = docStateId == '13'
          ? 'En proceso en SUNAT (Por anular)'
          : (docState.isEmpty ? 'Consultado' : docState);
    } else {
      final msg = '${best?['message'] ?? 'Sin respuesta del servidor'}';
      result = {'success': false, 'message': msg};
      stateDesc = 'No se pudo consultar: $msg';
    }

    if (dateStr != null && dateStr.isNotEmpty) {
      await _saveSummaryRecord(
        type: type,
        dateStr: dateStr,
        recordId: recordId,
        externalId: ext,
        ticket: tk,
        stateDesc: stateDesc,
      );
    }
    return result;
  }

  /// Generar Resumen Diario de Boletas (/summaries) y guardarlo
  static Future createAndSendDailySummary(String dateStr) async {
    try {
      final iso = _isoDate(dateStr);
      final raw = jsonDecode(
        (await ApiClient.post('/summaries', {
          'fecha_de_emision_de_documentos': iso,
          // 1 = informar boletas del día (3 = anular boletas)
          'codigo_tipo_proceso': '1',
        })).body,
      );
      final decoded = raw is Map ? ApiClient.normalizeErrors(raw) : raw;
      if (decoded is Map && decoded['success'] == true) {
        await _saveSummaryRecord(
          type: 'summaries',
          dateStr: dateStr,
          externalId: _findValue(decoded, 'external_id'),
          ticket: _findValue(decoded, 'ticket'),
          segment: 'summaries',
          label: 'Resumen Boletas $dateStr',
        );
      }
      return decoded;
    } catch (e) {
      return {
        'success': false,
        'message': 'Error generando resumen de boletas: $e',
      };
    }
  }

  // ───────────────────────── Nota de crédito ─────────────────────────

  static double _round(double v, int decimals) =>
      double.parse(v.toStringAsFixed(decimals));

  /// Emitir Nota de Crédito (codigo_tipo_documento = '07')
  static Future createCreditNote({
    required Map originalSale,
    required String seriesNumber,
    required String noteCreditTypeId,
    required String noteDescription,
  }) async {
    try {
      final record = await getDocumentRecord(originalSale['id']);
      final Map src = (record is Map) ? record : originalSale;
      final customer = src['customer'] is Map ? src['customer'] : {};
      final rawItems = src['items'] is List ? src['items'] as List : [];
      final num = ApiClient.toDouble;

      final mappedItems = rawItems.map((it) {
        final itemObj = it['item'] is Map ? it['item'] : {};
        final qty = num(it['quantity'], 1.0);
        final unitPrice = num(it['unit_price'] ?? it['price']);
        final unitValue = num(it['unit_value'] ?? (unitPrice / 1.18));
        final totalItem = num(
          it['total'] ?? (unitPrice * qty),
          unitPrice * qty,
        );
        final totalValue = num(
          it['total_value'] ?? (totalItem / 1.18),
          totalItem / 1.18,
        );
        final totalIgv = num(
          it['total_igv'] ?? (totalItem - totalValue),
          totalItem - totalValue,
        );

        return {
          'codigo_interno': (itemObj['internal_id'] ?? it['item_id'] ?? '')
              .toString(),
          'descripcion':
              (itemObj['description'] ?? it['description'] ?? 'Producto')
                  .toString(),
          'codigo_producto_sunat': (itemObj['item_code'] ?? '').toString(),
          'unidad_de_medida': (itemObj['unit_type_id'] ?? 'NIU').toString(),
          'cantidad': qty,
          'valor_unitario': _round(unitValue, 6),
          'codigo_tipo_precio': (it['price_type_id'] ?? '01').toString(),
          'precio_unitario': unitPrice,
          'codigo_tipo_afectacion_igv': (it['affectation_igv_type_id'] ?? '10')
              .toString(),
          'porcentaje_igv': num(it['percentage_igv'], 18.0),
          'total_base_igv': _round(totalValue, 2),
          'total_igv': _round(totalIgv, 2),
          'total_impuestos': _round(totalIgv, 2),
          'total_valor_item': _round(totalValue, 2),
          'total_item': _round(totalItem, 2),
        };
      }).toList();

      final rawNumber = (src['number'] ?? originalSale['number'] ?? '')
          .toString();
      var affectedSeries = (src['series'] ?? '').toString().trim();
      var affectedNumber = rawNumber.trim();
      if (affectedSeries.isEmpty && rawNumber.contains('-')) {
        final parts = rawNumber.split('-');
        affectedSeries = parts.first.trim();
        affectedNumber = parts.sublist(1).join('-').trim();
      }

      final totalVenta = num(src['total'] ?? originalSale['total']);
      final totalTaxed = num(
        src['total_taxed'] ?? (totalVenta / 1.18),
        totalVenta / 1.18,
      );
      final totalIgv = num(
        src['total_igv'] ?? (totalVenta - totalTaxed),
        totalVenta - totalTaxed,
      );

      final payload = {
        'serie_documento': seriesNumber,
        'numero_documento': '#',
        'fecha_de_emision': ApiClient.today(),
        'hora_de_emision': ApiClient.nowTime(),
        'codigo_tipo_documento': '07',
        'codigo_tipo_moneda': (src['currency_type_id'] ?? 'PEN').toString(),
        'factor_tipo_de_cambio': num(src['exchange_rate_sale'], 1.0),
        'documento_afectado': {
          'external_id':
              (src['external_id'] ?? originalSale['external_id'] ?? '')
                  .toString(),
          'codigo_tipo_documento':
              (src['document_type_id'] ??
                      originalSale['document_type_id'] ??
                      '03')
                  .toString(),
          'serie_documento': affectedSeries,
          'numero_documento': affectedNumber,
        },
        'codigo_tipo_nota': noteCreditTypeId,
        'motivo_o_sustento_de_nota': noteDescription.trim().isEmpty
            ? 'Anulación de la operación'
            : noteDescription.trim(),
        'datos_del_cliente_o_receptor': {
          'codigo_tipo_documento_identidad':
              (customer['identity_document_type_id'] ?? '0').toString(),
          'numero_documento':
              (customer['number'] ??
                      originalSale['customer_number'] ??
                      '99999999')
                  .toString(),
          'apellidos_y_nombres_o_razon_social':
              (customer['name'] ??
                      originalSale['customer_name'] ??
                      'CLIENTES VARIOS')
                  .toString(),
          'codigo_pais': (customer['country_id'] ?? 'PE').toString(),
          'ubigeo': (customer['district_id'] ?? '150101').toString(),
          'direccion': (customer['address'] ?? '-').toString(),
          'correo_electronico': (customer['email'] ?? '').toString(),
        },
        'totales': {
          'total_operaciones_gravadas': _round(totalTaxed, 2),
          'total_operaciones_inafectas': num(src['total_unaffected']),
          'total_operaciones_exoneradas': num(src['total_exonerated']),
          'total_igv': _round(totalIgv, 2),
          'total_impuestos': _round(totalIgv, 2),
          'total_valor': _round(totalTaxed, 2),
          'total_venta': _round(totalVenta, 2),
        },
        'items': mappedItems,
      };

      return jsonDecode((await ApiClient.post('/documents', payload)).body);
    } catch (e) {
      return {
        'success': false,
        'message': 'Error al emitir Nota de Crédito: $e',
      };
    }
  }

  // ───────────────────── Guías de remisión ─────────────────────

  /// Series de guía de remisión remitente (09).
  static Future<List> getDispatchSeries() async {
    final data = await ApiClient.getJson('/document/series-dispatch');
    return ApiClient.extractList(data)
        .where((s) => s is Map && '${s['document_type_id']}' == '09')
        .toList();
  }

  /// Catálogos: motivos, modos de transporte, vehículos, choferes, etc.
  static Future<Map> getDispatchTables() async {
    final data = await ApiClient.getJson('/dispatches/tables');
    return data is Map ? data : {};
  }

  static Future<List> getDispatches({String input = ''}) async {
    final data = await ApiClient.getJson(
      '/dispatches/records?input=${Uri.encodeComponent(input.trim())}',
    );
    return ApiClient.extractList(data);
  }

  static Future<Map> createDispatch(Map payload) => ApiClient.postJson(
    '/dispatches',
    payload,
    errorPrefix: 'Error al emitir la guía',
  );

  static Future<Map> sendDispatch(String externalId) => ApiClient.postJson(
    '/dispatches/send',
    {'external_id': externalId},
    errorPrefix: 'Error al enviar la guía',
  );

  static Future<Map> dispatchStatusTicket(String externalId) =>
      ApiClient.postJson('/dispatches/status_ticket', {
        'external_id': externalId,
      }, errorPrefix: 'Error al consultar la guía');

  // ───────────────────── Validador de comprobantes ─────────────────────

  /// Consulta en SUNAT si un comprobante existe y su estado.
  static Future<Map> validateCpe({
    required String ruc,
    required String documentTypeId,
    required String series,
    required String number,
    required String date,
    required String total,
  }) => ApiClient.postJson('/services/validate_cpe', {
    'numero_ruc_emisor': ruc.trim(),
    'codigo_tipo_documento': documentTypeId,
    'serie_documento': series.trim().toUpperCase(),
    'numero_documento': number.trim(),
    'fecha_de_emision': date,
    'total': total.trim(),
  }, errorPrefix: 'Error al validar el comprobante');

  // ───────────────────── Inventario ─────────────────────

  /// Ingreso o salida de stock (`input` / `output`).
  static Future<Map> inventoryMovement({
    required dynamic itemId,
    required String itemCode,
    required dynamic warehouseId,
    required String transactionId,
    required String type,
    required double quantity,
  }) => ApiClient.postJson('/inventory/transaction', {
    'item_id': itemId,
    'item_code': itemCode,
    'warehouse_id': warehouseId,
    'inventory_transaction_id': transactionId,
    'type': type,
    'quantity': quantity,
  }, errorPrefix: 'Error al registrar el movimiento');
}
