import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dark.dart';
import 'services/profiles.dart';

class C {
  static const green = Color(0xFF008069);
  static const greenDark = Color(0xFF005C4B);
  static const greenBright = Color(0xFF25D366);
  static const brand = Color(0xFF1DAA61); // başlık, rozet, düğmeler
  static const navPill = Color(0xFFD8FDD2);
  static const bubbleOut = Color(0xFFD9FDD3);
  static const chatBg = Color(0xFFEFEAE2);
  static const panel = Color(0xFFF0F2F5);
  static const divider = Color(0xFFE9EDEF);
  static const text = Color(0xFF111B21);
  static const grey = Color(0xFF667781);
  static const tick = Color(0xFF8696A0);
  static const icon = Color(0xFF54656F);
  static const red = Color(0xFFEA0038);
  static const notice = Color(0xFFFFEECD);
  static const callBg = Color(0xFF0B141A);
  static const callPanel = Color(0xFF1F2C34);
  static const callBtn = Color(0xFF2A3942);

  static const avatarColors = [
    Color(0xFF0369A1),
    Color(0xFFDB2777),
    Color(0xFF7C3AED),
    Color(0xFFB45309),
    Color(0xFF15803D),
    Color(0xFFBE123C),
  ];

  static Color avatarFor(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return avatarColors[h % avatarColors.length];
  }
}

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: C.green, primary: C.green, surface: Colors.white),
    scaffoldBackgroundColor: Colors.white,
    splashFactory: InkRipple.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: C.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      iconTheme: IconThemeData(color: C.text),
      actionsIconTheme: IconThemeData(color: C.text),
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.white,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: C.text),
    ),
    dividerTheme: const DividerThemeData(color: C.divider, thickness: 1, space: 1),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: C.brand,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: const Size.fromHeight(52),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: C.green),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.panel,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontSize: 16, color: C.text),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

class Avatar extends StatelessWidget {
  final String id;
  final String name;
  final double size;
  const Avatar({super.key, required this.id, required this.name, this.size = 52});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Profiles.I,
      builder: (context, _) {
        final photo = Profiles.photoOf(id);
        if (photo != null) {
          return ClipOval(
            child: Unfilter(
                child: Image.memory(photo, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true)),
          );
        }
        final shown = Profiles.nameOf(id, name);
        final letter = shown.isEmpty ? '?' : shown.characters.first.toUpperCase();
        final base = C.avatarFor(id);
        return Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(base, Colors.white, 0.18)!, base],
            ),
          ),
          child: Text(letter,
              style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.w700)),
        );
      },
    );
  }
}

/// Aile grubu simgesi.
class GroupAvatar extends StatelessWidget {
  final double size;
  const GroupAvatar({super.key, this.size = 52});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: C.brand),
      child: Icon(Icons.groups_rounded, color: Colors.white, size: size * 0.55),
    );
  }
}

/// Sohbet arka planındaki silik desen (kalp, yıldız, bulut…).
class DoodlePainter extends CustomPainter {
  const DoodlePainter();

  static const _icons = <IconData>[
    Icons.favorite_border,
    Icons.star_border,
    Icons.chat_bubble_outline,
    Icons.music_note_outlined,
    Icons.cloud_outlined,
    Icons.pets_outlined,
    Icons.wb_sunny_outlined,
    Icons.local_florist_outlined,
    Icons.cake_outlined,
    Icons.emoji_emotions_outlined,
    Icons.icecream_outlined,
    Icons.toys_outlined,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const step = 62.0;
    var i = 0;
    var row = 0;
    for (double y = 18; y < size.height + step; y += step, row++) {
      final shift = row.isOdd ? step / 2 : 0.0;
      for (double x = 14 + shift; x < size.width + step; x += step, i++) {
        final icon = _icons[(i * 5 + row * 3) % _icons.length];
        final tp = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
              fontSize: 22,
              color: const Color(0x12000000),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(((i % 5) - 2) * 0.2);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant DoodlePainter oldDelegate) => false;
}

/// Koyu arama ekranlarında durum çubuğu da koyu olsun.
const darkSystemBars = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: C.callBg,
  systemNavigationBarIconBrightness: Brightness.light,
);
