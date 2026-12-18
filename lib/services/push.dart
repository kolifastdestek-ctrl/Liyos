import 'dart:convert';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';

import '../push_config.dart';
import '../session.dart';
import 'profiles.dart';

/// Uygulama kapalıyken gelen bildirimler (Firebase Cloud Messaging).
/// Gönderme işini Cloudflare Worker yapar; pushUrl boşsa gönderme yapılmaz.
class Push {
  static Future<void> init() async {
    try {
      final fm = FirebaseMessaging.instance;
      await fm.requestPermission();
      await Profiles.saveToken(await fm.getToken());
      fm.onTokenRefresh.listen(Profiles.saveToken);
    } catch (_) {}
  }

  static Future<void> _post(Map<String, dynamic> body) async {
    if (pushUrl.isEmpty) return;
    final tokens = body['tokens'];
    if (tokens is! List || tokens.isEmpty) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse(pushUrl));
      req.headers.set('content-type', 'application/json');
      req.headers.set('x-key', pushKey);
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(const Duration(seconds: 10));
      await res.drain<void>();
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  static String get _me => Profiles.nameOf(Session.uid, Session.name);

  /// Birebir mesaj.
  static Future<void> message(String toUid, String preview) async {
    final t = Profiles.tokenOf(toUid);
    if (t == null || Profiles.isMutedBy(toUid, Session.uid)) return;
    await _post({'tokens': [t], 'kind': 'msg', 'title': _me, 'body': preview, 'chat': Session.uid, 'tag': Session.uid});
  }

  /// Aile grubu mesajı.
  static Future<void> group(String preview) async {
    await _post({
      'tokens': Profiles.otherTokens(chat: 'aile'),
      'kind': 'msg',
      'title': 'Aile grubu',
      'body': '$_me: $preview',
      'chat': 'aile',
      'tag': 'aile',
    });
  }

  /// Gelen arama.
  static Future<void> call(String toUid, bool video) async {
    final t = Profiles.tokenOf(toUid);
    if (t == null) return;
    await _post({
      'tokens': [t],
      'kind': 'call',
      'title': _me,
      'body': video ? 'Görüntülü arıyor…' : 'Sesli arıyor…',
      'chat': Session.uid,
      'tag': 'call',
    });
  }
}
