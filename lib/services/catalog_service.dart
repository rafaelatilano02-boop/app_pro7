import 'dart:convert';

import 'api_client.dart';
import 'api_service.dart';

/// Resultado de una consulta paginada del backend (Laravel paginate()).
class PagedResult {
  final List items;
  final int currentPage;
  final int lastPage;
  final String? error;

  const PagedResult(
    this.items, {
    this.currentPage = 1,
    this.lastPage = 1,
    this.error,
  });

  bool get hasMore => currentPage < lastPage;

  static Future<PagedResult> fetch(String path) async {
    try {
      final res = await ApiClient.get(path);
      if (res.statusCode == 404) {
        return PagedResult(
          const [],
          error: ApiClient.notFound(path.split('?').first)['message'],
        );
      }
      final data = jsonDecode(res.body);
      final meta = data is Map && data['meta'] is Map ? data['meta'] : {};
      return PagedResult(
        ApiClient.extractList(data),
        currentPage: int.tryParse('${meta['current_page'] ?? 1}') ?? 1,
        lastPage: int.tryParse('${meta['last_page'] ?? 1}') ?? 1,
      );
    } catch (e) {
      return PagedResult(const [], error: 'Error de conexión: $e');
    }
  }
}

/// Productos: catálogo, alta, edición y activar/desactivar.
class ProductService {
  static const unitTypes = {
    'NIU': 'Unidad (NIU)',
    'ZZ': 'Servicio (ZZ)',
    'KGM': 'Kilogramo (KGM)',
    'LTR': 'Litro (LTR)',
    'BX': 'Caja (BX)',
  };

  static const affectationTypes = {
    '10': 'Gravado (IGV 18%)',
    '20': 'Exonerado',
    '30': 'Inafecto',
  };

  /// Lista de productos. Usa la misma ruta que el POS
  /// (document/search-items de PRO7), que trae nombre, precio y stock.
  static Future<PagedResult> records({String input = '', int page = 1}) async {
    if (page > 1) return const PagedResult([]);
    final items = await ApiService.searchItems(input);
    return PagedResult(
      (items is List ? items : []).whereType<Map>().map(normalize).toList(),
    );
  }

  /// Unifica los nombres de campos que devuelven las distintas rutas.
  static Map normalize(Map raw) {
    final item = Map.from(raw);
    final nested = raw['item'] is Map ? raw['item'] as Map : const {};
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = raw[k] ?? nested[k];
        if (v != null && v.toString().trim().isNotEmpty && v != 'null') {
          return v.toString();
        }
      }
      return '';
    }

    item['description'] = pick([
      'description',
      'name',
      'full_description',
      'item_description',
    ]);
    item['id'] ??= raw['item_id'] ?? nested['id'];
    if (item['sale_unit_price'] == null) {
      item['sale_unit_price'] = pick(['price', 'unit_price']);
    }
    return item;
  }

  static Future<Map> create({
    required String description,
    required String internalId,
    required String barcode,
    required String unitTypeId,
    required String affectationId,
    required double salePrice,
    required double purchasePrice,
    required double stock,
    required double stockMin,
  }) {
    // Los servicios (unidad ZZ) no necesitan código interno: si se deja
    // vacío se genera uno, porque PRO7 lo exige al guardar.
    var code = internalId.trim();
    if (code.isEmpty && unitTypeId == 'ZZ') {
      code = 'SRV-${DateTime.now().millisecondsSinceEpoch}';
    }
    return ApiClient.postJson('/item', {
      'description': description.trim(),
      'internal_id': code.isEmpty ? null : code,
      'barcode': barcode.trim(),
      'unit_type_id': unitTypeId,
      'currency_type_id': 'PEN',
      'sale_unit_price': salePrice,
      'purchase_unit_price': purchasePrice,
      'sale_affectation_igv_type_id': affectationId,
      'purchase_affectation_igv_type_id': affectationId,
      'has_igv': true,
      'calculate_quantity': false,
      'stock': stock,
      'stock_min': stockMin,
    });
  }

  /// Edita los campos que permite /items/{id}/update
  static Future<Map> update({
    required dynamic id,
    required String description,
    required String internalId,
    required String barcode,
    required double salePrice,
    required double stockMin,
  }) {
    return ApiClient.postJson('/items/$id/update', {
      'id': id,
      'description': description.trim(),
      'internal_id': internalId.trim(),
      'barcode': barcode.trim(),
      'sale_unit_price': salePrice,
      'stock_min': stockMin,
      'has_igv': true,
    });
  }

  static Future<Map> changeActive(dynamic id, bool active) =>
      ApiClient.getFirstJson([
        '/items/change-active/$id/${active ? 1 : 0}',
        '/item/${active ? 'enable' : 'disable'}/$id',
      ]);
}

/// Clientes: lista, alta y edición.
class CustomerService {
  static const identityTypes = {
    '1': 'DNI',
    '6': 'RUC',
    '4': 'Carnet de extranjería',
    '7': 'Pasaporte',
    '0': 'Otros',
  };

