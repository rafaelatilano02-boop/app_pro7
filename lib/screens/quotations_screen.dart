import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/catalog_service.dart';
import '../widgets/common.dart';
import 'customers_screen.dart';
import 'pos_screen.dart';

/// Lista de cotizaciones con acceso a su PDF y a crear una nueva.
class QuotationsScreen extends StatefulWidget {
  const QuotationsScreen({super.key});

  @override
  State<QuotationsScreen> createState() => _QuotationsScreenState();
}

class _QuotationsScreenState extends State<QuotationsScreen> {
  List _items = [];
  bool _loading = true;
  String _input = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await QuotationService.list(input: _input);
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  Future<void> _create() async {
    final created = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => const QuotationFormScreen()));
    if (created == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cotizaciones')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Nueva'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: SearchField(
            hint: 'Buscar por número de cotización...',
            onSearch: (v) {
              _input = v;
              _load();
            },
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(children: const [
                          EmptyState(
                              icon: Icons.request_quote_outlined,
                              message: 'Aún no hay cotizaciones'),
                        ])
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 88),
                          itemCount: _items.length,
                          itemBuilder: (_, i) => _QuotationTile(_items[i]),
                        ),
                ),
        ),
      ]),
    );
  }
}

class _QuotationTile extends StatelessWidget {
  final Map q;
  const _QuotationTile(this.q);

  @override
  Widget build(BuildContext context) {
    final docs = [
      ...(q['documents'] is List ? q['documents'] : []),
      ...(q['sale_notes'] is List ? q['sale_notes'] : []),
    ];
    final converted = docs.isNotEmpty;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              converted ? Colors.green.shade100 : Colors.blue.shade50,
          child: Icon(converted ? Icons.check : Icons.request_quote_outlined,
              color: converted ? Colors.green.shade700 : null),
        ),
        title: Text('${q['number_full'] ?? q['identifier'] ?? ''}'),
        subtitle: Text(
          '${q['customer_name'] ?? ''}\n${q['date_of_issue'] ?? ''}'
          '${converted ? '  ·  Facturada: ${docs.map((d) => d['number_full']).join(', ')}' : ''}',
        ),
        isThreeLine: true,
        trailing: Text(money(q['total']),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        onTap: () => showQuotationActions(
          context,
          externalId: '${q['external_id']}',
          number: '${q['number_full'] ?? q['identifier'] ?? ''}',
          total: ApiClient.toDouble(q['total']),
          phone: '${q['customer_telephone'] ?? ''}',
          customer: customerFromQuotation(q),
          cart: cartFromQuotationItems(q['items']),
          converted: converted,
        ),
      ),
    );
  }
}

/// Cliente en el formato del POS a partir de una cotización de la lista.
Map customerFromQuotation(Map q) {
  final number = '${q['customer_number'] ?? ''}';
  return {
    'id': q['customer_id'],
    'number': number,
    'name': '${q['customer_name'] ?? ''}',
    'identity_document_type_id':
        number.length == 11 ? '6' : (number.length == 8 ? '1' : '0'),
    'address': '-',
    'telephone': '${q['customer_telephone'] ?? ''}',
  };
}

/// Items de cotización (si el servidor los envía) al formato del carrito.
List<Map> cartFromQuotationItems(dynamic items) {
  if (items is! List) return [];
  return items.whereType<Map>().map((row) {
    final item = row['item'] is Map ? row['item'] as Map : const {};
    return {
      'id': int.tryParse('${row['item_id'] ?? item['id']}') ?? 0,
      'internal_id': '${item['internal_id'] ?? ''}',
      'name': '${item['description'] ?? row['description'] ?? 'Producto'}',
      'price': ApiClient.toDouble(row['unit_price']),
      'quantity': ApiClient.toDouble(row['quantity'], 1),
      'unit_type_id': '${item['unit_type_id'] ?? 'NIU'}',
      'affectation_igv_type_id': '${row['affectation_igv_type_id'] ?? '10'}',
    };
  }).toList();
}

