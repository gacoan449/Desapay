import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../screens/saldo/topup_saldo_screen.dart';
import '../../screens/saldo/penarikan_saldo_screen.dart';
import '../../services/saldo_service.dart';

const _walletBlue = Color(0xFF125BC3);

class WalletHubPage extends StatelessWidget {
  const WalletHubPage({super.key});
  static final ISaldoService _saldoService = SaldoService();

  String _money(int value) => NumberFormat.currency(
    locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0,
  ).format(value);

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(body: Center(
        child: Text('Silakan login untuk membuka Dompet DesaPay.'),
      ));
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FD),
      appBar: AppBar(
        title: const Text('Dompet DesaPay',
          style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: Colors.white,
        elevation: 0,
      ),
      body: StreamBuilder<int>(
        stream: _saldoService.streamSaldo(user.uid),
        builder: (context, snapshot) {
          final balance = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0752D5), Color(0xFF08A7E8)],
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: _walletBlue.withOpacity(.18),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('SALDO TERSEDIA', style: TextStyle(
                      color: Colors.white70, fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    )),
                    const SizedBox(height: 12),
                    Text(
                      snapshot.hasError
                          ? 'Saldo belum dapat dimuat'
                          : balance == null ? 'Memuat saldo...' : _money(balance),
                      style: const TextStyle(
                        color: Colors.white, fontSize: 29,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('Saldo tersedia di rekening DesaPay',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(
                          backgroundColor: Colors.white30, color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: _action(context, Icons.add_card_rounded,
                    'Top Up', () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const TopupSaldoScreen())))),
                  const SizedBox(width: 12),
                  Expanded(child: _action(context, Icons.account_balance_wallet_outlined,
                    'Tarik Saldo', () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const PenarikanSaldoScreen())))),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE5EBF4)),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.verified_user_outlined, color: _walletBlue),
                    SizedBox(width: 12),
                    Expanded(child: Text(
                      'Keamanan transaksi: top up default diproses melalui verifikasi manual dan dikonfirmasi admin Finance. Jangan pernah membagikan PIN atau OTP.',
                      style: TextStyle(height: 1.45, color: Color(0xFF526174)),
                    )),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _action(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Column(
            children: [
              Icon(icon, color: _walletBlue, size: 28),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(
                fontWeight: FontWeight.w800, color: Color(0xFF17243A),
              )),
            ],
          ),
        ),
      ),
    );
  }
}
