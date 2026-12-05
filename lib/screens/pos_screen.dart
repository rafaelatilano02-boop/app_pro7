import 'package:flutter/material.dart';
import '../services/api_service.dart';
import 'barcode_scanner_screen.dart';
import 'cash_screen.dart';
import 'printer_settings_screen.dart';
import '../services/printer_service.dart';
import '../services/settings_service.dart';

class PosScreen extends StatefulWidget {
  final Map<dynamic, dynamic> sessionData;

  /// Cliente y productos para precargar (por ejemplo, desde una cotización).
  /// Cada producto: {id, name, price, quantity, unit_type_id, affectation_igv_type_id}
  final Map? initialCustomer;
  final List<Map> initialCart;
  final String? initialDocType;

  /// Cerrar el POS y devolver true al terminar la venta (Venta rápida).
  final bool returnAfterSale;

  const PosScreen({
    super.key,
    this.sessionData = const {},
    this.initialCustomer,
    this.initialCart = const [],
    this.initialDocType,
    this.returnAfterSale = false,
  });

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  String _docType = '03'; // 03: Boleta, 01: Factura, 80: Nota de Venta
  String _series = 'B001';
  List _allSeries = [];

  // Métodos de pago y destinos desde el backend
  List _paymentMethods = [];
  List _paymentDestinations = [];
  String _selectedPaymentMethodId = '01';
  String _selectedPaymentDestinationId = 'cash';

  Map _selectedCustomer = {
    'id': null,
    'number': '99999999',
    'name': 'CLIENTES VARIOS',
    'identity_document_type_id': '0',
    'address': '-',
  };

  final TextEditingController _searchCtrl = TextEditingController();
  List _searchResults = [];
  bool _isSearching = false;
  bool _isEmitting = false;

  final List _cart = [];

  /// false = muestra productos, true = muestra servicios (unidad ZZ).
  bool _showServices = false;

  static bool _isService(dynamic item) =>
      '${item['unit_type_id'] ?? ''}'.toUpperCase() == 'ZZ';

  List get _visibleResults =>
      _searchResults.where((i) => _isService(i) == _showServices).toList();

  /// null = revisando, true = hay caja abierta, false = caja cerrada
  bool? _cashOpen;

  @override
  void initState() {
    super.initState();
    if (widget.initialCustomer != null) {
      _selectedCustomer = Map.from(widget.initialCustomer!);
    }
    if (widget.initialDocType != null) _docType = widget.initialDocType!;
    _cart.addAll(widget.initialCart.map((e) => Map.from(e)));
    _loadInitialData();
    _checkCash();
  }

  Future<void> _checkCash() async {
    final open = await ApiService.getOpenCash();
    if (!mounted) return;
    setState(() => _cashOpen = open != null);
    if (open == null) _showCashClosedDialog();
  }

