import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'dark.dart';
import 'firebase_options.dart';
import 'services/prefs.dart';
import 'lock_gate.dart';
import 'screens/home_screen.dart';
import 'services/app_lock.dart';
import 'screens/setup_screen.dart';
import 'screens/waiting_screen.dart';
import 'session.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.android);
  if (FirebaseAuth.instance.currentUser == null) {
    await FirebaseAuth.instance.signInAnonymously();
  }
  await Session.load();
  await AppLock.load();
  await Prefs.load();
  runApp(const LiyosApp());
}

class LiyosApp extends StatelessWidget {
  const LiyosApp({super.key});

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (Session.familyId != null) {
      home = const HomeScreen();
    } else if (Session.pendingFamilyId != null) {
      home = const WaitingScreen();
    } else {
      home = const SetupScreen();
    }
    return MaterialApp(
      title: 'Liyos',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: home,
      builder: (context, child) => DarkWrap(child: LockGate(child: child ?? const SizedBox.shrink())),
    );
  }
}
