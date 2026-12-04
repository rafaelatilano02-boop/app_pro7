import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/catalog_service.dart';
import '../widgets/common.dart';

/// Catálogo: productos y servicios en un solo lugar, con búsqueda,
/// filtros de stock, creación, edición y activación.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

enum _StockFilter { all, low, out }

class _ProductsScreenState extends State<ProductsScreen> {
  List<Map> _items = [];
  bool _loading = true;
  String? _error;
  String _input = '';
  bool _services = false;
  _StockFilter _filter = _StockFilter.all;

  static bool isService(Map item) =>
      '${item['unit_type_id'] ?? ''}'.toUpperCase() == 'ZZ';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await ProductService.records(input: _input);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = result.error;
      _items = result.items.whereType<Map>().toList();
    });
  }

  List<Map> get _products => _items.where((i) => !isService(i)).toList();
  List<Map> get _serviceItems => _items.where(isService).toList();

  static double? _stock(Map i) =>
      i['stock'] == null ? null : ApiClient.toDouble(i['stock']);

  static bool _isOut(Map i) => (_stock(i) ?? 1) <= 0;
  static bool _isLow(Map i) {
    final s = _stock(i);
    if (s == null || s <= 0) return false;
    final min = ApiClient.toDouble(i['stock_min']);
    return s <= (min > 0 ? min : 5);
  }

  List<Map> get _visible {
    if (_services) return _serviceItems;
    return switch (_filter) {
      _StockFilter.all => _products,
      _StockFilter.low => _products.where(_isLow).toList(),
      _StockFilter.out => _products.where(_isOut).toList(),
    };
  }

  Future<void> _openForm([Map? item]) async {
    final service = item == null ? _services : isService(item);
    final saved = await showFormSheet<bool>(
      context,
      title: item == null
          ? (service ? 'Nuevo servicio' : 'Nuevo producto')
          : (service ? 'Editar servicio' : 'Editar producto'),
      child: _ProductForm(item: item, asService: service),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final products = _products;
    final low = products.where(_isLow).length;
    final out = products.where(_isOut).length;
    final visible = _visible;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Productos'),
            Text(
              'y servicios',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: Text(_services ? 'Nuevo servicio' : 'Nuevo producto'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SearchField(
              hint: 'Buscar por nombre o código...',
              onSearch: (v) {
                _input = v;
                _load();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: Text('Productos (${products.length})'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.design_services_outlined),
                    label: Text('Servicios (${_serviceItems.length})'),
                  ),
                ],
                selected: {_services},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _services = s.first),
              ),
            ),
          ),
          if (!_services)
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                children: [
                  _filterChip('Todos', _StockFilter.all, null),
                  _filterChip(
                    'Stock bajo ($low)',
                    _StockFilter.low,
                    Colors.orange.shade800,
                  ),
                  _filterChip(
                    'Sin stock ($out)',
                    _StockFilter.out,
                    Colors.red.shade700,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: _loading && _items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _load,
                    child: visible.isEmpty
                        ? ListView(
                            children: [
                              EmptyState(
                                icon: _error != null
                                    ? Icons.error_outline
                                    : (_services
                                          ? Icons.design_services_outlined
                                          : Icons.inventory_2_outlined),
                                message:
                                    _error ??
                                    (_services
                                        ? 'No hay servicios. Crea uno con "Nuevo servicio".'
                                        : 'No se encontraron productos'),
                              ),
                            ],
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(0, 4, 0, 96),
                            itemCount: visible.length,
                            itemBuilder: (_, i) => _ProductTile(
                              item: visible[i],
                              isService: isService(visible[i]),
                              isLow: _isLow(visible[i]),
                              isOut:
                                  !isService(visible[i]) && _isOut(visible[i]),
                              onTap: () => _openForm(visible[i]),
                              onChanged: _load,
                            ),
                          ),
                  ),
          ),
          if (_loading && _items.isNotEmpty)
            LinearProgressIndicator(
              minHeight: 2,
              color: scheme.primary.withValues(alpha: 0.6),
            ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, _StockFilter value, Color? color) {
    final selected = _filter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        labelStyle: TextStyle(
          color: selected ? null : color,
          fontWeight: color != null ? FontWeight.w600 : null,
        ),
        onSelected: (_) => setState(() => _filter = value),
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  final Map item;
  final bool isService;
  final bool isLow;
  final bool isOut;
  final VoidCallback onTap;
  final VoidCallback onChanged;
  const _ProductTile({
    required this.item,
    required this.isService,
    required this.isLow,
    required this.isOut,
    required this.onTap,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = item['active'] != false;
    final name = (item['description'] ?? '').toString();
    final code = (item['internal_id'] ?? '').toString();
    final image = (item['image_url'] ?? '').toString();
    final hasImage = image.isNotEmpty && !image.contains('imagen-no');
    final stock = ApiClient.toDouble(item['stock']);
    final hasStock = item['stock'] != null;

    final Color accent = isService
        ? Colors.indigo
        : (isOut
              ? Colors.red.shade700
              : (isLow ? Colors.orange.shade800 : Colors.green.shade700));
    final badge = isService
        ? 'Servicio'
        : (!hasStock
              ? null
              : (isOut
                    ? 'Sin stock'
                    : '${isLow ? 'Stock bajo: ' : 'Stock: '}'
                          '${stock == stock.roundToDouble() ? stock.toStringAsFixed(0) : stock.toStringAsFixed(2)}'));

    return Opacity(
      opacity: active ? 1 : 0.5,
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: (isService ? Colors.indigo : scheme.primary)
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                    image: hasImage
                        ? DecorationImage(
                            image: NetworkImage(image),
                            fit: BoxFit.cover,
                          )
                        : null,
                  ),
                  child: hasImage
                      ? null
                      : Icon(
                          isService
                              ? Icons.design_services_outlined
                              : Icons.inventory_2_outlined,
                          color: isService ? Colors.indigo : scheme.primary,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (badge != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                badge,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                          if (code.isNotEmpty)
                            Text(
                              'Cód: $code',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      money(item['sale_unit_price']),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(
                      height: 30,
                      child: Transform.scale(
                        scale: 0.8,
                        child: Switch(
                          value: active,
                          onChanged: (v) async {
                            final res = await ProductService.changeActive(
                              item['id'],
                              v,
                            );
                            if (!context.mounted) return;
                            if (res['success'] == false) {
                              showSnack(
                                context,
                                '${res['message'] ?? 'No se pudo cambiar'}',
                                error: true,
                              );
                            } else {
                              onChanged();
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductForm extends StatefulWidget {
  final Map? item;
  final bool asService;
  const _ProductForm({this.item, this.asService = false});

  @override
  State<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<_ProductForm> {
  late final _desc = TextEditingController(text: _s('description'));
  late final _code = TextEditingController(text: _s('internal_id'));
  late final _barcode = TextEditingController(text: _s('barcode'));
  late final _price = TextEditingController(text: _s('sale_unit_price'));
  late final _purchase = TextEditingController(
    text: _s('purchase_unit_price', '0'),
  );
  late final _stock = TextEditingController(text: '0');
  late final _stockMin = TextEditingController(text: _s('stock_min', '0'));
  late String _unit = _s('unit_type_id', widget.asService ? 'ZZ' : 'NIU');
  late String _aff = _s('sale_affectation_igv_type_id', '10');
  bool _saving = false;

  bool get _isNew => widget.item == null;
  bool get _isServiceUnit => _unit.toUpperCase() == 'ZZ';

  String _s(String key, [String fallback = '']) {
    final v = widget.item?[key];
    return (v == null || v.toString() == 'null') ? fallback : v.toString();
  }

  Future<void> _save() async {
    final price = ApiClient.toDouble(_price.text);
    if (_desc.text.trim().isEmpty || price <= 0) {
      showSnack(
        context,
        'Ingresa la descripción y un precio mayor a 0',
        error: true,
      );
      return;
    }
    if (!_isNew && _code.text.trim().isEmpty) {
      showSnack(
        context,
        'El código interno es obligatorio para editar',
        error: true,
      );
      return;
    }
    setState(() => _saving = true);
    final res = _isNew
        ? await ProductService.create(
            description: _desc.text,
            internalId: _code.text,
            barcode: _barcode.text,
            unitTypeId: _unit,
            affectationId: _aff,
            salePrice: price,
            purchasePrice: ApiClient.toDouble(_purchase.text),
            stock: ApiClient.toDouble(_stock.text),
            stockMin: ApiClient.toDouble(_stockMin.text),
          )
        : await ProductService.update(
            id: widget.item!['id'],
            description: _desc.text,
            internalId: _code.text,
            barcode: _barcode.text,
            salePrice: price,
            stockMin: ApiClient.toDouble(_stockMin.text),
          );
    if (!mounted) return;
    setState(() => _saving = false);
    if (res['success'] == true) {
      showSnack(context, '${res['message'] ?? 'Producto guardado'}');
      Navigator.pop(context, true);
    } else {
      showSnack(
        context,
        '${res['message'] ?? 'No se pudo guardar'}',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    final num = const TextInputType.numberWithOptions(decimal: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _desc,
          textCapitalization: TextCapitalization.characters,
          decoration: fieldDecoration('Descripción *', icon: Icons.label),
        ),
        gap,
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _code,
                decoration: fieldDecoration(
                  _isNew
                      ? (_isServiceUnit
                            ? 'Código interno (opcional)'
                            : 'Código interno (auto)')
                      : 'Código interno *',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _barcode,
                decoration: fieldDecoration('Código de barras'),
              ),
            ),
          ],
        ),
        gap,
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _price,
                keyboardType: num,
                decoration: fieldDecoration('Precio venta *'),
              ),
            ),
            if (!_isServiceUnit) ...[
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _stockMin,
                  keyboardType: num,
                  decoration: fieldDecoration('Stock mínimo'),
                ),
              ),
            ],
          ],
        ),
        if (_isNew) ...[
          gap,
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _purchase,
                  keyboardType: num,
                  decoration: fieldDecoration(
                    _isServiceUnit ? 'Costo' : 'Precio compra',
                  ),
                ),
              ),
              if (!_isServiceUnit) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _stock,
                    keyboardType: num,
                    decoration: fieldDecoration('Stock inicial'),
                  ),
                ),
              ],
            ],
          ),
          gap,
          DropdownButtonFormField<String>(
            initialValue: ProductService.unitTypes.containsKey(_unit)
                ? _unit
                : 'NIU',
            decoration: fieldDecoration('Unidad de medida'),
            items: ProductService.unitTypes.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (v) => setState(() => _unit = v ?? 'NIU'),
          ),
          gap,
          DropdownButtonFormField<String>(
            initialValue: ProductService.affectationTypes.containsKey(_aff)
                ? _aff
                : '10',
            decoration: fieldDecoration('Tipo de IGV'),
            items: ProductService.affectationTypes.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (v) => setState(() => _aff = v ?? '10'),
          ),
        ] else ...[
          gap,
          Text(
            'Stock actual: ${ApiClient.toDouble(widget.item!['stock']).toStringAsFixed(0)}. '
            'El stock, la unidad y el tipo de IGV se cambian desde el sistema web.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ],
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save),
          label: const Text('Guardar'),
        ),
      ],
    );
  }
}
