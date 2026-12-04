// Genera las imágenes base para los íconos a partir de assets/icon/quipu.png
// (el logo original no se modifica). Luego:
//   dart run flutter_launcher_icons
//
// Uso: dart run tool/make_icons.dart
// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  final src = img.decodePng(File('assets/icon/quipu.png').readAsBytesSync())!;
  final w = src.width;

  // 1) Ícono a sangre completa: se recorta dentro del cuadrado azul para
  //    quitar el margen blanco y las esquinas redondeadas del dibujo.
  final inset = (w * 0.166).round();
  final side = w - inset * 2;
  final full = img.copyResize(
    img.copyCrop(src, x: inset, y: inset, width: side, height: side),
    width: 1024,
    height: 1024,
    interpolation: img.Interpolation.cubic,
  );
  File('assets/icon/quipu_icon.png').writeAsBytesSync(img.encodePng(full));

  // 2) Primer plano del ícono adaptable de Android: el mismo dibujo achicado
  //    al 66 % sobre un fondo con el mismo degradado, para que la Q no se
  //    corte con las máscaras redondas de los launchers.
  final top = full.getPixel(512, 8);
  final bottom = full.getPixel(512, 1015);
  final canvas = img.Image(width: 1024, height: 1024, numChannels: 4);
  for (var y = 0; y < 1024; y++) {
    final t = y / 1023;
    final r = (top.r + (bottom.r - top.r) * t).round();
    final g = (top.g + (bottom.g - top.g) * t).round();
    final b = (top.b + (bottom.b - top.b) * t).round();
    for (var x = 0; x < 1024; x++) {
      canvas.setPixelRgba(x, y, r, g, b, 255);
    }
  }
  const inner = 676; // 66 % de 1024
  final small = img.copyResize(full,
      width: inner, height: inner, interpolation: img.Interpolation.cubic);
  // Bordes suaves para que no se note el cuadrado pegado.
  const feather = 60;
  for (var y = 0; y < inner; y++) {
    for (var x = 0; x < inner; x++) {
      final d = [x, y, inner - 1 - x, inner - 1 - y].reduce((a, b) => a < b ? a : b);
      if (d < feather) {
        final p = small.getPixel(x, y);
        p.a = (255 * d / feather).round();
      }
    }
  }
  img.compositeImage(canvas, small,
      dstX: (1024 - inner) ~/ 2, dstY: (1024 - inner) ~/ 2);
  File('assets/icon/quipu_adaptive.png').writeAsBytesSync(img.encodePng(canvas));

  final bg = full.getPixel(512, 512);
  print('Listo. Color de fondo sugerido: '
      '#${[bottom.r, bottom.g, bottom.b].map((c) => c.toInt().toRadixString(16).padLeft(2, '0')).join()}'
      ' (centro #${[bg.r, bg.g, bg.b].map((c) => c.toInt().toRadixString(16).padLeft(2, '0')).join()})');
}
