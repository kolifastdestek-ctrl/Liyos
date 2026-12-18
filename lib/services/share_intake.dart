import 'package:flutter/services.dart';

/// Android "Paylaş" menüsünden gelen fotoğraf ve yazılar.
class ShareIntake {
  static const _ch = MethodChannel('liyos/share');

  /// Bekleyen paylaşım varsa {files: [yol], text: yazı} döner ve temizler.
  static Future<Map<dynamic, dynamic>?> take() async {
    try {
      return await _ch.invokeMethod<Map<dynamic, dynamic>>('getShared');
    } catch (_) {
      return null;
    }
  }

  static void onArrived(void Function() cb) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'sharedArrived') cb();
      return null;
    });
  }
}
