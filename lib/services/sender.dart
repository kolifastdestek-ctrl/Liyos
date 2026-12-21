import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image/image.dart' as img;

import '../session.dart';
import 'push.dart';

String previewOfMessage(Map<String, dynamic> m) {
  switch (m['type']) {
    case 'image':
      final t = (m['text'] as String?) ?? '';
      return t.isEmpty ? '📷 Fotoğraf' : '📷 $t';
    case 'voice':
      return '🎤 Sesli mesaj';
    case 'video':
      return '🎥 Video';
    case 'file':
      return '📎 ${(m['name'] as String?) ?? 'Belge'}';
    case 'location':
      return '📍 Konum';
    case 'sticker':
      return '${(m['text'] as String?) ?? '🙂'} Çıkartma';
    default:
      return (m['text'] as String?) ?? '';
  }
}

/// Herhangi bir sohbete mesaj yazar (iletme ve paylaş menüsü için).
class Sender {
  static CollectionReference<Map<String, dynamic>> col(String peerUid, bool group) => group
      ? Session.family.collection('calls').doc('aile').collection('msgs')
      : Session.family.collection('chats').doc(Session.chatIdWith(peerUid)).collection('messages');

  static Future<void> send(String peerUid, bool group, Map<String, dynamic> data) async {
    await col(peerUid, group).add({
      ...data,
      'from': Session.uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final preview = previewOfMessage(data);
    if (group) {
      unawaited(Push.group(preview));
    } else {
      unawaited(Push.message(peerUid, preview));
    }
  }
}

/// Fotoğrafı ~680 KB altında kalacak en yüksek kalitede JPEG'e çevirir.
Uint8List? fitPhoto(Uint8List input) {
  const limit = 680 * 1024;
  final decoded = img.decodeImage(input);
  if (decoded == null) return input.length <= limit ? input : null;
  for (final side in [1920, 1600, 1280, 1024]) {
    final longest = decoded.width > decoded.height ? decoded.width : decoded.height;
    final scaled = longest > side
        ? (decoded.width >= decoded.height
            ? img.copyResize(decoded, width: side, interpolation: img.Interpolation.cubic)
            : img.copyResize(decoded, height: side, interpolation: img.Interpolation.cubic))
        : decoded;
    for (final q in [88, 80, 72, 64]) {
      final out = Uint8List.fromList(img.encodeJpg(scaled, quality: q));
      if (out.length <= limit) return out;
    }
  }
  return null;
}
