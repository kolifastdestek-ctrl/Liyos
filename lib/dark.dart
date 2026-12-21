import 'package:flutter/material.dart';

import 'services/prefs.dart';

/// Koyu tema: tüm uygulamaya "tersle + renk tonunu 180° çevir" süzgeci uygulanır.
/// Süzgeç kendi tersidir; fotoğraf/video gibi içerikler [Unfilter] ile sarılınca özgün renklerine döner.
const List<double> darkMatrix = <double>[
  0.574, -1.43, -0.144, 0, 255,
  -0.426, -0.43, -0.144, 0, 255,
  -0.426, -1.43, 0.856, 0, 255,
  0, 0, 0, 1, 0,
];

class DarkWrap extends StatelessWidget {
  final Widget child;
  const DarkWrap({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: Prefs.dark,
      builder: (_, dark, __) => dark
          ? ColorFiltered(colorFilter: const ColorFilter.matrix(darkMatrix), child: child)
          : child,
    );
  }
}

class _UnfilteredMarker extends InheritedWidget {
  const _UnfilteredMarker({required super.child});

  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) => false;
}

class Unfilter extends StatelessWidget {
  final Widget child;
  const Unfilter({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final nested = context.getInheritedWidgetOfExactType<_UnfilteredMarker>() != null;
    return ValueListenableBuilder<bool>(
      valueListenable: Prefs.dark,
      builder: (_, dark, __) => (dark && !nested)
          ? _UnfilteredMarker(
              child: ColorFiltered(colorFilter: const ColorFilter.matrix(darkMatrix), child: child))
          : child,
    );
  }
}