/// Opciones de PDF y WhatsApp para una cotización.
Future<void> showQuotationActions(
  BuildContext context, {
  required String externalId,
  required String number,
  required double total,
  String phone = '',
  Map? customer,
  List<Map> cart = const [],
  bool converted = false,
}) async {
  final urls = await QuotationService.pdfUrls(externalId);
  if (!context.mounted) return;
  var goToPos = false;
  await showModalBottomSheet(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text('Cotización $number',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(money(total)),
        ),
        if (!converted)
          ListTile(
            leading: const Icon(Icons.point_of_sale, color: Colors.indigo),
            title: const Text('Convertir en venta (boleta / factura)'),
            subtitle: cart.isEmpty
                ? const Text('El servidor no envía los productos de esta '
                    'cotización; se abrirá el POS solo con el cliente.')
                : null,
            onTap: () {
              goToPos = true;
              Navigator.pop(ctx);
            },
          ),
        ListTile(
          leading: const Icon(Icons.picture_as_pdf),
          title: const Text('Ver PDF A4'),
          onTap: () => ApiService.openPdfUrl(urls['a4']!),
        ),
        ListTile(
          leading: const Icon(Icons.receipt_long),
          title: const Text('Ver PDF ticket 80mm'),
          onTap: () => ApiService.openPdfUrl(urls['ticket']!),
        ),
        ListTile(
          leading: const Icon(Icons.chat, color: Colors.green),
          title: const Text('Enviar por WhatsApp'),
          onTap: () => ApiService.sendWhatsAppLink(
            phone: phone,
            docNumber: number,
            total: total,
            pdfUrl: urls['a4']!,
            docLabel: 'cotización',
          ),
        ),
      ]),
    ),
  );
  // Se abre el POS después de cerrar la hoja, y se espera a que termine
  // la venta para que la pantalla anterior no se cierre antes.
  if (goToPos && context.mounted) {
    final isRuc = customer?['identity_document_type_id'] == '6';
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PosScreen(
          initialCustomer: customer,
          initialCart: cart,
          initialDocType: isRuc ? '01' : '03',
        ),
      ),
    );
  }
}

/// Formulario para crear una cotización: cliente, productos y vigencia.
class QuotationFormScreen extends StatefulWidget {
  const QuotationFormScreen({super.key});

  @override
  State<QuotationFormScreen> createState() => _QuotationFormScreenState();
}

class _QuotationFormScreenState extends State<QuotationFormScreen> {
  Map? _customer;
  final List<Map> _lines = [];
  final _notes = TextEditingController();
  int _validDays = 7;
  bool _saving = false;

  double get _total => _lines.fold(
      0.0, (s, l) => s + ApiClient.toDouble(l['price']) * l['quantity']);

  Future<void> _pickCustomer() async {
    final c = await Navigator.push<Map>(
        context,
        MaterialPageRoute(
            builder: (_) => const CustomersScreen(selectMode: true)));
    if (c != null) setState(() => _customer = c);
  }

