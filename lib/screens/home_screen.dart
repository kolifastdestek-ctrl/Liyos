import 'dart:async';
import 'dart:convert';

import '../services/updater.dart';
import '../services/app_lock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/share_intake.dart';
import '../services/sender.dart';
import 'pick_chat.dart';
import 'package:flutter/foundation.dart' show compute;
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../format.dart';
import '../services/prefs.dart';
import 'status_screen.dart';
import '../services/call_service.dart';
import '../services/chat_state.dart';
import '../services/profiles.dart';
import '../services/push.dart';
import '../session.dart';
import '../theme.dart';
import 'call_screen.dart';
import 'chat_screen.dart';
import 'incoming_call_screen.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';

typedef MemberDoc = QueryDocumentSnapshot<Map<String, dynamic>>;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  StreamSubscription? callSub;
  StreamSubscription? selfSub;
  StreamSubscription? membersSub;
  Timer? presenceTimer;
  bool foreground = true;
  final Set<String> shownCalls = {};
  final searchCtrl = TextEditingController();
  Set<String> pinned = {};
  Timer? searchTimer;
  List<_Hit> hits = [];
  String hitsFor = '';
  bool hitsBusy = false;
  String? familyCode;
  List<MemberDoc>? people; // onaylı üyeler (ben hariç)
  int tab = 0;

  CollectionReference<Map<String, dynamic>> get members => Session.family.collection('members');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Profiles.I.addListener(_profilesChanged);
    Profiles.I.start();
    Push.init();
    unawaited(Updater.checkQuiet());
    unawaited(CallService.warmUp());
    _loadPinned();
    ShareIntake.onArrived(_checkShared);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkShared());
    ChatState.presence(true);
    presenceTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (foreground) ChatState.presence(true);
    });
    _listenCalls();
    _watchSelf();
    membersSub = members.where('approved', isEqualTo: true).snapshots().listen((q) {
      if (!mounted) return;
      setState(() => people = q.docs.where((d) => d.id != Session.uid).toList());
    }, onError: (_) {
      if (mounted) setState(() => people = []);
    });
    searchCtrl.addListener(() {
      setState(() {});
      searchTimer?.cancel();
      final q = searchCtrl.text.trim().toLowerCase();
      if (q.length < 2) {
        hits = [];
        hitsFor = '';
        return;
      }
      searchTimer = Timer(const Duration(milliseconds: 400), () => _searchMessages(q));
    });
    if (Session.isParent) _loadCode();
  }

  void _profilesChanged() {
    if (mounted) setState(() {});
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
            DateTime.now().difference(created.toDate()) > const Duration(minutes: 3)) {
          continue; // eski, cevapsız kalmış arama
        }
        shownCalls.add(ch.doc.id);
        final from = d['from'] as String? ?? '';
        // İkimiz aynı anda birbirimizi aradıysak: kimliği büyük olan kendi aramasını bırakıp gelen aramayı gösterir.
        if (CallService.ringingTo == from && Session.uid.compareTo(from) > 0 && CallService.cancelRinging != null) {
          CallService.cancelRinging!();
        } else if (CallService.active > 0) {
          // Başka bir görüşmedeyim: arayana "meşgul" bildir.
          ch.doc.reference.update({'status': 'rejected', 'busy': true}).catchError((_) {});
          continue;
        }
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => IncomingCallScreen(
            callId: ch.doc.id,
            fromUid: d['from'] as String,
            fromName: Profiles.nameOf(d['from'] as String, (d['fromName'] as String?) ?? 'Aile'),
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    ChatState.presence(foreground);
    if (foreground) _checkShared();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Profiles.I.removeListener(_profilesChanged);
    Profiles.I.stop();
    ChatState.presence(false);
    presenceTimer?.cancel();
    callSub?.cancel();
    selfSub?.cancel();
    membersSub?.cancel();
    searchTimer?.cancel();
    searchCtrl.dispose();
    super.dispose();
  }

  // ───────────────────────── yardımcılar

  String _nameOf(String uid, [String? fallback]) {
    for (final d in people ?? const <MemberDoc>[]) {
      if (d.id == uid) return Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?');
    }
    return fallback ?? 'Aile üyesi';
  }

  String _roleText(MemberDoc d) {
    switch (d.data()['role']) {
      case 'parent':
        return 'Ebeveyn';
      case 'adult':
        return 'Aile';
      default:
        return 'Çocuk';
    }
  }

  Future<void> _loadPinned() async {
    final p = await SharedPreferences.getInstance();
    final l = p.getStringList('pinned_chats');
    if (l != null && mounted) setState(() => pinned = l.toSet());
  }

  Future<void> _togglePin(String uid) async {
    final next = {...pinned};
    if (!next.add(uid)) next.remove(uid);
    setState(() => pinned = next);
    final p = await SharedPreferences.getInstance();
    await p.setStringList('pinned_chats', next.toList());
  }

  void _tileMenu(MemberDoc d, String name) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: Icon(pinned.contains(d.id) ? Icons.push_pin_outlined : Icons.push_pin_rounded),
            title: Text(pinned.contains(d.id) ? 'Sabitlemeyi kaldır' : 'Sohbeti sabitle'),
            onTap: () {
              Navigator.pop(ctx);
              _togglePin(d.id);
            },
          ),
          if (Session.isParent && d.data()['role'] != 'parent')
            ListTile(
              leading: const Icon(Icons.person_remove_outlined, color: C.red),
              title: const Text('Aileden çıkar', style: TextStyle(color: C.red)),
              onTap: () {
                Navigator.pop(ctx);
                _removeMember(d.id, name);
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _toggleLock() async {
    if (!await AppLock.supported()) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Telefonda ekran kilidi (PIN, desen veya parmak izi) tanımlı değil')));
      return;
    }
    if (!await AppLock.authenticate()) return;
    await AppLock.setEnabled(!AppLock.enabled);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLock.enabled ? 'Uygulama kilidi açıldı' : 'Uygulama kilidi kapatıldı')));
    }
  }

  bool _sharing = false;

  Future<void> _checkShared() async {
    if (_sharing) return;
    final r = await ShareIntake.take();
    if (r == null || !mounted) return;
    final files = ((r['files'] as List?) ?? const []).map((e) => e.toString()).toList();
    final text = ((r['text'] as String?) ?? '').trim();
    if (files.isEmpty && text.isEmpty) return;
    _sharing = true;
    try {
      final t = await pickChatTarget(context, title: 'Liyos\'ta kime gönderilsin?');
      if (t == null || !mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gönderiliyor…')));
      for (final path in files) {
        try {
          final bytes = await File(path).readAsBytes();
          final fitted = await compute(fitPhoto, bytes);
          if (fitted == null) continue;
          await Sender.send(t.uid, t.group, {'type': 'image', 'data': base64Encode(fitted)});
        } catch (_) {}
      }
      if (text.isNotEmpty) {
        await Sender.send(t.uid, t.group, {'type': 'text', 'text': text});
      }
      if (!mounted) return;
      if (t.group) {
        await _openGroup();
      } else {
        await _openChat(t.uid, t.name, '');
      }
    } finally {
      _sharing = false;
    }
  }

  Future<void> _openChat(String uid, String name, String subtitle) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatScreen(peerUid: uid, peerName: name, peerSubtitle: subtitle),
    ));
    if (mounted) setState(() {}); // okunmamış rozetlerini yenile
  }

  Future<void> _openGroup() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const ChatScreen(peerUid: 'aile', peerName: 'Aile grubu', group: true),
    ));
    if (mounted) setState(() {});
  }

  void _call(String uid, String name, bool video) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CallScreen(
        callId: CallService.newCallId(),
        isCaller: true,
        video: video,
        peerUid: uid,
        peerName: name,
      ),
    ));
  }

  void _showCode() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Aile kodu', style: TextStyle(fontWeight: FontWeight.w600)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Yeni cihazda Liyos\'u aç, "Aileye katıl" de ve bu kodu yaz:',
              style: TextStyle(fontSize: 15, color: C.grey)),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            decoration: BoxDecoration(color: C.navPill, borderRadius: BorderRadius.circular(16)),
            child: SelectableText(familyCode ?? '…',
                style: const TextStyle(
                    fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: 8, color: C.greenDark)),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () {
              if (familyCode != null) Clipboard.setData(ClipboardData(text: familyCode!));
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kod kopyalandı')));
            },
            child: const Text('Kopyala'),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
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

  void _manageMembers() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const _SheetHandle(),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Aile üyeleri', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ),
          ),
          ListTile(
            leading: const CircleAvatar(
                radius: 24, backgroundColor: C.brand, child: Icon(Icons.person_add_alt_1, color: Colors.white)),
            title: const Text('Yeni kişi ekle', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
            subtitle: const Text('Aile kodunu göster'),
            onTap: () {
              Navigator.pop(ctx);
              _showCode();
            },
          ),
          for (final d in people ?? const <MemberDoc>[])
            ListTile(
              leading: Avatar(id: d.id, name: Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), size: 48),
              title: Text(Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), style: const TextStyle(fontSize: 17)),
              subtitle: Text(_roleText(d)),
              trailing: d.data()['role'] == 'parent'
                  ? null
                  : TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _removeMember(d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'));
                      },
                      child: const Text('Çıkar', style: TextStyle(color: C.red)),
                    ),
            ),
          const SizedBox(height: 12),
        ]),
      ),
    );
  }

  void _pickMember({required bool forCall}) {
    final list = people ?? const <MemberDoc>[];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(shrinkWrap: true, children: [
            const _SheetHandle(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(forCall ? 'Arama yap' : 'Yeni sohbet',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Henüz ailede başka kimse yok.', style: TextStyle(color: C.grey, fontSize: 16)),
              ),
            for (final d in list)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                leading: Avatar(id: d.id, name: Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), size: 48),
                title: Text(Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                subtitle: Text(_roleText(d)),
                trailing: forCall
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          icon: const Icon(Icons.call_outlined, color: C.green),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _call(d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), false);
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.videocam_outlined, color: C.green),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _call(d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), true);
                          },
                        ),
                      ])
                    : null,
                onTap: forCall
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _openChat(d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), _roleText(d));
                      },
              ),
            const SizedBox(height: 12),
          ]),
        ),
      ),
    );
  }

  Future<void> _about() async {
    final ver = await Updater.currentVersion();
    if (!mounted) return;
    String? result;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          icon: const Icon(Icons.favorite, color: C.brand, size: 36),
          title: const Text('Liyos'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Sadece aile için mesajlaşma ve arama.\n\n'
              'Adın: ${Profiles.nameOf(Session.uid, Session.name)}\n'
              'Rol: ${Session.isParent ? 'Ebeveyn' : (Session.role == 'adult' ? 'Aile' : 'Çocuk')}\n'
              'Sürüm: ${ver > 1 ? '1.0.$ver' : 'eski kurulum'}',
              style: const TextStyle(fontSize: 15),
            ),
            if (result != null) Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(result!, style: const TextStyle(color: C.brand, fontSize: 14)),
            ),
          ]),
          actions: [
            TextButton(
              onPressed: () async {
                setD(() => result = 'Kontrol ediliyor…');
                final r = await Updater.checkAndInstall(manual: true);
                setD(() => result = r);
              },
              child: const Text('Güncellemeyi kontrol et'),
            ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tamam')),
          ],
        ),
      ),
    );
  }

  // ───────────────────────── ekran

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          tab == 0 ? 'Liyos' : (tab == 1 ? 'Aramalar' : 'Durum'),
          style: TextStyle(
            color: tab == 0 ? C.brand : C.text,
            fontSize: tab == 0 ? 26 : 22,
            fontWeight: tab == 0 ? FontWeight.w700 : FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          if (Session.isParent)
            IconButton(
              tooltip: 'Kişi ekle',
              icon: const Icon(Icons.person_add_alt_1_outlined),
              onPressed: _showCode,
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'code') _showCode();
              if (v == 'members') _manageMembers();
              if (v == 'about') _about();
              if (v == 'lock') _toggleLock();
              if (v == 'dark') Prefs.setDark(!Prefs.dark.value);
              if (v == 'profile') {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
              }
            },
            itemBuilder: (_) => [
              if (Session.isParent) const PopupMenuItem(value: 'code', child: Text('Aile kodu')),
              if (Session.isParent) const PopupMenuItem(value: 'members', child: Text('Aile üyeleri')),
              const PopupMenuItem(value: 'profile', child: Text('Profilim')),
              PopupMenuItem(value: 'lock', child: Text(AppLock.enabled ? 'Uygulama kilidini kapat' : 'Uygulama kilidi')),
              PopupMenuItem(value: 'dark', child: Text(Prefs.dark.value ? 'Açık tema' : 'Koyu tema')),
              const PopupMenuItem(value: 'about', child: Text('Uygulama hakkında')),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        ValueListenableBuilder<String?>(
          valueListenable: Updater.status,
          builder: (_, st, __) => st == null
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  color: C.brand,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                    const SizedBox(width: 12),
                    Text(st, style: const TextStyle(color: Colors.white, fontSize: 14)),
                  ]),
                ),
        ),
        ValueListenableBuilder<int?>(
          valueListenable: Updater.available,
          builder: (_, v, __) => v == null
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  color: const Color(0xFFE7F6EC),
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                  child: Row(children: [
                    const Icon(Icons.system_update_rounded, color: C.greenDark, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Yeni sürüm var (1.0.$v)', style: const TextStyle(fontSize: 14))),
                    TextButton(onPressed: Updater.later, child: const Text('Sonra')),
                    TextButton(
                      onPressed: () async {
                        final r = await Updater.checkAndInstall();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r)));
                        }
                      },
                      child: const Text('Güncelle', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
        ),
        Expanded(child: tab == 0 ? _chats() : (tab == 1 ? _calls() : const StatusTab())),
      ]),
      floatingActionButton: tab == 2 ? null : FloatingActionButton(
        onPressed: () => _pickMember(forCall: tab == 1),
        backgroundColor: C.brand,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Icon(tab == 0 ? Icons.add_comment_rounded : Icons.add_ic_call_rounded),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.divider))),
        child: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          indicatorColor: C.navPill,
          height: 70,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.chat_outlined),
              selectedIcon: Icon(Icons.chat, color: C.greenDark),
              label: 'Sohbetler',
            ),
            NavigationDestination(
              icon: Icon(Icons.call_outlined),
              selectedIcon: Icon(Icons.call, color: C.greenDark),
              label: 'Aramalar',
            ),
            NavigationDestination(
              icon: Icon(Icons.donut_large_outlined),
              selectedIcon: Icon(Icons.donut_large, color: C.greenDark),
              label: 'Durum',
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchBox() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: TextField(
        controller: searchCtrl,
        style: const TextStyle(fontSize: 16),
        decoration: InputDecoration(
          hintText: 'Ara',
          hintStyle: const TextStyle(color: C.grey),
          prefixIcon: const Icon(Icons.search, color: C.grey),
          suffixIcon: searchCtrl.text.isEmpty
              ? null
              : IconButton(icon: const Icon(Icons.close, color: C.grey), onPressed: searchCtrl.clear),
          filled: true,
          fillColor: C.panel,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide.none),
        ),
      ),
    );
  }

  Future<void> _searchMessages(String q) async {
    if (!mounted) return;
    setState(() => hitsBusy = true);
    final found = <_Hit>[];
    try {
      final targets = <List<String>>[
        ['aile', 'Aile grubu', '1'],
        for (final d in (people ?? const <MemberDoc>[]))
          [d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), '0'],
      ];
      for (final t in targets) {
        final group = t[2] == '1';
        final col = group
            ? Session.family.collection('calls').doc('aile').collection('msgs')
            : Session.family.collection('chats').doc(Session.chatIdWith(t[0])).collection('messages');
        final snap = await col.orderBy('createdAt', descending: true).limit(400).get();
        for (final doc in snap.docs) {
          final m = doc.data();
          final type = m['type'];
          if (type != 'text' && type != 'image') continue;
          final text = (m['text'] as String?) ?? '';
          if (text.isEmpty || !text.toLowerCase().contains(q)) continue;
          final ts = m['createdAt'];
          found.add(_Hit(t[0], t[1], group, text, ts is Timestamp ? ts.toDate() : null));
        }
      }
      found.sort((a, b) => (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
    } catch (_) {}
    if (!mounted || searchCtrl.text.trim().toLowerCase() != q) return;
    setState(() {
      hits = found.take(60).toList();
      hitsFor = q;
      hitsBusy = false;
    });
  }

  Widget _hitTile(_Hit h, String q) {
    final lower = h.text.toLowerCase();
    final i = lower.indexOf(q);
    final start = (i - 25).clamp(0, h.text.length);
    var snippet = h.text.substring(start);
    if (snippet.length > 90) snippet = '${snippet.substring(0, 90)}…';
    if (start > 0) snippet = '…$snippet';
    final d = h.time;
    final date = d == null ? '' : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    return ListTile(
      leading: h.group ? const GroupAvatar(size: 44) : Avatar(id: h.uid, name: h.name, size: 44),
      title: Row(children: [
        Expanded(child: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
        Text(date, style: const TextStyle(color: C.grey, fontSize: 12)),
      ]),
      subtitle: Text(snippet, maxLines: 2, overflow: TextOverflow.ellipsis),
      onTap: () => h.group ? _openGroup() : _openChat(h.uid, h.name, ''),
    );
  }

  Widget _chats() {
    final q = searchCtrl.text.trim().toLowerCase();
    final base = (people ?? const <MemberDoc>[])
        .where((d) => q.isEmpty || ((d.data()['name'] as String?) ?? '').toLowerCase().contains(q))
        .toList();
    final list = [...base.where((d) => pinned.contains(d.id)), ...base.where((d) => !pinned.contains(d.id))];
    return ListView(
      padding: const EdgeInsets.only(bottom: 90),
      children: [
        _searchBox(),
        if (Session.isParent) _requests(),
        if (people != null && people!.isNotEmpty && q.isEmpty)
          _ChatTile(
            key: const ValueKey('aile-grubu'),
            peerUid: 'aile',
            peerName: 'Aile grubu',
            group: true,
            onTap: _openGroup,
          ),
        if (people == null)
          const Padding(
            padding: EdgeInsets.only(top: 80),
            child: Center(child: CircularProgressIndicator(color: C.brand)),
          )
        else if (people!.isEmpty)
          _empty(
            Icons.family_restroom_rounded,
            'Henüz kimse yok',
            Session.isParent
                ? 'Sağ üstteki kişi ekle düğmesinden aile kodunu al ve kızının tabletinde yaz.'
                : 'Ebeveynin seni onayladığında aile burada görünecek.',
          )
        else if (list.isEmpty)
          const SizedBox.shrink()
        else
          for (final d in list)
            _ChatTile(
              key: ValueKey(d.id),
              peerUid: d.id,
              peerName: Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'),
              onTap: () => _openChat(d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), _roleText(d)),
              onLongPress: () => _tileMenu(d, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?')),
            ),
        if (q.length >= 2 && people != null) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 18, 16, 4),
            child: Text('Mesajlar', style: TextStyle(color: C.brand, fontWeight: FontWeight.w700)),
          ),
          if (hitsBusy && hitsFor != q)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: C.brand))),
            )
          else if (hits.isEmpty && hitsFor == q)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text('Bu kelimeyi içeren mesaj yok.', style: TextStyle(color: C.grey)),
            )
          else
            for (final h in hits) _hitTile(h, q),
        ],
        if (people != null && people!.isNotEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.lock_outline, size: 14, color: C.grey),
              SizedBox(width: 6),
              Flexible(
                child: Text('Sadece ebeveynin onayladığı aile üyeleri',
                    style: TextStyle(color: C.grey, fontSize: 13)),
              ),
            ]),
          ),
      ],
    );
  }

  Widget _empty(IconData icon, String title, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 60, 32, 20),
      child: Column(children: [
        Container(
          width: 96,
          height: 96,
          decoration: const BoxDecoration(color: C.navPill, shape: BoxShape.circle),
          child: Icon(icon, size: 48, color: C.green),
        ),
        const SizedBox(height: 20),
        Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: C.text)),
        const SizedBox(height: 8),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: C.grey, height: 1.4)),
      ]),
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
            final name = Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?');
            final role = d.data()['role'] == 'adult' ? 'yetişkin' : 'çocuk';
            return Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF2FCEF),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFBDEBC4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Avatar(id: d.id, name: name, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text('Aileye katılmak istiyor ($role)',
                            style: const TextStyle(fontSize: 14, color: C.grey)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => members.doc(d.id).update({'approved': true}),
                        style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                        child: const Text('Onayla'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        onPressed: () => members.doc(d.id).delete(),
                        style: TextButton.styleFrom(
                          foregroundColor: C.red,
                          minimumSize: const Size.fromHeight(44),
                          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                        ),
                        child: const Text('Reddet'),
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

  Widget _calls() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: CallService.calls
          .where(Filter.or(
            Filter('from', isEqualTo: Session.uid),
            Filter('to', isEqualTo: Session.uid),
          ))
          .limit(100)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return ListView(children: [
            _empty(Icons.call_outlined, 'Aramalar yüklenemedi', 'İnternet bağlantını kontrol et.'),
          ]);
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: C.brand));
        final docs = snap.data!.docs.toList()
          ..sort((a, b) {
            final ta = a.data()['createdAt'];
            final tb = b.data()['createdAt'];
            final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
            final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
            return mb.compareTo(ma);
          });
        if (docs.isEmpty) {
          return ListView(children: [
            _empty(Icons.call_outlined, 'Henüz arama yok',
                'Aşağıdaki yeşil düğmeye basarak aileden birini sesli ya da görüntülü arayabilirsin.'),
          ]);
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 90),
          itemCount: docs.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 6),
                child: Text('Son aramalar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              );
            }
            final d = docs[i - 1].data();
            final outgoing = d['from'] == Session.uid;
            final peer = outgoing ? (d['to'] as String? ?? '') : (d['from'] as String? ?? '');
            final name = _nameOf(peer, outgoing ? null : d['fromName'] as String?);
            final missed = !outgoing && d['answered'] != true;
            final video = d['video'] == true;
            final ts = d['createdAt'];
            final when = ts is Timestamp ? Fmt.callTime(ts.toDate()) : '';
            return InkWell(
              onTap: () => _call(peer, name, video),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  Avatar(id: peer, name: name, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w500, color: missed ? C.red : C.text)),
                      const SizedBox(height: 3),
                      Row(children: [
                        Icon(outgoing ? Icons.call_made : Icons.call_received,
                            size: 16, color: missed ? C.red : C.brand),
                        const SizedBox(width: 4),
                        Text(when, style: const TextStyle(fontSize: 14, color: C.grey)),
                      ]),
                    ]),
                  ),
                  Icon(video ? Icons.videocam_outlined : Icons.call_outlined, color: C.text),
                ]),
              ),
            );
          },
        );
      },
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 10),
        width: 36,
        height: 4,
        decoration: BoxDecoration(color: const Color(0xFFD1D7DB), borderRadius: BorderRadius.circular(2)),
      ),
    );
  }
}

