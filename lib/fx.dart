import 'dart:math';

import 'package:flutter/material.dart';

/// Görüntülü arama filtreleri (renk matrisleri) ve eğlenceli efektler.
class Fx {
  static const filterNames = ['Normal', 'Siyah-beyaz', 'Sepya', 'Sıcak', 'Soğuk', 'Canlı', 'Ters'];

  static const List<List<double>?> filters = [
    null,
    [0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0.2126, 0.7152, 0.0722, 0, 0, 0, 0, 0, 1, 0],
    [0.393, 0.769, 0.189, 0, 0, 0.349, 0.686, 0.168, 0, 0, 0.272, 0.534, 0.131, 0, 0, 0, 0, 0, 1, 0],
    [1.1, 0, 0, 0, 18, 0, 1.0, 0, 0, 4, 0, 0, 0.82, 0, -12, 0, 0, 0, 1, 0],
    [0.9, 0, 0, 0, -8, 0, 1.0, 0, 0, 2, 0, 0, 1.15, 0, 18, 0, 0, 0, 1, 0],
    [1.4, -0.2, -0.2, 0, 0, -0.2, 1.4, -0.2, 0, 0, -0.2, -0.2, 1.4, 0, 0, 0, 0, 0, 1, 0],
    [-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0],
  ];

  static const effectNames = ['Yok', 'Kalpler', 'Yıldızlar', 'Konfeti', 'Kar', 'Balonlar', 'Çerçeve'];
  static const effectKeys = ['none', 'hearts', 'stars', 'confetti', 'snow', 'balloons', 'frame'];

  static Widget filtered(int index, Widget child) {
    if (index <= 0 || index >= filters.length) return child;
    return ColorFiltered(colorFilter: ColorFilter.matrix(filters[index]!), child: child);
  }
}

/// Ekranda süzülen emojilerden oluşan efekt katmanı.
class FxOverlay extends StatefulWidget {
  final String effect;
  const FxOverlay({super.key, required this.effect});

  @override
  State<FxOverlay> createState() => _FxOverlayState();
}

class _FxOverlayState extends State<FxOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController ctrl =
      AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  static List<String> _glyphs(String e) {
    switch (e) {
      case 'hearts':
        return ['❤️', '💖', '💕', '💗'];
      case 'stars':
        return ['⭐', '✨', '🌟'];
      case 'confetti':
        return ['🎉', '🎊', '🟡', '🔴', '🔵', '🟢'];
      case 'snow':
        return ['❄️', '❅', '❆'];
      case 'balloons':
        return ['🎈', '🎈', '🎁'];
      default:
        return [];
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.effect == 'none') return const SizedBox.shrink();
    if (widget.effect == 'frame') {
      return IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFFF6FA5), width: 10),
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Stack(children: [
            Positioned(left: 6, top: 6, child: Text('🌸', style: TextStyle(fontSize: 34))),
            Positioned(right: 6, top: 6, child: Text('🌸', style: TextStyle(fontSize: 34))),
            Positioned(left: 6, bottom: 6, child: Text('🌼', style: TextStyle(fontSize: 34))),
            Positioned(right: 6, bottom: 6, child: Text('🌼', style: TextStyle(fontSize: 34))),
          ]),
        ),
      );
    }
    final glyphs = _glyphs(widget.effect);
    if (glyphs.isEmpty) return const SizedBox.shrink();
    final up = widget.effect == 'hearts' || widget.effect == 'balloons';
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (_, __) => CustomPaint(
          size: Size.infinite,
          painter: _FxPainter(glyphs, ctrl.value, up),
        ),
      ),
    );
  }
}

class _FxPainter extends CustomPainter {
  final List<String> glyphs;
  final double t;
  final bool up;
  _FxPainter(this.glyphs, this.t, this.up);

  @override
  void paint(Canvas canvas, Size size) {
    const n = 22;
    for (var i = 0; i < n; i++) {
      final r = Random(i * 7919 + 13);
      final x = r.nextDouble() * size.width;
      final speed = 0.6 + r.nextDouble() * 0.9;
      final phase = r.nextDouble();
      final fs = 20.0 + r.nextDouble() * 22;
      var p = (t * speed + phase) % 1.0;
      if (up) p = 1 - p;
      final y = p * (size.height + 60) - 30;
      final sway = sin((t * 2 * pi * speed) + i) * 14;
      final tp = TextPainter(
        text: TextSpan(text: glyphs[i % glyphs.length], style: TextStyle(fontSize: fs)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + sway, y));
    }
  }

  @override
  bool shouldRepaint(covariant _FxPainter old) => old.t != t;
}