  Future<void> _showCashClosedDialog() async {
    final goToCash = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.lock, color: Colors.orange),
          SizedBox(width: 8),
          Text('Caja cerrada'),
        ]),
        content: const Text(
            'No tienes una caja abierta. Abre la caja para poder registrar ventas.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('SALIR')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ABRIR CAJA')),
        ],
      ),
    );
    if (!mounted) return;
    if (goToCash == true) {
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => const CashScreen()));
      if (mounted) _checkCash();
    } else {
      Navigator.pop(context);
    }
  }

  Future _loadInitialData() async {
    if (widget.initialDocType == null) {
      _docType = await SalesSettings.defaultDocType();
    }
    final series = await ApiService.getSeries();
    final paymentData = await ApiService.getPaymentMethods();

    if (mounted) {
      setState(() {
        _allSeries = series is List ? series : [];
        _updateSeriesForDocType(_docType);

        if (paymentData is Map) {
          _paymentMethods = paymentData['methods'] is List
              ? List.from(paymentData['methods'])
              : [];
          if (_paymentMethods.isNotEmpty) {
            final hasCash =
                _paymentMethods.any((m) => m['id'].toString() == '01');
            _selectedPaymentMethodId = hasCash
                ? '01'
                : _paymentMethods.first['id'].toString();
          }

          _paymentDestinations = paymentData['destinations'] is List
              ? List.from(paymentData['destinations'])
              : [];
          if (_paymentDestinations.isNotEmpty) {
            final hasCashDest =
                _paymentDestinations.any((d) => d['id'].toString() == 'cash');
            _selectedPaymentDestinationId = hasCashDest
                ? 'cash'
                : _paymentDestinations.first['id'].toString();
          }
        }
      });
    }
    _searchProducts('');
  
  }

  void _updateSeriesForDocType(String type) {
    final filtered = _allSeries
        .where((s) => s['document_type_id'].toString() == type)
        .toList();
    if (filtered.isNotEmpty) {
      _series = filtered.first['number'].toString();
    } else {
      if (type == '01') _series = 'F001';
      if (type == '03') _series = 'B001';
      if (type == '80') _series = 'NV01';
    }
  }

  Future _searchProducts(String query) async {
    setState(() => _isSearching = true);
    final items = await ApiService.searchItems(query);
    if (mounted) {
      setState(() {
        _searchResults = items is List ? items : [];
        _isSearching = false;
      });
    }
  }

  void _addToCart(dynamic item) {
    final int itemId = int.tryParse(item['id'].toString()) ?? 0;
    final double price = double.tryParse(
            (item['sale_unit_price'] ?? item['price'] ?? '0').toString()) ??
        0.0;
    final String name =
        (item['description'] ?? item['name'] ?? 'Producto').toString();
    final String unitType = (item['unit_type_id'] ?? 'NIU').toString();
    final String affectation =
        (item['sale_affectation_igv_type_id'] ?? '10').toString();

    final stock = _stockOf(item);
    final isService = _isService(item);
    final index = _cart.indexWhere((e) => e['id'] == itemId);
    final newQty = (index >= 0 ? _cart[index]['quantity'] as double : 0.0) + 1;
    if (!isService && stock != null && newQty > stock) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(stock <= 0
            ? '"$name" no tiene stock disponible'
            : 'Solo hay ${_fmtQty(stock)} de "$name" en stock'),
        backgroundColor: Colors.orange.shade800,
        duration: const Duration(seconds: 2),
      ));
    }

    setState(() {
      if (index >= 0) {
        _cart[index]['quantity'] = newQty;
      } else {
        _cart.add({
          'id': itemId,
          'internal_id': (item['internal_id'] ?? '').toString(),
          'name': name,
          'price': price,
          'base_price': price,
          'discount_pct': 0.0,
          'quantity': 1.0,
          'unit_type_id': unitType,
          'affectation_igv_type_id': affectation,
          'stock': isService ? null : stock,
        });
      }
    });
  }

  /// Stock en rojo si no hay, en naranja si queda poco (5 o menos).
  Widget _stockSubtitle(dynamic item) {
    final stock = _stockOf(item);
    final code = 'Cód: ${item['internal_id'] ?? item['id']}';
    if (stock == null) return Text('Stock: ${item['stock'] ?? '-'} | $code');
    final Color? color = stock <= 0
        ? Colors.red.shade700
        : (stock <= 5 ? Colors.orange.shade800 : null);
    final label = stock <= 0
        ? 'Sin stock'
        : (stock <= 5
            ? 'Stock bajo: ${_fmtQty(stock)}'
            : 'Stock: ${_fmtQty(stock)}');
    return Text.rich(TextSpan(children: [
      TextSpan(
          text: label,
          style: color == null
              ? null
              : TextStyle(color: color, fontWeight: FontWeight.w700)),
      TextSpan(text: ' | $code'),
    ]));
  }

  static double? _stockOf(dynamic item) =>
      double.tryParse('${item['stock'] ?? ''}'.replaceAll(',', ''));

  static String _fmtQty(double q) =>
      q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(2);

  double _basePrice(Map item) =>
      (item['base_price'] as num?)?.toDouble() ?? (item['price'] as double);

  double _discountPct(Map item) =>
      (item['discount_pct'] as num?)?.toDouble() ?? 0.0;

  /// Aplica un descuento (%) sobre el precio de lista del producto.
  /// El descuento se refleja en el precio unitario que se envía a SUNAT,
  /// así la emisión sigue igual que siempre.
  void _applyDiscount(Map item, double pct) {
    final base = _basePrice(item);
    item['base_price'] = base;
    item['discount_pct'] = pct;
    final p = double.parse((base * (1 - pct / 100)).toStringAsFixed(2));
    item['price'] = p > 0 ? p : 0.01;
  }

  double get _totalBeforeDiscount {
    double sum = 0;
    for (final i in _cart) {
      sum += _basePrice(i) * (i['quantity'] as double);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  double get _totalSavings =>
      double.parse((_totalBeforeDiscount - _totalCart).toStringAsFixed(2));

  Future<void> _openGlobalDiscount() async {
    if (_cart.isEmpty) return;
    final ctrl = TextEditingController();
    bool isPercent = true;
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setDlg) {
        final v = double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? 0;
        final base = _totalBeforeDiscount;
        final pct = isPercent ? v : (base > 0 ? v / base * 100 : 0);
        final valid = pct > 0 && pct < 100;
        return AlertDialog(
          title: const Text('Descuento a toda la venta'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Porcentaje %')),
                ButtonSegment(value: false, label: Text('Monto S/')),
              ],
              selected: {isPercent},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setDlg(() => isPercent = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: isPercent ? 'Descuento (%)' : 'Descuento (S/)',
                prefixText: isPercent ? null : 'S/ ',
                suffixText: isPercent ? '%' : null,
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setDlg(() {}),
            ),
            const SizedBox(height: 10),
            Text(
              valid
                  ? 'Nuevo total aprox.: S/ ${(base * (1 - pct / 100)).toStringAsFixed(2)}'
                  : 'Subtotal: S/ ${base.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
                'Reemplaza los descuentos que tenga cada producto.',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, 0.0),
                child: const Text('QUITAR DESCUENTOS')),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('CANCELAR')),
            FilledButton(
                onPressed: valid ? () => Navigator.pop(ctx, pct) : null,
                child: const Text('APLICAR')),
          ],
        );
      }),
    );
    if (result == null || !mounted) return;
    setState(() {
      for (final item in _cart) {
        _applyDiscount(item, result);
      }
    });
  }

  /// Editar precio unitario y cantidad de un producto del carrito.
  Future<void> _editCartItem(int index) async {
    final item = _cart[index];
    final priceCtrl =
        TextEditingController(text: _basePrice(item).toStringAsFixed(2));
    final discCtrl = TextEditingController(
        text: _discountPct(item) > 0 ? _fmtQty(_discountPct(item)) : '');
    final qtyCtrl = TextEditingController(
        text: (item['quantity'] as double) ==
                (item['quantity'] as double).roundToDouble()
            ? (item['quantity'] as double).toStringAsFixed(0)
            : '${item['quantity']}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${item['name']}',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: priceCtrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Precio unitario (incluye IGV)',
              prefixText: 'S/ ',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: qtyCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Cantidad',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: discCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Descuento (opcional)',
              suffixText: '%',
              border: OutlineInputBorder(),
            ),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx, false);
              setState(() => _cart.removeAt(index));
            },
            child: const Text('QUITAR', style: TextStyle(color: Colors.red)),
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('CANCELAR')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('APLICAR')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final price =
        double.tryParse(priceCtrl.text.trim().replaceAll(',', '.')) ?? -1;
    final qty = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    final disc =
        double.tryParse(discCtrl.text.trim().replaceAll(',', '.')) ?? 0;
    if (price <= 0 || qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('El precio y la cantidad deben ser mayores a 0')));
      return;
    }
    if (disc < 0 || disc >= 100) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('El descuento debe estar entre 0 y 99 %')));
      return;
    }
    setState(() {
      item['base_price'] = double.parse(price.toStringAsFixed(2));
      _applyDiscount(item, disc);
      item['quantity'] = qty;
    });
  }

  void _updateQty(int index, double delta) {
    setState(() {
      final newQty = _cart[index]['quantity'] + delta;
      if (newQty <= 0) {
        _cart.removeAt(index);
      } else {
        _cart[index]['quantity'] = newQty;
      }
    });
  }

  double get _totalCart {
    double sum = 0.0;
    for (var item in _cart) {
      sum += (item['price'] * item['quantity']);
    }
    return double.parse(sum.toStringAsFixed(2));
  }

  void _openCustomerSearchModal() {
    final ctrl = TextEditingController();
    List results = [];
    bool loading = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(builder: (context, setModalState) {
          Future doSearch(String q) async {
            setModalState(() => loading = true);
            final res = await ApiService.searchCustomers(q, docType: _docType);
            setModalState(() {
              results = res is List ? res : [];
              loading = false;
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(context).viewInsets.bottom + 16,
            ),
            child: SizedBox(
              height: MediaQuery.of(context).size.height * 0.65,
              child: Column(
                children: [
                  const Text(
                    'Seleccionar Cliente',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'Buscar por DNI, RUC o Nombre...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onChanged: (v) {
                      if (v.length >= 2) doSearch(v);
                    },
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    leading: const Icon(Icons.person_outline,
                        color: Color(0xFF1E3A8A)),
                    title: const Text('CLIENTES VARIOS (99999999)'),
                    onTap: () {
                      setState(() {
                        _selectedCustomer = {
                          'id': null,
                          'number': '99999999',
                          'name': 'CLIENTES VARIOS',
                          'identity_document_type_id': '0',
                          'address': '-',
                        };
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                  const Divider(),
                  if (loading)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: CircularProgressIndicator(),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        itemCount: results.length,
                        itemBuilder: (_, i) {
                          final c = results[i];
                          return ListTile(
                            leading: const Icon(Icons.business),
                            title: Text(c['name'] ?? ''),
                            subtitle: Text('Doc: ${c['number'] ?? ''}'),
                            onTap: () {
                              setState(() {
                                _selectedCustomer = Map.from(c);
                              });
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  void _openNewCustomerDialog() {
    String idType = '1';
    final numberCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    bool consulting = false;
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(builder: (context, setDlgState) {
          Future querySunatReniec() async {
            final doc = numberCtrl.text.trim();
            if (doc.length != 8 && doc.length != 11) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Ingrese 8 dígitos (DNI) o 11 (RUC)')),
              );
              return;
            }
            setDlgState(() => consulting = true);
            final res = await ApiService.consultDocument(doc);
            setDlgState(() => consulting = false);

            if (res is Map && res['success'] == true && res['data'] != null) {
              final d = res['data'];
              setDlgState(() {
                idType = doc.length == 11 ? '6' : '1';
                nameCtrl.text = (d['name'] ??
                        d['nombre_completo'] ??
                        d['razon_social'] ??
                        '')
                    .toString();
                addressCtrl.text =
                    (d['address'] ?? d['direccion'] ?? '-').toString();
              });
            } else {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                      content: Text((res is Map ? res['message'] : null) ??
                          'No se encontraron datos en SUNAT/RENIEC')),
                );
              }
            }
          }

          Future saveCustomer() async {
            if (numberCtrl.text.trim().isEmpty ||
                nameCtrl.text.trim().isEmpty) {
              return;
            }
            setDlgState(() => saving = true);
            final res = await ApiService.createCustomer(
              identityDocTypeId: idType,
              number: numberCtrl.text.trim(),
              name: nameCtrl.text.trim(),
              address: addressCtrl.text.trim().isEmpty
                  ? '-'
                  : addressCtrl.text.trim(),
            );
            setDlgState(() => saving = false);

            if (res is Map && res['duplicate'] == true) {
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Cliente ya ha sido registrado')),
                );
              }
              return;
            }
            if (res is Map && res['success'] == true) {
              final created = res['data'] ??
                  {
                    'id': res['id'],
                    'identity_document_type_id': idType,
                    'number': numberCtrl.text.trim(),
                    'name': nameCtrl.text.trim(),
                    'address': addressCtrl.text.trim(),
                  };
              setState(() {
                _selectedCustomer = Map.from(created);
              });
              if (ctx.mounted) Navigator.pop(ctx);
            } else {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                      content: Text((res is Map ? res['message'] : null) ??
                          'Error al registrar cliente')),
                );
              }
            }
          }

          return AlertDialog(
            title: const Text('Nuevo Cliente (SUNAT / RENIEC)'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: idType,
                    decoration:
                        const InputDecoration(labelText: 'Tipo Documento'),
                    items: const [
                      DropdownMenuItem(
                          value: '1', child: Text('DNI (8 dígitos)')),
                      DropdownMenuItem(
                          value: '6', child: Text('RUC (11 dígitos)')),
                    ],
                    onChanged: (v) => setDlgState(() => idType = v!),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: numberCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Número DNI o RUC'),
                          onChanged: (v) {
                            if (v.length == 11 && idType != '6') {
                              setDlgState(() => idType = '6');
                            } else if (v.length == 8 && idType != '1') {
                              setDlgState(() => idType = '1');
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: consulting ? null : querySunatReniec,
                        child: consulting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.search),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                        labelText: 'Nombre o Razón Social'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration:
                        const InputDecoration(labelText: 'Dirección Fiscal'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('CANCELAR'),
              ),
              ElevatedButton(
                onPressed: saving ? null : saveCustomer,
                child: saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('GUARDAR'),
              ),
            ],
          );
        });
      },
    );
  }

  TicketData _buildTicketData({
    required String docNumber,
    required String hash,
    required double totalTaxed,
    required double totalExonerated,
    required double totalIgv,
    required double total,
    required String paymentLabel,
  }) {
    return TicketData(
      docTypeId: _docType,
      number: docNumber,
      date: DateTime.now(),
      customerDocTypeId:
          (_selectedCustomer['identity_document_type_id'] ?? '0').toString(),
      customerNumber: (_selectedCustomer['number'] ?? '').toString(),
      customerName: (_selectedCustomer['name'] ?? 'CLIENTES VARIOS').toString(),
      lines: _cart
          .map((i) => TicketLine('${i['name']}', i['quantity'], i['price']))
          .toList(),
      totalTaxed: totalTaxed,
      totalExonerated: totalExonerated,
      totalIgv: totalIgv,
      total: total,
      paymentLabel: paymentLabel,
      hash: hash,
    );
  }

  Future<void> _printTicket(TicketData ticket) async {
    final s = await PrinterService.load();
    if (!mounted) return;
    if (!s.isConfigured) {
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()));
      return;
    }
    final err = await PrinterService.printTicket(ticket);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err ?? 'Ticket enviado a la ticketera'),
      backgroundColor: err == null ? Colors.green.shade700 : Colors.red.shade700,
    ));
  }

  Future _emitSale() async {
    if (_cashOpen == false) {
      _showCashClosedDialog();
      return;
    }
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Agrega al menos un producto al carrito')),
      );
      return;
    }

    if (_docType == '01' &&
        (_selectedCustomer['identity_document_type_id']?.toString() != '6')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Para emitir Factura debes seleccionar un RUC')),
      );
      return;
    }

    // Hoja de cobro: uno o varios pagos (efectivo, Yape, tarjeta...) y,
    // si no se paga todo, el saldo queda en Cuentas por cobrar.
    final checkout = await showModalBottomSheet<_CheckoutResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _CheckoutSheet(
        total: _totalCart,
        docLabel: SalesSettings.docTypes[_docType] ?? 'Comprobante',
        series: _series,
        customerName: '${_selectedCustomer['name'] ?? ''}',
        hasRealCustomer: _selectedCustomer['id'] != null &&
            '${_selectedCustomer['number']}' != '99999999',
        methods: _paymentMethods,
        destinations: _paymentDestinations,
        defaultMethodId: _selectedPaymentMethodId,
        defaultDestinationId: _selectedPaymentDestinationId,
      ),
    );
    if (checkout == null || !mounted) return;

    setState(() => _isEmitting = true);

    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    double totalTaxed = 0;
    double totalExonerated = 0;
    double totalIgv = 0;
    final List apiItems = [];

    for (var item in _cart) {
      final double qty = item['quantity'];
      final double unitPrice = item['price'];
      final double totalItem = double.parse((qty * unitPrice).toStringAsFixed(2));
      final String aff = item['affectation_igv_type_id'];

      double unitValue = unitPrice;
      double totalBaseIgv = totalItem;
      double itemIgv = 0.0;

      if (aff == '10') {
        unitValue = double.parse((unitPrice / 1.18).toStringAsFixed(6));
        totalBaseIgv = double.parse((totalItem / 1.18).toStringAsFixed(2));
        itemIgv = double.parse((totalItem - totalBaseIgv).toStringAsFixed(2));
        totalTaxed += totalBaseIgv;
        totalIgv += itemIgv;
      } else {
        totalExonerated += totalItem;
      }

      apiItems.add({
        'item_id': item['id'],
        // PRO7 busca el producto por su código interno; si no coincide,
        // crea un producto nuevo. Por eso se envía el internal_id real.
        'codigo_interno': ApiService.internalCodeOf(item),
        'descripcion': item['name'],
        'unidad_de_medida': item['unit_type_id'],
        'cantidad': qty,
        'valor_unitario': unitValue,
        'codigo_tipo_precio': '01',
        'precio_unitario': unitPrice,
        'codigo_tipo_afectacion_igv': aff,
        'total_base_igv': totalBaseIgv,
        'porcentaje_igv': aff == '10' ? 18 : 0,
        'total_igv': itemIgv,
        'total_impuestos': itemIgv,
        'total_valor_item': totalBaseIgv,
        'total_item': totalItem,
      });
    }

    totalTaxed = double.parse(totalTaxed.toStringAsFixed(2));
    totalExonerated = double.parse(totalExonerated.toStringAsFixed(2));
    totalIgv = double.parse(totalIgv.toStringAsFixed(2));
    final double totalVenta = _totalCart;

    dynamic response;

    final pagosPayload = checkout.payments;

    if (_docType == '80') {
      response = await ApiService.createSaleNote({
        'customer_id': _selectedCustomer['id'],
        'serie_documento': _series,
        'numero_documento': '#',
        'fecha_de_emision': dateStr,
        'hora_de_emision': timeStr,
        'codigo_tipo_moneda': 'PEN',
        'datos_del_cliente_o_receptor': {
          'codigo_tipo_documento_identidad':
              _selectedCustomer['identity_document_type_id'] ?? '0',
          'numero_documento': _selectedCustomer['number'] ?? '99999999',
          'apellidos_y_nombres_o_razon_social':
              _selectedCustomer['name'] ?? 'CLIENTES VARIOS',
          'codigo_pais': 'PE',
          'ubigeo': '150101',
          'direccion': _selectedCustomer['address'] ?? '-',
        },
        'totales': {
          'total_operaciones_gravadas': totalTaxed,
          'total_operaciones_inafectas': 0,
          'total_operaciones_exoneradas': totalExonerated,
          'total_igv': totalIgv,
          'total_impuestos': totalIgv,
          'total_valor': totalTaxed + totalExonerated,
          'total_venta': totalVenta,
        },
        'items': apiItems,
        'pagos': pagosPayload,
      });
    } else {
      response = await ApiService.createDocument({
        'serie_documento': _series,
        'numero_documento': '#',
        'fecha_de_emision': dateStr,
        'hora_de_emision': timeStr,
        'fecha_de_vencimiento': dateStr,
        'codigo_tipo_operacion': '0101',
        'codigo_tipo_documento': _docType,
        'codigo_tipo_moneda': 'PEN',
        'factor_tipo_de_cambio': 1,
        'datos_del_cliente_o_receptor': {
          'codigo_tipo_documento_identidad':
              _selectedCustomer['identity_document_type_id'] ?? '0',
          'numero_documento': _selectedCustomer['number'] ?? '99999999',
          'apellidos_y_nombres_o_razon_social':
              _selectedCustomer['name'] ?? 'CLIENTES VARIOS',
          'codigo_pais': 'PE',
          'ubigeo': '150101',
          'direccion': _selectedCustomer['address'] ?? '-',
          'correo_electronico': '',
        },
        'totales': {
          'total_operaciones_gravadas': totalTaxed,
          'total_operaciones_inafectas': 0,
          'total_operaciones_exoneradas': totalExonerated,
          'total_igv': totalIgv,
          'total_impuestos': totalIgv,
          'total_valor': totalTaxed + totalExonerated,
          'total_venta': totalVenta,
        },
        'items': apiItems,
        'pagos': pagosPayload,
      });
    }

    setState(() => _isEmitting = false);

    if (!mounted) return;

    if (response is Map && response['success'] == true) {
      final data = response['data'] ?? {};
      final docNumber = (data['number'] ?? 'Emitido').toString();
      final externalId = (data['external_id'] ?? '').toString();
      final isSaleNote = _docType == '80';
      // Registra la venta en la caja abierta (reporte de caja y métodos de pago).
      final docId = data['id'];
      if (docId != null) {
        ApiService.linkSaleToCash(
          documentId: isSaleNote ? null : docId,
          saleNoteId: isSaleNote ? docId : null,
        );
      }
      final initialPhone =
          (_selectedCustomer['telephone'] ?? '').toString().trim();

      final urls = externalId.isNotEmpty
          ? await ApiService.buildPdfUrls(
              externalId: externalId,
              isSaleNote: isSaleNote,
            )
          : {
              'ticket': (response['links']?['pdf'] ?? '').toString(),
              'a4': (response['links']?['pdf'] ?? '').toString(),
            };

      final ticketUrl = (urls['ticket'] ?? '').toString();
      final a4Url = (urls['a4'] ?? '').toString();
      final phoneCtrl = TextEditingController(text: initialPhone);
      String selectedFormat = 'ticket';

      final ticket = _buildTicketData(
        docNumber: docNumber,
        hash: (data['hash'] ?? '').toString(),
        totalTaxed: totalTaxed,
        totalExonerated: totalExonerated,
        totalIgv: totalIgv,
        total: totalVenta,
        paymentLabel: checkout.label,
      );
      final printer = await PrinterService.load();
      if (printer.autoPrint && printer.isConfigured) _printTicket(ticket);

      setState(() => _cart.clear());
      if (!mounted) return;

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (context, setDlgState) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green, size: 28),
                SizedBox(width: 8),
                Text('¡Venta Exitosa!'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Comprobante: $docNumber\nTotal: S/ ${totalVenta.toStringAsFixed(2)}',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  if (checkout.change > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                          'Vuelto: S/ ${checkout.change.toStringAsFixed(2)}',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Colors.green.shade700)),
                    ),
                  if (checkout.pending > 0)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Saldo pendiente: S/ ${checkout.pending.toStringAsFixed(2)}\n'
                        'Quedó registrado en Cuentas por cobrar.',
                        style: TextStyle(
                            fontSize: 13, color: Colors.orange.shade900),
                      ),
                    ),
                  const SizedBox(height: 14),
                  const Text('Imprimir / Ver PDF:',
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: ticketUrl.isEmpty
                              ? null
                              : () => ApiService.openPdfUrl(ticketUrl),
                          icon: const Icon(Icons.receipt_long, size: 18),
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
                          onPressed: a4Url.isEmpty
                              ? null
                              : () => ApiService.openPdfUrl(a4Url),
                          icon: const Icon(Icons.picture_as_pdf, size: 18),
                          label: const Text('Formato A4'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => _printTicket(ticket),
                    icon: const Icon(Icons.print, size: 18),
                    label: Text(printer.isConfigured
                        ? 'Imprimir en ticketera'
                        : 'Configurar ticketera'),
                  ),
                  const Divider(height: 24),
                  const Text('Enviar por WhatsApp:',
                      style: TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Celular (9 dígitos)',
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
                            DropdownMenuItem(
                                value: 'ticket', child: Text('80mm')),
                            DropdownMenuItem(value: 'a4', child: Text('A4')),
                          ],
                          onChanged: (v) =>
                              setDlgState(() => selectedFormat = v ?? 'ticket'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: ticketUrl.isEmpty
                        ? null
                        : () {
                            final chosenUrl =
                                selectedFormat == 'a4' ? a4Url : ticketUrl;
                            ApiService.sendWhatsAppLink(
                              phone: phoneCtrl.text.trim(),
                              docNumber: docNumber,
                              total: totalVenta,
                              pdfUrl: chosenUrl,
                            );
                          },
                    icon: const Icon(Icons.send, size: 18),
                    label: const Text('Enviar Link por WhatsApp'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF16A34A),
                      foregroundColor: Colors.white,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: ticketUrl.isEmpty
                        ? null
                        : () {
                            final chosenUrl =
                                selectedFormat == 'a4' ? a4Url : ticketUrl;
                            ApiService.sharePdfFile(
                              pdfUrl: chosenUrl,
                              fileName: docNumber,
                              text: 'Comprobante $docNumber',
                            );
                          },
                    icon: const Icon(Icons.attach_file, size: 18),
                    label: const Text('Compartir archivo PDF directo'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (mounted) {
                    Navigator.of(this.context).popUntil((r) => r.isFirst);
                  }
                },
                child: const Text('IR AL INICIO'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  // Si se abrió desde Venta rápida, vuelve allá con la venta hecha.
                  if (widget.returnAfterSale && mounted) {
                    Navigator.pop(this.context, true);
                  }
                },
                child: Text(widget.returnAfterSale ? 'LISTO' : 'NUEVA VENTA'),
              ),
            ],
          ),
        ),
      );

    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text((response is Map ? response['message'] : null) ??
              'Error al emitir comprobante'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final availableSeries = _allSeries
        .where((s) => s['document_type_id'].toString() == _docType)
        .map((s) => s['number'].toString())
        .toList();
    if (!availableSeries.contains(_series)) {
      availableSeries.add(_series);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Punto de Venta (POS)'),
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Configurar ticketera',
            icon: const Icon(Icons.print_outlined),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const PrinterSettingsScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. Selector de Comprobante, Serie, Cliente y Método de Pago
          Container(
            padding: const EdgeInsets.all(10),
            color: const Color(0xFFEFF6FF),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonFormField<String>(
                        initialValue: _docType,
                        isDense: true,
                        decoration: InputDecoration(
                          labelText: 'Comprobante',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: '03', child: Text('Boleta Electrónica')),
                          DropdownMenuItem(
                              value: '01', child: Text('Factura Electrónica')),
                          DropdownMenuItem(
                              value: '80', child: Text('Nota de Venta')),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _docType = v!;
                            _updateSeriesForDocType(_docType);
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 1,
                      child: DropdownButtonFormField<String>(
                        initialValue: _series,
                        isDense: true,
                        decoration: InputDecoration(
                          labelText: 'Serie',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        items: availableSeries
                            .map((s) =>
                                DropdownMenuItem(value: s, child: Text(s)))
                            .toList(),
                        onChanged: (v) => setState(() => _series = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: _openCustomerSearchModal,
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Cliente (Toca para buscar)',
                            filled: true,
                            fillColor: Colors.white,
                            isDense: true,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                            prefixIcon: const Icon(Icons.person),
                          ),
                          child: Text(
                            '${_selectedCustomer['number']} - ${_selectedCustomer['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _openNewCustomerDialog,
                      icon: const Icon(Icons.person_add),
                      tooltip: 'Nuevo Cliente SUNAT/RENIEC',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFF1E3A8A),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 2. Productos / Servicios
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                      value: false,
                      icon: Icon(Icons.inventory_2_outlined),
                      label: Text('Productos')),
                  ButtonSegment(
                      value: true,
                      icon: Icon(Icons.design_services_outlined),
                      label: Text('Servicios')),
                ],
                selected: {_showServices},
                showSelectedIcon: false,
                onSelectionChanged: (s) =>
                    setState(() => _showServices = s.first),
              ),
            ),
          ),

          // 3. Buscador + Escáner de Código de Barras
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: TextField(
              controller: _searchCtrl,
              textInputAction: TextInputAction.search,
              onSubmitted: (value) => _handleBarcodeScan(value),
              decoration: InputDecoration(
                hintText: _showServices
                    ? 'Buscar servicio...'
                    : 'Buscar producto o escanear código...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_searchCtrl.text.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchCtrl.clear();
                          _searchProducts('');
                        },
                      ),
                    IconButton(
                      icon: const Icon(Icons.qr_code_scanner,
                          color: Color(0xFF1E3A8A)),
                      tooltip: 'Escanear código de barras',
                      onPressed: _openBarcodeCamera,
                    ),
                  ],
                ),
                isDense: true,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onChanged: (v) => _searchProducts(v),
            ),
          ),

          // 3. Catálogo rápido de productos
          Expanded(
            flex: 5,
            child: _isSearching
                ? const Center(child: CircularProgressIndicator())
                : _visibleResults.isEmpty
                    ? Center(
                        child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _showServices
                              ? 'No se encontraron servicios.\nBusca por nombre o créalos en Productos con unidad "Servicio (ZZ)".'
                              : 'No se encontraron productos',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.grey),
                        ),
                      ))
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        itemCount: _visibleResults.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = _visibleResults[index];
                          final price = double.tryParse(
                                  (item['sale_unit_price'] ??
                                          item['price'] ??
                                          '0')
                                      .toString()) ??
                              0.0;
                          return ListTile(
                            dense: true,
                            title: Text(
                              item['description'] ?? item['name'] ?? '',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: _isService(item)
                                ? Text(
                                    'Servicio | Cód: ${item['internal_id'] ?? item['id']}')
                                : _stockSubtitle(item),
                            trailing: ElevatedButton(
                              onPressed: () => _addToCart(item),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFEFF6FF),
                                foregroundColor: const Color(0xFF1E3A8A),
                                elevation: 0,
                              ),
                              child: Text('S/ ${price.toStringAsFixed(2)}'),
                            ),
                          );
                        },
                      ),
          ),

          const Divider(thickness: 2, height: 2),

          // 4. Carrito de Venta
          Expanded(
            flex: 4,
            child: Material(
              color: Colors.grey.shade50,
              child: _cart.isEmpty
                  ? const Center(
                      child: Text(
                        'El carrito está vacío',
                        style: TextStyle(color: Colors.grey),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      itemCount: _cart.length,
                      itemBuilder: (context, index) {
                        final item = _cart[index];
                        final disc = _discountPct(item);
                        final stock = (item['stock'] as num?)?.toDouble();
                        final overStock = stock != null &&
                            (item['quantity'] as double) > stock;
                        return ListTile(
                          dense: true,
                          title: Text(item['name'],
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text.rich(TextSpan(children: [
                            if (disc > 0)
                              TextSpan(
                                text:
                                    'S/ ${_basePrice(item).toStringAsFixed(2)} ',
                                style: const TextStyle(
                                    decoration: TextDecoration.lineThrough,
                                    color: Colors.grey),
                              ),
                            TextSpan(
                                text:
                                    'S/ ${(item['price'] as double).toStringAsFixed(2)} c/u'),
                            if (disc > 0)
                              TextSpan(
                                text: ' (-${_fmtQty(disc)}%)',
                                style: TextStyle(
                                    color: Colors.green.shade700,
                                    fontWeight: FontWeight.w600),
                              ),
                            TextSpan(
                                text:
                                    '  ·  S/ ${((item['price'] as double) * (item['quantity'] as double)).toStringAsFixed(2)}'),
                            if (overStock)
                              TextSpan(
                                text: '  ·  stock: ${_fmtQty(stock)}',
                                style: TextStyle(
                                    color: Colors.red.shade700,
                                    fontWeight: FontWeight.w600),
                              )
                            else
                              const TextSpan(text: '  ·  toca para editar'),
                          ])),
                          onTap: () => _editCartItem(index),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline,
                                    color: Colors.red),
                                onPressed: () => _updateQty(index, -1),
                              ),
                              Text(
                                  (item['quantity'] as double) ==
                                          (item['quantity'] as double)
                                              .roundToDouble()
                                      ? '${item['quantity'].toInt()}'
                                      : (item['quantity'] as double)
                                          .toStringAsFixed(2),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline,
                                    color: Colors.green),
                                onPressed: () => _updateQty(index, 1),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),

          // 5. Barra inferior Total + Emitir
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF1E3A8A),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('TOTAL A COBRAR',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 11)),
                        Text(
                          'S/ ${_totalCart.toStringAsFixed(2)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_totalSavings > 0)
                          Text(
                            'Descuento: S/ ${_totalSavings.toStringAsFixed(2)}',
                            style: const TextStyle(
                                color: Color(0xFF86EFAC), fontSize: 11.5),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Descuento a toda la venta',
                    onPressed: _cart.isEmpty ? null : _openGlobalDiscount,
                    icon: const Icon(Icons.percent_rounded),
                    color: Colors.white,
                    disabledColor: Colors.white38,
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed: _isEmitting ? null : _emitSale,
                    icon: _isEmitting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_circle),
                    label: Text(_isEmitting ? 'EMITIENDO...' : 'EMITIR'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 14),
                      textStyle: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  // Escaneo directo por código de barras (cámara o pistola USB/Bluetooth)
  Future _handleBarcodeScan(String code) async {
    final clean = code.trim();
    if (clean.isEmpty) return;

    setState(() => _isSearching = true);
    final found = await ApiService.findItemByBarcode(clean);
    if (!mounted) return;
    setState(() => _isSearching = false);

    if (found != null) {
      _addToCart(found);
      _searchCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Agregado: ${found['description'] ?? found['name'] ?? clean}'),
          duration: const Duration(seconds: 1),
          backgroundColor: Colors.green.shade700,
        ),
      );
    } else {
      _searchCtrl.text = clean;
      _searchProducts(clean);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se encontró coincidencia exacta para "$clean"'),
          backgroundColor: Colors.orange.shade800,
        ),
      );
    }
  }

  Future _openBarcodeCamera() async {
    final scannedCode = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (scannedCode is String && scannedCode.isNotEmpty) {
      await _handleBarcodeScan(scannedCode);
    }
  }
}

