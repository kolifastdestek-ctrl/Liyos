import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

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

  void Function()? onRemoteStream;
  void Function()? onConnected;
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
    pc = await createPeerConnection(_config);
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
        onConnected?.call();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        onEnded?.call('failed');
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
      if (d['answer'] != null && !_remoteSet) {
        _remoteSet = true;
        final a = d['answer'] as Map<String, dynamic>;
        await pc!.setRemoteDescription(RTCSessionDescription(a['sdp'] as String?, a['type'] as String?));
        await _flushCandidates();
      }
      final status = d['status'] as String?;
      if (status == 'ended' || status == 'rejected') onEnded?.call(status!);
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
    _callSub = callRef.snapshots().listen((s) {
      final status = s.data()?['status'] as String?;
      if (status == 'ended') onEnded?.call('ended');
    });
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
