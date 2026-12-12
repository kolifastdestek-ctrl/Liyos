import 'package:firebase_core/firebase_core.dart';

/// Firebase bağlantı bilgileri (google-services.json dosyasından alınır).
class DefaultFirebaseOptions {
  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'BURAYA_API_KEY',
    appId: 'BURAYA_APP_ID',
    messagingSenderId: 'BURAYA_SENDER_ID',
    projectId: 'BURAYA_PROJECT_ID',
    storageBucket: 'BURAYA_BUCKET',
  );
}
