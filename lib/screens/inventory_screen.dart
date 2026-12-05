import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../widgets/common.dart';

/// Inventario: stock por almacén e ingresos / salidas de productos.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  List _items = [];
  bool _loading = true;
  String _query = '';
  bool _onlyLow = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final res = await ApiService.searchItems(_query);
    if (!mounted) return;
    setState(() {
      _items = (res is List ? res : [])
          .whereType<Map>()
          // Los servicios (ZZ) no manejan stock
          .where((i) => '${i['unit_type_id']}' != 'ZZ')
          .toList();
      _loading = false;
    });
  }

  double _stock(Map i) => double.tryParse('${i['stock']}'.replaceAll(',', '')) ?? 0;

  String _qty(num v) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  Future<void> _move(Map item) async {
    final done = await showFormSheet<bool>(
      context,
      title: '${item['name'] ?? item['description']}',
      child: _MovementForm(item: item),
    );
    if (done == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _onlyLow ? _items.where((i) => _stock(i as Map) <= 0).toList() : _items;
    return Scaffold(
      appBar: AppBar(title: const Text('Inventario')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: SearchField(
              hint: 'Buscar producto',
              onSearch: (v) {
                _query = v;
                _load();
              },
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: FilterChip(
                label: const Text('Solo sin stock'),
                selected: _onlyLow,
                onSelected: (v) => setState(() => _onlyLow = v),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                ? const EmptyState(
                    icon: Icons.inventory_2_outlined,
                    message: 'No hay productos',
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final it = list[i] as Map;
                        final stock = _stock(it);
                        final whs = it['warehouses'] is List
                            ? it['warehouses'] as List
                            : const [];
                        return Card(
                          child: ListTile(
                            onTap: () => _move(it),
                            title: Text(
                              '${it['name'] ?? it['description']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: whs.length > 1
                                ? Text(
                                    whs
                                        .whereType<Map>()
                                        .map(
                                          (w) =>
                                              '${w['warehouse_description']}: ${w['stock']}',
                                        )
                                        .join('  ·  '),
                                  )
                                : Text('${it['internal_id'] ?? ''}'),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  _qty(stock),
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: stock <= 0 ? Colors.red : null,
                                  ),
                                ),
                                Text(
                                  '${it['unit_type_id'] ?? ''}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MovementForm extends StatefulWidget {
  final Map item;
  const _MovementForm({required this.item});

  @override
  State<_MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends State<_MovementForm> {
  static const _inputReasons = {
    '16': 'Inventario inicial',
    '02': 'Compra nacional',
    '05': 'Devolución recibida',
    '99': 'Otros',
  };
  static const _outputReasons = {
    '12': 'Retiro',
    '13': 'Mermas',
    '14': 'Desmedros',
    '09': 'Donación',
  };

  String _type = 'input';
  String _reason = '16';
  dynamic _warehouse;
  final _qty = TextEditingController();
  bool _saving = false;

  List get _warehouses => widget.item['warehouses'] is List
      ? (widget.item['warehouses'] as List).whereType<Map>().toList()
      : const [];

  @override
  void initState() {
    super.initState();
    if (_warehouses.isNotEmpty) _warehouse = _warehouses.first['warehouse_id'];
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final q = double.tryParse(_qty.text.replaceAll(',', '.')) ?? 0;
    if (q <= 0) {
      showSnack(context, 'Ingresa una cantidad mayor a 0', error: true);
      return;
    }
    if (_warehouse == null) {
      showSnack(context, 'Este producto no tiene almacén asignado', error: true);
      return;
    }
    setState(() => _saving = true);
    final res = await ApiService.inventoryMovement(
      itemId: widget.item['id'],
      itemCode: '${widget.item['internal_id'] ?? ''}',
      warehouseId: _warehouse,
      transactionId: _reason,
      type: _type,
      quantity: q,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    final ok = res['success'] == true;
    showSnack(
      context,
      '${res['message'] ?? (ok ? 'Movimiento registrado' : 'No se pudo registrar')}',
      error: !ok,
    );
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final reasons = _type == 'input' ? _inputReasons : _outputReasons;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Stock actual: ${widget.item['stock'] ?? '-'}'),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
              value: 'input',
              label: Text('Ingreso'),
              icon: Icon(Icons.add_box_outlined),
            ),
            ButtonSegment(
              value: 'output',
              label: Text('Salida'),
              icon: Icon(Icons.outbox_outlined),
            ),
          ],
          selected: {_type},
          onSelectionChanged: (s) => setState(() {
            _type = s.first;
            _reason = (_type == 'input' ? _inputReasons : _outputReasons).keys.first;
          }),
        ),
        const SizedBox(height: 12),
        if (_warehouses.length > 1) ...[
          DropdownButtonFormField<dynamic>(
            initialValue: _warehouse,
            decoration: fieldDecoration('Almacén'),
            items: _warehouses
                .map(
                  (w) => DropdownMenuItem<dynamic>(
                    value: w['warehouse_id'],
                    child: Text('${w['warehouse_description']} (${w['stock']})'),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _warehouse = v),
          ),
          const SizedBox(height: 12),
        ],
        DropdownButtonFormField<String>(
          key: ValueKey(_type),
          initialValue: _reason,
          decoration: fieldDecoration('Motivo'),
          items: reasons.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (v) => setState(() => _reason = v ?? _reason),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _qty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: fieldDecoration('Cantidad'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: Text(_saving ? 'Guardando...' : 'REGISTRAR'),
        ),
      ],
    );
  }
}
