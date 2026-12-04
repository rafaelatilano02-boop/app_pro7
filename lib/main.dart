import 'package:flutter/material.dart';
import 'screens/login_screen.dart';
import 'services/theme_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ThemeService.loadTheme();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeMode,
      builder: (_, mode, _) {
        return ValueListenableBuilder<int>(
          valueListenable: ThemeService.colorIndex,
          builder: (_, _, _) {
            return MaterialApp(
              title: 'Quipu Pro',
              debugShowCheckedModeBanner: false,
              themeMode: mode,
              theme: ThemeService.buildTheme(Brightness.light),
              darkTheme: ThemeService.buildTheme(Brightness.dark),
              home: const LoginScreen(),
            );
          },
        );
      },
    );
  }
}