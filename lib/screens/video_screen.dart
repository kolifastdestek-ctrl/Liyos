import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../dark.dart';

/// Tam ekran video oynatıcı.
class VideoScreen extends StatefulWidget {
  final File file;
  final void Function()? onSave;
  const VideoScreen({super.key, required this.file, this.onSave});

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  late final VideoPlayerController c = VideoPlayerController.file(widget.file);
  bool ready = false;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    c.initialize().then((_) {
      if (!mounted) return;
      setState(() => ready = true);
      c.play();
    }).catchError((_) {
      if (mounted) setState(() => failed = true);
    });
    c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Unfilter(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          actions: [
            if (widget.onSave != null)
              IconButton(
                tooltip: 'Galeriye kaydet',
                icon: const Icon(Icons.download_rounded),
                onPressed: widget.onSave,
              ),
          ],
        ),
        body: failed
            ? const Center(child: Text('Video açılamadı', style: TextStyle(color: Colors.white)))
            : !ready
                ? const Center(child: CircularProgressIndicator(color: Colors.white))
                : Column(children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => c.value.isPlaying ? c.pause() : c.play(),
                        child: Center(
                          child: AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                      child: Row(children: [
                        IconButton(
                          icon: Icon(c.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              color: Colors.white, size: 34),
                          onPressed: () => c.value.isPlaying ? c.pause() : c.play(),
                        ),
                        Expanded(
                          child: VideoProgressIndicator(c,
                              allowScrubbing: true,
                              colors: const VideoProgressColors(
                                  playedColor: Color(0xFF1DAA61), bufferedColor: Colors.white24)),
                        ),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}