  static Future<PagedResult> records({
    String input = '',
    int page = 1,
  }) => PagedResult.fetch(
    '/persons/customers/records?input=${Uri.encodeComponent(input.trim())}&page=$page',
  );

  static Future<Map> save({
    dynamic id,
    required String identityTypeId,
    required String number,
    required String name,
    String address = '',
    String email = '',
    String telephone = '',
    List addresses = const [],
    List locationId = const [],
  }) async {
    if (id == null) {
      return await ApiService.createCustomer(
        identityDocTypeId: identityTypeId,
        number: number,
        name: name,
        address: address,
        email: email,
        telephone: telephone,
      );
    }
    // persons/update borra y vuelve a crear las direcciones adicionales,
    // por eso se reenvían las que ya tenía el cliente.
    return ApiClient.postJson('/persons/update', {
      'id': id,
      'type': 'customers',
      'identity_document_type_id': identityTypeId,
      'number': number.trim(),
      'name': name.trim(),
      'country_id': 'PE',
      'address': address.trim().isEmpty ? '-' : address.trim(),
      'email': email.trim(),
      'telephone': telephone.trim(),
      'addresses': addresses,
      'location_id': locationId,
    });
  }
}

/// Cotizaciones: lista, creación y PDF.
class QuotationService {
  static Future<List> list({String input = ''}) async {
    final data = await ApiClient.getJson(
      '/quotations/list?input=${Uri.encodeComponent(input.trim())}',
    );
    return ApiClient.extractList(data);
  }

  /// Crea la cotización con el formato interno del sistema.
  /// [lines] usa el mismo formato del carrito del POS:
  /// {item: Map, quantity, price, affectation_igv_type_id}
  static Future<Map> create({
    required dynamic customerId,
    required List<Map> lines,
    String paymentMethodTypeId = '01',
    int validDays = 7,
    String description = '',
  }) {
    final today = DateTime.now();
    final due = today.add(Duration(days: validDays));
    double totalTaxed = 0, totalExonerated = 0, totalUnaffected = 0;
    double totalIgv = 0, total = 0;

    final items = lines.map((l) {
      final item = Map.from(l['item'] as Map);
      final qty = ApiClient.toDouble(l['quantity'], 1);
      final price = ApiClient.toDouble(l['price']);
      final aff = (l['affectation_igv_type_id'] ?? '10').toString();
      final lineTotal = _r(price * qty);
      final taxed = aff == '10';
      final lineValue = taxed ? _r(lineTotal / 1.18) : lineTotal;
      final lineIgv = _r(lineTotal - lineValue);

      if (taxed) {
        totalTaxed += lineValue;
      } else if (aff == '20') {
        totalExonerated += lineValue;
      } else {
        totalUnaffected += lineValue;
      }
      totalIgv += lineIgv;
      total += lineTotal;

      return {
        'item_id': item['id'] ?? item['item_id'],
        'item': {
          'id': item['id'] ?? item['item_id'],
          'description': item['description'] ?? item['full_description'],
          'internal_id': item['internal_id'],
          'unit_type_id': item['unit_type_id'] ?? 'NIU',
          'currency_type_id': item['currency_type_id'] ?? 'PEN',
          'sale_unit_price': price,
          'presentation': null,
        },
        'quantity': qty,
        'unit_value': taxed ? _r(price / 1.18) : price,
        'affectation_igv_type_id': aff,
        'total_base_igv': lineValue,
        'percentage_igv': 18,
        'total_igv': lineIgv,
        'total_taxes': lineIgv,
        'price_type_id': '01',
        'unit_price': price,
        'total_value': lineValue,
        'total_discount': 0,
        'total_charge': 0,
        'total': lineTotal,
      };
    }).toList();

    String ymd(DateTime d) => d.toIso8601String().substring(0, 10);

    return ApiClient.postJson('/quotations', {
      'prefix': 'COT',
      'date_of_issue': ymd(today),
      'time_of_issue': ApiClient.nowTime(),
      'date_of_due': ymd(due),
      'delivery_date': ymd(due),
      'customer_id': customerId,
      'currency_type_id': 'PEN',
      'exchange_rate_sale': 1,
      'payment_method_type_id': paymentMethodTypeId,
      'total_prepayment': 0,
      'total_charge': 0,
      'total_discount': 0,
      'total_exportation': 0,
      'total_free': 0,
      'total_taxed': _r(totalTaxed),
      'total_unaffected': _r(totalUnaffected),
      'total_exonerated': _r(totalExonerated),
      'total_igv': _r(totalIgv),
      'total_taxes': _r(totalIgv),
      'total_value': _r(totalTaxed + totalExonerated + totalUnaffected),
      'subtotal': _r(total),
      'total': _r(total),
      'description': description.trim(),
      'items': items,
      'payments': [],
    });
  }

  static Future<Map<String, String>> pdfUrls(String externalId) async {
    final root = await ApiClient.tenantRootUrl();
    return {
      'a4': '$root/quotations/print/$externalId/a4',
      'ticket': '$root/quotations/print/$externalId/ticket',
    };
  }

  static double _r(double v) => double.parse(v.toStringAsFixed(2));
}
