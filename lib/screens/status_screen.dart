import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../dark.dart';
import '../format.dart';
import '../services/profiles.dart';
import '../services/sender.dart';
import '../session.dart';
import '../theme.dart';
import 'photo_edit.dart';

const _bgColors = [
  0xFF1DAA61, 0xFF0369A1, 0xFF7C3AED, 0xFFDB2777, 0xFFEA580C, 0xFF334155,
];

/// 24 saat görünen durumlar. Güvenlik kuralları değişmesin diye "calls" koleksiyonunda st_<kişi>_<zaman> belgeleri.
class StatusItem {
  final String id;
  final String owner;
  final String type;
  final String text;
  final String? data;
  final int bg;
  final DateTime at;
  final List<String> views;
  const StatusItem(this.id, this.owner, this.type, this.text, this.data, this.bg, this.at, this.views);

  bool get seenByMe => owner == Session.uid || views.contains(Session.uid);

  static StatusItem? from(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    final owner = m['owner'];
    if (owner is! String) return null;
    final t = m['at'];
    final at = t is Timestamp ? t.toDate() : DateTime.now();
    if (DateTime.now().difference(at) > const Duration(hours: 24)) return null;
    return StatusItem(
      d.id,
      owner,
      (m['type'] as String?) ?? 'text',
      (m['text'] as String?) ?? '',
      m['data'] as String?,
      (m['bg'] as num?)?.toInt() ?? _bgColors[0],
      at,
      (m['views'] is List) ? List<String>.from(m['views'] as List) : <String>[],
    );
  }
}

class StatusService {
  static CollectionReference<Map<String, dynamic>> get _col => Session.family.collection('calls');

  static Stream<QuerySnapshot<Map<String, dynamic>>> stream() =>
      _col.where('kind', isEqualTo: 'status').snapshots();

  static Future<void> post(Map<String, dynamic> data) async {
    await _col.doc('st_${Session.uid}_${DateTime.now().millisecondsSinceEpoch}').set({
      'kind': 'status',
      'owner': Session.uid,
      'at': FieldValue.serverTimestamp(),
      'views': <String>[],
      ...data,
    });
  }

  static Future<void> markSeen(String id) async {
    try {
      await _col.doc(id).update({'views': FieldValue.arrayUnion([Session.uid])});
    } catch (_) {}
  }

  static Future<void> delete(String id) async {
    try {
      await _col.doc(id).delete();
    } catch (_) {}
  }

  /// Süresi dolmuş kendi durumlarımı temizle.
  static void cleanup(QuerySnapshot<Map<String, dynamic>> q) {
    for (final d in q.docs) {
      final m = d.data();
      if (m['owner'] != Session.uid) continue;
      final t = m['at'];
      if (t is Timestamp && DateTime.now().difference(t.toDate()) > const Duration(hours: 25)) {
        d.reference.delete().catchError((_) {});
      }
    }
  }
}

class StatusTab extends StatefulWidget {
  const StatusTab({super.key});

  @override
  State<StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends State<StatusTab> {
  final _cleaned = <int>{};

  Future<void> _addPhoto(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, maxWidth: 2200, maxHeight: 2200, imageQuality: 92);
    if (x == null || !mounted) return;
    final bytes = await x.readAsBytes();
    final fitted = await compute(fitPhoto, bytes);
    if (fitted == null || !mounted) return;
    final ed = await Navigator.of(context).push<EditedPhoto>(
      MaterialPageRoute(builder: (_) => PhotoEditScreen(bytes: fitted)),
    );
    if (ed == null) return;
    final refit = await compute(fitPhoto, ed.bytes);
    if (refit == null) return;
    try {
      await StatusService.post({
        'type': 'image',
        'data': base64Encode(refit),
        if (ed.caption.isNotEmpty) 'text': ed.caption,
      });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Durum eklenemedi')));
    }
  }

