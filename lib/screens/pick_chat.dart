import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/profiles.dart';
import '../session.dart';
import '../theme.dart';

class ChatTarget {
  final String uid;
  final String name;
  final bool group;
  const ChatTarget(this.uid, this.name, this.group);
}

/// "Kime gönderilsin?" penceresi (mesaj iletme ve paylaş menüsü için).
Future<ChatTarget?> pickChatTarget(BuildContext context, {String title = 'Kime gönderilsin?'}) async {
  List<ChatTarget> list = [const ChatTarget('aile', 'Aile grubu', true)];
  try {
    final q = await Session.family.collection('members').where('approved', isEqualTo: true).get();
    for (final d in q.docs) {
      if (d.id == Session.uid) continue;
      list.add(ChatTarget(d.id, Profiles.nameOf(d.id, (d.data()['name'] as String?) ?? '?'), false));
    }
  } catch (_) {}
  if (!context.mounted) return null;
  return showModalBottomSheet<ChatTarget>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
        ),
        Flexible(
          child: ListView(shrinkWrap: true, children: [
            for (final t in list)
              ListTile(
                leading: t.group ? const GroupAvatar(size: 42) : Avatar(id: t.uid, name: t.name, size: 42),
                title: Text(t.name),
                onTap: () => Navigator.pop(ctx, t),
              ),
          ]),
        ),
      ]),
    ),
  );
}
