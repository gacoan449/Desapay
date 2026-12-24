import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DigiflazzTestPage extends StatefulWidget {
  const DigiflazzTestPage({super.key});

  @override
  State<DigiflazzTestPage> createState() => _DigiflazzTestPageState();
}

class _DigiflazzTestPageState extends State<DigiflazzTestPage> {
  bool _busy = false;
  Map<String, dynamic>? _result;
  String? _error;

  Future<void> _runTest() async {
    if (_busy) return;
    setState(() { _busy = true; _result = null; _error = null; });
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Sesi admin berakhir. Login kembali.');
      // Do not force-refresh the Firebase ID token here. AdminAuthGate listens
      // to idTokenChanges(); a forced refresh rebuilds AdminShell and resets
      // the selected admin page back to Ringkasan while this test is running.
      final response = await Supabase.instance.client.functions.invoke(
        'digiflazz-test',
        body: const {'action': 'test'},
      );
      if (response.status < 200 || response.status >= 300 || response.data is! Map) {
        final data = response.data is Map
            ? Map<String, dynamic>.from(response.data as Map)
            : <String, dynamic>{};
        throw StateError((data['error'] ?? 'Tes Digiflazz gagal.').toString());
      }
      if (mounted) setState(() => _result = Map<String, dynamic>.from(response.data as Map));
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final success = result?['success'] == true;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text('Tes Koneksi Digiflazz (Development)',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        const Text(
          'Fitur ini hanya tersedia di Portal Web Super Admin. Permintaan menggunakan kredensial Development dan testing=true; tidak membuat transaksi pelanggan serta tidak memotong saldo.',
        ),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.shield_outlined),
                SizedBox(width: 10),
                Expanded(child: Text('Akses Super Admin + TOTP diverifikasi ulang di server')),
              ]),
              const SizedBox(height: 12),
              const Text('SKU dan nomor uji dibaca dari Supabase Secrets. Keduanya tidak dapat diubah dari browser.'),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _busy ? null : _runTest,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(_busy ? 'Menghubungi Digiflazz...' : 'Jalankan Tes Development'),
              ),
            ]),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          ),
        ],
        if (result != null) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(success ? Icons.check_circle : Icons.info_outline,
                      color: success ? Colors.green : Colors.orange),
                  const SizedBox(width: 8),
                  Text(success ? 'Provider merespons SUCCESS' : 'Hasil tes: ${result['outcome'] ?? 'UNKNOWN'}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
                const Divider(height: 24),
                _line('Mode', result['mode']),
                _line('Status provider', result['provider_status']),
                _line('SKU uji', result['buyer_sku_code']),
                _line('Reference ID', result['ref_id']),
                _line('Pesan', result['message']),
                const SizedBox(height: 8),
                Text((result['note'] ?? '').toString(),
                    style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
          ),
        ],
      ],
    );
  }

  Widget _line(String label, dynamic value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 130, child: Text(label, style: const TextStyle(color: Colors.black54))),
      Expanded(child: SelectableText((value ?? '-').toString())),
    ]),
  );
}
