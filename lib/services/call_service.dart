import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../push_config.dart';
import '../session.dart';

/// WebRTC görüntülü/sesli arama. Sinyalleşme Firestore üzerinden yapılır.
class CallService {
  final String callId;
  final bool isCaller;
  final bool video;

  RTCPeerConnection? pc;
  MediaStream? localStream;
  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();

  StreamSubscription? _callSub;
  StreamSubscription? _candSub;
  bool _remoteSet = false;
  final List<RTCIceCandidate> _pendingCandidates = [];

  /// Açık arama sayısı (meşgul bilgisi için).
  static int active = 0;

  /// Şu an çaldırdığım (henüz cevaplanmamış) giden arama: kime ve iptal etme işlevi.
  static String? ringingTo;
  static void Function()? cancelRinging;

  /// Görüntülü aramadaki filtre/efekt (iki taraf da aynı görür).
  final ValueNotifier<Map<String, dynamic>?> fx = ValueNotifier(null);

  int _rev = 0;
  int _appliedAnswerRev = -1;
  int _handledOfferRev = 0;
  int _restarts = 0;
  Timer? _restartTimer;
  Timer? _failTimer;

  void Function()? onRemoteStream;
  void Function()? onConnected;
  void Function()? onAccepted;
  bool _acceptedSeen = false;
  void Function(String status)? onEnded;

