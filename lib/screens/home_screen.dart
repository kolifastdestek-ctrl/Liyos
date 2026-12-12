import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/call_service.dart';
import '../session.dart';
import '../theme.dart';
import 'chat_screen.dart';
import 'incoming_call_screen.dart';
import 'setup_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  StreamSubscription? callSub;
  StreamSubscription? selfSub;
  final Set<String> shownCalls = {};
  String? familyCode;

  CollectionReference<Map<String, dynamic>> get members => Session.family.collection('members');

  @override
  void initState() {
    super.initState();
    _listenCalls();
    _watchSelf();
    if (Session.isParent) _loadCode();
  }

  void _listenCalls() {
    callSub = CallService.calls
        .where('to', isEqualTo: Session.uid)
        .where('status', isEqualTo: 'ringing')
        .snapshots()
        .listen((q) {
      for (final ch in q.docChanges) {
        if (ch.type != DocumentChangeType.added) continue;
        final d = ch.doc.data();
        if (d == null || shownCalls.contains(ch.doc.id)) continue;
        final created = d['createdAt'];
        if (created is Timestamp &&
            DateTime.now().difference(created.toDate()) > const Duration(seconds: 60)) {
          continue; // eski, cevapsız kalmış arama
        }
        shownCalls.add(ch.doc.id);
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => IncomingCallScreen(
            callId: ch.doc.id,
            fromUid: d['from'] as String,
            fromName: (d['fromName'] as String?) ?? 'Aile',
            video: d['video'] == true,
          ),
        ));
      }
    }, onError: (_) {});
  }

  /// Ebeveyn bu cihazı aileden çıkarırsa kurulum ekranına döner.
  void _watchSelf() {
    selfSub = members.doc(Session.uid).snapshots().listen((s) async {
      if (!s.exists) {
        await Session.clear();
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const SetupScreen()), (_) => false);
      }
    }, onError: (_) {});
  }

  Future<void> _loadCode() async {
    final f = await Session.family.get();
    if (mounted) setState(() => familyCode = f.data()?['code'] as String?);
  }

  @override
  void dispose() {
    callSub?.cancel();
    selfSub?.cancel();
    super.dispose();
  }

  void _showCode() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Aile kodu'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Kızının tabletinde Ailem\'i aç, "Aileye katıl" de ve bu kodu yaz:',
              style: TextStyle(fontSize: 16)),
          const SizedBox(height: 18),
          SelectableText(familyCode ?? '…',
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: 8, color: C.green)),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              if (familyCode != null) Clipboard.setData(ClipboardData(text: familyCode!));
              Navigator.pop(context);
            },
            child: const Text('Kopyala ve kapat'),
          ),
        ],
      ),
    );
  }

  Future<void> _removeMember(String uid, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('$name aileden çıkarılsın mı?'),
        content: const Text('Bu kişi artık mesaj gönderemez ve arayamaz.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Çıkar', style: TextStyle(color: C.red))),
        ],
      ),
    );
    if (ok == true) await members.doc(uid).delete();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ailem'),
        actions: [
          if (Session.isParent)
            IconButton(
              tooltip: 'Aile kodu',
              icon: const Icon(Icons.person_add_alt_1),
              onPressed: _showCode,
            ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: C.green,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Text(
              'Merhaba ${Session.name}! Kiminle konuşmak istersin?',
              style: const TextStyle(color: C.bubbleOut, fontSize: 16),
            ),
          ),
          if (Session.isParent) _requests(),
          Expanded(child: _memberList()),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE9EDEF)))),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shield_outlined, size: 18, color: C.grey),
                SizedBox(width: 8),
                Text('Sadece ebeveynin onayladığı kişiler', style: TextStyle(color: C.grey, fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _requests() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: members.where('approved', isEqualTo: false).snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) return const SizedBox.shrink();
        return Column(
          children: docs.map((d) {
            final name = (d.data()['name'] as String?) ?? '?';
            final role = d.data()['role'] == 'adult' ? 'yetişkin' : 'çocuk';
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFCD34D), width: 2),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('YENİ KİŞİ İSTEĞİ',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF92400E))),
                  const SizedBox(height: 10),
                  Row(children: [
                    Avatar(id: d.id, name: name, size: 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('$name ($role) aileye katılmak istiyor',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => members.doc(d.id).update({'approved': true}),
                        child: const Text('Onayla'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => members.doc(d.id).delete(),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: const Text('Reddet', style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  ]),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _memberList() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: members.where('approved', isEqualTo: true).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: C.green));
        final docs = snap.data!.docs.where((d) => d.id != Session.uid).toList();
        if (docs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                Session.isParent
                    ? 'Henüz kimse yok.\nSağ üstteki kişi ekle düğmesinden aile kodunu al ve kızının tabletinde yaz.'
                    : 'Henüz kimse yok.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, color: C.grey),
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const Divider(height: 1, indent: 88),
          itemBuilder: (context, i) {
            final d = docs[i];
            final name = (d.data()['name'] as String?) ?? '?';
            final isParent = d.data()['role'] == 'parent';
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              leading: Avatar(id: d.id, name: name, size: 56),
              title: Text(name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: C.text)),
              subtitle: Text(isParent ? 'Ebeveyn' : 'Aile', style: const TextStyle(fontSize: 15, color: C.grey)),
              trailing: const Icon(Icons.chevron_right, color: C.grey),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ChatScreen(peerUid: d.id, peerName: name),
              )),
              onLongPress: Session.isParent && !isParent ? () => _removeMember(d.id, name) : null,
            );
          },
        );
      },
    );
  }
}
