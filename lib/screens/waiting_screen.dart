import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../session.dart';
import '../theme.dart';
import 'home_screen.dart';
import 'setup_screen.dart';

/// Ebeveynin katılma isteğini onaylamasını bekler.
class WaitingScreen extends StatefulWidget {
  const WaitingScreen({super.key});

  @override
  State<WaitingScreen> createState() => _WaitingScreenState();
}

class _WaitingScreenState extends State<WaitingScreen> {
  StreamSubscription? sub;
  bool rejected = false;

  @override
  void initState() {
    super.initState();
    final fid = Session.pendingFamilyId!;
    sub = FirebaseFirestore.instance
        .collection('families')
        .doc(fid)
        .collection('members')
        .doc(Session.uid)
        .snapshots()
        .listen((snap) async {
      if (!snap.exists) {
        setState(() => rejected = true);
        return;
      }
      if (snap.data()?['approved'] == true) {
        await Session.save(fid: fid, n: Session.name, r: Session.role);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  Future<void> _restart() async {
    await Session.clear();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const SetupScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(rejected ? Icons.block : Icons.hourglass_top_rounded,
                    size: 80, color: rejected ? C.red : C.green),
                const SizedBox(height: 24),
                Text(
                  rejected ? 'İstek kabul edilmedi' : 'Onay bekleniyor',
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: C.text),
                ),
                const SizedBox(height: 10),
                Text(
                  rejected
                      ? 'Ebeveyn bu isteği reddetti.'
                      : 'Ebeveynin, telefonundaki Liyos uygulamasından isteğini onaylaması gerekiyor.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, color: C.grey),
                ),
                const SizedBox(height: 28),
                if (!rejected) const CircularProgressIndicator(color: C.green),
                const SizedBox(height: 28),
                TextButton(onPressed: _restart, child: const Text('Baştan başla', style: TextStyle(fontSize: 16))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
