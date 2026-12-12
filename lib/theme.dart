import 'package:flutter/material.dart';

class C {
  static const green = Color(0xFF008069);
  static const greenDark = Color(0xFF005C4B);
  static const greenBright = Color(0xFF25D366);
  static const bubbleOut = Color(0xFFD9FDD3);
  static const chatBg = Color(0xFFEFEAE2);
  static const panel = Color(0xFFF0F2F5);
  static const text = Color(0xFF111B21);
  static const grey = Color(0xFF667781);
  static const icon = Color(0xFF54656F);
  static const red = Color(0xFFEA0038);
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
    colorScheme: ColorScheme.fromSeed(seedColor: C.green, primary: C.green),
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: C.green,
      foregroundColor: Colors.white,
      elevation: 0,
      titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: C.green,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.panel,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
  );
}

class Avatar extends StatelessWidget {
  final String id;
  final String name;
  final double size;
  const Avatar({super.key, required this.id, required this.name, this.size = 52});

  @override
  Widget build(BuildContext context) {
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: C.avatarFor(id),
      child: Text(letter,
          style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: FontWeight.w800)),
    );
  }
}
