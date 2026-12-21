import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../dark.dart';
import '../format.dart';
import '../services/blobs.dart';
import '../services/native_loc.dart';
import '../services/prefs.dart';
import 'chat_extras.dart';
import 'photo_edit.dart';
import '../services/call_service.dart';
import '../services/chat_state.dart';
import '../services/profiles.dart';
import '../services/push.dart';
import '../services/sender.dart';
import 'pick_chat.dart';
import '../session.dart';
import '../theme.dart';
import 'call_screen.dart';

const _emojiSet =
    '😀😃😄😁😆😅😂🤣😊😇🙂😉😍🥰😘😗😋😛😜🤪🤗🤭🤔😐😏😴😷🤒🥳😎🤓😕😟😢😭😤😡🥺😱😨🤯'
    '👍👎👏🙌🙏💪👋✌️🤞🤟❤️🧡💛💚💙💜🖤💔💕💖💗🌹🌸🌞⭐✨🌈☁️🎈🎉🎁🎂🍕🍔🍟🍦🍪🍎🍌🍓'
    '🐶🐱🐰🐼🦄🐥🐢🦋⚽🎮🎵📷🏠🚗✈️';

const _reactionSet = ['❤️', '😂', '😮', '😢', '👍', '🙏'];

const _tickBlue = Color(0xFF53BDEB);

String _previewOf(Map<String, dynamic> m) => previewOfMessage(m);

const _stickerSet = [
  '😂', '🥰', '😍', '😎', '🤩', '😭', '😡', '🥳', '😴', '🤗', '🙈', '🙏',
  '👍', '👏', '💪', '❤️', '💔', '🔥', '⭐', '🌈', '🎉', '🎂', '🎁', '🍕',
  '🐶', '🐱', '🐼', '🦄', '🐥', '🐢', '🦋', '🌸', '☀️', '🌙', '⚽', '🎮',
];

