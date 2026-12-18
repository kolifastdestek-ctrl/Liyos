import 'package:flutter/material.dart';

import 'services/app_lock.dart';
import 'theme.dart';

/// Uygulama kilidi açıksa, arka plandan dönünce (30 sn+) her şeyin üstüne kilit ekranı koyar.
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  bool locked = AppLock.enabled;
  bool busy = false;
  DateTime? leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (busy) return;
    if (state == AppLifecycleState.paused) {
      leftAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final t = leftAt;
      leftAt = null;
      if (AppLock.enabled && t != null && DateTime.now().difference(t).inSeconds >= 30) {
        setState(() => locked = true);
        _unlock();
      }
    }
  }

  Future<void> _unlock() async {
    if (busy) return;
    busy = true;
    final ok = await AppLock.authenticate();
    busy = false;
    if (ok && mounted) setState(() => locked = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      if (locked && AppLock.enabled)
        Positioned.fill(
          child: Material(
            color: Colors.white,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.lock_rounded, size: 64, color: C.brand),
                const SizedBox(height: 16),
                const Text('Liyos kilitli', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 20),
                FilledButton(onPressed: _unlock, child: const Text('Kilidi aç')),
              ]),
            ),
          ),
        ),
    ]);
  }
}
