import 'package:flutter/services.dart';

/// Arama sürerken uygulamayı canlı tutar (ön plan servisi + ekran açık kalsın).
class CallNative {
  static const _ch = MethodChannel('liyos/callsvc');

  static Future<void> start(bool video) async {
    try {
      await _ch.invokeMethod('start', {'video': video});
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }
}
