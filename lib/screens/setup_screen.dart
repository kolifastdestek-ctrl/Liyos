import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../session.dart';
import '../theme.dart';
import 'home_screen.dart';
import 'waiting_screen.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  // 0 = seçim, 1 = aile kur, 2 = aileye katıl
  int mode = 0;
  final nameCtrl = TextEditingController();
  final codeCtrl = TextEditingController();
  String joinRole = 'child';
  bool busy = false;
  String? error;

  final db = FirebaseFirestore.instance;

  Future<String> _uniqueCode() async {
    final r = Random.secure();
    for (var i = 0; i < 20; i++) {
      final code = (100000 + r.nextInt(900000)).toString();
      final doc = await db.collection('codes').doc(code).get();
      if (!doc.exists) return code;
    }
    throw Exception('Kod üretilemedi');
  }

  Future<void> _createFamily() async {
    final name = nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => error = 'Adını yaz');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final code = await _uniqueCode();
      final fam = db.collection('families').doc();
      await fam.set({
        'code': code,
        'parentUid': Session.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await db.collection('codes').doc(code).set({'fid': fam.id});
      await fam.collection('members').doc(Session.uid).set({
        'name': name,
        'role': 'parent',
        'approved': true,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await Session.save(fid: fam.id, n: name, r: 'parent');
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (e) {
      setState(() => error = 'Bir hata oldu: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _joinFamily() async {
    final name = nameCtrl.text.trim();
    final code = codeCtrl.text.trim();
    if (name.isEmpty || code.length != 6) {
      setState(() => error = 'Adını ve 6 haneli aile kodunu yaz');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final codeDoc = await db.collection('codes').doc(code).get();
      if (!codeDoc.exists) {
        setState(() => error = 'Bu kodla bir aile bulunamadı');
        return;
      }
      final fid = codeDoc.data()!['fid'] as String;
      await db.collection('families').doc(fid).collection('members').doc(Session.uid).set({
        'name': name,
        'role': joinRole,
        'approved': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await Session.savePending(fid: fid, n: name, r: joinRole);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const WaitingScreen()));
    } catch (e) {
      setState(() => error = 'Bir hata oldu: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: C.green, borderRadius: BorderRadius.circular(26)),
                    child: const Icon(Icons.home_rounded, color: Colors.white, size: 52),
                  ),
                  const SizedBox(height: 20),
                  const Text('Liyos',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, color: C.text)),
                  const SizedBox(height: 6),
                  const Text('Sadece aileye açık mesajlaşma',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: C.grey)),
                  const SizedBox(height: 36),
                  if (mode == 0) ..._choice(),
                  if (mode != 0) ..._form(),
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: C.red, fontSize: 16)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _choice() => [
        ElevatedButton.icon(
          onPressed: () => setState(() => mode = 1),
          icon: const Icon(Icons.family_restroom),
          label: const Text('Yeni aile kur (ebeveyn)'),
        ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: () => setState(() => mode = 2),
          icon: const Icon(Icons.group_add),
          label: const Text('Aileye katıl (kod ile)'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            foregroundColor: C.green,
            side: const BorderSide(color: C.green, width: 2),
            textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      ];

  List<Widget> _form() => [
        TextField(
          controller: nameCtrl,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            labelText: mode == 1 ? 'Adın (ör. Babam)' : 'Adın (ör. Elif)',
          ),
        ),
        if (mode == 2) ...[
          const SizedBox(height: 14),
          TextField(
            controller: codeCtrl,
            keyboardType: TextInputType.number,
            maxLength: 6,
            style: const TextStyle(fontSize: 24, letterSpacing: 6, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(labelText: '6 haneli aile kodu', counterText: ''),
          ),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'child', label: Text('Çocuk'), icon: Icon(Icons.child_care)),
              ButtonSegment(value: 'adult', label: Text('Yetişkin'), icon: Icon(Icons.person)),
            ],
            selected: {joinRole},
            onSelectionChanged: (s) => setState(() => joinRole = s.first),
          ),
        ],
        const SizedBox(height: 22),
        ElevatedButton(
          onPressed: busy ? null : (mode == 1 ? _createFamily : _joinFamily),
          child: busy
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white))
              : Text(mode == 1 ? 'Aileyi kur' : 'Katılma isteği gönder'),
        ),
        TextButton(
          onPressed: busy ? null : () => setState(() {
            mode = 0;
            error = null;
          }),
          child: const Text('Geri', style: TextStyle(fontSize: 16)),
        ),
      ];
}
