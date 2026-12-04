import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeService {
  static final ValueNotifier<ThemeMode> themeMode =
      ValueNotifier(ThemeMode.light);
  static final ValueNotifier<int> colorIndex = ValueNotifier(0);

  static const List presets = [
    {'name': 'Azul Corporativo', 'color': Color(0xFF1E3A8A)},
    {'name': 'Esmeralda POS', 'color': Color(0xFF047857)},
    {'name': 'Índigo Moderno', 'color': Color(0xFF4338CA)},
    {'name': 'Naranja Energía', 'color': Color(0xFFC2410C)},
    {'name': 'Grafito Elegante', 'color': Color(0xFF334155)},
  ];

  static Color get primaryColor =>
      presets[colorIndex.value % presets.length]['color'] as Color;

  static Future<void> loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final isDark = prefs.getBool('theme_is_dark') ?? false;
    final savedIdx = prefs.getInt('theme_color_index') ?? 0;
    themeMode.value = isDark ? ThemeMode.dark : ThemeMode.light;
    colorIndex.value = savedIdx.clamp(0, presets.length - 1);
  }

  static Future<void> setDarkMode(bool isDark) async {
    themeMode.value = isDark ? ThemeMode.dark : ThemeMode.light;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('theme_is_dark', isDark);
  }

  static Future<void> setColorIndex(int index) async {
    colorIndex.value = index;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('theme_color_index', index);
  }

  /// Cifras de ancho fijo para que los montos queden alineados en columnas.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static ThemeData buildTheme(Brightness brightness) {
    final seed = primaryColor;
    final isLight = brightness == Brightness.light;
    final base = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    // Fondo neutro frío y tinta azul muy oscura: el color del tema queda
    // reservado para lo que se puede tocar.
    final scheme = base.copyWith(
      primary: isLight ? seed : base.primary,
      onPrimary: isLight ? Colors.white : base.onPrimary,
      surface: isLight ? const Color(0xFFF3F5F8) : const Color(0xFF12161F),
      onSurface: isLight ? const Color(0xFF172033) : const Color(0xFFE6E9EF),
      surfaceContainerLowest:
          isLight ? Colors.white : const Color(0xFF181D28),
      surfaceContainerLow: isLight ? Colors.white : const Color(0xFF1B2130),
      outlineVariant:
          isLight ? const Color(0xFFDDE2EA) : const Color(0xFF2A3142),
    );

    final text = ThemeData(brightness: brightness).textTheme.apply(
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        );

    final shape12 =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: text.copyWith(
        headlineSmall: text.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4),
        titleLarge: text.titleLarge
            ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
        titleMedium:
            text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: isLight ? seed : scheme.surfaceContainerLow,
        foregroundColor: isLight ? Colors.white : scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: isLight ? Colors.white : scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLowest,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme:
          DividerThemeData(color: scheme.outlineVariant, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: shape12,
          minimumSize: const Size(0, 48),
          textStyle:
              const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(shape: shape12, elevation: 0),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: shape12,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: shape12,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        showDragHandle: true,
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16),
      ),
    );
  }

  static void showThemeSettingsModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => ValueListenableBuilder<ThemeMode>(
        valueListenable: themeMode,
        builder: (_, mode, _) {
          final isDark = mode == ThemeMode.dark;
          return ValueListenableBuilder<int>(
            valueListenable: colorIndex,
            builder: (_, selectedIdx, _) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.palette_outlined),
                        SizedBox(width: 8),
                        Text(
                          'Apariencia',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                        isDark ? Icons.dark_mode : Icons.light_mode,
                        color: primaryColor,
                      ),
                      title: const Text('Modo oscuro'),
                      subtitle: Text(isDark
                          ? 'Activado (ideal para poca luz)'
                          : 'Desactivado (tema claro)'),
                      value: isDark,
                      onChanged: (v) => setDarkMode(v),
                    ),
                    const Divider(height: 24),
                    const Text(
                      'Color principal',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: List.generate(presets.length, (i) {
                        final item = presets[i];
                        final color = item['color'] as Color;
                        final isSelected = i == selectedIdx;
                        return InkWell(
                          onTap: () => setColorIndex(i),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color:
                                    isSelected ? color : Colors.grey.shade300,
                                width: isSelected ? 2 : 1,
                              ),
                              color: isSelected
                                  ? color.withValues(alpha: 0.12)
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircleAvatar(
                                  radius: 11,
                                  backgroundColor: color,
                                  child: isSelected
                                      ? const Icon(Icons.check,
                                          size: 14, color: Colors.white)
                                      : null,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  item['name'] as String,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}