  Future<void> _addProduct() async {
    final item = await showModalBottomSheet<Map>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ProductPicker(),
    );
    if (item == null) return;
    setState(() {
      final existing = _lines.where((l) => l['item']['id'] == item['id']);
      if (existing.isNotEmpty) {
        existing.first['quantity'] += 1;
      } else {
        _lines.add({
          'item': item,
          'quantity': 1.0,
          'price': ApiClient.toDouble(item['sale_unit_price']),
          'affectation_igv_type_id':
              (item['sale_affectation_igv_type_id'] ?? '10').toString(),
        });
      }
    });
  }

  Future<void> _editLine(Map line) async {
    final qty = TextEditingController(text: '${line['quantity']}');
    final price = TextEditingController(
        text: ApiClient.toDouble(line['price']).toStringAsFixed(2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${line['item']['description']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: qty,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration('Cantidad')),
          const SizedBox(height: 12),
          TextField(
              controller: price,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration('Precio unitario')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Aplicar')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      final q = ApiClient.toDouble(qty.text, 1);
      line['quantity'] = q <= 0 ? 1.0 : q;
      final p = ApiClient.toDouble(price.text);
      if (p > 0) line['price'] = p;
    });
  }

  Future<void> _save() async {
    if (_customer == null || _lines.isEmpty) {
      showSnack(context, 'Elige un cliente y agrega al menos un producto',
          error: true);
      return;
    }
    setState(() => _saving = true);
    final res = await QuotationService.create(
      customerId: _customer!['id'],
      lines: _lines,
      validDays: _validDays,
      description: _notes.text,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['success'] == true && res['data'] is Map) {
      final d = res['data'] as Map;
      await showQuotationActions(
        context,
        externalId: '${d['external_id']}',
        number: '${d['number_full'] ?? ''}',
        total: _total,
        phone: '${_customer!['telephone'] ?? ''}',
        customer: {
          ..._customer!,
          'identity_document_type_id':
              '${_customer!['identity_document_type_id'] ?? '0'}',
        },
        cart: _lines
            .map((l) => {
                  'id': int.tryParse('${l['item']['id']}') ?? 0,
                  'internal_id': '${l['item']['internal_id'] ?? ''}',
                  'name': '${l['item']['description']}',
                  'price': ApiClient.toDouble(l['price']),
                  'quantity': ApiClient.toDouble(l['quantity'], 1),
                  'unit_type_id': '${l['item']['unit_type_id'] ?? 'NIU'}',
                  'affectation_igv_type_id':
                      '${l['affectation_igv_type_id']}',
                })
            .toList(),
      );
      if (mounted) Navigator.pop(context, true);
    } else {
      showSnack(context, '${res['message'] ?? 'No se pudo guardar'}',
          error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nueva cotización')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.person),
            title: Text(_customer?['name']?.toString() ?? 'Elegir cliente *'),
            subtitle: _customer != null
                ? Text('Doc: ${_customer!['number'] ?? ''}')
                : null,
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickCustomer,
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Productos',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const Spacer(),
          TextButton.icon(
              onPressed: _addProduct,
              icon: const Icon(Icons.add),
              label: const Text('Agregar')),
        ]),
        if (_lines.isEmpty)
          const EmptyState(
              icon: Icons.shopping_cart_outlined,
              message: 'Agrega productos a la cotización'),
        ..._lines.map((l) => Card(
              child: ListTile(
                title: Text('${l['item']['description']}'),
                subtitle: Text(
                    '${l['quantity']} x ${money(l['price'])}  ·  toca para editar'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(money(ApiClient.toDouble(l['price']) * l['quantity']),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => setState(() => _lines.remove(l))),
                ]),
                onTap: () => _editLine(l),
              ),
            )),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _validDays,
          decoration: fieldDecoration('Vigencia', icon: Icons.event),
          items: const [3, 7, 15, 30]
              .map((d) => DropdownMenuItem(value: d, child: Text('$d días')))
              .toList(),
          onChanged: (v) => setState(() => _validDays = v ?? 7),
        ),
        const SizedBox(height: 12),
        TextField(
            controller: _notes,
            maxLines: 2,
            decoration: fieldDecoration('Observaciones', icon: Icons.notes)),
        const SizedBox(height: 80),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: Text('Total: ${money(_total)}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save),
              label: const Text('Guardar'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Buscador de productos que devuelve el producto elegido.
class _ProductPicker extends StatefulWidget {
  const _ProductPicker();

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  List _results = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String q) async {
    setState(() => _loading = true);
    final r = await ProductService.records(input: q);
    if (!mounted) return;
    setState(() {
      _results = r.items.where((i) => i is Map && i['active'] != false).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          SearchField(hint: 'Buscar producto...', onSearch: _search),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (_, i) {
                      final p = _results[i];
                      return ListTile(
                        title: Text('${p['description']}'),
                        subtitle: Text(
                            'Cód: ${p['internal_id'] ?? '-'}  ·  Stock: ${ApiClient.toDouble(p['stock']).toStringAsFixed(0)}'),
                        trailing: Text(money(p['sale_unit_price'])),
                        onTap: () => Navigator.pop(context, p),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
