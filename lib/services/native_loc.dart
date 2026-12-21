import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Konum: izin ister, Android'in LocationManager'ından bir kez konum alır.
class NativeLoc {
  static const _ch = MethodChannel('liyos/loc');

  /// (enlem, boylam) ya da null.
  static Future<(double, double)?> current() async {
    final st = await Permission.location.request();
    if (!st.isGranted) return null;
    try {
      final r = await _ch.invokeMethod<Map<dynamic, dynamic>>('get');
      if (r == null) return null;
      return ((r['lat'] as num).toDouble(), (r['lng'] as num).toDouble());
    } catch (_) {
      return null;
    }
  }
}
