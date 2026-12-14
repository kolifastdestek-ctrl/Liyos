import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/push.dart';
import '../services/call_service.dart';
import '../services/ringtone.dart';
import '../theme.dart';

class CallScreen extends StatefulWidget {
  final String callId;
  final bool isCaller;
  final bool video;
  final String peerUid;
  final String peerName;

  const CallScreen({
    super.key,
    required this.callId,
    required this.isCaller,
    required this.video,
    required this.peerUid,
    required this.peerName,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  late final CallService call;
  bool ready = false;
  bool connected = false;
  bool hasRemote = false;
  bool micOn = true;
  bool camOn = true;
  bool speakerOn = true;
  bool closing = false;
  String status = '';
  Duration elapsed = Duration.zero;
  Timer? ticker;
  Timer? noAnswer;

  @override
  void initState() {
    super.initState();
    call = CallService(callId: widget.callId, isCaller: widget.isCaller, video: widget.video);
    status = widget.isCaller ? 'Aranıyor…' : 'Bağlanıyor…';
    _start();
  }

  Future<void> _start() async {
    final perms = await [
      Permission.microphone,
      if (widget.video) Permission.camera,
    ].request();
    if (perms.values.any((p) => !p.isGranted)) {
      _finish('İzin verilmedi');
      return;
    }
    try {
      await call.init();
    } catch (e) {
      _finish('Kamera/mikrofon açılamadı');
      return;
    }
    call.onRemoteStream = () {
      if (mounted) setState(() => hasRemote = true);
    };
    call.onConnected = () {
      Ringtone.stop();
      noAnswer?.cancel();
      if (!mounted || connected) return;
      setState(() => connected = true);
      ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => elapsed += const Duration(seconds: 1));
      });
    };
    call.onEnded = (s) {
      if (s == 'rejected') {
        _finish('Arama reddedildi');
      } else if (s == 'failed') {
        _finish('Bağlantı kurulamadı');
      } else {
        _finish('Arama bitti');
      }
    };
    if (mounted) setState(() => ready = true);
    if (widget.isCaller) {
      Ringtone.playOutgoing();
      await call.startOutgoing(to: widget.peerUid);
      unawaited(Push.call(widget.peerUid, widget.video));
      noAnswer = Timer(const Duration(seconds: 45), () async {
        await call.hangUp(status: 'ended');
        _finish('Cevap yok');
      });
    } else {
      await call.answer();
    }
  }

  Future<void> _finish(String msg) async {
    if (closing) return;
    closing = true;
    ticker?.cancel();
    noAnswer?.cancel();
    Ringtone.stop();
    if (mounted) setState(() => status = msg);
    await call.dispose();
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _hangUp() async {
    await call.hangUp();
    _finish('Arama bitti');
  }

  @override
  void dispose() {
    ticker?.cancel();
    noAnswer?.cancel();
    Ringtone.stop();
    if (!closing) {
      call.hangUp();
      call.dispose();
    }
    super.dispose();
  }

  String get _time {
    final m = elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final showRemoteVideo = widget.video && hasRemote && connected;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkSystemBars,
      child: PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: C.callBg,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Container(
                      color: C.callPanel,
                      child: showRemoteVideo
                          ? RTCVideoView(call.remoteRenderer,
                              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                          : _infoPanel(),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 28,
                left: 28,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: C.callBg, borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock, size: 16, color: C.greenBright),
                    const SizedBox(width: 6),
                    Text(
                      showRemoteVideo ? '${widget.peerName} · $_time' : 'Sadece aile · şifreli',
                      style: const TextStyle(color: Color(0xFFE9EDEF), fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ]),
                ),
              ),
              if (widget.video && ready)
                Positioned(
                  right: 28,
                  bottom: 150,
                  width: 130,
                  height: 180,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      color: C.callBtn,
                      child: camOn
                          ? RTCVideoView(call.localRenderer,
                              mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                          : const Center(child: Icon(Icons.videocam_off, color: Colors.white54, size: 36)),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _btn(micOn ? Icons.mic : Icons.mic_off, 'Mikrofon', () {
                      setState(() => micOn = call.toggleMic());
                    }),
                    if (widget.video)
                      _btn(camOn ? Icons.videocam : Icons.videocam_off, 'Kamera', () {
                        setState(() => camOn = call.toggleCamera());
                      }),
                    if (widget.video)
                      _btn(Icons.cameraswitch, 'Çevir', () => call.switchCamera()),
                    if (!widget.video)
                      _btn(speakerOn ? Icons.volume_up : Icons.hearing, 'Hoparlör', () {
                        setState(() => speakerOn = !speakerOn);
                        call.setSpeaker(speakerOn);
                      }),
                    _btn(Icons.call_end, 'Kapat', _hangUp, color: C.red, size: 80),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

  Widget _infoPanel() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 120),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: const BoxDecoration(color: C.callBtn, shape: BoxShape.circle),
              child: Avatar(id: widget.peerUid, name: widget.peerName, size: 160),
            ),
            const SizedBox(height: 18),
            Text(widget.peerName,
                style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              connected ? '${widget.video ? 'Görüntülü' : 'Sesli'} arama · $_time' : status,
              style: const TextStyle(color: Color(0xFFAEBAC1), fontSize: 18),
            ),
          ],
        ),
      ),
    );
  }

  Widget _btn(IconData icon, String label, VoidCallback onTap, {Color color = C.callBtn, double size = 72}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: size, height: size, child: Icon(icon, color: Colors.white, size: size * 0.42)),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Color(0xFFE9EDEF), fontSize: 14, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
