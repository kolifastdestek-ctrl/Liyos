import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Kendi kendine güncelleme: GitHub'daki en yeni sürüme bakar, varsa indirir ve kurar.
class Updater {
  static const _ch = MethodChannel('liyos/update');
  static const _repo = 'kolifastdestek-ctrl/Liyos';
  static bool _running = false;

  /// Ekranda gösterilecek durum yazısı (null ise gizli).
  static final ValueNotifier<String?> status = ValueNotifier<String?>(null);

  static Future<int> currentVersion() async => (await _ch.invokeMethod<int>('versionCode')) ?? 0;

  /// Güncelleme başlatıldıysa true döner.
  /// manual=true: sonucu yazıyla bildirir. Dönüş: kullanıcıya gösterilecek kısa sonuç.
  static Future<String> checkAndInstall({bool manual = false}) async {
    if (_running) return 'Kontrol zaten sürüyor';
    _running = true;
    try {
      final mine = (await _ch.invokeMethod<int>('versionCode')) ?? 0;
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      final req = await client.getUrl(
          Uri.parse('https://api.github.com/repos/$_repo/releases/latest'));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'liyos-app');
      final res = await req.close();
      if (res.statusCode != 200) {
        client.close();
        return 'Sürüm bilgisi alınamadı (${res.statusCode})';
      }
      final body = await res.transform(utf8.decoder).join();
      final tag = (jsonDecode(body)['tag_name'] ?? '').toString();
      final latest = int.tryParse(tag.split('.').last) ?? 0;
      if (latest <= mine || mine <= 1) {
        // mine<=1: sürüm numarası olmayan eski kurulum; kendini tekrar tekrar güncellemesin
        client.close();
        return mine <= 1 ? 'Bu kurulum eski, elle kurmak gerekir' : 'Güncelsin (sürüm $mine)';
      }
      status.value = 'Yeni sürüm indiriliyor…';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/Liyos-$latest.apk');
      final dl = await client.getUrl(Uri.parse(
          'https://github.com/$_repo/releases/download/$tag/Liyos.apk'));
      dl.headers.set('User-Agent', 'liyos-app');
      final dres = await dl.close();
      if (dres.statusCode != 200) {
        client.close();
        status.value = null;
        return 'İndirilemedi (${dres.statusCode})';
      }
      final sink = file.openWrite();
      await dres.pipe(sink);
      client.close();
      status.value = 'Güncelleme kuruluyor…';
      final ok = await _ch.invokeMethod<bool>('install', {'path': file.path});
      if (ok != true) {
        status.value = null;
        return 'Kurulum başlatılamadı';
      }
      // Android onay isterse ekranda çıkar; sessiz güncellemede uygulama yeniden açılır.
      Future.delayed(const Duration(seconds: 20), () => status.value = null);
      return 'Kurulum başladı, onay isterse "Kur"a bas';
    } catch (e) {
      status.value = null;
      return 'Hata: ${e.toString().split('\n').first}';
    } finally {
      _running = false;
    }
  }
}
