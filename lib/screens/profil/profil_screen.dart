import 'package:flutter/material.dart';

import '../../config/app_tokens.dart';
import '../../config/theme_controller.dart';
import '../../services/desapay_sound_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../services/hybrid_backend_service.dart';
import 'edit_profil_screen.dart';
import 'keamanan_screen.dart';
import 'bantuan_cs_screen.dart';
import 'tentang_screen.dart';
import '../saldo/penarikan_saldo_screen.dart';

class ProfilScreen extends StatefulWidget {
  const ProfilScreen({super.key});

  @override
  State<ProfilScreen> createState() => _ProfilScreenState();
}

class _ProfilScreenState extends State<ProfilScreen> {
  AppTokens get _tokens =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  String _nama = "Member DesaPay";
  String _kontak = "Belum terverifikasi";
  String? _fotoProfil;
  String _kycStatus = "BELUM";

  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadProfil();
  }

  Future<void> _loadProfil() async {
    final user = _auth.currentUser;

    if (user == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    try {
      final doc =
          await _firestore.collection('users').doc(user.uid).get();

      if (!mounted) return;

      if (doc.exists) {
        final data = doc.data() ?? {};
        var profileUrl = data['fotoProfil']?.toString();
        if (profileUrl != null && profileUrl.isNotEmpty && !profileUrl.startsWith('http')) {
          try {
            profileUrl = await HybridBackendService.createPrivateFileUrl(
              profileUrl,
              bucket: 'profile-images',
            );
          } catch (_) {
            profileUrl = null;
          }
        }
        if (!mounted) return;

        setState(() {
          _nama = (data['nama'] ??
                  user.displayName ??
                  "Member DesaPay")
              .toString();

          _kontak = (data['phone'] ??
                  user.phoneNumber ??
                  data['email'] ??
                  user.email ??
                  "Belum terverifikasi")
              .toString();

          _fotoProfil = profileUrl;

          _kycStatus =
              (data['kycStatus'] ?? "BELUM").toString().toUpperCase();
        });
      } else {
        setState(() {
          _nama = user.displayName ?? "Member DesaPay";
          _kontak =
              user.phoneNumber ?? user.email ?? "Belum terverifikasi";
        });
      }
    } catch (e) {
      debugPrint("Gagal memuat profil: $e");
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  String _labelKyc() {
    switch (_kycStatus) {
      case "APPROVED":
        return "Terverifikasi";
      case "PENDING":
        return "Menunggu Verifikasi";
      case "REJECTED":
        return "Ditolak";
      default:
        return "Belum Verifikasi";
    }
  }

  Color _kycColor() {
    switch (_kycStatus) {
      case "APPROVED":
        return _tokens.success;
      case "PENDING":
        return _tokens.warning;
      case "REJECTED":
        return _tokens.danger;
      default:
        return _tokens.textSub;
    }
  }

  Future<void> _bukaEditProfil() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const EditProfilScreen(),
      ),
    );

    if (result == true) {
      await _loadProfil();
    }
  }

  Future<void> _logout() async {
    final keluar = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: Row(
            children: [
              Icon(
                Icons.logout_rounded,
                color: _tokens.danger,
                size: 26,
              ),
              SizedBox(width: 10),
              Text(
                "Keluar Akun",
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                  color: _tokens.textMain,
                ),
              ),
            ],
          ),
          content: Text(
            "Apakah Anda yakin ingin keluar dari sesi aktif DesaPay?",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                "Batal",
                style: TextStyle(
                  color: _tokens.textSub,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _tokens.danger,
                elevation: 0,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(
                "Keluar",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (keluar != true) return;

    // Auth gate di lib/main.dart mendengarkan authStateChanges().
    // Setelah signOut, root akan otomatis menampilkan LoginScreen.
    // Jangan push LoginScreen kedua di atas root, karena halaman duplikat
    // ini akan tetap menutupi root setelah login berikutnya berhasil.
    try {
      await HybridBackendService.unregisterCurrentDevice();
    } catch (error, stackTrace) {
      debugPrint('Gagal unregister device saat logout: $error');
      debugPrint(stackTrace.toString());
    }

    await _auth.signOut();
    // Tidak perlu Navigator: DesaPayHome menangani perpindahan halaman.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _tokens.background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            expandedHeight: 220,
            pinned: true,
            elevation: 0,
            backgroundColor: _tokens.primary,
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      _tokens.primary,
                      Color(0xFF1E40AF),
                      _tokens.secondary,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        "Profil Pengguna",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 20),

                      Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withOpacity(0.85),
                                width: 2,
                              ),
                            ),
                            child: CircleAvatar(
                              radius: 42,
                              backgroundColor: Colors.white,
                              backgroundImage: _fotoProfil != null &&
                                      _fotoProfil!.isNotEmpty
                                  ? NetworkImage(_fotoProfil!)
                                  : null,
                              child: _fotoProfil == null ||
                                      _fotoProfil!.isEmpty
                                  ? Icon(
                                      Icons.person_rounded,
                                      size: 50,
                                      color: _tokens.primary,
                                    )
                                  : null,
                            ),
                          ),

                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: _kycColor(),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              _kycStatus == "APPROVED"
                                  ? Icons.verified_rounded
                                  : Icons.person_rounded,
                              color: Colors.white,
                              size: 14,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  // ==========================================
                  // DATA PROFIL
                  // ==========================================
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: _tokens.shadow.withOpacity(0.06),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        if (_loading)
                          const SizedBox(
                            height: 28,
                            width: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                            ),
                          )
                        else ...[
                          Text(
                            _nama,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: _tokens.textMain,
                            ),
                          ),

                          const SizedBox(height: 4),

                          Text(
                            _kontak,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _tokens.textSub,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),

                          const SizedBox(height: 10),

                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _kycColor().withOpacity(0.10),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _labelKyc(),
                              style: TextStyle(
                                color: _kycColor(),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),

                          const SizedBox(height: 16),

                          Divider(
                            color: _tokens.field,
                            height: 1,
                          ),

                          const SizedBox(height: 16),

                          SizedBox(
                            width: double.infinity,
                            child: _PressScale(
                              onTap: _bukaEditProfil,
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  color: _tokens.primary
                                      .withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _tokens.primary
                                        .withOpacity(0.20),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.edit_rounded,
                                      color: _tokens.primary,
                                      size: 16,
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      "Ubah Profil & Verifikasi KTP",
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: _tokens.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      "Pengaturan & Keamanan",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: _tokens.textSub,
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  Container(
                    decoration: BoxDecoration(
                      color: _tokens.surface,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: _tokens.shadow.withOpacity(0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        const Divider(height: 1),
                        if (ThemeController.instance != null)
                          AnimatedBuilder(
                            animation: ThemeController.instance!,
                            builder: (context, _) {
                              final tc = ThemeController.instance!;
                              return SwitchListTile(
                                secondary: Icon(
                                  tc.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                                  color: tc.isDarkMode ? const Color(0xFFF5C451) : _tokens.primary,
                                ),
                                title: Text(
                                  'Mode Dark · DesaPay Premier',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _tokens.textMain,
                                  ),
                                ),
                                subtitle: Text(
                                  tc.isDarkMode
                                      ? 'Tema gelap navy & emas aktif'
                                      : 'Ketuk untuk beralih ke tema gelap',
                                  style: TextStyle(fontSize: 12, color: _tokens.textSub),
                                ),
                                value: tc.isDarkMode,
                                onChanged: (_) => tc.toggleThemeMode(),
                              );
                            },
                          ),
                        const Divider(height: 1),
                        _SoundSettingTile(
                          title: 'Suara Transaksi',
                          subtitle: 'Nada klik bayar, berhasil, & gagal',
                          icon: Icons.payments_outlined,
                          initialValue: DesaPaySoundService.instance.isTrxEnabled,
                          onChanged: DesaPaySoundService.instance.setTrxEnabled,
                          onTest: () => DesaPaySoundService.instance.playSuccess(force: true),
                          tokens: _tokens,
                        ),
                        const Divider(height: 1),
                        _SoundSettingTile(
                          title: 'Suara Notifikasi DesaPay',
                          subtitle: 'Sonic logo DesaPay saat notifikasi masuk',
                          icon: Icons.notifications_active_outlined,
                          initialValue: DesaPaySoundService.instance.isNotifEnabled,
                          onChanged: DesaPaySoundService.instance.setNotifEnabled,
                          onTest: () => DesaPaySoundService.instance.playNotifBrand(force: true),
                          tokens: _tokens,
                        ),
                        const Divider(height: 1),
                        _menu(
                          Icons.account_balance_wallet_rounded,
                          "Penarikan Saldo",
                          "Ajukan dan pantau status penarikan",
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const PenarikanSaldoScreen(),
                              ),
                            );
                          },
                        ),

                        Divider(
                          height: 1,
                          indent: 56,
                          color: _tokens.field,
                        ),

                        _menu(
                          Icons.security_rounded,
                          "Keamanan Akun",
                          "PIN Transaksi & Biometrik",
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const KeamananScreen(),
                              ),
                            );
                          },
                        ),

                        Divider(
                          height: 1,
                          indent: 56,
                          color: _tokens.field,
                        ),

                        _menu(
                          Icons.headset_mic_rounded,
                          "Pusat Bantuan CS",
                          "Layanan Pelanggan 24/7",
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const BantuanCsScreen(),
                              ),
                            );
                          },
                        ),

                        Divider(
                          height: 1,
                          indent: 56,
                          color: _tokens.field,
                        ),

                        _menu(
                          Icons.info_outline_rounded,
                          "Tentang Aplikasi",
                          "DesaPay v1.0.0 (Production)",
                          () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    const TentangScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 32),

                  _PressScale(
                    onTap: _logout,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: _tokens.danger.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              _tokens.danger.withOpacity(0.15),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment:
                            MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.logout_rounded,
                            color: _tokens.danger,
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Text(
                            "Keluar Aplikasi",
                            style: TextStyle(
                              color: _tokens.danger,
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _tokens.primary.withOpacity(0.08),
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          color: _tokens.primary,
          size: 20,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          color: _tokens.textMain,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: _tokens.textSub,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: Icon(
        Icons.arrow_forward_ios_rounded,
        size: 14,
        color: _tokens.textSub,
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
    );
  }
}

// ============================================================
// MICRO INTERACTION KHUSUS PROFIL
// Tidak bergantung pada menu_item.dart
// ============================================================

class _PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;

  const _PressScale({
    required this.child,
    required this.onTap,
  });

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
      lowerBound: 0.0,
      upperBound: 0.04,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _controller.forward(),
      onTapUp: (_) {
        _controller.reverse();
        widget.onTap();
      },
      onTapCancel: () => _controller.reverse(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, child) {
          return Transform.scale(
            scale: 1.0 - _controller.value,
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _SoundSettingTile extends StatefulWidget {
  const _SoundSettingTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.initialValue,
    required this.onChanged,
    required this.onTest,
    required this.tokens,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool initialValue;
  final Future<void> Function(bool) onChanged;
  final Future<void> Function() onTest;
  final AppTokens tokens;

  @override
  State<_SoundSettingTile> createState() => _SoundSettingTileState();
}

class _SoundSettingTileState extends State<_SoundSettingTile> {
  late bool _enabled = widget.initialValue;

  @override
  void initState() {
    super.initState();
    DesaPaySoundService.instance.init().then((_) {
      if (!mounted) return;
      final current = widget.title == 'Suara Transaksi'
          ? DesaPaySoundService.instance.isTrxEnabled
          : DesaPaySoundService.instance.isNotifEnabled;
      if (current != _enabled) {
        setState(() => _enabled = current);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(widget.icon, color: widget.tokens.primary),
      title: Text(
        widget.title,
        style: TextStyle(
          fontWeight: FontWeight.w700,
          color: widget.tokens.textMain,
        ),
      ),
      subtitle: Row(
        children: [
          Expanded(
            child: Text(
              widget.subtitle,
              style: TextStyle(fontSize: 12, color: widget.tokens.textSub),
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: widget.onTest,
            icon: const Icon(Icons.volume_up_rounded, size: 14),
            label: const Text('Tes Suara', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
      trailing: Switch(
        value: _enabled,
        onChanged: (val) async {
          setState(() => _enabled = val);
          await widget.onChanged(val);
        },
      ),
    );
  }
}
