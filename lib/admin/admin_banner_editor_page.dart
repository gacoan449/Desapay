import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/errors/user_facing_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../services/hybrid_backend_service.dart';

class AdminBannerEditorPage extends StatefulWidget {
  const AdminBannerEditorPage({super.key});
  @override
  State<AdminBannerEditorPage> createState() => _AdminBannerEditorPageState();
}

class _AdminBannerEditorPageState extends State<AdminBannerEditorPage> {
  final _collection = FirebaseFirestore.instance.collection('banners');
  bool _busy = false;
  String? _error;

  Future<String?> _upload(String bannerId) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['png','jpg','jpeg','webp'],
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) {
      throw StateError('Banner harus berukuran 1 byte sampai 2 MB.');
    }
    final ext = (file.extension ?? '').toLowerCase();
    final mime = switch (ext) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      _ => throw StateError('Format harus PNG/JPG/WebP.'),
    };
    if (!HybridBackendService.isConfigured) {
      throw StateError('Supabase belum dikonfigurasi.');
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sesi admin tidak ditemukan.');
    final path = '$uid/$bannerId/${DateTime.now().microsecondsSinceEpoch}.$ext';
    final storage = HybridBackendService.client.storage.from('home-banners');
    await storage.uploadBinary(path, bytes, fileOptions: FileOptions(
      contentType: mime, cacheControl: '86400', upsert: false,
    ));
    return storage.getPublicUrl(path);
  }

  Future<void> _edit({String? id, Map<String, dynamic>? initial}) async {
    final title = TextEditingController(text: (initial?['title'] ?? '').toString());
    final subtitle = TextEditingController(text: (initial?['subtitle'] ?? '').toString());
    final badge = TextEditingController(text: (initial?['badge'] ?? 'DESAPAY').toString());
    final target = TextEditingController(text: (initial?['target'] ?? '').toString());
    final order = TextEditingController(text: (initial?['order'] ?? 0).toString());
    var imageUrl = (initial?['imageUrl'] ?? '').toString();
    var enabled = initial?['enabled'] is bool ? initial!['enabled'] as bool : true;
    var placement = (initial?['placement'] ?? 'all').toString().trim().toLowerCase();
    if (!const {'all', 'home', 'chat_ai'}.contains(placement)) placement = 'all';
    var startAt = (initial?['startAt'] as Timestamp?)?.toDate();
    var endAt = (initial?['endAt'] as Timestamp?)?.toDate();
    final bannerId = id ?? _collection.doc().id;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
          title: Text(id == null ? 'Tambah banner' : 'Edit banner'),
          content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: title, maxLength: 80, decoration: const InputDecoration(labelText: 'Judul')),
              TextField(controller: subtitle, maxLength: 160, decoration: const InputDecoration(labelText: 'Deskripsi')),
              TextField(controller: badge, maxLength: 30, decoration: const InputDecoration(labelText: 'Badge')),
              TextField(controller: target, maxLength: 240, decoration: const InputDecoration(labelText: 'Target / Link (opsional)', hintText: 'screen:belanjaku / screen:pulsa / screen:promo / https://...')),
              DropdownButtonFormField<String>(
                value: placement,
                decoration: const InputDecoration(labelText: 'Penempatan banner'),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Umum · Beranda & Chat AI')),
                  DropdownMenuItem(value: 'home', child: Text('Beranda saja')),
                  DropdownMenuItem(value: 'chat_ai', child: Text('Chat AI · Sahabat DesaPay')),
                ],
                onChanged: (value) => setDialog(() => placement = value ?? 'all'),
              ),
              TextField(controller: order, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Urutan')),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    final uploaded = await _upload(bannerId);
                    if (uploaded != null) setDialog(() => imageUrl = uploaded);
                  } catch (error) {
                    if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext)
                      .showSnackBar(SnackBar(content: Text('Upload belum berhasil: ${UserFacingError.message(error, fallback: 'Silakan periksa koneksi lalu coba lagi.')}')));
                  }
                },
                icon: const Icon(Icons.upload),
                label: const Text('Unggah banner (maks. 2 MB)'),
              ),
              if (imageUrl.isNotEmpty) Text('Gambar siap: ${Uri.tryParse(imageUrl)?.host ?? 'URL tidak valid'}'),
              SwitchListTile(value: enabled, onChanged: (v) => setDialog(() => enabled = v), title: const Text('Aktif')),
              ListTile(
                title: const Text('Mulai tayang'),
                subtitle: Text(startAt?.toLocal().toString() ?? 'Tanpa jadwal mulai'),
                trailing: IconButton(icon: const Icon(Icons.calendar_month), onPressed: () async {
                  final picked = await showDatePicker(context: context, initialDate: startAt ?? DateTime.now(),
                    firstDate: DateTime(2020), lastDate: DateTime(2100));
                  if (picked != null) setDialog(() => startAt = picked);
                }),
              ),
              ListTile(
                title: const Text('Akhir tayang'),
                subtitle: Text(endAt?.toLocal().toString() ?? 'Tanpa jadwal akhir'),
                trailing: IconButton(icon: const Icon(Icons.event_available), onPressed: () async {
                  final picked = await showDatePicker(context: context, initialDate: endAt ?? DateTime.now().add(const Duration(days: 7)),
                    firstDate: DateTime(2020), lastDate: DateTime(2100));
                  if (picked != null) setDialog(() => endAt = DateTime(picked.year,picked.month,picked.day,23,59,59));
                }),
              ),
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Simpan')),
          ],
        )),
      );
      if (ok != true) return;
      final parsedOrder = int.tryParse(order.text);
      final uri = Uri.tryParse(imageUrl);
      final imageRequired = placement != 'chat_ai';
      if (title.text.trim().isEmpty ||
          (imageRequired && (imageUrl.isEmpty || uri == null || uri.scheme != 'https')) ||
          (imageUrl.isNotEmpty && (uri == null || uri.scheme != 'https')) ||
          parsedOrder == null || parsedOrder < 0 ||
          (startAt != null && endAt != null && !endAt!.isAfter(startAt!))) {
        _notice('Judul, gambar, urutan, atau jadwal tidak valid.');
        return;
      }
      setState(() => _busy = true);
      await _collection.doc(bannerId).set({
        'id': bannerId,
        'title': title.text.trim(),
        'subtitle': subtitle.text.trim(),
        'badge': badge.text.trim().isEmpty ? 'PROMO' : badge.text.trim(),
        'placement': placement,
        if (target.text.trim().isNotEmpty) 'target': target.text.trim(),
        'imageUrl': imageUrl,
        'enabled': enabled,
        'order': parsedOrder,
        if (startAt != null) 'startAt': Timestamp.fromDate(startAt!),
        if (endAt != null) 'endAt': Timestamp.fromDate(endAt!),
        'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _notice('Banner tersimpan. Jadwal dan status aktif akan diterapkan oleh aplikasi.');
    } catch (error) {
      _notice('Gagal menyimpan banner: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
      title.dispose(); subtitle.dispose(); badge.dispose(); target.dispose(); order.dispose();
    }
  }

  void _notice(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    Padding(
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        const Expanded(child: Text('Editor Banner Beranda & Chat AI', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
        FilledButton.icon(onPressed: _busy ? null : () => _edit(), icon: const Icon(Icons.add), label: const Text('Tambah banner')),
      ]),
    ),
    if (_error != null) Text(_error!),
    if (_busy) const LinearProgressIndicator(),
    Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _collection.orderBy('order').limit(100).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text('Gagal memuat banner: ${snapshot.error}'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        if (snapshot.data!.docs.isEmpty) return const Center(child: Text('Belum ada banner.'));
        return ListView(children: [
          for (final doc in snapshot.data!.docs)
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text((doc.data()['title'] ?? doc.id).toString()),
              subtitle: Text('Penempatan: ${doc.data()['placement'] ?? 'Umum'} • Urutan ${doc.data()['order'] ?? 0} • ${doc.data()['enabled'] == true ? 'Aktif' : 'Nonaktif'}'),
              trailing: IconButton(icon: const Icon(Icons.edit_outlined),
                onPressed: _busy ? null : () => _edit(id: doc.id, initial: doc.data())),
            ),
        ]);
      },
    )),
  ]);
}