  Future<void> _addText() async {
    final c = TextEditingController();
    var bg = _bgColors[0];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: Color(bg),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: c,
              autofocus: true,
              maxLines: 5,
              minLines: 2,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
              decoration: const InputDecoration(
                hintText: 'Bir şeyler yaz…',
                hintStyle: TextStyle(color: Colors.white70),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              for (final col in _bgColors)
                GestureDetector(
                  onTap: () => setS(() => bg = col),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Color(col),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: bg == col ? 3 : 1),
                    ),
                  ),
                ),
            ]),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('İptal', style: TextStyle(color: Colors.white))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Paylaş', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          ],
        ),
      ),
    );
    final text = c.text.trim();
    if (ok == true && text.isNotEmpty) {
      try {
        await StatusService.post({'type': 'text', 'text': text, 'bg': bg});
      } catch (_) {}
    }
  }

  void _addSheet() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Kamera'),
            onTap: () {
              Navigator.pop(ctx);
              _addPhoto(ImageSource.camera);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Galeri'),
            onTap: () {
              Navigator.pop(ctx);
              _addPhoto(ImageSource.gallery);
            },
          ),
          ListTile(
            leading: const Icon(Icons.text_fields_rounded),
            title: const Text('Metin'),
            onTap: () {
              Navigator.pop(ctx);
              _addText();
            },
          ),
        ]),
      ),
    );
  }

  void _open(List<StatusItem> items, String name) {
    var start = items.indexWhere((e) => !e.seenByMe);
    if (start < 0) start = 0;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StatusViewer(items: items, start: start, name: name),
    ));
  }

  Widget _ring(String uid, String name, bool unseen, double size) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: unseen ? C.brand : const Color(0xFFBFC7CC), width: 3),
      ),
      child: Avatar(id: uid, name: name, size: size),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: StatusService.stream(),
      builder: (context, snap) {
        if (snap.hasData && _cleaned.add(snap.data!.docs.length)) StatusService.cleanup(snap.data!);
        final all = <StatusItem>[];
        for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {
          final s = StatusItem.from(d);
          if (s != null) all.add(s);
        }
        all.sort((a, b) => a.at.compareTo(b.at));
        final byOwner = <String, List<StatusItem>>{};
        for (final s in all) {
          byOwner.putIfAbsent(s.owner, () => []).add(s);
        }
        final mine = byOwner.remove(Session.uid) ?? const <StatusItem>[];
        final others = byOwner.entries.toList()
          ..sort((a, b) => b.value.last.at.compareTo(a.value.last.at));
        final fresh = others.where((e) => e.value.any((s) => !s.seenByMe)).toList();
        final seen = others.where((e) => e.value.every((s) => s.seenByMe)).toList();

        Widget row(String uid, List<StatusItem> items) {
          final name = Profiles.nameOf(uid, 'Aile üyesi');
          return InkWell(
            onTap: () => _open(items, name),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                _ring(uid, name, items.any((s) => !s.seenByMe), 50),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    Text(Fmt.callTime(items.last.at), style: const TextStyle(fontSize: 14, color: C.grey)),
                  ]),
                ),
              ]),
            ),
          );
        }

        return ListView(padding: const EdgeInsets.only(bottom: 90), children: [
          InkWell(
            onTap: mine.isEmpty ? _addSheet : () => _open(mine, 'Durumum'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                Stack(children: [
                  mine.isEmpty
                      ? Avatar(id: Session.uid, name: Session.name, size: 56)
                      : _ring(Session.uid, Session.name, true, 50),
                  if (mine.isEmpty)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        decoration: BoxDecoration(color: C.brand, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                        child: const Icon(Icons.add, color: Colors.white, size: 18),
                      ),
                    ),
                ]),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Durumum', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    Text(mine.isEmpty ? 'Durum eklemek için dokun' : '${mine.length} durum · ${Fmt.callTime(mine.last.at)}',
                        style: const TextStyle(fontSize: 14, color: C.grey)),
                  ]),
                ),
                if (mine.isNotEmpty)
                  IconButton(icon: const Icon(Icons.add_circle_outline, color: C.brand), onPressed: _addSheet),
              ]),
            ),
          ),
          if (fresh.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Yeni güncellemeler', style: TextStyle(fontSize: 14, color: C.grey, fontWeight: FontWeight.w600)),
            ),
            for (final e in fresh) row(e.key, e.value),
          ],
          if (seen.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Görülenler', style: TextStyle(fontSize: 14, color: C.grey, fontWeight: FontWeight.w600)),
            ),
            for (final e in seen) row(e.key, e.value),
          ],
          if (fresh.isEmpty && seen.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(32, 40, 32, 0),
              child: Text('Ailenden kimse durum paylaşmadı. Durumlar 24 saat sonra kaybolur.',
                  textAlign: TextAlign.center, style: TextStyle(color: C.grey, fontSize: 15)),
            ),
        ]);
      },
    );
  }
}

