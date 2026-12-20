
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class BuatKeluhanScreen extends StatefulWidget {
  const BuatKeluhanScreen({super.key});

  @override
  State<BuatKeluhanScreen> createState() => _BantuanCsScreenState();
}

class _BantuanCsScreenState extends State<BuatKeluhanScreen> {
  final _message = TextEditingController();
  final _picker = ImagePicker();
  String _category = 'transaksi_gagal';
  String? _transactionId;
  final List<XFile> _images = [];
  bool _busy = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    if (_images.length >= 3) return;
    final image = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1600,
    );
    if (image != null && mounted) setState(() => _images.add(image));
  }

  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    final message = _message.text.trim();
    if (user == null) {
      _show('Silakan login kembali.');
      return;
    }
    if (message.isEmpty || message.length > 2000) {
      _show('Pesan harus berisi 1–2.000 karakter.');
      return;
    }
    setState(() => _busy = true);
    try {
      final ref = FirebaseFirestore.instance.collection('keluhan_pelanggan').doc();
      final attachmentPaths = <String>[];
      for (var i = 0; i < _images.length; i++) {
        final name = '${DateTime.now().microsecondsSinceEpoch}_$i.jpg';
        final storageRef = FirebaseStorage.instance
            .ref('complaint-attachments/${user.uid}/${ref.id}/$name');
        final task = await storageRef.putData(
          await _images[i].readAsBytes(),
          SettableMetadata(contentType: 'image/jpeg'),
        );
        attachmentPaths.add(task.ref.fullPath);
      }
      await ref.set({
        'uid': user.uid,
        'namaUser': user.displayName ?? 'Pengguna DesaPay',
        'phoneUser': user.phoneNumber ?? user.email ?? '-',
        'pesan': message,
        'kategori': _category,
        'status': 'Pending',
        'waktuMasuk': FieldValue.serverTimestamp(),
        if (_transactionId != null) 'transactionId': _transactionId,
        if (attachmentPaths.isNotEmpty) 'attachmentPaths': attachmentPaths,
      });
      if (!mounted) return;
      _message.clear();
      setState(() { _images.clear(); _transactionId = null; });
      _show('Keluhan berhasil dikirim. Pantau balasannya di Keluhan Saya.');
      Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => const KeluhanSayaScreen()));
    } catch (error) {
      _show('Keluhan belum berhasil dikirim. Periksa koneksi dan coba lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pusat Bantuan CS'),
        actions: [TextButton(
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const KeluhanSayaScreen())),
          child: const Text('Keluhan Saya'),
        )],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Ada kendala? Kami siap membantu.',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text('Pilih kategori, ceritakan masalah, dan lampirkan foto bila diperlukan.'),
          const SizedBox(height: 18),
          DropdownButtonFormField<String>(
            value: _category,
            decoration: const InputDecoration(labelText: 'Kategori keluhan', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'transaksi_gagal', child: Text('Transaksi gagal')),
              DropdownMenuItem(value: 'saldo', child: Text('Saldo')),
              DropdownMenuItem(value: 'akun', child: Text('Akun')),
              DropdownMenuItem(value: 'lainnya', child: Text('Lainnya')),
            ],
            onChanged: _busy ? null : (v) => setState(() => _category = v ?? 'lainnya'),
          ),
          const SizedBox(height: 14),
          if (user != null) StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('transaction_requests')
                .where('uid', isEqualTo: user.uid).limit(20).snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Row(children: [
                  const Expanded(child: Text('Daftar transaksi terkait gagal dimuat.')),
                  TextButton(onPressed: () => setState(() {}), child: const Text('Coba lagi')),
                ]);
              }
              final docs = snapshot.data?.docs ?? [];
              return DropdownButtonFormField<String?>(
                value: _transactionId,
                decoration: const InputDecoration(
                  labelText: 'Transaksi terkait (opsional)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Tidak terkait transaksi')),
                  ...docs.map((d) => DropdownMenuItem(
                    value: d.id,
                    child: Text('${d.data()['productName'] ?? d.data()['sku'] ?? d.id}',
                        overflow: TextOverflow.ellipsis),
                  )),
                ],
                onChanged: _busy ? null : (v) => setState(() => _transactionId = v),
              );
            },
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _message,
            maxLength: 2000,
            minLines: 4,
            maxLines: 7,
            decoration: const InputDecoration(
              labelText: 'Ceritakan keluhan',
              hintText: 'Jelaskan kronologi dan waktu kejadian...',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy || _images.length >= 3 ? null : _pickImage,
            icon: const Icon(Icons.image_outlined),
            label: Text('Tambah foto (${_images.length}/3) • Maks. 5 MB/foto'),
          ),
          if (_images.isNotEmpty)
            Wrap(spacing: 8, children: [
              for (var i = 0; i < _images.length; i++)
                InputChip(
                  avatar: const Icon(Icons.image, size: 18),
                  label: Text('Foto ${i + 1}'),
                  onDeleted: _busy ? null : () => setState(() => _images.removeAt(i)),
                ),
            ]),
          const SizedBox(height: 22),
          SizedBox(
            height: 50,
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Kirim Keluhan'),
            ),
          ),
        ],
      ),
    );
  }
}

