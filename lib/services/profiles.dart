import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../session.dart';

/// Herkesin profili (ad, hakkımda, fotoğraf, bildirim anahtarı).
/// Güvenlik kuralları değişmesin diye "calls" koleksiyonunda pf_<kişi> belgesi olarak tutulur.
class Profiles extends ChangeNotifier {
  static final Profiles I = Profiles._();
  Profiles._();

  final Map<String, Map<String, dynamic>> _m = {};
  final Map<String, Uint8List> _photos = {};
  final Map<String, int> _photoLen = {};
  StreamSubscription? _sub;

  static CollectionReference<Map<String, dynamic>> get _col => Session.family.collection('calls');

  static DocumentReference<Map<String, dynamic>> refOf(String uid) => _col.doc('pf_$uid');

  void start() {
    _sub?.cancel();
    _sub = _col
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: 'pf_')
        .where(FieldPath.documentId, isLessThan: 'pf`')
        .snapshots()
        .listen((q) {
      var changed = false;
      for (final ch in q.docChanges) {
        final uid = ch.doc.id.substring(3);
        if (ch.type == DocumentChangeType.removed) {
          _m.remove(uid);
          _photos.remove(uid);
          changed = true;
          continue;
        }
        final d = ch.doc.data() ?? <String, dynamic>{};
        _m[uid] = d;
        final p = d['photo'];
        if (p is String && p.isNotEmpty) {
          if (_photoLen[uid] != p.length || !_photos.containsKey(uid)) {
            try {
              _photos[uid] = base64Decode(p);
              _photoLen[uid] = p.length;
            } catch (_) {}
          }
        } else {
          _photos.remove(uid);
          _photoLen.remove(uid);
        }
        changed = true;
      }
      if (changed) notifyListeners();
    }, onError: (_) {});
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _m.clear();
    _photos.clear();
    _photoLen.clear();
  }

  static String nameOf(String uid, String fallback) {
    final n = I._m[uid]?['name'];
    return (n is String && n.trim().isNotEmpty) ? n.trim() : fallback;
  }

  static String aboutOf(String uid) {
    final n = I._m[uid]?['about'];
    return n is String ? n : '';
  }

  static Uint8List? photoOf(String uid) => I._photos[uid];

  static String? tokenOf(String uid) {
    final t = I._m[uid]?['token'];
    return (t is String && t.isNotEmpty) ? t : null;
  }

  /// [uid] kişisi, [chat] sohbetini (kişi uid'si ya da 'aile') sessize almış mı?
  static bool isMutedBy(String uid, String chat) {
    final l = I._m[uid]?['muted'];
    return l is List && l.contains(chat);
  }

  static bool iMuted(String chat) => isMutedBy(Session.uid, chat);

  static Future<void> setMuted(String chat, bool on) async {
    await refOf(Session.uid).set(
      {'muted': on ? FieldValue.arrayUnion([chat]) : FieldValue.arrayRemove([chat])},
      SetOptions(merge: true),
    );
  }

  /// Ben hariç, profili ve bildirim anahtarı olan herkesin anahtarları.
  /// [chat] verilirse o sohbeti sessize alanlar atlanır.
  static List<String> otherTokens({String? chat}) {
    final out = <String>[];
    I._m.forEach((uid, d) {
      if (uid == Session.uid) return;
      if (chat != null && isMutedBy(uid, chat)) return;
      final t = d['token'];
      if (t is String && t.isNotEmpty) out.add(t);
    });
    return out;
  }

  static Future<void> saveMine({String? name, String? about, String? photoBase64, bool removePhoto = false}) async {
    final data = <String, dynamic>{'updated': FieldValue.serverTimestamp()};
    if (name != null) data['name'] = name;
    if (about != null) data['about'] = about;
    if (photoBase64 != null) data['photo'] = photoBase64;
    if (removePhoto) data['photo'] = FieldValue.delete();
    await refOf(Session.uid).set(data, SetOptions(merge: true));
  }

  static Future<void> saveToken(String? token) async {
    if (token == null) return;
    try {
      await refOf(Session.uid).set({'token': token}, SetOptions(merge: true));
    } catch (_) {}
  }
}
