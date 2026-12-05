import 'package:flutter/material.dart';
import '../services/theme_service.dart';
import 'dispatch_screen.dart';
import 'inventory_screen.dart';
import 'login_screen.dart';
import 'validate_cpe_screen.dart';
import 'pos_screen.dart';
import 'sales_history_screen.dart';
import 'cash_screen.dart';
import 'customers_screen.dart';
import 'products_screen.dart';
import 'quotations_screen.dart';
import 'settings_screen.dart';
import 'quick_sale_screen.dart';
import 'reports_screen.dart';
import '../services/api_service.dart';
import '../services/report_service.dart';
import '../widgets/common.dart';

class HomeScreen extends StatelessWidget {
  final Map sessionData;
  const HomeScreen({super.key, required this.sessionData});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurfaceVariant,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        toolbarHeight: 52,
        actions: [
          IconButton(
            onPressed: () => _open(context, const SettingsScreen()),
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Configuración',
          ),
          IconButton(
            onPressed: () async {
              await ApiService.logout();
              if (!context.mounted) return;
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginScreen()),
              );
            },
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Empresa conectada: tarjeta compacta.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: _Centered(
              child: _CompanyHeader(sessionData: sessionData),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _Centered(
              child: _TodaySummary(
                  onTap: () => _open(context, const SalesHistoryScreen())),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            child: _Centered(
              child: LayoutBuilder(builder: (context, c) {
                final cols = c.maxWidth >= 520 ? 3 : 2;
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.08,
                  children: [
                    _ModuleCard(
                      title: 'Nueva venta',
                      subtitle: 'Boleta, factura o nota de venta',
                      icon: Icons.point_of_sale_rounded,
                      color: scheme.primary,
                      onTap: () => _open(context, const PosScreen()),
                    ),
                    _ModuleCard(
                      title: 'Venta rápida',
                      subtitle: 'Toca los productos del catálogo',
                      icon: Icons.bolt_rounded,
                      color: Colors.amber.shade800,
                      onTap: () => _open(context, const QuickSaleScreen()),
                    ),
                    _ModuleCard(
                      title: 'Comprobantes',
                      subtitle: 'Listado, reenvío, notas de crédito y bajas',
                      icon: Icons.receipt_long_rounded,
                      color: Colors.indigo,
                      onTap: () =>
                          _open(context, const SalesHistoryScreen()),
                    ),
                    _ModuleCard(
                      title: 'Reportes',
                      subtitle: 'Exporta a PDF, Excel o WhatsApp',
                      icon: Icons.bar_chart_rounded,
                      color: Colors.green,
                      onTap: () => _open(context, const ReportsScreen()),
                    ),
                    _ModuleCard(
                      title: 'Caja',
                      subtitle: 'Apertura y cierre del turno',
                      icon: Icons.account_balance_wallet_rounded,
                      color: Colors.teal,
                      onTap: () => _open(context, const CashScreen()),
                    ),
                    _ModuleCard(
                      title: 'Productos',
                      subtitle: 'Catálogo, precios y stock',
                      icon: Icons.inventory_2_rounded,
                      color: Colors.orange,
                      onTap: () => _open(context, const ProductsScreen()),
                    ),
                    _ModuleCard(
                      title: 'Cotizaciones',
                      subtitle: 'Presupuestos en PDF',
                      icon: Icons.request_quote_rounded,
                      color: Colors.purple,
                      onTap: () => _open(context, const QuotationsScreen()),
                    ),
                    _ModuleCard(
                      title: 'Clientes',
                      subtitle: 'Cartera por DNI o RUC',
                      icon: Icons.people_alt_rounded,
                      color: Colors.blueGrey,
                      onTap: () => _open(context, const CustomersScreen()),
                    ),
                    _ModuleCard(
                      title: 'Guías de remisión',
                      subtitle: 'Emitir y enviar a SUNAT',
                      icon: Icons.local_shipping_rounded,
                      color: Colors.deepOrange,
                      onTap: () => _open(context, const DispatchScreen()),
                    ),
                    _ModuleCard(
                      title: 'Inventario',
                      subtitle: 'Stock, ingresos y salidas',
                      icon: Icons.warehouse_rounded,
                      color: Colors.cyan.shade700,
                      onTap: () => _open(context, const InventoryScreen()),
                    ),
                    _ModuleCard(
                      title: 'Validar comprobante',
                      subtitle: 'Consulta en SUNAT',
                      icon: Icons.verified_rounded,
                      color: Colors.lightGreen.shade800,
                      onTap: () => _open(context, const ValidateCpeScreen()),
                    ),
                    _ModuleCard(
                      title: 'Configuración',
                      subtitle: 'Tema, ticketera y preferencias',
                      icon: Icons.settings_rounded,
                      color: Colors.brown,
                      onTap: () => _open(context, const SettingsScreen()),
                    ),
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    // Al volver (por ejemplo, después de vender) se actualiza el resumen.
    _TodaySummary.refresh.value++;
  }
}

/// Datos de la empresa conectada. Muestra primero lo guardado en el equipo
/// y luego lo actualiza con la ruta `company` del servidor.
class _CompanyHeader extends StatefulWidget {
  final Map sessionData;
  const _CompanyHeader({required this.sessionData});

  @override
  State<_CompanyHeader> createState() => _CompanyHeaderState();
}

class _CompanyHeaderState extends State<_CompanyHeader> {
  Map _info = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cached = await ApiService.getCompanyInfo(refresh: false);
    if (mounted && cached.isNotEmpty) setState(() => _info = cached);
    final fresh = await ApiService.getCompanyInfo();
    if (mounted && fresh.isNotEmpty) setState(() => _info = fresh);
  }

  String _pick(List<dynamic> values, [String fallback = '']) {
    for (final v in values) {
      final t = '${v ?? ''}'.trim();
      if (t.isNotEmpty && t != 'null' && t != '-') return t;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.sessionData;
    final c = session['company'] is Map ? session['company'] as Map : const {};
    final tradeName = _pick(
        [_info['trade_name'], c['trade_name'], c['name']], 'Mi empresa');
    final legalName = _pick([_info['name'], c['name']]);
    final ruc = _pick([_info['number'], c['number'], c['ruc'], session['ruc']]);
    final address = _pick([_info['address'], c['address']]);
    final establishment = _pick([_info['establishment']]);
    final user = _pick([session['name']]);
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final words = tradeName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[A-Za-zÁÉÍÓÚÑáéíóúñ0-9]').hasMatch(w[0]))
        .toList();
    final initials = words.isEmpty
        ? 'E'
        : words.take(2).map((w) => w[0].toUpperCase()).join();
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Buenos días'
        : (hour < 19 ? 'Buenas tardes' : 'Buenas noches');
    final firstName = user.split(' ').first;

    Widget meta(IconData icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5, color: scheme.onSurfaceVariant)),
            ),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            firstName.isEmpty ? greeting : '$greeting, $firstName',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: scheme.onSurface,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: primary.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: primary.withValues(alpha: 0.16)),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(initials,
                    style: TextStyle(
                        color: scheme.onPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 16)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tradeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        if (ruc.isNotEmpty)
                          Text('RUC $ruc',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: primary,
                                fontFeatures: ThemeService.tabular,
                              )),
                        if (establishment.isNotEmpty)
                          meta(Icons.storefront_outlined, establishment),
                      ],
                    ),
                    if (address.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      meta(Icons.place_outlined, address),
                    ],
                  ],
                ),
              ),
              if (legalName.isNotEmpty && legalName != tradeName)
                Tooltip(
                  message: legalName,
                  child: Icon(Icons.info_outline,
                      size: 18, color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Resumen de las ventas del día y estado de la caja.
class _TodaySummary extends StatefulWidget {
  final VoidCallback onTap;
  const _TodaySummary({required this.onTap});

  static final ValueNotifier<int> refresh = ValueNotifier(0);

  @override
  State<_TodaySummary> createState() => _TodaySummaryState();
}

class _TodaySummaryState extends State<_TodaySummary> {
  bool _loading = true;
  SalesReport? _report;
  bool? _cashOpen;

  @override
  void initState() {
    super.initState();
    _TodaySummary.refresh.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _TodaySummary.refresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final iso = '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    final dmy = '${iso.substring(8, 10)}-${iso.substring(5, 7)}-'
        '${iso.substring(0, 4)}';
    try {
      final results = await Future.wait([
        ApiService.getSalesHistory(startDate: iso, endDate: iso),
        ApiService.getOpenCash(),
      ]);
      final all = results[0] is List ? results[0] as List : const [];
      // Algunas rutas no filtran por fecha: se filtra aquí también.
      final sales = all.whereType<Map>().where((s) {
        final d = '${s['date_of_issue']}';
        return d.startsWith(iso) || d.startsWith(dmy);
      }).toList();
      if (!mounted) return;
      setState(() {
        _report = SalesReport(today, today, sales);
        _cashOpen = results[1] != null;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = _report;
    final types = r == null
        ? const <(String, String, int, double)>[]
        : r.byType.where((t) => t.$3 > 0 && t.$2 != '07').toList();
    final detail = r == null || r.count == 0
        ? 'Aún no hay ventas hoy'
        : '${r.count} comprobante${r.count == 1 ? '' : 's'}'
            '${types.isEmpty ? '' : ' · ${types.map((t) => '${t.$3} ${t.$1.toLowerCase()}').join(', ')}'}';

    return Material(
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text('Ventas de hoy',
                          style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(width: 8),
                      if (_cashOpen != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: (_cashOpen! ? Colors.green : Colors.orange)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            _cashOpen! ? 'Caja abierta' : 'Caja cerrada',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _cashOpen!
                                    ? Colors.green.shade700
                                    : Colors.orange.shade800),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 4),
                    if (_loading && r == null)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    else ...[
                      Text(
                        'S/ ${(r?.total ?? 0).toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: scheme.onSurface,
                          fontFeatures: ThemeService.tabular,
                        ),
                      ),
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 12.5, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Actualizar',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Limita el ancho en tabletas y escritorio para que no se estire.
class _Centered extends StatelessWidget {
  final Widget child;
  const _Centered({required this.child});

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: child,
        ),
      );
}

class _ModuleCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final bool isPrimary;

  const _ModuleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
    this.isPrimary = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // En modo oscuro el color del módulo se aclara para que se lea bien.
    final accent = isPrimary
        ? scheme.onPrimary
        : (isDark ? Color.lerp(color, Colors.white, 0.35)! : color);
    final bg = isPrimary ? color : scheme.surfaceContainerLowest;
    final titleColor = isPrimary ? scheme.onPrimary : scheme.onSurface;
    final subColor = isPrimary
        ? scheme.onPrimary.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;

    return Material(
      color: bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: isPrimary
            ? BorderSide.none
            : BorderSide(color: scheme.outlineVariant),
      ),
      elevation: isPrimary ? 3 : 0,
      shadowColor: color.withValues(alpha: 0.4),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            // Cuerdas del quipu en la esquina, en el color del módulo.
            Positioned(
              right: -6,
              top: 0,
              width: 78,
              height: 64,
              child: QuipuCords(
                color: accent.withValues(alpha: isPrimary ? 0.30 : 0.22),
                height: 64,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: isPrimary
                          ? scheme.onPrimary.withValues(alpha: 0.18)
                          : accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(icon, size: 25, color: accent),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: titleColor,
                          ),
                        ),
                      ),
                      Icon(Icons.arrow_forward_rounded,
                          size: 18, color: isPrimary ? titleColor : accent),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, height: 1.3, color: subColor),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
