import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Güncelleme: açılışta sadece yeni sürüm var mı bakar ve şerit gösterir.
/// İndirme yalnızca kullanıcı "Güncelle"ye basınca yapılır; indirilen dosya tekrar indirilmez.
class Updater {
  static const _ch = MethodChannel('liyos/update');
  static const _repo = 'kolifastdestek-ctrl/Liyos';
  static bool _running = false;

  /// İşlem sırasında gösterilecek durum yazısı (null ise gizli).
  static final ValueNotifier<String?> status = ValueNotifier<String?>(null);

  /// Yeni sürüm numarası (şerit için); null ise gösterilmez.
  static final ValueNotifier<int?> available = ValueNotifier<int?>(null);

  static Future<int> currentVersion() async => (await _ch.invokeMethod<int>('versionCode')) ?? 0;

  static Future<int> _latest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$_repo/releases/latest'));
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'liyos-app');
      final res = await req.close();
      if (res.statusCode != 200) return -1;
      final body = await res.transform(utf8.decoder).join();
      final tag = (jsonDecode(body)['tag_name'] ?? '').toString();
      return int.tryParse(tag.split('.').last) ?? 0;
    } finally {
      client.close(force: true);
    }
  }

  /// Açılışta: sadece kontrol eder, yeni sürüm varsa şerit gösterir (indirmez).
  static Future<void> checkQuiet() async {
    try {
      final mine = await currentVersion();
      final latest = await _latest();
      if (mine <= 1 || latest <= mine) return;
      final p = await SharedPreferences.getInstance();
      if (p.getInt('upd_later') == latest) return; // "Sonra" denmiş
      available.value = latest;
    } catch (_) {}
  }

  static Future<void> later() async {
    final v = available.value;
    available.value = null;
    if (v != null) {
      final p = await SharedPreferences.getInstance();
      await p.setInt('upd_later', v);
    }
  }

  /// "Güncelle" ya da menüden "Güncellemeyi kontrol et".
  static Future<String> checkAndInstall({bool manual = true}) async {
    if (_running) return 'Güncelleme zaten sürüyor';
    _running = true;
    try {
      final mine = await currentVersion();
      final latest = await _latest();
      if (latest < 0) return 'Sürüm bilgisi alınamadı';
      if (latest <= mine) {
        available.value = null;
        return 'Güncelsin (sürüm $mine)';
      }
      available.value = null;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/Liyos-$latest.apk');
      if (!await file.exists() || await file.length() < 1000000) {
        status.value = 'Yeni sürüm indiriliyor…';
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
        try {
          final dl = await client.getUrl(
              Uri.parse('https://github.com/$_repo/releases/download/v1.0.$latest/Liyos.apk'));
          dl.headers.set('User-Agent', 'liyos-app');
          final dres = await dl.close();
          if (dres.statusCode != 200) {
            status.value = null;
            return 'İndirilemedi (${dres.statusCode})';
          }
          final part = File('${file.path}.part');
          await dres.pipe(part.openWrite());
          await part.rename(file.path);
        } finally {
          client.close(force: true);
        }
      }
      status.value = null;
      // Android'in normal yükleyicisi: "Güncelle"ye basmak yeterli.
      final r = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
      if (r.type != ResultType.done) return 'Yükleyici açılamadı: ${r.message}';
      return 'Açılan ekranda "Güncelle"ye bas';
    } catch (e) {
      status.value = null;
      return 'Hata: ${e.toString().split('\n').first}';
    } finally {
      _running = false;
    }
  }
}
