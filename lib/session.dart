import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bu cihazdaki kullanıcının aile bilgisi.
class Session {
  static String? familyId;
  static String? pendingFamilyId;
  static String name = '';
  static String role = 'child';
  static final Map<String, int> lastRead = {};

  static String get uid => FirebaseAuth.instance.currentUser!.uid;
  static bool get isParent => role == 'parent';

  static DocumentReference<Map<String, dynamic>> get family =>
      FirebaseFirestore.instance.collection('families').doc(familyId);

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    familyId = p.getString('familyId');
    pendingFamilyId = p.getString('pendingFamilyId');
    name = p.getString('name') ?? '';
    role = p.getString('role') ?? 'child';
    for (final k in p.getKeys()) {
      if (k.startsWith('read_')) lastRead[k.substring(5)] = p.getInt(k) ?? 0;
    }
  }

  /// Bu sohbetteki mesajlar okundu sayılsın (okunmamış rozeti için).
  static Future<void> markRead(String chatId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    lastRead[chatId] = now;
    final p = await SharedPreferences.getInstance();
    await p.setInt('read_$chatId', now);
  }

  static Future<void> setName(String n) async {
    final p = await SharedPreferences.getInstance();
    name = n;
    await p.setString('name', n);
  }

  static Future<void> save({required String fid, required String n, required String r}) async {
    final p = await SharedPreferences.getInstance();
    familyId = fid;
    name = n;
    role = r;
    pendingFamilyId = null;
    await p.setString('familyId', fid);
    await p.setString('name', n);
    await p.setString('role', r);
    await p.remove('pendingFamilyId');
  }

  static Future<void> savePending({required String fid, required String n, required String r}) async {
    final p = await SharedPreferences.getInstance();
    pendingFamilyId = fid;
    name = n;
    role = r;
    await p.setString('pendingFamilyId', fid);
    await p.setString('name', n);
    await p.setString('role', r);
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.clear();
    lastRead.clear();
    familyId = null;
    pendingFamilyId = null;
    name = '';
    role = 'child';
  }

  static String chatIdWith(String other) {
    final ids = [uid, other]..sort();
    return ids.join('_');
  }
}
