import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';

import '../services/hybrid_backend_service.dart';

class AdminCsPage extends StatefulWidget {
  const AdminCsPage({super.key});

  @override
  State<AdminCsPage> createState() => _AdminCsPageState();
}

class _AdminCsPageState extends State<AdminCsPage> {
  final _search = TextEditingController();
  final _reply = TextEditingController();
  final _note = TextEditingController();
  String _status = 'Semua';
  String? _selectedId;
  bool _busy = false;
  Map<String, dynamic>? _report;
  String? _contextId;
  Map<String, dynamic>? _context;

  static const _templates = [
    'Terima kasih sudah menghubungi DesaPay. Kami sedang memeriksa kendala Anda.',
    'Mohon maaf atas ketidaknyamanannya. Tim kami sedang menindaklanjuti laporan ini.',
    'Pemeriksaan telah selesai. Silakan periksa kembali status transaksi Anda.',
  ];

  @override
  void dispose() {
    _search.dispose();
    _reply.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _call(String name, Map<String, dynamic> args) async {
    await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
        .httpsCallable(name).call(args);
  }

  Future<void> _replyTicket(Map<String, dynamic> ticket) async {
    final message = _reply.text.trim();
    if (message.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _call('adminCsReplyComplaint', {
        'ticketId': _selectedId,
        'message': message,
      });
      // Firestore notification is authoritative; push is best-effort through Supabase.
      if (HybridBackendService.isConfigured) {
        try {
          await HybridBackendService.client.functions.invoke(
            'send-complaint-push',
            body: {'uid': ticket['uid'], 'ticketId': _selectedId},
          );
        } catch (_) {
          _snack('Balasan tersimpan. Push belum terkirim; notifikasi tetap tersedia di aplikasi.');
        }
      }
      _reply.clear();
      _snack('Balasan berhasil dikirim ke pengguna.');
    } catch (e) {
      _snack('Gagal mengirim balasan. Periksa akses dan koneksi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateTicket(Map<String, dynamic> patch) async {
    final id = _selectedId;
    if (id == null) return;
    setState(() => _busy = true);
    try {
      await _call('adminCsUpdateComplaint', {'ticketId': id, ...patch});
      _snack('Keluhan berhasil diperbarui.');
    } catch (e) {
      _snack('Perubahan gagal disimpan.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadContext(String ticketId) async {
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
          .httpsCallable('adminCsGetComplaintContext').call({'ticketId': ticketId});
      if (mounted && result.data is Map && _selectedId == ticketId) {
        setState(() { _contextId = ticketId; _context = Map<String, dynamic>.from(result.data as Map); });
      }
    } catch (_) {
      if (mounted) _snack('Profil pengguna atau transaksi terkait tidak dapat dimuat.');
    }
  }

  Future<void> _checkProviderStatus() async {
    if (_selectedId == null) return;
    setState(() => _busy = true);
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
          .httpsCallable('adminCsRecheckDigiflazzStatus').call({'ticketId': _selectedId});
      final data = result.data is Map ? Map<String, dynamic>.from(result.data as Map) : <String, dynamic>{};
      _snack('Digiflazz: ${data['status'] ?? 'Tidak diketahui'} • ${data['message'] ?? ''}');
    } on FirebaseFunctionsException catch (error) {
      _snack(error.message ?? 'Cek status belum dapat dilakukan.');
    } catch (_) {
      _snack('Cek status Digiflazz gagal. Coba lagi setelah satu menit.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestRefund() async {
    final reason = TextEditingController();
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Ajukan pemeriksaan refund'),
        content: TextField(controller: reason, maxLines: 3, maxLength: 500,
          decoration: const InputDecoration(labelText: 'Alasan pengajuan', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Ajukan')),
        ],
      ),
    );
    final value = reason.text.trim();
    reason.dispose();
    if (approved != true || value.isEmpty || _selectedId == null) return;
    setState(() => _busy = true);
    try {
      await _call('adminCsRequestRefund', {'ticketId': _selectedId, 'reason': value});
      _snack('Permintaan refund dicatat untuk ditinjau. Saldo tidak diubah oleh CS.');
    } catch (_) {
      _snack('Pengajuan refund gagal. Pastikan transaksi terkait tersedia.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadReport() async {
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'asia-southeast2')
          .httpsCallable('adminCsComplaintReport').call();
      if (mounted && result.data is Map) {
        setState(() => _report = Map<String, dynamic>.from(result.data as Map));
      }
    } catch (_) {
      _snack('Laporan belum dapat dimuat.');
    }
  }

  void _snack(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  bool _isLate(Map<String, dynamic> d) {
    final created = d['waktuMasuk'];
    if (created is! Timestamp || d['status'] == 'Selesai' || d['status'] == 'Ditolak') return false;
    return DateTime.now().difference(created.toDate()) > const Duration(hours: 24);
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(width: 260, child: TextField(
                controller: _search,
                decoration: const InputDecoration(labelText: 'Cari nama, UID, atau isi keluhan', prefixIcon: Icon(Icons.search), border: OutlineInputBorder(), isDense: true),
                onChanged: (_) => setState(() {}),
              )),
              DropdownButton<String>(
                value: _status,
                items: ['Semua', 'Pending', 'Diproses', 'Selesai', 'Ditolak']
                    .map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (v) => setState(() => _status = v ?? 'Semua'),
              ),
              OutlinedButton.icon(onPressed: _loadReport, icon: const Icon(Icons.analytics_outlined), label: const Text('Laporan')),
            ],
          ),
        ),
        if (_report != null) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Card(child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 22, runSpacing: 8, children: [
              Text('Sampel: ${_report!['sampleSize'] ?? 0}'),
              Text('Selesai: ${((_report!['completionRate'] as num? ?? 0) * 100).toStringAsFixed(1)}%'),
              Text('Respons rata-rata: ${_report!['averageResponseMinutes'] ?? '-'} menit'),
              if (_report!['limited'] == true) const Text('Maks. 500 data terakhir'),
            ]),
          )),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('keluhan_pelanggan')
                .orderBy('waktuMasuk', descending: true).limit(200).snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) return const Center(child: Text('Gagal memuat antrean keluhan.'));
              if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
              final term = _search.text.trim().toLowerCase();
              final docs = snapshot.data!.docs.where((doc) {
                final d = doc.data();
                final matchesStatus = _status == 'Semua' || d['status'] == _status;
                final matchesText = term.isEmpty ||
                    ['namaUser', 'uid', 'pesan', 'phoneUser'].any(
                      (k) => (d[k] ?? '').toString().toLowerCase().contains(term));
                return matchesStatus && matchesText;
              }).toList();
              if (docs.isNotEmpty && _selectedId != null && _contextId != _selectedId) {
                final selectedId = _selectedId!;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _contextId != selectedId) _loadContext(selectedId);
                });
              }
              if (_selectedId == null && docs.isNotEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _selectedId == null) setState(() => _selectedId = docs.first.id);
                });
              }
              final selected = docs.where((d) => d.id == _selectedId).toList();
              final selectedData = selected.isEmpty ? null : selected.first.data();
              return LayoutBuilder(builder: (context, constraints) {
                final compact = constraints.maxWidth < 850;
                if (compact) {
                  return ListView(children: [
                    SizedBox(height: 360, child: _queue(docs)),
                    if (selectedData != null)
                      SizedBox(height: 850, child: _detail(selectedData, currentUid)),
                  ]);
                }
                return Row(children: [
                  SizedBox(width: 360, child: _queue(docs)),
                  const VerticalDivider(width: 1),
                  Expanded(child: selectedData == null
                      ? const Center(child: Text('Pilih keluhan untuk melihat detail.'))
                      : _detail(selectedData, currentUid)),
                ]);
              });
            },
          ),
        ),
      ],
    );
  }

  Widget _queue(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    if (docs.isEmpty) return const Center(child: Text('Tidak ada keluhan yang cocok.'));
    return ListView.separated(
      shrinkWrap: true,
      itemCount: docs.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final doc = docs[i];
        final d = doc.data();
        final late = _isLate(d);
        return ListTile(
          selected: doc.id == _selectedId,
          title: Text((d['namaUser'] ?? 'Pengguna').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${d['kategori'] ?? 'lainnya'} • ${d['status'] ?? 'Pending'}\n${d['pesan'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: late ? const Chip(label: Text('SLA lewat'), visualDensity: VisualDensity.compact) : null,
          onTap: () => setState(() { _selectedId = doc.id; _contextId = null; _context = null; }),
        );
      },
    );
  }

  Widget _detail(Map<String, dynamic> d, String currentUid) {
    final id = _selectedId;
    if (id == null) return const SizedBox.shrink();
    final assigned = (d['assigneeUid'] ?? '').toString();
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text((d['namaUser'] ?? 'Pengguna').toString(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        SelectableText('UID: ${d['uid'] ?? '-'} • Kontak: ${d['phoneUser'] ?? '-'}'),
        if (_contextId == id && _context?['user'] is Map) ...[
          const SizedBox(height: 8),
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Profil pengguna', style: TextStyle(fontWeight: FontWeight.bold)),
            Text('Nama: ${(_context!['user'] as Map)['name'] ?? '-'}'),
            Text('Email: ${(_context!['user'] as Map)['email'] ?? '-'}'),
            Text('Telepon: ${(_context!['user'] as Map)['phone'] ?? '-'}'),
            Text('Membership: ${(_context!['user'] as Map)['member'] ?? '-'} • KYC: ${(_context!['user'] as Map)['kycStatus'] ?? '-'}'),
          ]))),
        ],
        if (_contextId == id && _context?['transaction'] is Map) ...[
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Transaksi terkait', style: TextStyle(fontWeight: FontWeight.bold)),
            Text('Produk: ${(_context!['transaction'] as Map)['productName'] ?? '-'}'),
            Text('Status: ${(_context!['transaction'] as Map)['status'] ?? '-'}'),
            Text('ID: ${(_context!['transaction'] as Map)['id'] ?? '-'}'),
          ]))),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          Chip(label: Text((d['kategori'] ?? 'lainnya').toString())),
          Chip(label: Text((d['status'] ?? 'Pending').toString())),
          if (_isLate(d)) const Chip(label: Text('SLA terlambat')),
        ]),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Text((d['pesan'] ?? '').toString()))),
        if (d['transactionId'] is String && (d['transactionId'] as String).isNotEmpty) ...[
          SelectableText('Transaksi terkait: ${d['transactionId']}'),
          OutlinedButton.icon(
            onPressed: _busy ? null : _checkProviderStatus,
            icon: const Icon(Icons.sync),
            label: const Text('Cek Ulang Status Digiflazz'),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _requestRefund,
            icon: const Icon(Icons.assignment_return_outlined),
            label: Text(d['refundRequest'] is Map && (d['refundRequest'] as Map)['status'] == 'REQUESTED'
                ? 'Refund sudah diajukan' : 'Ajukan Refund untuk Ditinjau'),
          ),
        ],
        if (d['lastProviderCheck'] is Map)
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Hasil cek terakhir Digiflazz', style: TextStyle(fontWeight: FontWeight.bold)),
            Text('Status: ${(d['lastProviderCheck'] as Map)['status'] ?? '-'}'),
            Text('Pesan: ${(d['lastProviderCheck'] as Map)['message'] ?? '-'}'),
          ]))),
        if (d['attachmentPaths'] is List)
          for (final path in (d['attachmentPaths'] as List).whereType<String>())
            Card(child: Padding(padding: const EdgeInsets.all(8), child: FutureBuilder(
              future: FirebaseStorage.instance.ref(path).getData(5 * 1024 * 1024),
              builder: (context, snapshot) {
                if (snapshot.hasError) return const Text('Lampiran tidak dapat ditampilkan.');
                if (!snapshot.hasData) return const LinearProgressIndicator();
                return Image.memory(snapshot.data!, height: 180, width: double.infinity, fit: BoxFit.contain);
              },
            ))),
        const SizedBox(height: 12),
        const Text('Riwayat percakapan', style: TextStyle(fontWeight: FontWeight.bold)),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('keluhan_pelanggan').doc(id)
              .collection('percakapan').orderBy('createdAt').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Riwayat tidak dapat dimuat.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            if (snapshot.data!.docs.isEmpty) return const Text('Belum ada balasan.');
            return Column(children: [
              for (final item in snapshot.data!.docs)
                ListTile(
                  leading: const Icon(Icons.chat_bubble_outline),
                  title: Text(item.data()['senderRole'] == 'cs' ? 'Customer Service' : 'Admin'),
                  subtitle: Text((item.data()['message'] ?? '').toString()),
                ),
            ]);
          },
        ),
        const Divider(),
        const Text('Tindak lanjut', style: TextStyle(fontWeight: FontWeight.bold)),
        DropdownButtonFormField<String>(
          value: (d['status'] ?? 'Pending').toString(),
          decoration: const InputDecoration(labelText: 'Status'),
          items: ['Pending', 'Diproses', 'Selesai', 'Ditolak']
              .map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
          onChanged: _busy ? null : (v) { if (v != null) _updateTicket({'status': v}); },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: (d['priority'] ?? 'Normal').toString(),
          decoration: const InputDecoration(labelText: 'Prioritas'),
          items: ['Rendah', 'Normal', 'Tinggi', 'Urgent']
              .map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
          onChanged: _busy ? null : (v) { if (v != null) _updateTicket({'priority': v}); },
        ),
        const SizedBox(height: 10),
        TextFormField(
          initialValue: assigned.isEmpty ? currentUid : assigned,
          decoration: const InputDecoration(labelText: 'UID petugas yang ditugaskan'),
          onFieldSubmitted: (v) => _updateTicket({'assigneeUid': v.trim()}),
        ),
        const SizedBox(height: 10),
        TextField(controller: _note, maxLines: 2, decoration: const InputDecoration(labelText: 'Catatan internal (tidak terlihat pengguna)', border: OutlineInputBorder())),
        Align(alignment: Alignment.centerRight, child: TextButton(
          onPressed: _busy ? null : () => _updateTicket({'internalNote': _note.text.trim()}),
          child: const Text('Simpan catatan internal'),
        )),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance.collection('keluhan_pelanggan').doc(id)
              .collection('catatan_internal').orderBy('createdAt', descending: true).limit(20).snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final item in snapshot.data!.docs)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Catatan internal'),
                  subtitle: Text((item.data()['note'] ?? '').toString()),
                ),
            ]);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          decoration: const InputDecoration(labelText: 'Template balasan cepat'),
          items: _templates.map((s) => DropdownMenuItem(value: s, child: Text(s, maxLines: 2, overflow: TextOverflow.ellipsis))).toList(),
          onChanged: (v) => _reply.text = v ?? '',
        ),
        const SizedBox(height: 10),
        TextField(controller: _reply, maxLines: 3, maxLength: 2000, decoration: const InputDecoration(labelText: 'Balasan untuk pengguna', border: OutlineInputBorder())),
        FilledButton.icon(
          onPressed: _busy ? null : () => _replyTicket(d),
          icon: const Icon(Icons.send),
          label: Text(_busy ? 'Mengirim...' : 'Kirim Balasan'),
        ),
        const SizedBox(height: 10),
        const Text('Pemeriksaan ulang status Digiflazz harus dilakukan melalui modul Transaksi yang tersedia. Modul CS tidak mengubah status provider atau saldo secara langsung.',
          style: TextStyle(fontSize: 12, color: Colors.black54)),
      ],
    );
  }
}
