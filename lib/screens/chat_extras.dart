import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import '../dark.dart';
import '../services/blobs.dart';
import '../theme.dart';
import 'video_screen.dart';

/// Video mesajı: dokununca parçaları indirir, sonra oynatır.
class VideoTile extends StatefulWidget {
  final Map<String, dynamic> data;
  final Widget meta;
  final Future<void> Function(File)? onSave;
  const VideoTile({super.key, required this.data, required this.meta, this.onSave});

  @override
  State<VideoTile> createState() => _VideoTileState();
}

class _VideoTileState extends State<VideoTile> {
  bool loading = false;
  double progress = 0;
  bool failed = false;

  Future<void> _open() async {
    if (loading) return;
    final d = widget.data;
    setState(() {
      loading = true;
      failed = false;
      progress = 0;
    });
    try {
      final f = await Blobs.download(
        d['blob'] as String,
        (d['chunks'] as num).toInt(),
        (d['name'] as String?) ?? 'video.mp4',
        onProgress: (p) {
          if (mounted) setState(() => progress = p);
        },
      );
      if (!mounted) return;
      setState(() => loading = false);
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => VideoScreen(file: f, onSave: widget.onSave == null ? null : () => widget.onSave!(f)),
      ));
    } catch (_) {
      if (mounted) setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final secs = (d['seconds'] as num?)?.toInt() ?? 0;
    final size = (d['size'] as num?)?.toInt() ?? 0;
    final caption = (d['text'] as String?) ?? '';
    return Padding(
      padding: const EdgeInsets.all(3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(
          onTap: _open,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Container(
              width: 250,
              height: 160,
              color: const Color(0xFF1F2C34),
              child: Stack(children: [
                Center(
                  child: loading
                      ? SizedBox(
                          width: 54,
                          height: 54,
                          child: CircularProgressIndicator(
                              value: progress > 0 ? progress : null, color: Colors.white, strokeWidth: 3))
                      : Container(
                          width: 58,
                          height: 58,
                          decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                          child: Icon(failed ? Icons.refresh_rounded : Icons.play_arrow_rounded,
                              color: Colors.white, size: 38),
                        ),
                ),
                Positioned(
                  left: 8,
                  bottom: 6,
                  child: Row(children: [
                    const Icon(Icons.videocam_rounded, color: Colors.white70, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      failed
                          ? 'İndirilemedi, tekrar dene'
                          : '${secs > 0 ? '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')} · ' : ''}${Blobs.sizeText(size)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ]),
                ),
                if (caption.isEmpty) Positioned(right: 7, bottom: 5, child: widget.meta),
              ]),
            ),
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
                  children: const [WidgetSpan(child: SizedBox(width: 64, height: 10))],
                )),
              ),
              Positioned(right: 4, bottom: 3, child: widget.meta),
            ]),
          ),
      ]),
    );
  }
}

/// Belge mesajı.
class FileTile extends StatefulWidget {
  final Map<String, dynamic> data;
  final Widget meta;
  const FileTile({super.key, required this.data, required this.meta});

  @override
  State<FileTile> createState() => _FileTileState();
}

class _FileTileState extends State<FileTile> {
  bool loading = false;
  double progress = 0;
  bool failed = false;

  IconData _icon(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_rounded;
    if (n.endsWith('.doc') || n.endsWith('.docx') || n.endsWith('.txt')) return Icons.description_rounded;
    if (n.endsWith('.xls') || n.endsWith('.xlsx') || n.endsWith('.csv')) return Icons.table_chart_rounded;
    if (n.endsWith('.zip') || n.endsWith('.rar')) return Icons.folder_zip_rounded;
    if (n.endsWith('.mp3') || n.endsWith('.m4a') || n.endsWith('.wav')) return Icons.audiotrack_rounded;
    return Icons.insert_drive_file_rounded;
  }

  Future<void> _open() async {
    if (loading) return;
    final d = widget.data;
    setState(() {
      loading = true;
      failed = false;
      progress = 0;
    });
    try {
      final f = await Blobs.download(
        d['blob'] as String,
        (d['chunks'] as num).toInt(),
        (d['name'] as String?) ?? 'belge',
        onProgress: (p) {
          if (mounted) setState(() => progress = p);
        },
      );
      if (mounted) setState(() => loading = false);
      await OpenFilex.open(f.path);
    } catch (_) {
      if (mounted) setState(() {
        loading = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final name = (d['name'] as String?) ?? 'Belge';
    final size = (d['size'] as num?)?.toInt() ?? 0;
    return GestureDetector(
      onTap: _open,
      child: SizedBox(
        width: 250,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 10, 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: const Color(0x14000000), borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(_icon(name), size: 34, color: C.icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14.5, color: C.text, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 2),
                    Text(failed ? 'İndirilemedi, tekrar dene' : Blobs.sizeText(size),
                        style: const TextStyle(fontSize: 12.5, color: C.grey)),
                  ]),
                ),
                if (loading)
                  SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(value: progress > 0 ? progress : null, strokeWidth: 2.5))
                else
                  const Icon(Icons.download_rounded, color: C.icon),
              ]),
            ),
            const SizedBox(height: 4),
            Align(alignment: Alignment.centerRight, child: widget.meta),
          ]),
        ),
      ),
    );
  }
}

