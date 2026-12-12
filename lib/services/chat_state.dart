import 'package:cloud_firestore/cloud_firestore.dart';

import '../session.dart';

/// Okundu / iletildi / yazıyor / çevrimiçi bilgileri.
/// Güvenlik kuralları değişmesin diye, üyelerin yazabildiği "calls" koleksiyonunda
/// özel adlı belgeler olarak tutulur (rs_<sohbet>, pr_<kişi>). Arama listesine karışmazlar.
class ChatState {
  static CollectionReference<Map<String, dynamic>> get _col => Session.family.collection('calls');

  static DocumentReference<Map<String, dynamic>> chatRef(String chatId) => _col.doc('rs_$chatId');

  static DocumentReference<Map<String, dynamic>> presenceRef(String uid) => _col.doc('pr_$uid');

  static int ms(dynamic v) => v is num ? v.toInt() : 0;

  static DateTime? time(dynamic v) => v is Timestamp ? v.toDate() : null;

  /// [upTo]: okunan en yeni mesajın sunucu zamanı (milisaniye).
  static Future<void> markRead(String chatId, int upTo) async {
    try {
      await chatRef(chatId).set(
        {'read_${Session.uid}': upTo, 'deliv_${Session.uid}': upTo},
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  static Future<void> markDelivered(String chatId, int upTo) async {
    try {
      await chatRef(chatId).set({'deliv_${Session.uid}': upTo}, SetOptions(merge: true));
    } catch (_) {}
  }

  static Future<void> setTyping(String chatId, bool on) async {
    try {
      await chatRef(chatId).set(
        {'typing_${Session.uid}': on ? FieldValue.serverTimestamp() : null},
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  static Future<void> presence(bool online) async {
    try {
      await presenceRef(Session.uid).set({'online': online, 'seen': FieldValue.serverTimestamp()});
    } catch (_) {}
  }
}
