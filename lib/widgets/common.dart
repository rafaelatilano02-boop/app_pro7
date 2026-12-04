import 'dart:async';
import 'package:flutter/material.dart';

/// Utilidades de interfaz compartidas por los módulos.

void showSnack(BuildContext context, String message, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: error ? Colors.red.shade700 : null,
  ));
}

String money(dynamic v) {
  final n = double.tryParse((v ?? '0').toString().replaceAll(',', '')) ?? 0;
  return 'S/ ${n.toStringAsFixed(2)}';
}

/// Campo de búsqueda que espera a que el usuario deje de escribir.
class SearchField extends StatefulWidget {
  final String hint;
  final ValueChanged<String> onSearch;
  const SearchField({super.key, required this.hint, required this.onSearch});

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      decoration: InputDecoration(
        hintText: widget.hint,
        prefixIcon: const Icon(Icons.search),
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onChanged: (v) {
        _debounce?.cancel();
        _debounce = Timer(
            const Duration(milliseconds: 400), () => widget.onSearch(v));
      },
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  const EmptyState({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon,
              size: 48,
              color: Theme.of(context)
                  .colorScheme
                  .onSurfaceVariant
                  .withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          Text(message,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

/// Encabezado y contenedor estándar de un formulario en hoja inferior.
Future<T?> showFormSheet<T>(BuildContext context,
    {required String title, required Widget child}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 0,
        bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    ),
  );
}

InputDecoration fieldDecoration(String label, {IconData? icon}) =>
    InputDecoration(
      labelText: label,
      prefixIcon: icon != null ? Icon(icon) : null,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    );


/// Cuerdas de quipu: el registro contable andino de nudos, usado como
/// firma visual de la marca. Cada cuerda cuelga de una cuerda principal y
/// lleva nudos a distintas alturas, como unidades, decenas y centenas.
class QuipuCords extends StatelessWidget {
  final Color color;
  final double height;

  /// De 0 a 1: cuánto han bajado las cuerdas (para animar su entrada).
  final double progress;
  const QuipuCords(
      {super.key, required this.color, this.height = 120, this.progress = 1});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _QuipuPainter(color, progress)),
      ),
    );
  }
}

class _QuipuPainter extends CustomPainter {
  final Color color;
  final double progress;
  _QuipuPainter(this.color, this.progress);

  // Largo relativo de cada cuerda y la cantidad de nudos por nivel.
  static const _cords = [
    [0.92, 3, 1, 4],
    [0.70, 1, 2, 0],
    [0.84, 2, 0, 3],
    [0.58, 0, 4, 1],
    [0.96, 4, 1, 2],
    [0.66, 1, 3, 0],
    [0.80, 2, 2, 5],
    [0.52, 0, 1, 2],
    [0.88, 3, 0, 1],
    [0.74, 1, 2, 3],
    [0.62, 2, 1, 0],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final top = 6.0;
    final main = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, top), Offset(size.width, top), main);

    final cord = Paint()
      ..color = color.withValues(alpha: color.a * 0.75)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final knot = Paint()..color = color;

    final gap = size.width / (_cords.length + 1);
    for (var i = 0; i < _cords.length; i++) {
      final c = _cords[i];
      final x = gap * (i + 1);
      final len = (size.height - top) * (c[0] as double);
      // Cada cuerda empieza a bajar un poco después que la anterior.
      final t = ((progress - i * 0.03) / 0.7).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final end = top + len * t;
      canvas.drawLine(Offset(x, top), Offset(x, end), cord);
      // Tres niveles de nudos: cada nudo es un pequeño óvalo.
      for (var level = 0; level < 3; level++) {
        final count = c[level + 1] as int;
        final y0 = top + len * (0.22 + level * 0.27);
        for (var k = 0; k < count; k++) {
          if (y0 + k * 5.5 > end) break;
          canvas.drawOval(
            Rect.fromCenter(
                center: Offset(x, y0 + k * 5.5), width: 6, height: 4.2),
            knot,
          );
        }
      }
      if (t >= 1) canvas.drawCircle(Offset(x, end), 1.8, knot);
    }
  }

  @override
  bool shouldRepaint(_QuipuPainter old) =>
      old.color != color || old.progress != progress;
}
