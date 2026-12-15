import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../session.dart';

class PushService {
  static Future<void> post(String path, Map<String, String> data) async {
    try {
      final family = Session.familyId;
      final user = FirebaseAuth.instance.currentUser;
      if (family == null || user == null) return;
      final token = await user.getIdToken();
      if (token == null) return;
      final response = await http.post(
        Uri.https('liyos-bildirim.minzircocuk.workers.dev', '/$path'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({'family': family, ...data}),
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode >= 300) {
        debugPrint('Bildirim servisi HTTP ${response.statusCode}');
      }
    } catch (error) {
      debugPrint('Bildirim servisine erişilemedi: ${error.runtimeType}');
    }
  }
}