class ChatScreen extends StatefulWidget {
  final String peerUid;
  final String peerName;
  final String peerSubtitle;
  final bool group;
  const ChatScreen({
    super.key,
    required this.peerUid,
    required this.peerName,
    this.peerSubtitle = 'Liyos ailesi',
    this.group = false,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final textCtrl = TextEditingController();
  final focus = FocusNode();
  final recorder = AudioRecorder();
  late final String chatId = widget.group ? 'aile' : Session.chatIdWith(widget.peerUid);
  late final CollectionReference<Map<String, dynamic>> messages = widget.group
      ? Session.family.collection('calls').doc('aile').collection('msgs')
      : Session.family.collection('chats').doc(chatId).collection('messages');
  late final Stream<QuerySnapshot<Map<String, dynamic>>> stream =
      messages.orderBy('createdAt', descending: true).limit(200).snapshots();

  StreamSubscription? stateSub;
  StreamSubscription? presSub;
  Timer? uiTimer;
  Timer? recordTimer;

  bool recording = false;
  bool sending = false;
  double? upProgress;
  bool searching = false;
  bool starOnly = false;
  String query = '';
  bool stickerTab = false;
  final searchCtrl = TextEditingController();
  bool showEmoji = false;
  bool foreground = true;
  int recordSeconds = 0;
  static const maxRecordSeconds = 60;

  int peerRead = 0;
  int peerDeliv = 0;
  int myRead = 0;
  int lastMarked = 0;
  DateTime? peerTyping;
  DateTime? peerSeen;
  bool peerOnline = false;
  DateTime? lastTypingSent;

  Set<String> hidden = {};
  List<String> groupOthers = [];
  int groupRead = 0;
  int groupDeliv = 0;
  StreamSubscription? profSub;
  Map<String, dynamic>? replyTo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    textCtrl.addListener(_onTextChanged);
    stateSub = ChatState.chatRef(chatId).snapshots().listen((s) {
      if (!mounted) return;
      final d = s.data() ?? <String, dynamic>{};
      setState(() {
        peerRead = ChatState.ms(d['read_${widget.peerUid}']);
        peerDeliv = ChatState.ms(d['deliv_${widget.peerUid}']);
        myRead = ChatState.ms(d['read_${Session.uid}']);
        peerTyping = ChatState.time(d['typing_${widget.peerUid}']);
        if (widget.group && groupOthers.isNotEmpty) {
          int? r;
          int? dl;
          for (final u in groupOthers) {
            final a = ChatState.ms(d['read_$u']);
            final b = ChatState.ms(d['deliv_$u']);
            r = r == null ? a : (a < r ? a : r);
            dl = dl == null ? b : (b < dl ? b : dl);
          }
          groupRead = r ?? 0;
          groupDeliv = dl ?? 0;
        }
      });
    }, onError: (_) {});
    presSub = ChatState.presenceRef(widget.peerUid).snapshots().listen((s) {
      if (!mounted) return;
      final d = s.data();
      setState(() {
        peerSeen = ChatState.time(d?['seen']);
        peerOnline = d?['online'] == true;
      });
    }, onError: (_) {});
    uiTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
    _loadHidden();
    Profiles.I.addListener(_profChanged);
    if (widget.group) _loadGroupMembers();
  }

  void _profChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadGroupMembers() async {
    try {
      final q = await Session.family.collection('members').where('approved', isEqualTo: true).get();
      if (!mounted) return;
      setState(() => groupOthers = q.docs.where((d) => d.id != Session.uid).map((d) => d.id).toList());
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Profiles.I.removeListener(_profChanged);
    ChatState.setTyping(chatId, false);
    stateSub?.cancel();
    presSub?.cancel();
    uiTimer?.cancel();
    recordTimer?.cancel();
    recorder.dispose();
    textCtrl.dispose();
    searchCtrl.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (mounted) setState(() {});
  }

  Future<void> _loadHidden() async {
    final p = await SharedPreferences.getInstance();
    final l = p.getStringList('hidden_$chatId');
    if (l != null && mounted) setState(() => hidden = l.toSet());
  }

  Future<void> _hide(String id) async {
    setState(() => hidden = {...hidden, id});
    final p = await SharedPreferences.getInstance();
    await p.setStringList('hidden_$chatId', hidden.toList());
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
    final has = textCtrl.text.trim().isNotEmpty;
    final now = DateTime.now();
    if (has && (lastTypingSent == null || now.difference(lastTypingSent!).inSeconds >= 3)) {
      lastTypingSent = now;
      ChatState.setTyping(chatId, true);
    } else if (!has && lastTypingSent != null) {
      lastTypingSent = null;
      ChatState.setTyping(chatId, false);
    }
  }

  // ───────────────────────── gönderme

  Future<void> _send(Map<String, dynamic> data) async {
    final r = replyTo;
    if (r != null && mounted) setState(() => replyTo = null);
    lastTypingSent = null;
    ChatState.setTyping(chatId, false);
    await messages.add({
      ...data,
      if (r != null) 'replyTo': r,
      'from': Session.uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final preview = _previewOf(data);
    if (widget.group) {
      unawaited(Push.group(preview));
    } else if (widget.peerUid != Session.uid) {
      unawaited(Push.message(widget.peerUid, preview));
    }
  }

  Future<void> _edit(String targetId, String text) async {
    try {
      await messages.add({
        'type': 'edit',
        'target': targetId,
        'text': text,
        'from': Session.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      _toast('Düzenlenemedi');
    }
  }

  Future<void> _editDialog(String id, String current) async {
    final c = TextEditingController(text: current);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mesajı düzenle'),
        content: TextField(controller: c, autofocus: true, minLines: 1, maxLines: 6),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Kaydet')),
        ],
      ),
    );
    if (v != null && v.isNotEmpty && v != current) await _edit(id, v);
  }

  Future<void> _revoke(String targetId) async {
    try {
      await messages.add({
        'type': 'revoke',
        'target': targetId,
        'from': Session.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      _toast('Silinemedi');
    }
  }

  Future<void> _sendText() async {
    final t = textCtrl.text.trim();
    if (t.isEmpty) return;
    textCtrl.clear();
    await _send({'type': 'text', 'text': t});
  }

  Future<String?> _captionDialog(Uint8List bytes) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, height: 260, fit: BoxFit.contain),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: c,
            maxLines: 2,
            minLines: 1,
            decoration: const InputDecoration(hintText: 'Başlık ekle…', filled: false),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Gönder', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Future<void> _pickPhoto(ImageSource source) async {
    List<XFile> files;
    if (source == ImageSource.gallery) {
      files = await ImagePicker().pickMultiImage(maxWidth: 2200, maxHeight: 2200, imageQuality: 92, limit: 10);
    } else {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 2200, maxHeight: 2200, imageQuality: 92);
      files = f == null ? <XFile>[] : [f];
    }
    if (files.isEmpty) return;
    if (files.length == 1) {
      await _sendOnePhoto(await files.first.readAsBytes(), askCaption: true);
      return;
    }
    setState(() => sending = true);
    var failed = 0;
    try {
      for (final f in files) {
        final ok = await _sendOnePhoto(await f.readAsBytes(), askCaption: false);
        if (!ok) failed++;
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
    if (failed > 0) _toast('$failed fotoğraf gönderilemedi');
  }

  Future<bool> _sendOnePhoto(Uint8List original, {required bool askCaption}) async {
    // Mesaj belgesi 1 MB'ı geçemez: en yüksek kaliteyi sığacak şekilde seç.
    final bytes = await compute(fitPhoto, original);
    if (bytes == null) {
      _toast('Fotoğraf çok büyük');
      return false;
    }
    var caption = '';
    Uint8List sendBytes = bytes;
    if (askCaption) {
      if (!mounted) return false;
      final ed = await Navigator.of(context).push<EditedPhoto>(
        MaterialPageRoute(builder: (_) => PhotoEditScreen(bytes: bytes)),
      );
      if (ed == null) return false;
      caption = ed.caption;
      final refit = await compute(fitPhoto, ed.bytes);
      if (refit == null) {
        _toast('Fotoğraf çok büyük');
        return false;
      }
      sendBytes = refit;
    }
    if (askCaption) setState(() => sending = true);
    try {
      await _send({
        'type': 'image',
        'data': base64Encode(sendBytes),
        if (caption.isNotEmpty) 'text': caption,
      });
      return true;
    } catch (_) {
      return false;
    } finally {
      if (askCaption && mounted) setState(() => sending = false);
    }
  }

  Future<void> _savePhoto(Uint8List bytes) async {
    try {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      await Gal.putImageBytes(bytes);
      _toast('Galeriye kaydedildi');
    } catch (_) {
      _toast('Kaydedilemedi, galeri iznini kontrol et');
    }
  }

  Future<void> _forward(Map<String, dynamic> m) async {
    final t = await pickChatTarget(context, title: 'İlet');
    if (t == null) return;
    final data = <String, dynamic>{
      'type': m['type'],
      if (m['text'] != null) 'text': m['text'],
      if (m['data'] != null) 'data': m['data'],
      if (m['seconds'] != null) 'seconds': m['seconds'],
      for (final k in const ['blob', 'chunks', 'name', 'size', 'lat', 'lng'])
        if (m[k] != null) k: m[k],
      'forwarded': true,
    };
    try {
      await Sender.send(t.uid, t.group, data);
      _toast('${t.name} sohbetine iletildi');
    } catch (_) {
      _toast('İletilemedi');
    }
  }

  Future<void> _sendBlob(String type, File f, String name, int size, {Map<String, dynamic> extra = const {}}) async {
    setState(() {
      sending = true;
      upProgress = 0;
    });
    try {
      final (id, n) = await Blobs.upload(f, name, onProgress: (p) {
        if (mounted) setState(() => upProgress = p);
      });
      await _send({'type': type, 'blob': id, 'chunks': n, 'name': name, 'size': size, ...extra});
    } catch (_) {
      _toast('Gönderilemedi');
    } finally {
      if (mounted) {
        setState(() {
          sending = false;
          upProgress = null;
        });
      }
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    final x = await ImagePicker().pickVideo(source: source, maxDuration: const Duration(seconds: 30));
    if (x == null) return;
    final f = File(x.path);
    final size = await f.length();
    if (size > Blobs.maxBytes) {
      _toast('Video çok büyük (en fazla 30 MB). Daha kısa çek.');
      return;
    }
    var secs = 0;
    try {
      final c = VideoPlayerController.file(f);
      await c.initialize();
      secs = c.value.duration.inSeconds;
      await c.dispose();
    } catch (_) {}
    await _sendBlob('video', f, x.name.isEmpty ? 'video.mp4' : x.name, size, extra: {'seconds': secs});
  }

  Future<void> _pickFile() async {
    final r = await FilePicker.platform.pickFiles(withData: false);
    if (r == null || r.files.isEmpty) return;
    final pf = r.files.single;
    final path = pf.path;
    if (path == null) return;
    final f = File(path);
    final size = await f.length();
    if (size > Blobs.maxBytes) {
      _toast('Dosya çok büyük (en fazla 30 MB)');
      return;
    }
    await _sendBlob('file', f, pf.name, size);
  }

  Future<void> _sendLocation() async {
    _toast('Konum alınıyor…');
    final loc = await NativeLoc.current();
    if (loc == null) {
      _toast('Konum alınamadı. Konum iznini ve GPS\'i kontrol et.');
      return;
    }
    await _send({'type': 'location', 'lat': loc.$1, 'lng': loc.$2});
  }

  Future<void> _saveVideo(File f) async {
    try {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      await Gal.putVideo(f.path);
      _toast('Galeriye kaydedildi');
    } catch (_) {
      _toast('Kaydedilemedi');
    }
  }

  void _attachSheet() {
    Widget item(IconData icon, Color color, String label, VoidCallback onTap) => InkWell(
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
          child: SizedBox(
            width: 92,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircleAvatar(radius: 28, backgroundColor: color, child: Icon(icon, color: Colors.white, size: 28)),
              const SizedBox(height: 6),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
            ]),
          ),
        );
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 18),
          child: Wrap(alignment: WrapAlignment.center, runSpacing: 18, spacing: 6, children: [
            item(Icons.photo_library_rounded, const Color(0xFF7C3AED), 'Galeri', () => _pickPhoto(ImageSource.gallery)),
            item(Icons.photo_camera_rounded, const Color(0xFFDB2777), 'Kamera', () => _pickPhoto(ImageSource.camera)),
            item(Icons.videocam_rounded, const Color(0xFFEA580C), 'Video çek', () => _pickVideo(ImageSource.camera)),
            item(Icons.video_library_rounded, const Color(0xFF0369A1), 'Galeriden video', () => _pickVideo(ImageSource.gallery)),
            item(Icons.insert_drive_file_rounded, const Color(0xFF2563EB), 'Belge', _pickFile),
            item(Icons.location_on_rounded, const Color(0xFF15803D), 'Konum', _sendLocation),
          ]),
        ),
      ),
    );
  }

  // ───────────────────────── duvar kağıdı / dışa aktar

  Future<void> _wallpaperSheet() async {
    const colors = [
      'EFEAE2', 'DCF8C6', 'FFE4EC', 'E3F2FD', 'FFF9C4', 'E8EAF6', 'D7CCC8', '263238',
    ];
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Sohbet duvar kağıdı', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final c in colors)
                GestureDetector(
                  onTap: () {
                    Prefs.setWall('c:$c');
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Color(int.parse('FF$c', radix: 16)),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0x33000000)),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.photo_outlined),
              title: const Text('Galeriden seç'),
              onTap: () async {
                Navigator.pop(ctx);
                final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
                if (x == null) return;
                final dir = await getApplicationDocumentsDirectory();
                final dest = File('${dir.path}/wall_${DateTime.now().millisecondsSinceEpoch}.jpg');
                await File(x.path).copy(dest.path);
                Prefs.setWall('f:${dest.path}');
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restart_alt_rounded),
              title: const Text('Varsayılan desen'),
              onTap: () {
                Prefs.setWall('doodle');
                Navigator.pop(ctx);
              },
            ),
          ]),
        ),
      ),
    );
  }

  Widget _wallpaper() {
    return ValueListenableBuilder<String>(
      valueListenable: Prefs.wall,
      builder: (_, w, __) {
        if (w.startsWith('c:')) {
          return Positioned.fill(child: ColoredBox(color: Color(int.parse('FF${w.substring(2)}', radix: 16))));
        }
        if (w.startsWith('f:')) {
          final f = File(w.substring(2));
          if (f.existsSync()) {
            return Positioned.fill(
              child: Unfilter(child: Image.file(f, fit: BoxFit.cover)),
            );
          }
        }
        return const Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: DoodlePainter())));
      },
    );
  }

  Future<void> _export() async {
    try {
      _toast('Hazırlanıyor…');
      final snap = await messages.where('type', isEqualTo: 'text').get();
      final rows = snap.docs.map((d) => d.data()).toList()
        ..sort((a, b) => _timeOf(a).compareTo(_timeOf(b)));
      final b = StringBuffer('Liyos sohbeti: $_title\n\n');
      for (final m in rows) {
        final when = _timeOf(m);
        final who = m['from'] == Session.uid ? 'Ben' : Profiles.nameOf((m['from'] as String?) ?? '', widget.peerName);
        b.writeln('[${Fmt.dayLabel(when)} ${Fmt.hm(when)}] $who: ${m['text'] ?? ''}');
      }
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/liyos_sohbet.txt');
      await f.writeAsString(b.toString());
      await OpenFilex.open(f.path);
    } catch (_) {
      _toast('Dışa aktarılamadı');
    }
  }

  Future<void> _toggleRecord() async {
    if (recording) {
      await _stopRecord();
      return;
    }
    if (!await recorder.hasPermission()) {
      _toast('Mikrofon izni gerekli');
      return;
    }
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/ses_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 32000, sampleRate: 22050, numChannels: 1),
      path: path,
    );
    setState(() {
      recording = true;
      recordSeconds = 0;
    });
    recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => recordSeconds++);
      if (recordSeconds >= maxRecordSeconds) _stopRecord();
    });
  }

  Future<void> _stopRecord({bool cancel = false}) async {
    recordTimer?.cancel();
    final secs = recordSeconds;
    final path = await recorder.stop();
    setState(() => recording = false);
    if (cancel || path == null || secs < 1) return;
    final bytes = await File(path).readAsBytes();
    setState(() => sending = true);
    try {
      await _send({'type': 'voice', 'data': base64Encode(bytes), 'seconds': secs});
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> _startCall(bool video) async {
    final id = CallService.newCallId();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CallScreen(
        callId: id,
        isCaller: true,
        video: video,
        peerUid: widget.peerUid,
        peerName: _title,
      ),
    ));
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ───────────────────────── mesaj işlemleri

  Future<void> _react(String targetId, String emoji) async {
    try {
      await messages.add({
        'type': 'reaction',
        'target': targetId,
        'emoji': emoji,
        'from': Session.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {}
  }

  void _startReply(String id, Map<String, dynamic> m) {
    setState(() {
      replyTo = {'id': id, 'from': m['from'], 'text': _previewOf(m)};
      showEmoji = false;
    });
    focus.requestFocus();
  }

  void _onLongPress(String id, Map<String, dynamic> m, String? myReaction, bool isRevoked) {
    if (isRevoked) {
      showModalBottomSheet(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: C.red),
              title: const Text('Benden sil', style: TextStyle(color: C.red)),
              onTap: () {
                Navigator.pop(ctx);
                _hide(id);
              },
            ),
          ]),
        ),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 36,
            height: 4,
            decoration: BoxDecoration(color: const Color(0xFFD1D7DB), borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final e in _reactionSet)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      Navigator.pop(ctx);
                      _react(id, myReaction == e ? '' : e);
                    },
                    child: Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: myReaction == e ? C.navPill : Colors.transparent,
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 27)),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.reply_rounded),
            title: const Text('Yanıtla'),
            onTap: () {
              Navigator.pop(ctx);
              _startReply(id, m);
            },
          ),
          ListTile(
            leading: const Icon(Icons.forward_rounded),
            title: const Text('İlet'),
            onTap: () {
              Navigator.pop(ctx);
              _forward(m);
            },
          ),
          ListTile(
            leading: Icon(Prefs.isStarred(chatId, id) ? Icons.star_rounded : Icons.star_border_rounded),
            title: Text(Prefs.isStarred(chatId, id) ? 'Yıldızı kaldır' : 'Yıldızla'),
            onTap: () async {
              Navigator.pop(ctx);
              await Prefs.toggleStar(chatId, id);
              if (mounted) setState(() {});
            },
          ),
          if (m['type'] == 'text' && m['from'] == Session.uid)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Düzenle'),
              onTap: () {
                Navigator.pop(ctx);
                _editDialog(id, (m['text'] as String?) ?? '');
              },
            ),
          if (m['type'] == 'video')
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('Galeriye kaydet'),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  final f = await Blobs.download(
                      m['blob'] as String, (m['chunks'] as num).toInt(), (m['name'] as String?) ?? 'video.mp4');
                  await _saveVideo(f);
                } catch (_) {
                  _toast('Kaydedilemedi');
                }
              },
            ),
          if (m['type'] == 'image')
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('Galeriye kaydet'),
              onTap: () {
                Navigator.pop(ctx);
                try {
                  _savePhoto(base64Decode(m['data'] as String));
                } catch (_) {
                  _toast('Kaydedilemedi');
                }
              },
            ),
          if (m['type'] == 'text')
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Kopyala'),
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(text: (m['text'] as String?) ?? ''));
                _toast('Kopyalandı');
              },
            ),
          if (m['from'] == Session.uid)
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined, color: C.red),
              title: const Text('Herkesten sil', style: TextStyle(color: C.red)),
              onTap: () {
                Navigator.pop(ctx);
                _revoke(id);
              },
            ),
          ListTile(
            leading: const Icon(Icons.delete_outline_rounded, color: C.red),
            title: const Text('Benden sil', style: TextStyle(color: C.red)),
            onTap: () {
              Navigator.pop(ctx);
              _hide(id);
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  // ───────────────────────── emoji

  void _toggleEmoji() {
    if (showEmoji) {
      setState(() => showEmoji = false);
      focus.requestFocus();
    } else {
      focus.unfocus();
      setState(() => showEmoji = true);
    }
  }

  void _insertEmoji(String e) {
    final t = textCtrl.text;
    final sel = textCtrl.selection;
    final start = sel.isValid ? sel.start : t.length;
    final end = sel.isValid ? sel.end : t.length;
    textCtrl.value = TextEditingValue(
      text: t.replaceRange(start, end, e),
      selection: TextSelection.collapsed(offset: start + e.length),
    );
  }

  void _backspaceEmoji() {
    final chars = textCtrl.text.characters;
    if (chars.isEmpty) return;
    final next = chars.skipLast(1).toString();
    textCtrl.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length));
  }

  Widget _emojiPanel() {
    final list = _emojiSet.characters.toList();
    return Container(
      height: 270,
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 0),
            child: Row(children: [
              TextButton(
                onPressed: () => setState(() => stickerTab = false),
                child: Text('Emoji',
                    style: TextStyle(fontSize: 14, color: stickerTab ? C.grey : C.brand, fontWeight: FontWeight.w700)),
              ),
              TextButton(
                onPressed: () => setState(() => stickerTab = true),
                child: Text('Çıkartma',
                    style: TextStyle(fontSize: 14, color: stickerTab ? C.brand : C.grey, fontWeight: FontWeight.w700)),
              ),
              const Spacer(),
              if (!stickerTab)
                IconButton(
                  icon: const Icon(Icons.backspace_outlined, color: C.icon),
                  onPressed: _backspaceEmoji,
                ),
            ]),
          ),
          Expanded(
            child: stickerTab
                ? GridView.count(
                    crossAxisCount: 4,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    children: [
                      for (final e in _stickerSet)
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            setState(() => showEmoji = false);
                            _send({'type': 'sticker', 'text': e});
                          },
                          child: Center(child: Text(e, style: const TextStyle(fontSize: 44))),
                        ),
                    ],
                  )
                : GridView.count(
              crossAxisCount: 8,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              children: [
                for (final e in list)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _insertEmoji(e),
                    child: Center(child: Text(e, style: const TextStyle(fontSize: 26))),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  // ───────────────────────── ekran

  (String, bool) _status() {
    if (widget.group) return (widget.peerSubtitle, false);
    final t = peerTyping;
    if (t != null && DateTime.now().difference(t).inSeconds < 6) return ('yazıyor…', true);
    final seen = peerSeen;
    if (seen == null) return (widget.peerSubtitle, false);
    if (peerOnline && DateTime.now().difference(seen).inSeconds < 75) return ('çevrimiçi', true);
    return ('son görülme ${Fmt.lastSeen(seen)}', false);
  }

  void _maybeMarkRead(List<QueryDocumentSnapshot<Map<String, dynamic>>> all) {
    if (!foreground) return;
    for (final d in all) {
      final m = d.data();
      if (widget.group ? m['from'] == Session.uid : m['from'] != widget.peerUid) continue;
      final t = m['createdAt'];
      if (t is! Timestamp) continue;
      final ms = t.millisecondsSinceEpoch;
      if (ms > lastMarked && ms > myRead) {
        lastMarked = ms;
        ChatState.markRead(chatId, ms);
      }
      break;
    }
  }

  static DateTime _timeOf(Map<String, dynamic> d) {
    final t = d['createdAt'];
    return t is Timestamp ? t.toDate() : DateTime.now();
  }

  String get _title =>
      (widget.group || widget.peerUid == Session.uid) ? widget.peerName : Profiles.nameOf(widget.peerUid, widget.peerName);

  @override
  Widget build(BuildContext context) {
    final status = _status();
    return PopScope(
      canPop: !showEmoji && !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (showEmoji) {
          setState(() => showEmoji = false);
        } else if (searching) {
          setState(() {
            searching = false;
            query = '';
            searchCtrl.clear();
          });
        }
      },
      child: Scaffold(
        backgroundColor: C.chatBg,
        appBar: AppBar(
          titleSpacing: 0,
          leadingWidth: 40,
          title: searching
              ? TextField(
                  controller: searchCtrl,
                  autofocus: true,
                  style: const TextStyle(fontSize: 17),
                  decoration: const InputDecoration(
                    hintText: 'Sohbette ara…',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                  onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
                )
              : Row(children: [
            widget.group
                ? const GroupAvatar(size: 40)
                : Avatar(id: widget.peerUid, name: widget.peerName, size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(_title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: C.text)),
                Text(status.$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13, color: status.$2 ? C.brand : C.grey, fontWeight: FontWeight.w400)),
              ]),
            ),
          ]),
          actions: searching
              ? [
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      searching = false;
                      query = '';
                      searchCtrl.clear();
                    }),
                  ),
                ]
              : [
            if (!widget.group && widget.peerUid != Session.uid)
              IconButton(
                tooltip: 'Görüntülü ara',
                icon: const Icon(Icons.videocam_outlined, size: 27),
                onPressed: () => _startCall(true)),
            if (!widget.group && widget.peerUid != Session.uid)
              IconButton(
                tooltip: 'Sesli ara',
                icon: const Icon(Icons.call_outlined, size: 24),
                onPressed: () => _startCall(false)),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'mute') {
                  final key = widget.group ? 'aile' : widget.peerUid;
                  Profiles.setMuted(key, !Profiles.iMuted(key));
                }
                if (v == 'search') setState(() => searching = true);
                if (v == 'stars') setState(() => starOnly = !starOnly);
                if (v == 'wall') _wallpaperSheet();
                if (v == 'export') _export();
                if (v == 'dark') Prefs.setDark(!Prefs.dark.value);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'search', child: Text('Sohbette ara')),
                PopupMenuItem(value: 'stars', child: Text(starOnly ? 'Tüm mesajları göster' : 'Yıldızlı mesajlar')),
                if (!(widget.peerUid == Session.uid && !widget.group))
                  PopupMenuItem(
                    value: 'mute',
                    child: Text(Profiles.iMuted(widget.group ? 'aile' : widget.peerUid) ? 'Sesi aç' : 'Sessize al'),
                  ),
                const PopupMenuItem(value: 'wall', child: Text('Duvar kağıdı')),
                PopupMenuItem(value: 'dark', child: Text(Prefs.dark.value ? 'Açık tema' : 'Koyu tema')),
                const PopupMenuItem(value: 'export', child: Text('Sohbeti dışa aktar')),
              ],
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1),
          ),
        ),
        body: Stack(
          children: [
            _wallpaper(),
            Column(
              children: [
                Expanded(child: _messageList()),
                if (replyTo != null) _replyBar(),
                if (upProgress != null)
                  LinearProgressIndicator(value: upProgress! > 0 ? upProgress : null, color: C.brand, minHeight: 3),
                _inputBar(),
                if (showEmoji) _emojiPanel(),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _messageList() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: C.brand));
        final all = snap.data!.docs;
        _maybeMarkRead(all);

        // Tepkiler: hedef mesaj -> (kişi -> emoji). Eskiden yeniye işlenir.
        final reactions = <String, Map<String, String>>{};
        for (final d in all.reversed) {
          final m = d.data();
          if (m['type'] != 'reaction') continue;
          final target = m['target'] as String?;
          if (target == null) continue;
          final from = (m['from'] as String?) ?? '';
          final e = (m['emoji'] as String?) ?? '';
          final map = reactions.putIfAbsent(target, () => <String, String>{});
          if (e.isEmpty) {
            map.remove(from);
          } else {
            map[from] = e;
          }
        }
        final revokedBy = <String, String>{};
        for (final d in all) {
          final m = d.data();
          if (m['type'] == 'revoke' && m['target'] is String) {
            revokedBy[m['target'] as String] = (m['from'] as String?) ?? '';
          }
        }
        // Düzenlemeler: hedef mesaj -> son düzenleme (eskiden yeniye)
        final edits = <String, Map<String, dynamic>>{};
        for (final d in all.reversed) {
          final m = d.data();
          if (m['type'] == 'edit' && m['target'] is String) edits[m['target'] as String] = m;
        }
        var docs = all
            .where((d) =>
                d.data()['type'] != 'reaction' &&
                d.data()['type'] != 'revoke' &&
                d.data()['type'] != 'edit' &&
                !hidden.contains(d.id))
            .toList();
        if (starOnly) docs = docs.where((d) => Prefs.isStarred(chatId, d.id)).toList();
        if (query.isNotEmpty) {
          docs = docs.where((d) {
            final x = d.data();
            final txt = ((edits[d.id]?['text'] ?? x['text']) as String?) ?? '';
            return txt.toLowerCase().contains(query);
          }).toList();
        }

        if (docs.isEmpty) {
          return ListView(
            reverse: true,
            padding: const EdgeInsets.all(16),
            children: [
              const SizedBox(height: 8),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                      (query.isNotEmpty || starOnly)
                          ? 'Sonuç bulunamadı'
                          : (widget.group ? 'Aile grubuna ilk mesajı yaz 👋' : '$_title ile ilk mesajını yaz 👋'),
                      style: const TextStyle(fontSize: 14, color: C.grey)),
                ),
              ),
              const SizedBox(height: 12),
              const _NoticeChip(),
            ],
          );
        }
        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final doc = docs[i];
            final d = Map<String, dynamic>.from(doc.data());
            final ed = edits[doc.id];
            if (ed != null && ed['from'] == d['from'] && d['type'] == 'text') {
              d['text'] = ed['text'];
              d['edited'] = true;
            }
            final older = i + 1 < docs.length ? docs[i + 1].data() : null;
            final when = _timeOf(d);
            final olderWhen = older == null ? null : _timeOf(older);
            final newDay = olderWhen == null || !Fmt.sameDay(when, olderWhen);
            final tail = older == null || older['from'] != d['from'] || newDay;
            final mine = d['from'] == Session.uid;
            final ts = d['createdAt'];
            final ms = ts is Timestamp ? ts.millisecondsSinceEpoch : 0;
            final pr = widget.group ? groupRead : peerRead;
            final pd = widget.group ? groupDeliv : peerDeliv;
            final ticks = (doc.metadata.hasPendingWrites || ms == 0)
                ? 0
                : (ms <= pr && pr > 0 ? 3 : (ms <= pd && pd > 0 ? 2 : 1));
            final isRevoked = revokedBy[doc.id] == d['from'];
            final fromUid = (d['from'] as String?) ?? '';
            final rx = reactions[doc.id] ?? const <String, String>{};
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (older == null) const _NoticeChip(),
                if (newDay) _DayChip(Fmt.dayLabel(when)),
                _Bubble(
                  data: d,
                  id: doc.id,
                  mine: mine,
                  tail: tail,
                  time: Fmt.hm(when),
                  ticks: mine ? ticks : -1,
                  peerName: Profiles.nameOf(fromUid, widget.peerName),
                  senderName: widget.group && !mine && tail ? Profiles.nameOf(fromUid, 'Aile üyesi') : null,
                  senderId: fromUid,
                  revoked: isRevoked,
                  reactions: rx,
                  onLongPress: () => _onLongPress(doc.id, d, rx[Session.uid], isRevoked),
                  onSavePhoto: _savePhoto,
                  onSaveVideo: _saveVideo,
                  starred: Prefs.isStarred(chatId, doc.id),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _replyBar() {
    final r = replyTo!;
    final fromMe = r['from'] == Session.uid;
    final bar = fromMe ? C.green : const Color(0xFF9B59B6);
    return Container(
      margin: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: bar, width: 5))),
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(fromMe ? 'Sen' : Profiles.nameOf((r['from'] as String?) ?? '', widget.peerName),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: bar)),
                Text((r['text'] as String?) ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: C.grey)),
              ]),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20, color: C.icon),
              onPressed: () => setState(() => replyTo = null),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _inputBar() {
    final hasText = textCtrl.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      bottom: !showEmoji,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(25),
                boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
              ),
              child: recording ? _recordingRow() : _typingRow(hasText),
            ),
          ),
          const SizedBox(width: 6),
          Material(
            color: C.brand,
            shape: const CircleBorder(),
            elevation: 1,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: sending ? null : (hasText && !recording ? _sendText : _toggleRecord),
              child: SizedBox(
                width: 50,
                height: 50,
                child: sending
                    ? const Padding(
                        padding: EdgeInsets.all(15),
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                    : Icon(
                        recording || hasText ? Icons.send_rounded : Icons.mic_rounded,
                        color: Colors.white,
                        size: 25,
                      ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _typingRow(bool hasText) {
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      IconButton(
        tooltip: 'Emoji',
        icon: Icon(showEmoji ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined, color: C.icon),
        onPressed: _toggleEmoji,
      ),
      Expanded(
        child: TextField(
          controller: textCtrl,
          focusNode: focus,
          minLines: 1,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 17, color: C.text),
          onTap: () {
            if (showEmoji) setState(() => showEmoji = false);
          },
          decoration: const InputDecoration(
            hintText: 'Mesaj',
            hintStyle: TextStyle(color: C.grey, fontSize: 17),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
      IconButton(
        tooltip: 'Ekle',
        icon: Transform.rotate(angle: -0.7, child: const Icon(Icons.attach_file, color: C.icon)),
        onPressed: sending ? null : _attachSheet,
      ),
      if (!hasText)
        IconButton(
          tooltip: 'Kamera',
          icon: const Icon(Icons.photo_camera_outlined, color: C.icon),
          onPressed: sending ? null : () => _pickPhoto(ImageSource.camera),
        ),
    ]);
  }

  Widget _recordingRow() {
    return SizedBox(
      height: 50,
      child: Row(children: [
        const SizedBox(width: 16),
        const Icon(Icons.mic, color: C.red),
        const SizedBox(width: 8),
        Text(Fmt.secs(recordSeconds),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: C.text)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text('Kaydediliyor…', overflow: TextOverflow.ellipsis, style: TextStyle(color: C.grey)),
        ),
        IconButton(
          tooltip: 'Sil',
          icon: const Icon(Icons.delete_outline, color: C.red),
          onPressed: () => _stopRecord(cancel: true),
        ),
      ]),
    );
  }
}

class _NoticeChip extends StatelessWidget {
  const _NoticeChip();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.fromLTRB(28, 6, 28, 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: C.notice, borderRadius: BorderRadius.circular(10)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_outline, size: 14, color: Color(0xFF54656F)),
          SizedBox(width: 6),
          Flexible(
            child: Text(
              'Bu sohbeti sadece aile üyeleri görebilir.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Color(0xFF54656F)),
            ),
          ),
        ]),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  final String label;
  const _DayChip(this.label);

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Color(0x10000000), blurRadius: 1, offset: Offset(0, 1))],
        ),
        child: Text(label, style: const TextStyle(fontSize: 12.5, color: C.icon, fontWeight: FontWeight.w500)),
      ),
    );
  }
}