  static const Map<String, dynamic> _config = {
    'iceServers': [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
          'stun:stun2.l.google.com:19302',
        ]
      },
      // Farklı ağlardaki (mobil veri / Wi-Fi) cihazlar için aktarma (TURN) sunucusu.
      {
        'urls': [
          'turn:openrelay.metered.ca:80',
          'turn:openrelay.metered.ca:80?transport=tcp',
          'turn:openrelay.metered.ca:443',
          'turns:openrelay.metered.ca:443?transport=tcp',
        ],
        'username': 'openrelayproject',
        'credential': 'openrelayproject',
      }
    ],
    'sdpSemantics': 'unified-plan',
  };

  static const _turnUrl = 'https://liyos-turn.kolifastdestek.workers.dev';
  static List<dynamic>? _turnCache;
  static DateTime? _turnAt;

  /// Cloudflare TURN (aktarma) sunucusu bilgilerini alır; farklı ağlardaki cihazların bağlanması için.
  static Future<List<dynamic>> _iceServers() async {
    final base = List<dynamic>.from(_config['iceServers'] as List);
    if (_turnCache != null && _turnAt != null && DateTime.now().difference(_turnAt!) < const Duration(hours: 12)) {
      return [..._turnCache!, ...base];
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.postUrl(Uri.parse(_turnUrl)).timeout(const Duration(seconds: 6));
      req.headers.set('x-key', pushKey);
      final res = await req.close().timeout(const Duration(seconds: 6));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 200) {
        final j = jsonDecode(body);
        final s = j is Map ? j['iceServers'] : null;
        final list = s is List ? s : (s is Map ? [s] : <dynamic>[]);
        if (list.isNotEmpty) {
          _turnCache = list;
          _turnAt = DateTime.now();
          return [...list, ...base];
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return base;
  }

  /// Arama ekranı açılmadan önce çağrılabilir (ilk aramada bekleme olmasın).
  static Future<void> warmUp() async {
    try {
      await _iceServers();
    } catch (_) {}
  }

  CallService({required this.callId, required this.isCaller, required this.video});

  static CollectionReference<Map<String, dynamic>> get calls => Session.family.collection('calls');

  DocumentReference<Map<String, dynamic>> get callRef => calls.doc(callId);

  static String newCallId() => calls.doc().id;

  Future<void> init() async {
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    localStream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 640},
              'height': {'ideal': 480},
            }
          : false,
    });
    localRenderer.srcObject = localStream;
    pc = await createPeerConnection({
      'iceServers': await _iceServers(),
      'sdpSemantics': 'unified-plan',
    });
    for (final t in localStream!.getTracks()) {
      await pc!.addTrack(t, localStream!);
    }
    pc!.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams[0];
        onRemoteStream?.call();
      }
    };
    pc!.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _restartTimer?.cancel();
        _restartTimer = null;
        _failTimer?.cancel();
        _failTimer = null;
        _restarts = 0;
        onConnected?.call();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        // Ağ değişti (Wi-Fi <-> mobil veri): birkaç saniye bekle, düzelmezse bağlantıyı yenile.
        _restartTimer ??= Timer(const Duration(seconds: 4), () {
          _restartTimer = null;
          _restartIce();
        });
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _restartIce();
        _failTimer ??= Timer(const Duration(seconds: 25), () {
          _failTimer = null;
          onEnded?.call('failed');
        });
      }
    };
    try {
      await Helper.setSpeakerphoneOnButPreferBluetooth();
    } catch (_) {}
  }

  /// Arayan taraf: arama kaydını teklif (offer) ile oluşturur.
  Future<void> startOutgoing({required String to}) async {
    final callerCands = callRef.collection('callerCandidates');
    pc!.onIceCandidate = (c) {
      if (c.candidate != null) callerCands.add(c.toMap());
    };
    final offer = await pc!.createOffer();
    await pc!.setLocalDescription(offer);
    await callRef.set({
      'from': Session.uid,
      'fromName': Session.name,
      'to': to,
      'video': video,
      'status': 'ringing',
      'offer': {'type': offer.type, 'sdp': offer.sdp},
      'createdAt': FieldValue.serverTimestamp(),
    });
    _callSub = callRef.snapshots().listen((snap) async {
      final d = snap.data();
      if (d == null) return;
      fx.value = d['fx'] is Map ? Map<String, dynamic>.from(d['fx'] as Map) : null;
      final ansRev = (d['answerRev'] as num?)?.toInt() ?? 0;
      if (d['answer'] != null && ansRev == _rev && _appliedAnswerRev != _rev) {
        _appliedAnswerRev = _rev;
        final a = d['answer'] as Map<String, dynamic>;
        await pc!.setRemoteDescription(RTCSessionDescription(a['sdp'] as String?, a['type'] as String?));
        _remoteSet = true;
        await _flushCandidates();
      }
      final status = d['status'] as String?;
      if (status == 'accepted' && !_acceptedSeen) {
        _acceptedSeen = true;
        onAccepted?.call();
      }
      if (status == 'rejected' && d['busy'] == true) {
        onEnded?.call('busy');
      } else if (status == 'ended' || status == 'rejected') {
        onEnded?.call(status!);
      }
    });
    _listenCandidates('calleeCandidates');
  }

  /// Aranan taraf: teklife cevap verir.
  Future<void> answer() async {
    final snap = await callRef.get();
    final d = snap.data();
    if (d == null || d['offer'] == null) {
      onEnded?.call('ended');
      return;
    }
    final calleeCands = callRef.collection('calleeCandidates');
    pc!.onIceCandidate = (c) {
      if (c.candidate != null) calleeCands.add(c.toMap());
    };
    final o = d['offer'] as Map<String, dynamic>;
    await pc!.setRemoteDescription(RTCSessionDescription(o['sdp'] as String?, o['type'] as String?));
    _remoteSet = true;
    final ans = await pc!.createAnswer();
    await pc!.setLocalDescription(ans);
    await callRef.update({
      'answer': {'type': ans.type, 'sdp': ans.sdp},
      'status': 'accepted',
      'answered': true,
    });
    _listenCandidates('callerCandidates');
    _callSub = callRef.snapshots().listen((s) async {
      final dd = s.data();
      if (dd == null) return;
      fx.value = dd['fx'] is Map ? Map<String, dynamic>.from(dd['fx'] as Map) : null;
      final status = dd['status'] as String?;
      if (status == 'ended') {
        onEnded?.call('ended');
        return;
      }
      // Arayan bağlantıyı yeniledi (ağ değişimi): yeni teklife cevap ver.
      final rev = (dd['rev'] as num?)?.toInt() ?? 0;
      if (rev > _handledOfferRev && dd['offer'] != null) {
        _handledOfferRev = rev;
        try {
          final oo = dd['offer'] as Map<String, dynamic>;
          await pc!.setRemoteDescription(RTCSessionDescription(oo['sdp'] as String?, oo['type'] as String?));
          final a2 = await pc!.createAnswer();
          await pc!.setLocalDescription(a2);
          await callRef.update({
            'answer': {'type': a2.type, 'sdp': a2.sdp},
            'answerRev': rev,
          });
        } catch (_) {}
      }
    });
  }

  /// Bağlantı koptuysa (yalnızca arayan taraf) ICE'ı yenileyip yeni teklif gönderir.
  Future<void> _restartIce() async {
    if (!isCaller || pc == null || _restarts >= 4) return;
    _restarts++;
    try {
      try {
        await (pc as dynamic).restartIce();
      } catch (_) {}
      _rev++;
      final offer = await pc!.createOffer({
        'mandatory': {'IceRestart': true}
      });
      await pc!.setLocalDescription(offer);
      await callRef.update({
        'offer': {'type': offer.type, 'sdp': offer.sdp},
        'rev': _rev,
      });
    } catch (_) {}
  }

  Future<void> setFx(Map<String, dynamic>? v) async {
    fx.value = v;
    try {
      await callRef.update({'fx': v ?? FieldValue.delete()});
    } catch (_) {}
  }

  void _listenCandidates(String collection) {
    _candSub = callRef.collection(collection).snapshots().listen((q) async {
      for (final ch in q.docChanges) {
        if (ch.type != DocumentChangeType.added) continue;
        final m = ch.doc.data();
        if (m == null) continue;
        final cand = RTCIceCandidate(
          m['candidate'] as String?,
          m['sdpMid'] as String?,
          (m['sdpMLineIndex'] as num?)?.toInt(),
        );
        if (_remoteSet) {
          await pc?.addCandidate(cand);
        } else {
          _pendingCandidates.add(cand);
        }
      }
    });
  }

  Future<void> _flushCandidates() async {
    for (final c in _pendingCandidates) {
      await pc?.addCandidate(c);
    }
    _pendingCandidates.clear();
  }

  bool toggleMic() {
    final tracks = localStream?.getAudioTracks() ?? [];
    if (tracks.isEmpty) return false;
    final enabled = !tracks.first.enabled;
    for (final t in tracks) {
      t.enabled = enabled;
    }
    return enabled;
  }

  bool toggleCamera() {
    final tracks = localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return false;
    final enabled = !tracks.first.enabled;
    for (final t in tracks) {
      t.enabled = enabled;
    }
    return enabled;
  }

  Future<void> switchCamera() async {
    final tracks = localStream?.getVideoTracks() ?? [];
    if (tracks.isNotEmpty) await Helper.switchCamera(tracks.first);
  }

  Future<void> setSpeaker(bool on) async {
    try {
      if (on) {
        await Helper.setSpeakerphoneOnButPreferBluetooth();
      } else {
        await Helper.setSpeakerphoneOn(false);
      }
    } catch (_) {}
  }

  /// Telefondaki ses çıkışları (hoparlör, ahize, Bluetooth/araba, kulaklık).
  Future<List<MediaDeviceInfo>> audioOutputs() async {
    try {
      final l = await navigator.mediaDevices.enumerateDevices();
      return l.where((d) => d.kind == 'audiooutput').toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> selectOutput(String deviceId) async {
    try {
      await Helper.selectAudioOutput(deviceId);
    } catch (_) {}
  }

  Future<void> hangUp({String status = 'ended'}) async {
    try {
      await callRef.update({'status': status});
    } catch (_) {}
  }

  Future<void> dispose() async {
    _restartTimer?.cancel();
    _failTimer?.cancel();
    await _callSub?.cancel();
    await _candSub?.cancel();
    try {
      for (final t in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await localStream?.dispose();
    } catch (_) {}
    try {
      await pc?.close();
    } catch (_) {}
    try {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
      await localRenderer.dispose();
      await remoteRenderer.dispose();
    } catch (_) {}
  }
}