/// Resultado de la hoja de cobro.
class _CheckoutResult {
  /// Pagos en el formato de la API (`pagos`).
  final List<Map<String, dynamic>> payments;
  final double pending;
  final double change;
  final String label;
  const _CheckoutResult(this.payments, this.pending, this.change, this.label);
}

class _PayLine {
  String methodId;
  String destinationId;
  final TextEditingController amount;
  _PayLine(this.methodId, this.destinationId, double value)
      : amount = TextEditingController(
            text: value > 0 ? value.toStringAsFixed(2) : '');

  double get value =>
      double.tryParse(amount.text.trim().replaceAll(',', '.')) ?? 0;
}

/// Hoja de cobro: permite dividir el pago (efectivo + Yape, etc.) y dejar
/// un saldo pendiente que el sistema registra en Cuentas por cobrar.
class _CheckoutSheet extends StatefulWidget {
  final double total;
  final String docLabel;
  final String series;
  final String customerName;
  final bool hasRealCustomer;
  final List methods;
  final List destinations;
  final String defaultMethodId;
  final String defaultDestinationId;

  const _CheckoutSheet({
    required this.total,
    required this.docLabel,
    required this.series,
    required this.customerName,
    required this.hasRealCustomer,
    required this.methods,
    required this.destinations,
    required this.defaultMethodId,
    required this.defaultDestinationId,
  });

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  late final List<_PayLine> _lines;