/// Baloncuk şekli: yuvarlak köşeli kutu + grubun ilk mesajında üst köşede kuyruk.
class _BubblePainter extends CustomPainter {
  final Color color;
  final bool mine;
  final bool tail;
  const _BubblePainter({required this.color, required this.mine, required this.tail});

  static const t = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(9);
    final left = mine ? 0.0 : t;
    final right = mine ? size.width - t : size.width;
    final path = Path()
      ..addRRect(RRect.fromRectAndCorners(
        Rect.fromLTRB(left, 0, right, size.height),
        topLeft: !mine && tail ? Radius.zero : r,
        topRight: mine && tail ? Radius.zero : r,
        bottomLeft: r,
        bottomRight: r,
      ));
    if (tail) {
      final tri = Path();
      if (mine) {
        tri
          ..moveTo(right - 1, 0)
          ..lineTo(size.width - 1.5, 0)
          ..quadraticBezierTo(size.width, 0, size.width - 1.2, 1.8)
          ..lineTo(right - 1, t + 3)
          ..close();
      } else {
        tri
          ..moveTo(left + 1, 0)
          ..lineTo(1.5, 0)
          ..quadraticBezierTo(0, 0, 1.2, 1.8)
          ..lineTo(left + 1, t + 3)
          ..close();
      }
      path.addPath(tri, Offset.zero);
    }
    canvas.drawShadow(path, const Color(0x66000000), 0.7, true);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BubblePainter old) =>
      old.color != color || old.mine != mine || old.tail != tail;
}

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> data;
  final String id;
  final bool mine;
  final bool tail;
  final String time;

  /// -1: karşıdan gelen mesaj, 0: gönderiliyor, 1: gönderildi, 2: iletildi, 3: okundu
  final int ticks;
  final String peerName;
  final String? senderName;
  final String senderId;
  final bool revoked;
  final Map<String, String> reactions;
  final VoidCallback onLongPress;
  final void Function(Uint8List bytes)? onSavePhoto;
  final Future<void> Function(File)? onSaveVideo;
  final bool starred;
  const _Bubble({
    required this.data,
    required this.id,
    required this.mine,
    required this.tail,
    required this.time,
    required this.ticks,
    required this.peerName,
    this.senderName,
    required this.senderId,
    this.revoked = false,
    required this.reactions,
    required this.onLongPress,
    this.onSavePhoto,
    this.onSaveVideo,
    this.starred = false,
  });

  static final Map<String, Uint8List> _imageCache = {};

  Widget _meta(Color color) {
    IconData? icon;
    var c = color;
    if (ticks == 0) {
      icon = Icons.schedule;
    } else if (ticks == 1) {
      icon = Icons.done;
    } else if (ticks == 2) {
      icon = Icons.done_all;
    } else if (ticks == 3) {
      icon = Icons.done_all;
      c = _tickBlue;
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (starred) Icon(Icons.star_rounded, size: 13, color: color),
      if (data['edited'] == true) Text('düzenlendi ', style: TextStyle(fontSize: 11, color: color)),
      Text(time, style: TextStyle(fontSize: 11.5, color: color)),
      if (icon != null) ...[
        const SizedBox(width: 3),
        Icon(icon, size: 16, color: c),
      ],
    ]);
  }

  Widget? _quote() {
    final r = data['replyTo'];
    if (r is! Map) return null;
    final fromMe = r['from'] == Session.uid;
    final bar = fromMe ? C.green : const Color(0xFF9B59B6);
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0x14000000),
          border: Border(left: BorderSide(color: bar, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(fromMe ? 'Sen' : Profiles.nameOf((r['from'] as String?) ?? '', peerName),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: bar)),
          Text((r['text'] as String?) ?? '',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: C.grey)),
        ]),
      ),
    );
  }

  Widget _reactionChip() {
    final counts = <String, int>{};
    for (final e in reactions.values) {
      counts[e] = (counts[e] ?? 0) + 1;
    }
    final total = reactions.length;
    return Transform.translate(
      offset: const Offset(0, -7),
      child: Container(
        margin: EdgeInsets.only(left: mine ? 0 : 14, right: mine ? 14 : 0),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: Text(
          counts.keys.join('') + (total > 1 ? ' $total' : ''),
          style: const TextStyle(fontSize: 14, color: C.icon),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const metaColor = Color(0xFF667781);
    final caption = (data['text'] as String?) ?? '';
    Widget content;
    switch (revoked ? 'revoked' : data['type']) {
      case 'revoked':
        content = Stack(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 7, 9, 9),
            child: Text.rich(TextSpan(
              text: '🚫 ${mine ? 'Bu mesajı sildin' : 'Bu mesaj silindi'}',
              style: const TextStyle(fontSize: 15.5, color: C.grey, fontStyle: FontStyle.italic, height: 1.25),
              children: [WidgetSpan(child: SizedBox(width: 44, height: 10))],
            )),
          ),
          Positioned(right: 8, bottom: 4, child: _meta(metaColor)),
        ]);
        break;
      case 'image':
        final bytes = _imageCache.putIfAbsent(id, () => base64Decode(data['data'] as String));
        content = Padding(
          padding: const EdgeInsets.all(3),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => Unfilter(child: Scaffold(
                  backgroundColor: Colors.black,
                  appBar: AppBar(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    iconTheme: const IconThemeData(color: Colors.white),
                    actions: [
                      IconButton(
                        tooltip: 'Galeriye kaydet',
                        icon: const Icon(Icons.download_rounded),
                        onPressed: onSavePhoto == null ? null : () => onSavePhoto!(bytes),
                      ),
                    ],
                  ),
                  body: _PhotoViewer(bytes: bytes),
                )),
              )),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Stack(children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: Unfilter(
                        child: Image.memory(bytes,
                            width: 250, fit: BoxFit.cover, gaplessPlayback: true, filterQuality: FilterQuality.high)),
                  ),
                  if (caption.isEmpty)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(16, 10, 7, 4),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0x00000000), Color(0x66000000)],
                          ),
                        ),
                        child: _meta(Colors.white),
                      ),
                    ),
                ]),
              ),
            ),
            if (caption.isNotEmpty)
              SizedBox(
                width: 250,
                child: Stack(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(5, 6, 5, 8),
                    child: Text.rich(TextSpan(
                      text: caption,
                      style: const TextStyle(fontSize: 16, color: C.text, height: 1.25),
                      children: [WidgetSpan(child: SizedBox(width: mine ? 64 : 44, height: 10))],
                    )),
                  ),
                  Positioned(right: 4, bottom: 3, child: _meta(metaColor)),
                ]),
              ),
          ]),
        );
        break;
      case 'video':
        content = VideoTile(data: data, meta: _meta(Colors.white), onSave: onSaveVideo);
        break;
      case 'file':
        content = FileTile(data: data, meta: _meta(metaColor));
        break;
      case 'location':
        content = LocationTile(data: data, meta: _meta(metaColor));
        break;
      case 'sticker':
        content = Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text((data['text'] as String?) ?? '🙂', style: const TextStyle(fontSize: 76)),
            _meta(metaColor),
          ]),
        );
        break;
      case 'voice':
        content = Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 10, 4),
          child: _VoicePlayer(
            id: id,
            base64: data['data'] as String,
            seconds: (data['seconds'] as num?)?.toInt() ?? 0,
            mine: mine,
            meta: _meta(metaColor),
          ),
        );
        break;
      default:
        final link = LinkCard.firstUrl(caption);
        final spans = <InlineSpan>[];
        var pos = 0;
        for (final mt in LinkCard.re.allMatches(caption)) {
          if (mt.start > pos) spans.add(TextSpan(text: caption.substring(pos, mt.start)));
          spans.add(TextSpan(
              text: mt.group(0),
              style: const TextStyle(color: Color(0xFF027EB5), decoration: TextDecoration.underline)));
          pos = mt.end;
        }
        if (pos < caption.length) spans.add(TextSpan(text: caption.substring(pos)));
        spans.add(WidgetSpan(child: SizedBox(width: (mine ? 64 : 44) + (data['edited'] == true ? 62 : 0), height: 10)));
        final textPart = Stack(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 6, 9, 8),
            child: Text.rich(TextSpan(
              style: const TextStyle(fontSize: 16.5, color: C.text, height: 1.25),
              children: spans,
            )),
          ),
          Positioned(right: 8, bottom: 4, child: _meta(metaColor)),
        ]);
        content = link == null
            ? textPart
            : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                LinkCard(url: link),
                textPart,
              ]);
    }

    final quote = revoked ? null : _quote();
    if (senderName != null) {
      content = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(9, 5, 9, 0),
          child: Text(senderName!,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.avatarFor(senderId))),
        ),
        content,
      ]);
    }
    if (quote != null) {
      content = IntrinsicWidth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 0), child: quote),
          content,
        ]),
      );
    }

    return Padding(
      padding: EdgeInsets.only(top: tail ? 6 : 2),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onLongPress: onLongPress,
                child: (!revoked && data['type'] == 'sticker')
                    ? content
                    : CustomPaint(
                        painter: _BubblePainter(color: mine ? C.bubbleOut : Colors.white, mine: mine, tail: tail),
                        child: Padding(
                          padding: EdgeInsets.only(
                              left: mine ? 0 : _BubblePainter.t, right: mine ? _BubblePainter.t : 0),
                          child: content,
                        ),
                      ),
              ),
              if (reactions.isNotEmpty) _reactionChip(),
            ],
          ),
        ),
      ),
    );
  }
}

