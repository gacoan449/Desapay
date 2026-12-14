import 'package:flutter/material.dart';
import '../../config/app_tokens.dart';
import '../../services/security_service.dart';
import 'ubah_password_screen.dart';
import 'ubah_pin_screen.dart';

class KeamananScreen extends StatefulWidget {
  const KeamananScreen({super.key});

  @override
  State<KeamananScreen> createState() => _KeamananScreenState();
}

class _KeamananScreenState extends State<KeamananScreen> {
  final SecurityService _securityService = SecurityService();

  bool _biometricEnabled = false;
  bool _loadingBiometric = true;

  AppTokens get _tokens => Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  @override
  void initState() {
    super.initState();
    _loadBiometricStatus();
  }

  // ============================================================
  // MEMUAT STATUS BIOMETRIK
  // ============================================================
  Future<void> _loadBiometricStatus() async {
    final enabled = await _securityService.isBiometricEnabled();

    if (!mounted) return;

    setState(() {
      _biometricEnabled = enabled;
      _loadingBiometric = false;
    });
  }

  // ============================================================
  // AKTIFKAN / NONAKTIFKAN BIOMETRIK
  // ============================================================
  Future<void> _toggleBiometric(bool value) async {
    if (_loadingBiometric) return;

    if (value) {
      setState(() {
        _loadingBiometric = true;
      });

      final available =
          await _securityService.isBiometricAvailable();

      if (!available) {
        if (!mounted) return;

        setState(() {
          _loadingBiometric = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Biometrik tidak tersedia atau belum diatur pada perangkat ini.',
            ),
          ),
        );

        return;
      }

      final success =
          await _securityService.enableBiometric();

      if (!mounted) return;

      setState(() {
        _biometricEnabled = success;
        _loadingBiometric = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? 'Login biometrik berhasil diaktifkan.'
                : 'Verifikasi biometrik gagal.',
          ),
        ),
      );

      return;
    }

    // ==========================================================
    // NONAKTIFKAN BIOMETRIK
    // ==========================================================
    setState(() {
      _loadingBiometric = true;
    });

    await _securityService.disableBiometric();

    if (!mounted) return;

    setState(() {
      _biometricEnabled = false;
      _loadingBiometric = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Login biometrik telah dinonaktifkan.',
        ),
      ),
    );
  }

  // ============================================================
  // BUKA UBAH PIN
  // ============================================================
  Future<void> _openPinScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const UbahPinScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _tokens.background,

      appBar: AppBar(
        title: const Text(
          "Keamanan Akun",
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: _tokens.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
      ),

      body: ListView(
        padding: const EdgeInsets.all(20),

        children: [
          Container(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.onPrimary,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _tokens.field,
              ),
            ),

            child: Column(
              children: [

                // ==================================================
                // UBAH PIN TRANSAKSI
                // ==================================================
                ListTile(
                  leading: Icon(
                    Icons.pin_rounded,
                    color: _tokens.primary,
                  ),

                  title: const Text(
                    "Ubah PIN Transaksi",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),

                  subtitle: const Text(
                    "6 digit angka rahasia",
                    style: TextStyle(
                      fontSize: 12,
                      color: _tokens.textSub,
                    ),
                  ),

                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 14,
                  ),

                  // ==================================================
                  // SUDAH TERHUBUNG KE UBAH PIN
                  // ==================================================
                  onTap: _openPinScreen,
                ),

                Divider(
                  height: 1,
                  indent: 50,
                  color: _tokens.field,
                ),

                // ==================================================
                // UBAH KATA SANDI
                // ==================================================
                ListTile(
                  leading: Icon(
                    Icons.lock_rounded,
                    color: _tokens.primary,
                  ),

                  title: const Text(
                    "Ubah Kata Sandi",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),

                  subtitle: const Text(
                    "Untuk login ke aplikasi",
                    style: TextStyle(
                      fontSize: 12,
                      color: _tokens.textSub,
                    ),
                  ),

                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 14,
                  ),

                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            const UbahPasswordScreen(),
                      ),
                    );
                  },
                ),

                Divider(
                  height: 1,
                  indent: 50,
                  color: _tokens.field,
                ),

                // ==================================================
                // LOGIN BIOMETRIK
                // ==================================================
                SwitchListTile(
                  value: _biometricEnabled,

                  activeColor: _tokens.primary,

                  secondary: _loadingBiometric
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(
                          Icons.fingerprint_rounded,
                          color: _tokens.primary,
                        ),

                  title: const Text(
                    "Login Biometrik",
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),

                  subtitle: const Text(
                    "Gunakan Sidik Jari / Face ID",
                    style: TextStyle(
                      fontSize: 12,
                      color: _tokens.textSub,
                    ),
                  ),

                  onChanged: _loadingBiometric
                      ? null
                      : _toggleBiometric,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