  List get _methods => widget.methods.isNotEmpty
      ? widget.methods
      : const [
          {'id': '01', 'description': 'Efectivo'}
        ];
  List get _destinations => widget.destinations.isNotEmpty
      ? widget.destinations
      : const [
          {'id': 'cash', 'description': 'Caja General'}
        ];

  @override
  void initState() {
    super.initState();
    _lines = [
      _PayLine(widget.defaultMethodId, widget.defaultDestinationId,
          widget.total)
    ];
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.amount.dispose();
    }
    super.dispose();
  }

  double _r(double v) => double.parse(v.toStringAsFixed(2));
  double get _paid => _r(_lines.fold(0.0, (s, l) => s + l.value));
  bool _isCash(_PayLine l) => l.methodId == '01';
  double get _cashPaid =>
      _r(_lines.where(_isCash).fold(0.0, (s, l) => s + l.value));
  double get _excess => _r((_paid - widget.total).clamp(0, double.infinity));
  double get _pending => _r((widget.total - _paid).clamp(0, double.infinity));

  String _methodName(String id) {
    final m = _methods.firstWhere((m) => '${m['id']}' == id,
        orElse: () => {'description': id});
    return '${m['description'] ?? id}';
  }

  String? get _error {
    if (_lines.any((l) => l.value < 0)) return 'Hay montos negativos';
    if (_excess > 0 && _excess > _cashPaid) {
      return 'Lo pagado supera el total. Solo el efectivo puede dar vuelto.';
    }
    if (_pending > 0 && !widget.hasRealCustomer) {
      return 'Para dejar saldo pendiente selecciona un cliente (no "Clientes varios").';
    }
    return null;
  }

  /// null = monto exacto; luego billetes redondos mayores al total.
  List<double?> get _quickAmounts {
    final t = widget.total;
    if (!_lines.any(_isCash)) return [null];
    final set = <double>{};
    for (final step in [10.0, 20.0, 50.0, 100.0, 200.0]) {
      final v = (t / step).ceil() * step;
      if (v > t + 0.001) set.add(v);
    }
    final list = set.toList()..sort();
    return [null, ...list.take(4)];
  }

  void _setQuickAmount(double? v) {
    // Los otros pagos se mantienen; este completa lo que falta (o el billete).
    final target = _lines.firstWhere(_isCash, orElse: () => _lines.first);
    final others = _r(_lines
        .where((l) => !identical(l, target))
        .fold(0.0, (s, l) => s + l.value));
    final amount = v ?? _r((widget.total - others).clamp(0, double.infinity));
    setState(() => target.amount.text = amount.toStringAsFixed(2));
  }

  void _addLine() {
    final used = _lines.map((l) => l.methodId).toSet();
    final next = _methods
        .map((m) => '${m['id']}')
        .firstWhere((id) => !used.contains(id), orElse: () => '01');
    final dest = next == '01'
        ? widget.defaultDestinationId
        : '${(_destinations.firstWhere((d) => '${d['id']}' != 'cash', orElse: () => _destinations.first))['id']}';
    setState(() => _lines.add(_PayLine(next, dest, _pending)));
  }

  void _confirm() {
    // El vuelto se descuenta de las líneas en efectivo.
    var excess = _excess;
    final payments = <Map<String, dynamic>>[];
    for (final l in _lines) {
      var monto = _r(l.value);
      double? received;
      if (excess > 0 && _isCash(l)) {
        final cut = excess > monto ? monto : excess;
        received = monto;
        monto = _r(monto - cut);
        excess = _r(excess - cut);
      }
      if (monto <= 0) continue;
      payments.add({
        'codigo_metodo_pago': l.methodId,
        'codigo_destino_pago': l.destinationId,
        'monto': monto,
        'pago_recibido': ?received,
      });
    }
    final label = payments.isEmpty
        ? 'Crédito'
        : payments
                .map((p) =>
                    '${_methodName('${p['codigo_metodo_pago']}')} S/ ${(p['monto'] as double).toStringAsFixed(2)}')
                .join(' + ') +
            (_pending > 0
                ? ' | Saldo S/ ${_pending.toStringAsFixed(2)}'
                : '');
    Navigator.pop(
        context, _CheckoutResult(payments, _pending, _excess, label));
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final error = _error;
    String money(double v) => 'S/ ${v.toStringAsFixed(2)}';

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            Text('Cobrar ${money(widget.total)}',
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(
                '${widget.docLabel} ${widget.series} · ${widget.customerName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            for (var i = 0; i < _lines.length; i++) ...[
              _lineCard(i),
              const SizedBox(height: 10),
            ],
            // Montos rápidos: llenan el pago en efectivo (o el primero).
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final v in _quickAmounts)
                  ActionChip(
                    label: Text(v == null
                        ? 'Exacto'
                        : 'S/ ${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}'),
                    onPressed: () => _setQuickAmount(v),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addLine,
                icon: const Icon(Icons.add),
                label: const Text('Agregar otro método de pago'),
              ),
            ),
            const Divider(height: 20),
            _sumRow('Total', money(widget.total)),
            _sumRow('Pagado', money(_paid)),
            if (_excess > 0 && error == null)
              _sumRow('Vuelto', money(_excess),
                  color: Colors.green.shade700, bold: true),
            if (_pending > 0)
              _sumRow('Saldo pendiente', money(_pending),
                  color: Colors.orange.shade800, bold: true),
            if (_pending > 0 && error == null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    'El saldo quedará registrado en Cuentas por cobrar del cliente.',
                    style: TextStyle(
                        fontSize: 12.5, color: scheme.onSurfaceVariant)),
              ),
            if (error != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(error,
                    style: TextStyle(color: scheme.onErrorContainer)),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: error == null ? _confirm : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                backgroundColor: Colors.green.shade600,
                textStyle:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              icon: const Icon(Icons.check_circle),
              label: Text(_pending > 0
                  ? 'EMITIR CON SALDO PENDIENTE'
                  : 'EMITIR ${widget.docLabel.toUpperCase()}'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sumRow(String label, String value,
          {Color? color, bool bold = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: color,
                      fontWeight: bold ? FontWeight.w700 : null))),
          Text(value,
              style: TextStyle(
                  color: color,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  fontSize: bold ? 16 : 14)),
        ]),
      );

  Widget _lineCard(int i) {
    final l = _lines[i];
    final scheme = Theme.of(context).colorScheme;
    final methodValue =
        _methods.any((m) => '${m['id']}' == l.methodId) ? l.methodId : null;
    final destValue = _destinations.any((d) => '${d['id']}' == l.destinationId)
        ? l.destinationId
        : null;
    return Container(
      key: ObjectKey(l),
      padding: const EdgeInsets.fromLTRB(10, 12, 4, 10),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: [
        Row(children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              initialValue: methodValue,
              isExpanded: true,
              isDense: true,
              decoration: _dec('Método'),
              items: _methods
                  .map((m) => DropdownMenuItem<String>(
                        value: '${m['id']}',
                        child: Text('${m['description'] ?? m['id']}',
                            overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  l.methodId = v;
                  if (v == '01' &&
                      _destinations.any((d) => '${d['id']}' == 'cash')) {
                    l.destinationId = 'cash';
                  }
                });
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: l.amount,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Monto').copyWith(prefixText: 'S/ '),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_lines.length > 1)
            IconButton(
              tooltip: 'Quitar',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _lines.removeAt(i).amount.dispose();
              }),
            )
          else
            const SizedBox(width: 6),
        ]),
        const SizedBox(height: 8),
        Padding(
          padding: EdgeInsets.only(right: _lines.length > 1 ? 48 : 6),
          child: DropdownButtonFormField<String>(
            initialValue: destValue,
            isExpanded: true,
            isDense: true,
            decoration: _dec('Destino (Caja / Banco)'),
            items: _destinations
                .map((d) => DropdownMenuItem<String>(
                      value: '${d['id']}',
                      child: Text('${d['description'] ?? d['id']}',
                          overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => l.destinationId = v);
            },
          ),
        ),
      ]),
    );
  }
}