/// Sohbet listesindeki satır: son mesaj, tik, saat ve okunmamış rozeti.
class _ChatTile extends StatefulWidget {
  final String peerUid;
  final String peerName;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool group;
  const _ChatTile({
    super.key,
    required this.peerUid,
    required this.peerName,
    required this.onTap,
    this.onLongPress,
    this.group = false,
  });

  @override
  State<_ChatTile> createState() => _ChatTileState();
}

class _ChatTileState extends State<_ChatTile> {
  late final String chatId = widget.group ? 'aile' : Session.chatIdWith(widget.peerUid);
  late final Stream<QuerySnapshot<Map<String, dynamic>>> msgStream = (widget.group
          ? Session.family.collection('calls').doc('aile').collection('msgs')
          : Session.family.collection('chats').doc(chatId).collection('messages'))
      .orderBy('createdAt', descending: true)
      .limit(40)
      .snapshots();
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> stateStream = ChatState.chatRef(chatId).snapshots();
  int deliveredMarked = 0;
  int readInit = 0;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: stateStream,
      builder: (context, stateSnap) {
        final sd = stateSnap.data?.data() ?? <String, dynamic>{};
        final stateLoaded = stateSnap.hasData;
        final haveMyRead = sd.containsKey('read_${Session.uid}');
        final myRead = ChatState.ms(sd['read_${Session.uid}']);
        final myDeliv = ChatState.ms(sd['deliv_${Session.uid}']);
        final peerRead = ChatState.ms(sd['read_${widget.peerUid}']);
        final peerDeliv = ChatState.ms(sd['deliv_${widget.peerUid}']);
        final typingAt = ChatState.time(sd['typing_${widget.peerUid}']);
        final typingNow = !widget.group && typingAt != null && DateTime.now().difference(typingAt).inSeconds < 6;

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: msgStream,
          builder: (context, snap) {
            final docs = snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[];
            final revoked = <String>{};
            for (final d in docs) {
              final m = d.data();
              if (m['type'] == 'revoke' && m['target'] is String) revoked.add(m['target'] as String);
            }
            final shown =
                docs
                    .where((d) =>
                        d.data()['type'] != 'reaction' &&
                        d.data()['type'] != 'revoke' &&
                        d.data()['type'] != 'edit')
                    .toList();
            final lastDoc = shown.isEmpty ? null : shown.first;
            final last = lastDoc?.data();

            // Karşıdan gelen en yeni mesajın sunucu zamanı
            var newestPeer = 0;
            for (final d in docs) {
              final m = d.data();
              final t = m['createdAt'];
              if ((widget.group ? m['from'] != Session.uid : m['from'] == widget.peerUid) && t is Timestamp) {
                newestPeer = t.millisecondsSinceEpoch;
                break;
              }
            }

            var unread = 0;
            if (stateLoaded && newestPeer > 0) {
              if (!haveMyRead) {
                // İlk geçiş: eski mesajlar okunmuş sayılsın
                if (readInit < newestPeer) {
                  readInit = newestPeer;
                  WidgetsBinding.instance.addPostFrameCallback((_) => ChatState.markRead(chatId, newestPeer));
                }
              } else {
                for (final d in shown) {
                  final m = d.data();
                  final t = m['createdAt'];
                  final fromOther = widget.group ? m['from'] != Session.uid : m['from'] == widget.peerUid;
                  if (fromOther && t is Timestamp && t.millisecondsSinceEpoch > myRead) unread++;
                }
                if (newestPeer > myDeliv && newestPeer > deliveredMarked) {
                  deliveredMarked = newestPeer;
                  WidgetsBinding.instance.addPostFrameCallback((_) => ChatState.markDelivered(chatId, newestPeer));
                }
              }
            }

            final ts = last?['createdAt'];
            final lastMs = ts is Timestamp ? ts.millisecondsSinceEpoch : 0;
            final time = ts is Timestamp ? Fmt.listTime(ts.toDate()) : '';
            final mine = last?['from'] == Session.uid;
            final ticks = (lastDoc != null && lastDoc.metadata.hasPendingWrites) || lastMs == 0
                ? 0
                : (widget.group ? 1 : (lastMs <= peerRead ? 3 : (lastMs <= peerDeliv ? 2 : 1)));

            IconData? kindIcon;
            String preview;
            final isRevoked = lastDoc != null && revoked.contains(lastDoc.id);
            switch (isRevoked ? 'revoked' : last?['type']) {
              case 'revoked':
                kindIcon = Icons.block;
                preview = 'Bu mesaj silindi';
                break;
              case null:
                preview = 'Sohbeti başlatmak için dokun';
                break;
              case 'image':
                kindIcon = Icons.photo_camera;
                final cap = (last!['text'] as String?) ?? '';
                preview = cap.isEmpty ? 'Fotoğraf' : cap;
                break;
              case 'voice':
                kindIcon = Icons.mic;
                preview = 'Sesli mesaj (${Fmt.secs((last!['seconds'] as num?)?.toInt() ?? 0)})';
                break;
              case 'video':
                kindIcon = Icons.videocam;
                preview = 'Video';
                break;
              case 'file':
                kindIcon = Icons.insert_drive_file;
                preview = (last!['name'] as String?) ?? 'Belge';
                break;
              case 'location':
                kindIcon = Icons.location_on;
                preview = 'Konum';
                break;
              case 'sticker':
                preview = '${(last!['text'] as String?) ?? ''} Çıkartma';
                break;
              default:
                preview = (last!['text'] as String?) ?? '';
            }
            if (widget.group && last != null && !mine && !isRevoked) {
              final who = Profiles.nameOf((last['from'] as String?) ?? '', 'Biri');
              preview = '$who: $preview';
            }

            return InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  widget.group
                      ? const GroupAvatar(size: 54)
                      : Avatar(id: widget.peerUid, name: widget.peerName, size: 54),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                              (widget.group || widget.peerUid == Session.uid)
                                  ? widget.peerName
                                  : Profiles.nameOf(widget.peerUid, widget.peerName),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: C.text)),
                        ),
                        const SizedBox(width: 8),
                        Text(time,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: unread > 0 ? C.brand : C.grey,
                              fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.w400,
                            )),
                      ]),
                      const SizedBox(height: 3),
                      Row(children: [
                        if (typingNow)
                          const Expanded(
                            child: Text('yazıyor…',
                                maxLines: 1,
                                style: TextStyle(fontSize: 15, color: C.brand, fontWeight: FontWeight.w500)),
                          )
                        else ...[
                          if (mine && last != null) ...[
                            Icon(ticks == 0 ? Icons.schedule : (ticks == 1 ? Icons.done : Icons.done_all),
                                size: 17, color: ticks == 3 ? const Color(0xFF53BDEB) : C.tick),
                            const SizedBox(width: 3),
                          ],
                          if (kindIcon != null) ...[
                            Icon(kindIcon, size: 16, color: C.grey),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: unread > 0 ? C.text : C.grey,
                                  fontWeight: unread > 0 ? FontWeight.w500 : FontWeight.w400,
                                )),
                          ),
                        ],
                        if (unread > 0)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            constraints: const BoxConstraints(minWidth: 22),
                            height: 22,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: C.brand, borderRadius: BorderRadius.circular(11)),
                            child: Text(unread > 29 ? '29+' : '$unread',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                      ]),
                    ]),
                  ),
                ]),
              ),
            );
          },
        );
      },
    );
  }
}


class _Hit {
  final String uid;
  final String name;
  final bool group;
  final String text;
  final DateTime? time;
  _Hit(this.uid, this.name, this.group, this.text, this.time);
}
