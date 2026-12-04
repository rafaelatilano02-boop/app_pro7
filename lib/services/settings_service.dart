import 'package:shared_preferences/shared_preferences.dart';

/// Preferencias de venta guardadas en el equipo.
class SalesSettings {
  static const _docTypeKey = 'qpos_default_doc_type';
  static const _confirmKey = 'qpos_confirm_before_emit';

  static const docTypes = {
    '03': 'Boleta electrónica',
    '01': 'Factura electrónica',
    '80': 'Nota de venta',
  };

  /// Comprobante que aparece elegido al abrir Nueva Venta.
  static Future<String> defaultDocType() async {
    final v = (await SharedPreferences.getInstance()).getString(_docTypeKey);
    return docTypes.containsKey(v) ? v! : '03';
  }

  static Future<void> setDefaultDocType(String v) async =>
      (await SharedPreferences.getInstance()).setString(_docTypeKey, v);

  /// Pedir confirmación antes de emitir un comprobante.
  static Future<bool> confirmBeforeEmit() async =>
      (await SharedPreferences.getInstance()).getBool(_confirmKey) ?? false;

  static Future<void> setConfirmBeforeEmit(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_confirmKey, v);

  /// Borra la lista local de bajas y resúmenes enviados a SUNAT.
  static Future<void> clearLocalSummaries() async =>
      (await SharedPreferences.getInstance()).remove('qpos_sunat_summaries_v1');
}