class _VoicePlayer extends StatefulWidget {
  final String id;
  final String base64;
  final int seconds;
  final bool mine;
  final Widget meta;
  const _VoicePlayer({
    required this.id,
    required this.base64,
    required this.seconds,
    required this.mine,
    required this.meta,
  });

  @override
  State<_VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<_VoicePlayer> {
  final player = AudioPlayer();
  bool playing = false;
  double progress = 0;
  double rate = 1;
  StreamSubscription? doneSub;
  StreamSubscription? posSub;

  static const _bars = <double>[8, 14, 22, 12, 26, 18, 10, 24, 16, 28, 12, 20, 9, 22, 15, 26, 11, 18, 8, 14, 20, 10];

  @override
  void initState() {
    super.initState();
    doneSub = player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          playing = false;
          progress = 0;
        });
      }
    });
    posSub = player.onPositionChanged.listen((p) {
      if (!mounted || widget.seconds <= 0) return;
      setState(() => progress = (p.inMilliseconds / (widget.seconds * 1000)).clamp(0.0, 1.0));
    });
  }

  @override
  void dispose() {
    doneSub?.cancel();
    posSub?.cancel();
    player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (playing) {
      await player.pause();
      setState(() => playing = false);
      return;
    }
    if (progress > 0) {
      await player.resume();
      setState(() => playing = true);
      return;
    }
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/msg_${widget.id}.m4a');
    if (!await file.exists()) {
      await file.writeAsBytes(Uint8List.fromList(base64Decode(widget.base64)));
    }
    await player.play(DeviceFileSource(file.path));
    try {
      await player.setPlaybackRate(rate);
    } catch (_) {}
    setState(() => playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final played = (progress * _bars.length).round();
    return SizedBox(
      width: 250,
      child: Row(children: [
        IconButton(
          onPressed: _toggle,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 34, color: C.icon),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 8),
            SizedBox(
              height: 28,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: List.generate(
                  _bars.length,
                  (i) => Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: _bars[i],
                      decoration: BoxDecoration(
                        color: i < played ? _tickBlue : const Color(0xFFADB5BA),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(children: [
              Text(Fmt.secs(widget.seconds), style: const TextStyle(fontSize: 11.5, color: C.grey)),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () async {
                  final next = rate == 1 ? 1.5 : (rate == 1.5 ? 2.0 : 1.0);
                  setState(() => rate = next);
                  try {
                    await player.setPlaybackRate(next);
                  } catch (_) {}
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0x14000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(rate == 1 ? '1x' : (rate == 1.5 ? '1.5x' : '2x'),
                      style: const TextStyle(fontSize: 11.5, color: C.icon, fontWeight: FontWeight.w700)),
                ),
              ),
              const Spacer(),
              widget.meta,
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        CircleAvatar(
          radius: 21,
          backgroundColor: widget.mine ? C.green : const Color(0xFFFF9F43),
          child: const Icon(Icons.mic, color: Colors.white, size: 22),
        ),
      ]),
    );
  }
}




/// Tam ekran fotoğraf: iki parmakla yakınlaştırma, çift dokunma ile büyütme.
class _PhotoViewer extends StatefulWidget {
  final Uint8List bytes;
  const _PhotoViewer({required this.bytes});

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  final controller = TransformationController();
  Offset tapPos = Offset.zero;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _doubleTap() {
    if (controller.value.getMaxScaleOnAxis() > 1.05) {
      controller.value = Matrix4.identity();
    } else {
      const z = 2.5;
      controller.value = Matrix4.identity()
        ..translate(-tapPos.dx * (z - 1), -tapPos.dy * (z - 1))
        ..scale(z);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: GestureDetector(
        onDoubleTapDown: (d) => tapPos = d.localPosition,
        onDoubleTap: _doubleTap,
        child: InteractiveViewer(
          transformationController: controller,
          minScale: 1,
          maxScale: 8,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.expand(
            child: Unfilter(child: Image.memory(widget.bytes, fit: BoxFit.contain, filterQuality: FilterQuality.high)),
          ),
        ),
      ),
    );
  }
}
