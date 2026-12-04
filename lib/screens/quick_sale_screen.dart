import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/catalog_service.dart';
import '../services/settings_service.dart';
import '../widgets/common.dart';
import 'barcode_scanner_screen.dart';
import 'pos_screen.dart';

/// Venta rápida: catálogo en cuadrícula con imágenes, categorías, favoritos
/// y lector de código de barras. Al cobrar abre el POS con el carrito listo.
class QuickSaleScreen extends StatefulWidget {
  const QuickSaleScreen({super.key});

  @override
  State<QuickSaleScreen> createState() => _QuickSaleScreenState();
}

class _QuickSaleScreenState extends State<QuickSaleScreen> {
  static const _favKey = 'qpos_quick_sale_favorites';
  static const _favorites = '★ Favoritos';
  static const _all = 'Todos';

  List<Map> _products = [];
  final Map<String, Map> _cart = {}; // id → línea
  Set<String> _favIds = {};
  String _category = _all;
  String _query = '';
  bool _loading = true;
  final _codeCtrl = TextEditingController();
  final _codeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadFavorites();
    _load();
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final raw = (await SharedPreferences.getInstance()).getString(_favKey);
    if (raw == null) return;
    try {
      setState(() => _favIds = Set<String>.from(jsonDecode(raw) as List));
    } catch (_) {}
  }

  Future<void> _toggleFavorite(Map p) async {
    final id = '${p['id']}';
    setState(() => _favIds.contains(id) ? _favIds.remove(id) : _favIds.add(id));
    await (await SharedPreferences.getInstance())
        .setString(_favKey, jsonEncode(_favIds.toList()));
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final r = await ProductService.records(input: _query);
    if (!mounted) return;
    setState(() {
      _products = r.items
          .whereType<Map>()
          .where((p) => p['active'] != false)
          .toList();
      _loading = false;
    });
  }

  List<String> get _categories {
    final cats = _products
        .map((p) => '${p['category'] ?? ''}'.trim())
        .where((c) => c.isNotEmpty && c != 'null')
        .toSet()
        .toList()
      ..sort();
    return [_all, if (_favIds.isNotEmpty) _favorites, ...cats];
  }

  List<Map> get _visible => _products.where((p) {
        if (_category == _all) return true;
        if (_category == _favorites) return _favIds.contains('${p['id']}');
        return '${p['category'] ?? ''}'.trim() == _category;
      }).toList();

  double get _total => _cart.values
      .fold(0.0, (t, l) => t + (l['price'] as double) * (l['quantity'] as double));

  double get _units =>
      _cart.values.fold(0.0, (t, l) => t + (l['quantity'] as double));

  void _add(Map p, [double qty = 1]) {
    final id = '${p['id']}';
    setState(() {
      final line = _cart[id];
      if (line != null) {
        line['quantity'] = (line['quantity'] as double) + qty;
      } else {
        _cart[id] = {
          'id': int.tryParse(id) ?? 0,
          'internal_id': '${p['internal_id'] ?? ''}',
          'name': '${p['description']}',
          'price': ApiClient.toDouble(p['sale_unit_price']),
          'quantity': qty,
          'unit_type_id': '${p['unit_type_id'] ?? 'NIU'}',
          'affectation_igv_type_id':
              '${p['sale_affectation_igv_type_id'] ?? '10'}',
        };
      }
    });
  }

  void _changeQty(String id, double delta) {
    setState(() {
      final line = _cart[id];
      if (line == null) return;
      final q = (line['quantity'] as double) + delta;
      q <= 0 ? _cart.remove(id) : line['quantity'] = q;
    });
  }

  Future<void> _handleCode(String code) async {
    final clean = code.trim();
    if (clean.isEmpty) return;
    _codeCtrl.clear();
    Map? found;
    for (final p in _products) {
      if ('${p['barcode'] ?? ''}'.trim() == clean ||
          '${p['internal_id'] ?? ''}'.trim() == clean) {
        found = p;
        break;
      }
    }
    found ??= await ApiService.findItemByBarcode(clean);
    if (!mounted) return;
    if (found == null) {
      showSnack(context, 'No se encontró el código $clean', error: true);
    } else {
      _add(ProductService.normalize(found));
      showSnack(context, 'Agregado: ${found['description'] ?? found['name']}');
    }
    _codeFocus.requestFocus();
  }

  Future<void> _scan() async {
    final code = await Navigator.push(context,
        MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()));
    if (code is String) _handleCode(code);
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
    final docType = await SalesSettings.defaultDocType();
    if (!mounted) return;
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PosScreen(
          initialCart: _cart.values.map((l) => Map.from(l)).toList(),
          initialDocType: docType,
          returnAfterSale: true,
        ),
      ),
    );
    if (done == true && mounted) {
      setState(_cart.clear);
      showSnack(context, 'Venta registrada. Carrito listo para la siguiente.');
    }
  }

  void _openCart() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void change(String id, double d) {
            _changeQty(id, d);
            setSheet(() {});
          }

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(children: [
                ListTile(
                  title: const Text('Carrito',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  trailing: TextButton.icon(
                    onPressed: _cart.isEmpty
                        ? null
                        : () {
                            setState(_cart.clear);
                            setSheet(() {});
                          },
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Vaciar'),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: _cart.isEmpty
                      ? const EmptyState(
                          icon: Icons.shopping_cart_outlined,
                          message: 'El carrito está vacío')
                      : ListView(
                          children: _cart.entries.map((e) {
                          final l = e.value;
                          final q = l['quantity'] as double;
                          return ListTile(
                            title: Text('${l['name']}'),
                            subtitle: Text(
                                '${money(l['price'])} c/u  ·  ${money((l['price'] as double) * q)}'),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () => change(e.key, -1)),
                              Text(q == q.roundToDouble()
                                  ? q.toStringAsFixed(0)
                                  : q.toStringAsFixed(2)),
                              IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => change(e.key, 1)),
                            ]),
                          );
                        }).toList()),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52)),
                    onPressed: _cart.isEmpty
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            _checkout();
                          },
                    icon: const Icon(Icons.point_of_sale),
                    label: Text('Cobrar ${money(_total)}'),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  int _columns(double width) => width > 1100
      ? 6
      : width > 850
          ? 5
          : width > 600
              ? 4
              : width > 400
                  ? 3
                  : 2;

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Venta rápida'),
        actions: [
          if (!kIsWeb)
            IconButton(
                tooltip: 'Escanear con la cámara',
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: _scan),
          IconButton(
              tooltip: 'Actualizar',
              icon: const Icon(Icons.refresh),
              onPressed: _load),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(children: [
            Expanded(
              flex: 3,
              child: SearchField(
                hint: 'Buscar producto...',
                onSearch: (v) {
                  _query = v;
                  _load();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _codeCtrl,
                focusNode: _codeFocus,
                textInputAction: TextInputAction.done,
                onSubmitted: _handleCode,
                decoration: InputDecoration(
                  hintText: 'Código de barras',
                  prefixIcon: const Icon(Icons.qr_code),
                  isDense: true,
                  border:
                      OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ]),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: _categories
                .map((c) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(c),
                        selected: _category == c,
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    ))
                .toList(),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : visible.isEmpty
                  ? const EmptyState(
                      icon: Icons.inventory_2_outlined,
                      message: 'No hay productos para mostrar')
                  : LayoutBuilder(
                      builder: (_, c) => GridView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 100),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: _columns(c.maxWidth),
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.78,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (_, i) {
                          final p = visible[i];
                          final id = '${p['id']}';
                          return _ProductCard(
                            product: p,
                            inCart: (_cart[id]?['quantity'] as double?) ?? 0,
                            favorite: _favIds.contains(id),
                            onTap: () => _add(p),
                            onLongPress: () => _toggleFavorite(p),
                          );
                        },
                      ),
                    ),
        ),
      ]),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _cart.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _openCart,
                  style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16))),
                  child: Row(children: [
                    Badge(
                      label: Text(_units == _units.roundToDouble()
                          ? _units.toStringAsFixed(0)
                          : _units.toStringAsFixed(1)),
                      child: const Icon(Icons.shopping_cart),
                    ),
                    const SizedBox(width: 16),
                    const Text('Ver carrito y cobrar'),
                    const Spacer(),
                    Text(money(_total),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ]),
                ),
              ),
            ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Map product;
  final double inCart;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ProductCard({
    required this.product,
    required this.inCart,
    required this.favorite,
    required this.onTap,
    required this.onLongPress,
  });

  String get _image {
    final url = '${product['image_url'] ?? product['image'] ?? ''}';
    return url.contains('imagen-no-disponible') || url == 'null' ? '' : url;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = '${product['description']}';
    final stock = product['stock'];
    final isService = product['unit_type_id'] == 'ZZ';
    final stockNum = ApiClient.toDouble(stock);
    final initials = name
        .split(' ')
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0])
        .join();

    final placeholder = Container(
      color: scheme.primaryContainer,
      alignment: Alignment.center,
      child: Text(initials.toUpperCase(),
          style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: scheme.onPrimaryContainer)),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: inCart > 0 ? 3 : 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: inCart > 0
            ? BorderSide(color: scheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              _image.isEmpty
                  ? placeholder
                  : Image.network(_image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => placeholder),
              if (favorite)
                const Positioned(
                    top: 4,
                    left: 4,
                    child: Icon(Icons.star, color: Colors.amber, size: 20)),
              if (inCart > 0)
                Positioned(
                  top: 4,
                  right: 4,
                  child: CircleAvatar(
                    radius: 13,
                    backgroundColor: scheme.primary,
                    child: Text(
                        inCart == inCart.roundToDouble()
                            ? inCart.toStringAsFixed(0)
                            : inCart.toStringAsFixed(1),
                        style: TextStyle(
                            fontSize: 12,
                            color: scheme.onPrimary,
                            fontWeight: FontWeight.bold)),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, height: 1.2)),
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: Text(money(product['sale_unit_price']),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
                if (!isService && stock != null)
                  Text('Stk ${stockNum.toStringAsFixed(0)}',
                      style: TextStyle(
                          fontSize: 11,
                          color: stockNum <= 0
                              ? Colors.red.shade700
                              : scheme.onSurfaceVariant)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
