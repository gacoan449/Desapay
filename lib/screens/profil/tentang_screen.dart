import 'package:flutter/material.dart';
import '../../config/app_tokens.dart';

class TentangScreen extends StatelessWidget {
  const TentangScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        title: const Text("Tentang & Ketentuan", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        backgroundColor: tokens.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: tokens.primary.withValues(alpha: 0.1), shape: BoxShape.circle),
                    child: Icon(Icons.account_balance_wallet_rounded, size: 48, color: tokens.primary),
                  ),
                  const SizedBox(height: 12),
                  Text("DesaPay v1.0.0", style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: tokens.textMain)),
                  Text("Platform PPOB & Pembayaran Digital", style: TextStyle(color: tokens.textSub, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 32),
            _buildSection(context, "Pasal 1: Definisi Layanan", 
                "DesaPay merupakan platform keagenan (PPOB) yang terintegrasi dengan aggregator bilyer nasional (Digiflazz & TriPay). Aplikasi ini melayani pembelian produk prabayar, pembayaran tagihan pascabayar, dan pergerakan saldo elektronik."),
            _buildSection(context, "Pasal 2: Keamanan Akun & Saldo", 
                "Pengguna wajib menjaga kerahasiaan PIN dan OTP. Segala kerugian yang diakibatkan oleh kelalaian pengguna dalam menjaga kredensial tidak menjadi tanggung jawab pihak pengembang DesaPay."),
            _buildSection(context, "Pasal 3: Service Level Agreement (SLA)", 
                "Proses top-up saldo dan transaksi produk digital akan diproses secara real-time (maksimal 3x24 jam kerja jika terjadi gangguan pada server pusat bilyer). Pengembalian dana (refund) atas transaksi yang dinyatakan GAGAL oleh sistem akan dikembalikan langsung ke saldo akun secara otomatis."),
            _buildSection(context, "Pasal 4: Pemblokiran Sepihak", 
                "Sistem keamanan DesaPay memiliki hak penuh untuk melakukan blokir akun secara instan jika terdeteksi adanya indikasi fraud, manipulasi API, atau spam request yang membahayakan server."),
            const SizedBox(height: 40),
            Center(child: Text("© 2026 DesaPay Network. All Rights Reserved.", style: TextStyle(fontSize: 11, color: tokens.textSub, fontWeight: FontWeight.bold))),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(BuildContext context, String title, String content) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: tokens.textMain)),
          const SizedBox(height: 8),
          Text(content, style: const TextStyle(color: tokens.textSub, fontSize: 13, height: 1.5), textAlign: TextAlign.justify),
        ],
      ),
    );
  }
}
