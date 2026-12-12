import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../format.dart';
import '../services/call_service.dart';
import '../session.dart';
import '../theme.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  final String peerUid;
  final String peerName;
  final String peerSubtitle;
  const ChatScreen({
    super.key,
    required this.peerUid,
    required this.peerName,
    this.peerSubtitle = 'Liyos ailesi',
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final textCtrl = TextEditingController();
  final focus = FocusNode();
  late final String chatId = Session.chatIdWith(widget.peerUid);
  late final Stream<QuerySnapshot<Map<String, dynamic>>> stream =
      messages.orderBy('createdAt', descending: true).limit(200).snapshots();
  final recorder = AudioRecorder();
  bool recording = false;
  bool sending = false;
  int recordSeconds = 0;
  Timer? recordTimer;
  static const maxRecordSeconds = 60;

  late final CollectionReference<Map<String, dynamic>> messages =
      Session.family.collection('chats').doc(chatId).collection('messages');

  @override
  void initState() {
    super.initState();
    textCtrl.addListener(() => setState(() {}));
    Session.markRead(chatId);
  }

  @override
  void dispose() {
    Session.markRead(chatId);
    recordTimer?.cancel();
    recorder.dispose();
    textCtrl.dispose();
    focus.dispose();
    super.dispose();
  }

  Future<void> _send(Map<String, dynamic> data) async {
    await messages.add({
      ...data,
      'from': Session.uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _sendText() async {
    final t = textCtrl.text.trim();
    if (t.isEmpty) return;
    textCtrl.clear();
    await _send({'type': 'text', 'text': t});
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 1024, maxHeight: 1024, imageQuality: 55);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.length > 700 * 1024) {
      _toast('Fotoğraf çok büyük');
      return;
    }
    setState(() => sending = true);
    try {
      await _send({'type': 'image', 'data': base64Encode(bytes)});
    } finally {
      if (mounted) setState(() => sending = false);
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
        peerName: widget.peerName,
      ),
    ));
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }


  // ───────────────────────── ekran

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.chatBg,
      appBar: AppBar(
        titleSpacing: 0,
        leadingWidth: 40,
        title: Row(children: [
          Avatar(id: widget.peerUid, name: widget.peerName, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(widget.peerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: C.text)),
              Text(widget.peerSubtitle,
                  maxLines: 1, style: const TextStyle(fontSize: 13, color: C.grey, fontWeight: FontWeight.w400)),
            ]),
          ),
        ]),
        actions: [
          IconButton(
              tooltip: 'Görüntülü ara',
              icon: const Icon(Icons.videocam_outlined, size: 27),
              onPressed: () => _startCall(true)),
          IconButton(
              tooltip: 'Sesli ara', icon: const Icon(Icons.call_outlined, size: 24), onPressed: () => _startCall(false)),
          const SizedBox(width: 6),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: Stack(
        children: [
          const Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: DoodlePainter()))),
          Column(
            children: [
              Expanded(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: stream,
                  builder: (context, snap) {
                    if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: C.brand));
                    final docs = snap.data!.docs;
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
                              child: Text('${widget.peerName} ile ilk mesajını yaz 👋',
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
                        final d = docs[i].data();
                        final older = i + 1 < docs.length ? docs[i + 1].data() : null;
                        final when = _timeOf(d);
                        final olderWhen = older == null ? null : _timeOf(older);
                        final newDay = olderWhen == null || !Fmt.sameDay(when, olderWhen);
                        final tail = older == null || older['from'] != d['from'] || newDay;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (older == null) const _NoticeChip(),
                            if (newDay) _DayChip(Fmt.dayLabel(when)),
                            _Bubble(
                              data: d,
                              id: docs[i].id,
                              mine: d['from'] == Session.uid,
                              tail: tail,
                              time: Fmt.hm(when),
                              pending: docs[i].metadata.hasPendingWrites,
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
              _inputBar(),
            ],
          ),
        ],
      ),
    );
  }

  static DateTime _timeOf(Map<String, dynamic> d) {
    final t = d['createdAt'];
    return t is Timestamp ? t.toDate() : DateTime.now();
  }

  Widget _inputBar() {
    final hasText = textCtrl.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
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
        tooltip: 'Klavye',
        icon: const Icon(Icons.emoji_emotions_outlined, color: C.icon),
        onPressed: () => focus.requestFocus(),
      ),
      Expanded(
        child: TextField(
          controller: textCtrl,
          focusNode: focus,
          minLines: 1,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 17, color: C.text),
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
        tooltip: 'Galeri',
        icon: Transform.rotate(angle: -0.7, child: const Icon(Icons.attach_file, color: C.icon)),
        onPressed: sending ? null : () => _pickPhoto(ImageSource.gallery),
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
  final bool pending;
  const _Bubble({
    required this.data,
    required this.id,
    required this.mine,
    required this.tail,
    required this.time,
    required this.pending,
  });

  static final Map<String, Uint8List> _imageCache = {};

  Widget _meta(Color color) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(time, style: TextStyle(fontSize: 11.5, color: color)),
      if (mine) ...[
        const SizedBox(width: 3),
        Icon(pending ? Icons.schedule : Icons.done, size: 15, color: color),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    const metaColor = Color(0xFF667781);
    Widget content;
    switch (data['type']) {
      case 'image':
        final bytes = _imageCache.putIfAbsent(id, () => base64Decode(data['data'] as String));
        content = Padding(
          padding: const EdgeInsets.all(3),
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => Scaffold(
                backgroundColor: Colors.black,
                appBar: AppBar(
                  backgroundColor: Colors.black,
                  foregroundColor: Colors.white,
                  iconTheme: const IconThemeData(color: Colors.white),
                ),
                body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
              ),
            )),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Stack(children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: Image.memory(bytes, width: 250, fit: BoxFit.cover, gaplessPlayback: true),
                ),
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
        final text = (data['text'] as String?) ?? '';
        content = Stack(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 6, 9, 8),
            child: Text.rich(TextSpan(
              text: text,
              style: const TextStyle(fontSize: 16.5, color: C.text, height: 1.25),
              children: [
                WidgetSpan(child: SizedBox(width: mine ? 64 : 44, height: 10)),
              ],
            )),
          ),
          Positioned(right: 8, bottom: 4, child: _meta(metaColor)),
        ]);
    }

    return Padding(
      padding: EdgeInsets.only(top: tail ? 6 : 2),
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
          child: CustomPaint(
            painter: _BubblePainter(color: mine ? C.bubbleOut : Colors.white, mine: mine, tail: tail),
            child: Padding(
              padding: EdgeInsets.only(left: mine ? 0 : _BubblePainter.t, right: mine ? _BubblePainter.t : 0),
              child: content,
            ),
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
                        color: i < played ? const Color(0xFF34B7F1) : const Color(0xFFADB5BA),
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
