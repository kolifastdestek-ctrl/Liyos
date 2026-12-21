import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../dark.dart';
import '../services/call_service.dart';
import '../services/ringtone.dart';
import '../theme.dart';
import 'call_screen.dart';

class IncomingCallScreen extends StatefulWidget {
  final String callId;
  final String fromUid;
  final String fromName;
  final bool video;

  const IncomingCallScreen({
    super.key,
    required this.callId,
    required this.fromUid,
    required this.fromName,
    required this.video,
  });

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  StreamSubscription? sub;
  bool done = false;

  @override
  void initState() {
    super.initState();
    CallService.active++;
    Ringtone.playIncoming();
    sub = CallService.calls.doc(widget.callId).snapshots().listen((s) {
      final status = s.data()?['status'];
      if (!done && (status == 'ended' || status == null)) _close();
    });
  }

  void _close() {
    done = true;
    Ringtone.stop();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _reject() async {
    done = true;
    Ringtone.stop();
    try {
      await CallService.calls.doc(widget.callId).update({'status': 'rejected'});
    } catch (_) {}
    if (mounted) Navigator.of(context).pop();
  }

  void _accept() {
    done = true;
    Ringtone.stop();
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => CallScreen(
        callId: widget.callId,
        isCaller: false,
        video: widget.video,
        peerUid: widget.fromUid,
        peerName: widget.fromName,
      ),
    ));
  }

  @override
  void dispose() {
    CallService.active = CallService.active > 0 ? CallService.active - 1 : 0;
    sub?.cancel();
    Ringtone.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Unfilter(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: darkSystemBars,
      child: PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: C.callBg,
        body: SafeArea(
          child: Column(
            children: [
              const Spacer(),
              Avatar(id: widget.fromUid, name: widget.fromName, size: 170),
              const SizedBox(height: 22),
              Text(widget.fromName,
                  style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(widget.video ? 'Seni görüntülü arıyor…' : 'Seni sesli arıyor…',
                  style: const TextStyle(color: Color(0xFFAEBAC1), fontSize: 20)),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _btn(Icons.call_end, 'Reddet', C.red, _reject),
                  _btn(widget.video ? Icons.videocam : Icons.call, 'Cevapla', C.greenBright, _accept),
                ],
              ),
              const SizedBox(height: 56),
            ],
          ),
        ),
      ),
    )));
  }

  Widget _btn(IconData icon, String label, Color color, VoidCallback onTap) {
    return Column(
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 88, height: 88, child: Icon(icon, color: Colors.white, size: 40)),
          ),
        ),
        const SizedBox(height: 10),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
