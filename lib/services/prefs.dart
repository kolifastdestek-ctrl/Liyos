import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cihaza özel ayarlar: koyu tema, sohbet duvar kağıdı, yıldızlı mesajlar.
class Prefs {
  static final ValueNotifier<bool> dark = ValueNotifier(false);

  /// 'doodle' | 'c:RRGGBB' | 'f:<dosya yolu>'
  static final ValueNotifier<String> wall = ValueNotifier('doodle');
  static Set<String> stars = {};

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    dark.value = p.getBool('dark') ?? false;
    wall.value = p.getString('wall') ?? 'doodle';
    stars = (p.getStringList('stars') ?? const <String>[]).toSet();
  }

  static Future<void> setDark(bool v) async {
    dark.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('dark', v);
  }

  static Future<void> setWall(String v) async {
    wall.value = v;
    final p = await SharedPreferences.getInstance();
    await p.setString('wall', v);
  }

  static bool isStarred(String chatId, String msgId) => stars.contains('$chatId/$msgId');

  static Future<void> toggleStar(String chatId, String msgId) async {
    final k = '$chatId/$msgId';
    if (!stars.remove(k)) stars.add(k);
    final p = await SharedPreferences.getInstance();
    await p.setStringList('stars', stars.toList());
  }
}
