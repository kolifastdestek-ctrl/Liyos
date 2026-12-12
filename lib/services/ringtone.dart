import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

/// Gelen/giden arama için kodla üretilen basit zil sesi.
class Ringtone {
  static final AudioPlayer _player = AudioPlayer();
  static String? _incomingPath;
  static String? _outgoingPath;

  static Future<String> _makeTone(String name, List<List<double>> pattern) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name.wav');
    if (await file.exists()) return file.path;
    const rate = 16000;
    final samples = <int>[];
    for (final seg in pattern) {
      final freq = seg[0];
      final secs = seg[1];
      final n = (rate * secs).round();
      for (var i = 0; i < n; i++) {
        double v = 0;
        if (freq > 0) {
          final env = min(1.0, min(i / 400, (n - i) / 400));
          v = sin(2 * pi * freq * i / rate) * 0.6 * env;
        }
        samples.add((v * 32767).round());
      }
    }
    final dataLen = samples.length * 2;
    final b = BytesBuilder();
    void str(String s) => b.add(s.codeUnits);
    void u32(int v) => b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
    void u16(int v) => b.add(Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little));
    str('RIFF');
    u32(36 + dataLen);
    str('WAVE');
    str('fmt ');
    u32(16);
    u16(1);
    u16(1);
    u32(rate);
    u32(rate * 2);
    u16(2);
    u16(16);
    str('data');
    u32(dataLen);
    final pcm = ByteData(dataLen);
    for (var i = 0; i < samples.length; i++) {
      pcm.setInt16(i * 2, samples[i], Endian.little);
    }
    b.add(pcm.buffer.asUint8List());
    await file.writeAsBytes(b.toBytes());
    return file.path;
  }

  static Future<void> playIncoming() async {
    _incomingPath ??= await _makeTone('ailem_incoming', [
      [880, 0.25], [0, 0.08], [880, 0.25], [0, 0.08], [1175, 0.4], [0, 1.2],
    ]);
    await _play(_incomingPath!);
  }

  static Future<void> playOutgoing() async {
    _outgoingPath ??= await _makeTone('ailem_outgoing', [
      [440, 1.0], [0, 2.0],
    ]);
    await _play(_outgoingPath!);
  }

  static Future<void> _play(String path) async {
    try {
      await _player.stop();
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.play(DeviceFileSource(path));
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }
}