/// Tam ekran durum görüntüleyici: dokununca ileri/geri, 5 saniyede otomatik geçer.
class StatusViewer extends StatefulWidget {
  final List<StatusItem> items;
  final int start;
  final String name;
  const StatusViewer({super.key, required this.items, required this.start, required this.name});

  @override
  State<StatusViewer> createState() => _StatusViewerState();
}

class _StatusViewerState extends State<StatusViewer> with SingleTickerProviderStateMixin {
  late int index = widget.start;
  late final AnimationController ctrl =
      AnimationController(vsync: this, duration: const Duration(seconds: 5))
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) _next();
        });
  final Map<String, Uint8List> _bytes = {};

  StatusItem get cur => widget.items[index];
  bool get isMine => cur.owner == Session.uid;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  void _begin() {
    if (!isMine) StatusService.markSeen(cur.id);
    ctrl.forward(from: 0);
  }

  void _next() {
    if (index + 1 >= widget.items.length) {
      if (mounted) Navigator.pop(context);
      return;
    }
    setState(() => index++);
    _begin();
  }

  void _prev() {
    if (index == 0) {
      ctrl.forward(from: 0);
      return;
    }
    setState(() => index--);
    _begin();
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  Future<void> _viewers() async {
    ctrl.stop();
    final names = cur.views.where((u) => u != Session.uid).map((u) => Profiles.nameOf(u, 'Aile üyesi')).toList();
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Görenler (${names.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (names.isEmpty) const Text('Henüz kimse görmedi.', style: TextStyle(color: C.grey)),
            for (final n in names) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(n)),
          ]),
        ),
      ),
    );
    if (mounted) ctrl.forward();
  }

  Future<void> _delete() async {
    ctrl.stop();
    await StatusService.delete(cur.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = cur;
    Widget body;
    if (s.type == 'image' && s.data != null) {
      final b = _bytes.putIfAbsent(s.id, () => base64Decode(s.data!));
      body = Stack(fit: StackFit.expand, children: [
        Image.memory(b, fit: BoxFit.contain),
        if (s.text.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 70,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(10)),
              child: Text(s.text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18)),
            ),
          ),
      ]);
    } else {
      body = Container(
        color: Color(s.bg),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(28),
        child: Text(s.text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
      );
    }
    return Unfilter(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(children: [
            Positioned.fill(child: body),
            Positioned.fill(
              child: Row(children: [
                Expanded(flex: 1, child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _prev)),
                Expanded(flex: 2, child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _next)),
              ]),
            ),
            Positioned(
              left: 8,
              right: 8,
              top: 6,
              child: Column(children: [
                Row(children: [
                  for (var i = 0; i < widget.items.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: i == index
                            ? AnimatedBuilder(
                                animation: ctrl,
                                builder: (_, __) => LinearProgressIndicator(
                                    value: ctrl.value, minHeight: 3, color: Colors.white, backgroundColor: Colors.white30),
                              )
                            : LinearProgressIndicator(
                                value: i < index ? 1 : 0, minHeight: 3, color: Colors.white, backgroundColor: Colors.white30),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.pop(context)),
                  Avatar(id: s.owner, name: widget.name, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(isMine ? 'Durumum' : widget.name,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                      Text(Fmt.callTime(s.at), style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                    ]),
                  ),
                  if (isMine) IconButton(icon: const Icon(Icons.delete_outline, color: Colors.white), onPressed: _delete),
                ]),
              ]),
            ),
            if (isMine)
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: Center(
                  child: TextButton.icon(
                    onPressed: _viewers,
                    icon: const Icon(Icons.visibility_outlined, color: Colors.white),
                    label: Text('${s.views.where((u) => u != Session.uid).length}',
                        style: const TextStyle(color: Colors.white, fontSize: 16)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
