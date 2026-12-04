import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Conexión base con la API del facturador (sesión, cabeceras y peticiones).
/// Todos los servicios (ventas, productos, clientes, cotizaciones) la usan.
class ApiClient {
  /// Dominio del facturador. Cada APK lo recibe al compilar:
  ///   flutter build apk --release --flavor tufactnet --dart-define=BASE_DOMAIN=tufact.net
  /// Si no se indica (por ejemplo en `flutter run -d chrome`), usa tufact.com.
  static const String baseDomain =
      String.fromEnvironment('BASE_DOMAIN', defaultValue: 'tufact.com');

  static Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  static Future<String> baseUrl() async =>
      (await _prefs).getString('base_url') ?? '';

  /// URL raíz del tenant (ej: https://empresa.tufact.com)
  static Future<String> tenantRootUrl() async {
    final sub = (await _prefs).getString('subdomain') ?? '';
    return 'https://$sub.$baseDomain';
  }

  static Future<Map<String, String>> headers() async {
    final token = (await _prefs).getString('token') ?? '';
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  static Future<void> saveSession({
    required String subdomain,
    required String baseUrl,
    required Map data,
  }) async {
    final prefs = await _prefs;
    await prefs.setString('subdomain', subdomain);
    await prefs.setString('base_url', baseUrl);
    await prefs.setString('token', (data['token'] ?? '').toString());
    await prefs.setString('session_data', jsonEncode(data));
  }

  /// Borra el token y los datos de sesión guardados.
  static Future<void> clearSession() async {
    final prefs = await _prefs;
    await prefs.remove('token');
    await prefs.remove('session_data');
    await prefs.remove('qpos_company_info');
  }

  static Future<http.Response> get(String path) async => http.get(
        Uri.parse('${await baseUrl()}$path'),
        headers: await headers(),
      );

  static Future<http.Response> post(String path, Object body) async =>
      http.post(
        Uri.parse('${await baseUrl()}$path'),
        headers: await headers(),
        body: jsonEncode(body),
      );

  /// GET que devuelve el JSON decodificado (o null si falla la conexión).
  static Future<dynamic> getJson(String path) async {
    try {
      return jsonDecode((await get(path)).body);
    } catch (_) {
      return null;
    }
  }

  /// POST que siempre devuelve un Map; si falla arma uno con success=false.
  static Future<Map> postJson(String path, Object body,
      {String errorPrefix = 'Error de conexión'}) async {
    try {
      final res = await post(path, body);
      if (res.statusCode == 404) return notFound(path);
      final decoded = jsonDecode(res.body);
      if (decoded is Map) return normalizeErrors(decoded);
      return {'success': res.statusCode < 300, 'data': decoded};
    } catch (e) {
      return {'success': false, 'message': '$errorPrefix: $e'};
    }
  }

  /// GET que prueba varias rutas en orden y usa la primera que exista
  /// (sirve cuando el servidor tiene una ruta con otro nombre).
  static Future<Map> getFirstJson(List<String> paths) async {
    for (final path in paths) {
      try {
        final res = await get(path);
        if (res.statusCode == 404) continue;
        final decoded = jsonDecode(res.body);
        if (decoded is Map) return normalizeErrors(decoded);
        return {'success': res.statusCode < 300, 'data': decoded};
      } catch (e) {
        return {'success': false, 'message': 'Error de conexión: $e'};
      }
    }
    return notFound(paths.first);
  }

  static Map notFound(String path) => {
        'success': false,
        'message': 'Tu servidor no tiene la ruta $path. '
            'Revisa que esté habilitada en el sistema de facturación.',
      };

  /// Convierte los errores de validación de Laravel (422) en un 'message' legible.
  static Map normalizeErrors(Map data) {
    if (data['errors'] is Map && data['success'] != true) {
      final msgs = (data['errors'] as Map)
          .values
          .expand((v) => v is List ? v : [v])
          .map((v) => v.toString())
          .join('\n');
      return {...data, 'success': false, 'message': msgs};
    }
    if (data['message'] == null && data['msg'] != null) {
      return {...data, 'message': data['msg']};
    }
    return data;
  }

  /// Extrae una lista de las respuestas típicas: {data: {key: []}}, {data: []},
  /// {key: []} o directamente [].
  static List extractList(dynamic data, [String? key]) {
    if (data is List) return data;
    if (data is Map) {
      final inner = data['data'];
      if (key != null && inner is Map && inner[key] is List) return inner[key];
      if (inner is List) return inner;
      if (key != null && data[key] is List) return data[key];
    }
    return [];
  }

  static double toDouble(dynamic v, [double fallback = 0.0]) =>
      double.tryParse((v ?? '').toString().replaceAll(',', '')) ?? fallback;

  static String today() => DateTime.now().toIso8601String().substring(0, 10);

  static String nowTime() =>
      DateTime.now().toIso8601String().substring(11, 19);
}
