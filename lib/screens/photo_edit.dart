import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../dark.dart';
import '../theme.dart';

class EditedPhoto {
  final Uint8List bytes;
  final String caption;
  const EditedPhoto(this.bytes, this.caption);
}

const _names = ['Orijinal', 'Siyah-beyaz', 'Sepya', 'Parlak', 'Soğuk', 'Sıcak'];

const List<List<double>?> _matrices = [
  null,
  [0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0, 0, 0, 1, 0],
  [0.393, 0.769, 0.189, 0, 0, 0.349, 0.686, 0.168, 0, 0, 0.272, 0.534, 0.131, 0, 0, 0, 0, 0, 1, 0],
  [1.15, 0, 0, 0, 10, 0, 1.15, 0, 0, 10, 0, 0, 1.15, 0, 10, 0, 0, 0, 1, 0],
  [0.92, 0, 0, 0, -8, 0, 1, 0, 0, 0, 0, 0, 1.15, 0, 20, 0, 0, 0, 1, 0],
  [1.1, 0, 0, 0, 20, 0, 1, 0, 0, 0, 0, 0, 0.88, 0, -15, 0, 0, 0, 1, 0],
];

/// [dönüş (çeyrek tur), filtre] uygulanmış JPEG döndürür.
Uint8List applyPhotoEdit(List<dynamic> a) {
  final bytes = a[0] as Uint8List;
  final rot = a[1] as int;
  final filter = a[2] as int;
  if (rot % 4 == 0 && filter == 0) return bytes;
  var im = img.decodeImage(bytes);
  if (im == null) return bytes;
  if (rot % 4 != 0) im = img.copyRotate(im, angle: (rot % 4) * 90);
  switch (filter) {
    case 1:
      im = img.grayscale(im);
      break;
    case 2:
      im = img.sepia(im);
      break;
    case 3:
      im = img.adjustColor(im, brightness: 1.12, contrast: 1.12);
      break;
    case 4:
      im = img.colorOffset(im, red: -8, blue: 20);
      break;
    case 5:
      im = img.colorOffset(im, red: 20, blue: -15);
      break;
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 95));
}

/// Göndermeden önce: döndür, filtre uygula, başlık yaz.
class PhotoEditScreen extends StatefulWidget {
  final Uint8List bytes;
  const PhotoEditScreen({super.key, required this.bytes});

  @override
  State<PhotoEditScreen> createState() => _PhotoEditScreenState();
}

class _PhotoEditScreenState extends State<PhotoEditScreen> {
  int rot = 0;
  int filter = 0;
  bool busy = false;
  final cap = TextEditingController();

  @override
  void dispose() {
    cap.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => busy = true);
    final out = await compute(applyPhotoEdit, <dynamic>[widget.bytes, rot, filter]);
    if (!mounted) return;
    Navigator.pop(context, EditedPhoto(out, cap.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    Widget preview = RotatedBox(
      quarterTurns: rot % 4,
      child: Image.memory(widget.bytes, fit: BoxFit.contain),
    );
    final m = _matrices[filter];
    if (m != null) preview = ColorFiltered(colorFilter: ColorFilter.matrix(m), child: preview);
    return Unfilter(
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          actions: [
            IconButton(
              tooltip: 'Sola döndür',
              icon: const Icon(Icons.rotate_left_rounded),
              onPressed: () => setState(() => rot = (rot + 3) % 4),
            ),
            IconButton(
              tooltip: 'Sağa döndür',
              icon: const Icon(Icons.rotate_right_rounded),
              onPressed: () => setState(() => rot = (rot + 1) % 4),
            ),
          ],
        ),
        body: Column(children: [
          Expanded(child: Center(child: preview)),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                for (var i = 0; i < _names.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      label: Text(_names[i]),
                      selected: filter == i,
                      onSelected: (_) => setState(() => filter = i),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: cap,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Başlık ekle…',
                      hintStyle: const TextStyle(color: Colors.white54),
                      filled: true,
                      fillColor: const Color(0xFF2A3942),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: C.brand,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: busy ? null : _send,
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: busy
                          ? const Padding(
                              padding: EdgeInsets.all(15),
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : const Icon(Icons.send_rounded, color: Colors.white),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
