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

import '../services/call_service.dart';
import '../session.dart';
import '../theme.dart';
import 'call_screen.dart';

class ChatScreen extends StatefulWidget {
  final String peerUid;
  final String peerName;
  const ChatScreen({super.key, required this.peerUid, required this.peerName});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final textCtrl = TextEditingController();
  final recorder = AudioRecorder();
  bool recording = false;
  bool sending = false;
  int recordSeconds = 0;
  Timer? recordTimer;
  static const maxRecordSeconds = 60;

  late final CollectionReference<Map<String, dynamic>> messages =
      Session.family.collection('chats').doc(Session.chatIdWith(widget.peerUid)).collection('messages');

  @override
  void initState() {
    super.initState();
    textCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    recordTimer?.cancel();
    recorder.dispose();
    textCtrl.dispose();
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

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.photo_camera, color: C.green),
            title: const Text('Fotoğraf çek', style: TextStyle(fontSize: 18)),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library, color: C.green),
            title: const Text('Galeriden seç', style: TextStyle(fontSize: 18)),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
        ]),
      ),
    );
    if (source == null) return;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.chatBg,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          Avatar(id: widget.peerUid, name: widget.peerName, size: 42),
          const SizedBox(width: 12),
          Expanded(child: Text(widget.peerName, overflow: TextOverflow.ellipsis)),
        ]),
        actions: [
          IconButton(
              tooltip: 'Sesli ara', iconSize: 28, icon: const Icon(Icons.call), onPressed: () => _startCall(false)),
          IconButton(
              tooltip: 'Görüntülü ara',
              iconSize: 30,
              icon: const Icon(Icons.videocam),
              onPressed: () => _startCall(true)),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: messages.orderBy('createdAt', descending: true).limit(200).snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: C.green));
                final docs = snap.data!.docs;
                if (docs.isEmpty) {
                  return Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                      child: Text('${widget.peerName} ile ilk mesajını yaz!',
                          style: const TextStyle(fontSize: 16, color: C.grey)),
                    ),
                  );
                }
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                  itemCount: docs.length,
                  itemBuilder: (context, i) => _Bubble(data: docs[i].data(), id: docs[i].id),
                );
              },
            ),
          ),
          _inputBar(),
        ],
      ),
    );
  }

  Widget _inputBar() {
    final hasText = textCtrl.text.trim().isNotEmpty;
    return Container(
      color: C.panel,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: SafeArea(
        top: false,
        child: Row(children: [
          if (!recording)
            IconButton(
              tooltip: 'Fotoğraf',
              iconSize: 30,
              icon: const Icon(Icons.photo_camera, color: C.icon),
              onPressed: sending ? null : _pickPhoto,
            ),
          Expanded(
            child: recording
                ? Container(
                    height: 54,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(27)),
                    child: Row(children: [
                      const Icon(Icons.fiber_manual_record, color: C.red),
                      const SizedBox(width: 8),
                      Text('Kaydediliyor  0:${recordSeconds.toString().padLeft(2, '0')}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => _stopRecord(cancel: true),
                        child: const Text('İptal', style: TextStyle(color: C.red, fontSize: 16)),
                      ),
                    ]),
                  )
                : TextField(
                    controller: textCtrl,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    style: const TextStyle(fontSize: 18),
                    decoration: InputDecoration(
                      hintText: 'Mesaj yaz…',
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(27), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          Material(
            color: C.green,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: sending ? null : (hasText && !recording ? _sendText : _toggleRecord),
              child: SizedBox(
                width: 56,
                height: 56,
                child: sending
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3))
                    : Icon(
                        recording ? Icons.send : (hasText ? Icons.send : Icons.mic),
                        color: Colors.white,
                        size: 28,
                      ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> data;
  final String id;
  const _Bubble({required this.data, required this.id});

  @override
  Widget build(BuildContext context) {
    final mine = data['from'] == Session.uid;
    final ts = data['createdAt'];
    final time = ts is Timestamp
        ? '${ts.toDate().hour.toString().padLeft(2, '0')}:${ts.toDate().minute.toString().padLeft(2, '0')}'
        : '';
    Widget content;
    switch (data['type']) {
      case 'image':
        final bytes = base64Decode(data['data'] as String);
        content = GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(backgroundColor: Colors.black),
              body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
            ),
          )),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(bytes, width: 240, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        );
        break;
      case 'voice':
        content = _VoicePlayer(id: id, base64: data['data'] as String, seconds: (data['seconds'] as num?)?.toInt() ?? 0);
        break;
      default:
        content = Text((data['text'] as String?) ?? '', style: const TextStyle(fontSize: 18, color: C.text));
    }
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(
          color: mine ? C.bubbleOut : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18),
          ),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            content,
            const SizedBox(height: 4),
            Text(time, style: const TextStyle(fontSize: 12, color: Color(0xFF4B5B66))),
          ],
        ),
      ),
    );
  }
}

class _VoicePlayer extends StatefulWidget {
  final String id;
  final String base64;
  final int seconds;
  const _VoicePlayer({required this.id, required this.base64, required this.seconds});

  @override
  State<_VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<_VoicePlayer> {
  final player = AudioPlayer();
  bool playing = false;
  StreamSubscription? doneSub;

  @override
  void initState() {
    super.initState();
    doneSub = player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => playing = false);
    });
  }

  @override
  void dispose() {
    doneSub?.cancel();
    player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (playing) {
      await player.stop();
      setState(() => playing = false);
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
    return SizedBox(
      width: 220,
      child: Row(children: [
        Material(
          color: C.green,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _toggle,
            child: SizedBox(
                width: 46,
                height: 46,
                child: Icon(playing ? Icons.stop : Icons.play_arrow, color: Colors.white, size: 28)),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Row(
            children: List.generate(
              14,
              (i) => Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  height: <double>[10, 20, 28, 16, 24, 12, 26, 18, 8, 22, 14, 20, 10, 16][i],
                  decoration: BoxDecoration(
                      color: playing ? C.green : const Color(0xFF8696A0), borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text('0:${widget.seconds.toString().padLeft(2, '0')}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.text)),
      ]),
    );
  }
}
