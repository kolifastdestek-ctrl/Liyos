import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../dark.dart';
import '../fx.dart';
import '../services/push.dart';
import '../services/call_native.dart';
import '../services/call_service.dart';
import '../services/ringtone.dart';
import '../session.dart';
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
    CallService.active++;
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
    // Bluetooth (araba/kulaklık) izni: verilmese de arama yapılır.
    try {
      await Permission.bluetoothConnect.request();
    } catch (_) {}
    try {
      await call.init();
      await CallNative.start(widget.video);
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
      if (s == 'busy') {
        _finish('Meşgul, daha sonra tekrar dene');
      } else if (s == 'rejected') {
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
      CallService.ringingTo = widget.peerUid;
      CallService.cancelRinging = () {
        call.hangUp(status: 'ended');
        _finish('Karşı taraf seni arıyor');
      };
      call.onAccepted = () {
        CallService.ringingTo = null;
        CallService.cancelRinging = null;
        Ringtone.stop();
        noAnswer?.cancel();
        // Cevaplandı: bağlantı için 35 sn daha bekle.
        noAnswer = Timer(const Duration(seconds: 35), () async {
          if (connected) return;
          await call.hangUp(status: 'ended');
          _finish('Bağlantı kurulamadı');
        });
      };
      await call.startOutgoing(to: widget.peerUid);
      unawaited(Push.call(widget.peerUid, widget.video));
      noAnswer = Timer(const Duration(seconds: 45), () async {
        await call.hangUp(status: 'ended');
        _finish('Cevap yok');
      });
    } else {
      await call.answer();
      noAnswer = Timer(const Duration(seconds: 35), () async {
        if (connected) return;
        await call.hangUp(status: 'ended');
        _finish('Bağlantı kurulamadı');
      });
    }
  }

  Future<void> _finish(String msg) async {
    if (closing) return;
    closing = true;
    if (CallService.ringingTo == widget.peerUid) {
      CallService.ringingTo = null;
      CallService.cancelRinging = null;
    }
    ticker?.cancel();
    noAnswer?.cancel();
    Ringtone.stop();
    CallNative.stop();
    if (mounted) setState(() => status = msg);
    await call.dispose();
    await Future.delayed(const Duration(milliseconds: 900));
    if (mounted) Navigator.of(context).pop();
  }

  IconData _outIcon(MediaDeviceInfo d) {
    final s = '${d.deviceId} ${d.label}'.toLowerCase();
    if (s.contains('bluetooth')) return Icons.bluetooth_audio;
    if (s.contains('wired') || s.contains('headset') || s.contains('headphone')) return Icons.headset;
    if (s.contains('earpiece')) return Icons.phone_in_talk;
    return Icons.volume_up;
  }

  String _outName(MediaDeviceInfo d) {
    final s = '${d.deviceId} ${d.label}'.toLowerCase();
    if (s.contains('bluetooth')) return d.label.isNotEmpty ? 'Bluetooth · ${d.label}' : 'Bluetooth / Araba';
    if (s.contains('wired') || s.contains('headset') || s.contains('headphone')) return 'Kulaklık';
    if (s.contains('earpiece')) return 'Telefon (kulak)';
    if (s.contains('speaker')) return 'Hoparlör';
    return d.label.isNotEmpty ? d.label : d.deviceId;
  }

  Future<void> _pickFx() async {
    await showModalBottomSheet(
      context: context,
      builder: (c) {
        final cur = call.fx.value;
        var filter = (cur?['filter'] as num?)?.toInt() ?? 0;
        var effect = (cur?['effect'] as String?) ?? 'none';
        return StatefulBuilder(builder: (c, setS) {
          void apply() => call.setFx({'filter': filter, 'effect': effect, 'by': Session.uid});
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Filtre', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  for (var i = 0; i < Fx.filterNames.length; i++)
                    ChoiceChip(
                      label: Text(Fx.filterNames[i]),
                      selected: filter == i,
                      onSelected: (_) {
                        setS(() => filter = i);
                        apply();
                      },
                    ),
                ]),
                const SizedBox(height: 12),
                const Text('Efekt', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  for (var i = 0; i < Fx.effectNames.length; i++)
                    ChoiceChip(
                      label: Text(Fx.effectNames[i]),
                      selected: effect == Fx.effectKeys[i],
                      onSelected: (_) {
                        setS(() => effect = Fx.effectKeys[i]);
                        apply();
                      },
                    ),
                ]),
                const SizedBox(height: 6),
                const Text('Seçtiğin filtre ve efekti karşı taraf da görür.',
                    style: TextStyle(fontSize: 12.5, color: C.grey)),
              ]),
            ),
          );
        });
      },
    );
  }

  Future<void> _pickOutput() async {
    final outs = await call.audioOutputs();
    if (!mounted) return;
    if (outs.length < 2) {
      setState(() => speakerOn = !speakerOn);
      call.setSpeaker(speakerOn);
      return;
    }
    await showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text('Ses çıkışı', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            for (final d in outs)
              ListTile(
                leading: Icon(_outIcon(d)),
                title: Text(_outName(d)),
                onTap: () {
                  Navigator.pop(c);
                  call.selectOutput(d.deviceId);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _hangUp() async {
    await call.hangUp();
    _finish('Arama bitti');
  }

  @override
  void dispose() {
    CallService.active = CallService.active > 0 ? CallService.active - 1 : 0;
    if (CallService.ringingTo == widget.peerUid) {
      CallService.ringingTo = null;
      CallService.cancelRinging = null;
    }
    ticker?.cancel();
    noAnswer?.cancel();
    Ringtone.stop();
    CallNative.stop();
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
    return Unfilter(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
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
                          ? ValueListenableBuilder<Map<String, dynamic>?>(
                              valueListenable: call.fx,
                              builder: (_, f, __) => Stack(fit: StackFit.expand, children: [
                                Fx.filtered(
                                  (f?['filter'] as num?)?.toInt() ?? 0,
                                  RTCVideoView(call.remoteRenderer,
                                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                                ),
                                FxOverlay(effect: (f?['effect'] as String?) ?? 'none'),
                              ]),
                            )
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
                          ? ValueListenableBuilder<Map<String, dynamic>?>(
                              valueListenable: call.fx,
                              builder: (_, f, __) => Fx.filtered(
                                (f?['filter'] as num?)?.toInt() ?? 0,
                                RTCVideoView(call.localRenderer,
                                    mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                              ),
                            )
                          : const Center(child: Icon(Icons.videocam_off, color: Colors.white54, size: 36)),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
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
                    if (widget.video) _btn(Icons.auto_awesome, 'Efekt', _pickFx),
                    _btn(Icons.volume_up, 'Ses', _pickOutput),
                    _btn(Icons.call_end, 'Kapat', _hangUp, color: C.red, size: 80),
                  ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    )));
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