/// Konum mesajı: dokununca haritada açar.
class LocationTile extends StatelessWidget {
  final Map<String, dynamic> data;
  final Widget meta;
  const LocationTile({super.key, required this.data, required this.meta});

  @override
  Widget build(BuildContext context) {
    final lat = (data['lat'] as num?)?.toDouble() ?? 0;
    final lng = (data['lng'] as num?)?.toDouble() ?? 0;
    return GestureDetector(
      onTap: () => launchUrl(
        Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
        mode: LaunchMode.externalApplication,
      ),
      child: SizedBox(
        width: 250,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 10, 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              height: 90,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: const Color(0xFFDDEBDD), borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.location_on_rounded, color: C.red, size: 46),
            ),
            const SizedBox(height: 6),
            Row(children: [
              const Expanded(
                child: Text('📍 Konum · haritada aç',
                    style: TextStyle(fontSize: 14.5, color: C.text, fontWeight: FontWeight.w500)),
              ),
              meta,
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Preview {
  final String title;
  final String desc;
  final String? image;
  final String host;
  const _Preview(this.title, this.desc, this.image, this.host);
}

/// Mesajdaki ilk bağlantının önizlemesi (başlık, açıklama, resim).
class LinkCard extends StatefulWidget {
  final String url;
  const LinkCard({super.key, required this.url});

  static final RegExp re = RegExp(r'https?://[^\s]+');

  static String? firstUrl(String text) {
    final m = re.firstMatch(text);
    if (m == null) return null;
    return m.group(0)!.replaceAll(RegExp(r'[).,;!?]+$'), '');
  }

  @override
  State<LinkCard> createState() => _LinkCardState();
}

class _LinkCardState extends State<LinkCard> {
  static final Map<String, _Preview?> _cache = {};
  _Preview? p;
  bool done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  static String? _meta(String html, String prop) {
    final a = RegExp('<meta[^>]+(?:property|name)=["\']$prop["\'][^>]*content=["\']([^"\']*)["\']', caseSensitive: false)
        .firstMatch(html);
    if (a != null) return a.group(1);
    final b = RegExp('<meta[^>]+content=["\']([^"\']*)["\'][^>]*(?:property|name)=["\']$prop["\']', caseSensitive: false)
        .firstMatch(html);
    return b?.group(1);
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  Future<void> _load() async {
    final url = widget.url;
    if (_cache.containsKey(url)) {
      setState(() {
        p = _cache[url];
        done = true;
      });
      return;
    }
    _Preview? res;
    try {
      final uri = Uri.parse(url);
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 8));
      req.headers.set('User-Agent', 'Mozilla/5.0 (Linux; Android 14) Liyos');
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final bytes = <int>[];
      await for (final c in resp.timeout(const Duration(seconds: 8))) {
        bytes.addAll(c);
        if (bytes.length > 300 * 1024) break;
      }
      client.close(force: true);
      final html = utf8.decode(bytes, allowMalformed: true);
      var title = _meta(html, 'og:title') ?? RegExp(r'<title[^>]*>([^<]*)</title>', caseSensitive: false).firstMatch(html)?.group(1) ?? '';
      final desc = _meta(html, 'og:description') ?? _meta(html, 'description') ?? '';
      var image = _meta(html, 'og:image');
      if (image != null && image.isNotEmpty) {
        image = uri.resolve(_unescape(image)).toString();
      }
      title = _unescape(title);
      if (title.isNotEmpty || desc.isNotEmpty) {
        res = _Preview(title, _unescape(desc), (image == null || image.isEmpty) ? null : image, uri.host);
      }
    } catch (_) {}
    _cache[url] = res;
    if (mounted) {
      setState(() {
        p = res;
        done = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pr = p;
    if (!done || pr == null) return const SizedBox.shrink();
    return GestureDetector(
      onTap: () => launchUrl(Uri.parse(widget.url), mode: LaunchMode.externalApplication),
      child: Container(
        width: 250,
        margin: const EdgeInsets.fromLTRB(5, 0, 5, 6),
        decoration: BoxDecoration(color: const Color(0x14000000), borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (pr.image != null)
            Unfilter(
              child: Image.network(pr.image!,
                  width: 250, height: 130, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (pr.title.isNotEmpty)
                Text(pr.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: C.text)),
              if (pr.desc.isNotEmpty)
                Text(pr.desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: C.grey)),
              Text(pr.host, style: const TextStyle(fontSize: 12, color: C.grey)),
            ]),
          ),
        ]),
      ),
    );
  }
}
