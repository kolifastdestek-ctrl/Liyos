import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/profiles.dart';
import '../session.dart';
import '../theme.dart';

/// Profilim: fotoğraf, ad, hakkımda.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool busy = false;

  @override
  void initState() {
    super.initState();
    Profiles.I.addListener(_r);
  }

  @override
  void dispose() {
    Profiles.I.removeListener(_r);
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pick(ImageSource src) async {
    final f = await ImagePicker().pickImage(source: src, maxWidth: 480, maxHeight: 480, imageQuality: 60);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    if (bytes.length > 200 * 1024) {
      _toast('Fotoğraf çok büyük');
      return;
    }
    setState(() => busy = true);
    try {
      await Profiles.saveMine(photoBase64: base64Encode(bytes));
    } catch (_) {
      _toast('Kaydedilemedi');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _removePhoto() async {
    setState(() => busy = true);
    try {
      await Profiles.saveMine(removePhoto: true);
    } catch (_) {
      _toast('Kaydedilemedi');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _photoMenu() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Galeriden seç'),
            onTap: () {
              Navigator.pop(ctx);
              _pick(ImageSource.gallery);
            },
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Fotoğraf çek'),
            onTap: () {
              Navigator.pop(ctx);
              _pick(ImageSource.camera);
            },
          ),
          if (Profiles.photoOf(Session.uid) != null)
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: C.red),
              title: const Text('Fotoğrafı kaldır', style: TextStyle(color: C.red)),
              onTap: () {
                Navigator.pop(ctx);
                _removePhoto();
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _edit({required String title, required String initial, required int max, required bool isName}) async {
    final c = TextEditingController(text: initial);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: max,
          maxLines: isName ? 1 : 3,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Kaydet', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (v == null) return;
    if (isName && v.isEmpty) return;
    try {
      if (isName) {
        await Profiles.saveMine(name: v);
        await Session.setName(v);
      } else {
        await Profiles.saveMine(about: v);
      }
      if (mounted) setState(() {});
    } catch (_) {
      _toast('Kaydedilemedi');
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = Profiles.nameOf(Session.uid, Session.name);
    final about = Profiles.aboutOf(Session.uid);
    final role = Session.isParent ? 'Ebeveyn' : (Session.role == 'adult' ? 'Aile' : 'Çocuk');
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          Center(
            child: Stack(children: [
              GestureDetector(
                onTap: busy ? null : _photoMenu,
                child: Avatar(id: Session.uid, name: name, size: 150),
              ),
              Positioned(
                right: 2,
                bottom: 2,
                child: Material(
                  color: C.brand,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: busy ? null : _photoMenu,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: busy
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 22),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 20),
          ListTile(
            leading: const Icon(Icons.person_outline_rounded, color: C.icon),
            title: const Text('Ad', style: TextStyle(fontSize: 13.5, color: C.grey)),
            subtitle: Text(name, style: const TextStyle(fontSize: 17, color: C.text)),
            trailing: const Icon(Icons.edit_outlined, color: C.brand, size: 22),
            onTap: () => _edit(title: 'Adını yaz', initial: name, max: 25, isName: true),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded, color: C.icon),
            title: const Text('Hakkımda', style: TextStyle(fontSize: 13.5, color: C.grey)),
            subtitle: Text(about.isEmpty ? 'Merhaba! Liyos kullanıyorum.' : about,
                style: const TextStyle(fontSize: 17, color: C.text)),
            trailing: const Icon(Icons.edit_outlined, color: C.brand, size: 22),
            onTap: () => _edit(title: 'Hakkımda', initial: about, max: 80, isName: false),
          ),
          ListTile(
            leading: const Icon(Icons.family_restroom_rounded, color: C.icon),
            title: const Text('Rol', style: TextStyle(fontSize: 13.5, color: C.grey)),
            subtitle: Text(role, style: const TextStyle(fontSize: 17, color: C.text)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Text(
              'Adın ve fotoğrafın sadece aile üyelerinde görünür.',
              style: TextStyle(fontSize: 13.5, color: C.grey),
            ),
          ),
        ],
      ),
    );
  }
}
