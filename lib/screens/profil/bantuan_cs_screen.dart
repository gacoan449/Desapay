import 'package:flutter/material.dart';
import 'keluhan_saya_screen.dart';

class BantuanCsScreen extends StatelessWidget {
  const BantuanCsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pusat Bantuan CS'),
        actions: [
          TextButton(
            onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const KeluhanSayaScreen())),
            child: const Text('Keluhan Saya'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.support_agent_rounded, size: 56),
          const SizedBox(height: 16),
          const Text('Kami siap membantu',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text('Buat tiket keluhan untuk transaksi gagal, saldo, akun, atau hal lainnya. Sertakan transaksi terkait dan foto pendukung bila diperlukan.',
            textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const BuatKeluhanScreen())),
            icon: const Icon(Icons.add_comment_outlined),
            label: const Text('Buat Keluhan'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const KeluhanSayaScreen())),
            icon: const Icon(Icons.history),
            label: const Text('Lihat Keluhan Saya'),
          ),
        ],
      ),
    );
  }
}
