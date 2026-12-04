import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:qpos_app/screens/login_screen.dart';

void main() {
  for (final size in const [Size(390, 844), Size(360, 640), Size(1280, 800)]) {
    testWidgets('login sin errores en $size', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      expect(find.text('Quipu Pro'), findsOneWidget);
    });
  }
}