class KeluhanSayaScreen extends StatelessWidget {
  const KeluhanSayaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const Scaffold(body: Center(child: Text('Silakan login.')));
    return Scaffold(
      appBar: AppBar(title: const Text('Keluhan Saya')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('keluhan_pelanggan')
            .where('uid', isEqualTo: user.uid).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Text('Gagal memuat keluhan.'), const SizedBox(height: 8), OutlinedButton(onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const KeluhanSayaScreen())), child: const Text('Coba lagi'))]));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snapshot.data!.docs.toList()
            ..sort((a, b) {
              final av = a.data()['waktuMasuk'];
              final bv = b.data()['waktuMasuk'];
              final at = av is Timestamp ? av.millisecondsSinceEpoch : 0;
              final bt = bv is Timestamp ? bv.millisecondsSinceEpoch : 0;
              return bt.compareTo(at);
            });
          if (docs.isEmpty) return const Center(child: Text('Belum ada keluhan.'));
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: docs.length,
            itemBuilder: (context, i) {
              final doc = docs[i];
              final d = doc.data();
              return Card(
                child: ListTile(
                  title: Text((d['kategori'] ?? 'Keluhan').toString()),
                  subtitle: Text((d['pesan'] ?? '').toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: Chip(label: Text((d['status'] ?? 'Pending').toString())),
                  onTap: () => Navigator.push(context, MaterialPageRoute(
                    builder: (_) => KeluhanDetailScreen(ticketId: doc.id, data: d),
                  )),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class KeluhanDetailScreen extends StatelessWidget {
  final String ticketId;
  final Map<String, dynamic> data;
  const KeluhanDetailScreen({super.key, required this.ticketId, required this.data});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail Keluhan')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(title: const Text('Status'), subtitle: Text((data['status'] ?? 'Pending').toString())),
        ListTile(title: const Text('Keluhan'), subtitle: Text((data['pesan'] ?? '').toString())),
        if (data['transactionId'] is String)
          ListTile(title: const Text('ID Transaksi'), subtitle: Text(data['transactionId'].toString())),
        if (data['attachmentPaths'] is List)
          for (final path in (data['attachmentPaths'] as List).whereType<String>())
            Padding(padding: const EdgeInsets.only(bottom: 12), child: FutureBuilder(
              future: FirebaseStorage.instance.ref(path).getData(5 * 1024 * 1024),
              builder: (context, snapshot) {
                if (snapshot.hasError) return TextButton(
                  onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(
                    builder: (_) => KeluhanDetailScreen(ticketId: ticketId, data: data),
                  )),
                  child: const Text('Lampiran gagal dimuat. Coba lagi'),
                );
                if (!snapshot.hasData) return const LinearProgressIndicator();
                return Image.memory(snapshot.data!, height: 180, width: double.infinity, fit: BoxFit.contain);
              },
            )),
        const Divider(),
        const Text('Percakapan', style: TextStyle(fontWeight: FontWeight.bold)),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('keluhan_pelanggan')
              .doc(ticketId).collection('percakapan').orderBy('createdAt').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Percakapan belum dapat dimuat.'),
                TextButton(
                  onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(
                    builder: (_) => KeluhanDetailScreen(ticketId: ticketId, data: data),
                  )),
                  child: const Text('Coba lagi'),
                ),
              ]);
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            if (snapshot.data!.docs.isEmpty) return const Text('Belum ada balasan dari CS.');
            return Column(children: [
              for (final doc in snapshot.data!.docs)
                ListTile(
                  leading: const Icon(Icons.support_agent),
                  title: Text(doc.data()['senderRole'] == 'cs' ? 'Customer Service' : 'Tim DesaPay'),
                  subtitle: Text((doc.data()['message'] ?? '').toString()),
                ),
            ]);
          },
        ),
      ],
    ),
  );
}
