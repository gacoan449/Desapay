import 'package:flutter/material.dart';
import '../config/app_tokens.dart';
import 'package:intl/intl.dart';
import 'menu_item.dart'; // Menggunakan standarisasi CustomBounce dari arsitektur menu sebelumnya

/// Dummy Screen Fallback jika TopupSaldoScreen belum diinisialisasi secara penuh di modul lain
class TopupSaldoScreen extends StatelessWidget {
  const TopupSaldoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Scaffold(
      appBar: AppBar(
        title: const Text("Top Up Saldo"),
        backgroundColor: tokens.primary,
        foregroundColor: Colors.white,
      ),
      body: const Center(
        child: Text("Halaman Pengisian Saldo DesaPay"),
      ),
    );
  }
}

/// Widget Stateless Komponen Kartu Informasi Saldo Premium DesaPay (Presentation Layer)
class SaldoCard extends StatelessWidget {
  final int saldo; // Menggunakan tipe data int untuk menjamin konsistensi skema database finansial kita

  const SaldoCard({
    super.key, 
    required this.saldo,
  });

  // Deklarasi properti desain di tingkat kelas sebagai konstanta untuk menjaga efisiensi RAM (Zero Memory Leak)
  /// Helper pemformatan mata uang Rupiah berbasis int (Type-Safe & No Crash)
  String _formatKeRupiah(int nominal) {
    return NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    ).format(nominal);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<AppTokens>() ?? AppTokens.light;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tokens.radiusCard + 2),
        gradient: tokens.heroGradient,
        border: Border.all(color: tokens.glassBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: tokens.primary.withValues(alpha: 0.24),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.radiusCard + 2),
        child: Stack(
          children: [
            Positioned(
              left: -60,
              top: -80,
              child: Transform.rotate(
                angle: -0.35,
                child: Container(
                  width: 220,
                  height: 170,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0.16),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: -36,
              top: -36,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      tokens.secondary.withValues(alpha: 0.30),
                      tokens.secondary.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.26),
                            width: 0.8,
                          ),
                        ),
                        child: const Icon(
                          Icons.account_balance_wallet_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        "Saldo DesaPay Anda",
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _formatKeRupiah(saldo),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 29,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      CustomBounce(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const TopupSaldoScreen(),
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(100),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.14),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.add_circle_rounded,
                                color: tokens.primary,
                                size: 18,
                              ),
                              const SizedBox(width: 7),
                              Text(
                                "Isi Saldo",
                                style: TextStyle(
                                  color: tokens.primary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
