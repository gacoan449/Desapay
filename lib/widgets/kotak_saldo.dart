import 'dart:async';
import '../config/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import '../services/saldo_service.dart';

/// Widget Dashboard Informasi Saldo Pengguna DesaPay (Presentation Layer)
class KotakSaldo extends StatefulWidget {
  const KotakSaldo({super.key});

  @override
  State<KotakSaldo> createState() => _KotakSaldoState();
}

class _KotakSaldoState extends State<KotakSaldo> with SingleTickerProviderStateMixin {
  final ISaldoService _saldoService = SaldoService();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  
  late AnimationController _rotationController;
  Stream<int>? _saldoStream;
  bool _isRefreshing = false;

  // Nilai konstan visual dideklarasikan di tingkat kelas demi efisiensi render (No Memory Leak)
  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _inisialisasiStreamSaldo();
  }

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  /// Membangun koneksi saldo langsung dari PostgreSQL/Supabase.
  void _inisialisasiStreamSaldo() {
    final User? currentUser = _auth.currentUser;
    if (currentUser != null) {
      _saldoStream = _saldoService.streamSaldo(currentUser.uid);
    }
  }

  /// Simulasi manual trigger refresh untuk memberikan animasi taktil premium pada ikon
  Future<void> _manualRefreshTrigger() async {
    if (_isRefreshing) return;

    setState(() {
      _isRefreshing = true;
    });
    
    _rotationController.repeat();

    // Memberikan delay jeda visual agar animasi rotasi berputar halus setara GoPay/OVO
    await Future.delayed(const Duration(milliseconds: 1000));
    
    if (!mounted) return;
    
    _rotationController.stop();
    _rotationController.reset();
    
    setState(() {
      _isRefreshing = false;
    });
  }

  /// Helper format mata uang Rupiah internal berbasis int (Type-Safe & No Crash)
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
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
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
                        const SizedBox(height: 14),
                        StreamBuilder<int>(
                          stream: _saldoStream,
                          builder: (context, snapshot) {
                            final saldoAktif = snapshot.data;
                            final display = snapshot.hasError
                                ? 'Saldo gagal dimuat'
                                : saldoAktif == null
                                    ? 'Memuat saldo...'
                                    : _formatKeRupiah(saldoAktif);

                            return FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                display,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.28),
                        width: 1,
                      ),
                    ),
                    child: RotationTransition(
                      turns: _rotationController,
                      child: IconButton(
                        icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 22),
                        tooltip: "Perbarui Tampilan",
                        onPressed: _isRefreshing ? null : _manualRefreshTrigger,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                      ),
                    ),
                  )
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
