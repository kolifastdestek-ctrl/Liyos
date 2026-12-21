import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:path_provider/path_provider.dart';

import '../session.dart';

/// Büyük dosyalar (video, belge): Firestore belge sınırı 1 MB olduğu için parçalara bölünüp
/// "calls" koleksiyonunda fc_<kimlik>_<sıra> belgeleri olarak saklanır.
class Blobs {
  static CollectionReference<Map<String, dynamic>> get _col => Session.family.collection('calls');

  static const chunkRaw = 540 * 1024;
  static const maxBytes = 30 * 1024 * 1024;

  static String safeName(String n) => n.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  static Future<File> cacheFile(String id, String name) async {
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/blob_${id}_${safeName(name)}');
  }

  /// Dosyayı yükler; (kimlik, parça sayısı) döndürür.
  static Future<(String, int)> upload(File f, String name, {void Function(double)? onProgress}) async {
    final id = _col.doc().id;
    final len = await f.length();
    final raf = await f.open();
    var n = 0;
    var sent = 0;
    try {
      while (sent < len) {
        final take = min(chunkRaw, len - sent);
        final bytes = await raf.read(take);
        await _col.doc('fc_${id}_$n').set({'d': base64Encode(bytes), 'n': n});
        n++;
        sent += take;
        onProgress?.call(sent / len);
      }
    } finally {
      await raf.close();
    }
    // Gönderenin kendi cihazında hemen açılsın.
    try {
      await f.copy((await cacheFile(id, name)).path);
    } catch (_) {}
    return (id, n);
  }

  static Future<File> download(String id, int chunks, String name, {void Function(double)? onProgress}) async {
    final out = await cacheFile(id, name);
    if (await out.exists() && await out.length() > 0) return out;
    final tmp = File('${out.path}.part');
    final sink = tmp.openWrite();
    try {
      for (var i = 0; i < chunks; i++) {
        final s = await _col.doc('fc_${id}_$i').get();
        final d = s.data()?['d'];
        if (d is! String) throw Exception('parça yok');
        sink.add(base64Decode(d));
        onProgress?.call((i + 1) / chunks);
      }
      await sink.close();
    } catch (e) {
      try {
        await sink.close();
        await tmp.delete();
      } catch (_) {}
      rethrow;
    }
    await tmp.rename(out.path);
    return out;
  }

  static String sizeText(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
