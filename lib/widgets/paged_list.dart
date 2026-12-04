import 'package:flutter/material.dart';

import '../services/catalog_service.dart';
import 'common.dart';

typedef PageLoader = Future<PagedResult> Function(String input, int page);

/// Lista con búsqueda y "cargar más" para endpoints paginados.
class PagedList extends StatefulWidget {
  final String searchHint;
  final PageLoader loader;
  final Widget Function(BuildContext, Map item, VoidCallback reload)
      itemBuilder;
  final IconData emptyIcon;
  final String emptyMessage;

  const PagedList({
    super.key,
    required this.searchHint,
    required this.loader,
    required this.itemBuilder,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyMessage = 'No hay registros',
  });

  @override
  State<PagedList> createState() => PagedListState();
}

class PagedListState extends State<PagedList> {
  final List<Map> _items = [];
  String _input = '';
  int _page = 1;
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// Vuelve a cargar desde la primera página (también tras guardar).
  Future<void> reload() => _load(reset: true);

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _page = 1;
        _items.clear();
        _error = null;
      }
    });
    final result = await widget.loader(_input, _page);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = result.error;
      _items.addAll(result.items.whereType<Map>());
      _hasMore = result.hasMore;
      if (_hasMore) _page++;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: SearchField(
          hint: widget.searchHint,
          onSearch: (v) {
            _input = v;
            reload();
          },
        ),
      ),
      Expanded(child: _buildBody()),
    ]);
  }

  Widget _buildBody() {
    if (_items.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(children: [
          EmptyState(
            icon: _error != null ? Icons.error_outline : widget.emptyIcon,
            message: _error ?? widget.emptyMessage,
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: _items.length + (_hasMore ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (i == _items.length) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : OutlinedButton(
                      onPressed: _load, child: const Text('Cargar más')),
            );
          }
          return widget.itemBuilder(ctx, _items[i], reload);
        },
      ),
    );
  }
}
