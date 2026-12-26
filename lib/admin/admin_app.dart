import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import '../core/errors/user_facing_error.dart';
import 'package:intl/intl.dart';

import '../screens/admin/admin_main_dashboard_screen.dart';
import '../screens/belanjaku/admin/admin_belanjaku_dashboard_screen.dart';
import 'widgets/admin_cursor_table.dart';
import 'admin_pricing_page.dart';
import 'admin_voucher_page.dart';
import 'admin_cs_page.dart';
import 'admin_home_layout_page.dart';
import 'admin_belanjaku_layout_page.dart';
import 'admin_menu_services_page.dart';
import 'admin_theme_editor_page.dart';
import '../services/admin_operations_backend_service.dart';
import 'admin_banner_editor_page.dart';
import 'admin_sahabat_config_page.dart';
import 'admin_games_page.dart';
import 'digiflazz_test_page.dart';

const _brand = Color(0xFF125BC3);
const _surface = Color(0xFFF5F7FB);

class AdminRole {
  const AdminRole._();

  static const superAdmin = 'super_admin';
  static const finance = 'finance';
  static const cs = 'cs';
  static const marketing = 'marketing';
  static const ops = 'ops';

  static const all = {superAdmin, finance, cs, marketing, ops};

  static String label(String role) => switch (role) {
        superAdmin => 'Super Admin',
        'user' => 'Pengguna',
        finance => 'Finance',
        cs => 'Customer Service',
        marketing => 'Marketing',
        ops => 'Operasional',
        _ => 'Tidak dikenal',
      };

  static bool has(String role, Set<String> allowed) => allowed.contains(role);
}

class AdminPortalApp extends StatelessWidget {
  const AdminPortalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DesaPay Admin',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _brand),
        scaffoldBackgroundColor: _surface,
        useMaterial3: true,
        cardTheme: const CardThemeData(
          elevation: 0,
          color: Colors.white,
          margin: EdgeInsets.zero,
        ),
      ),
      home: const AdminAuthGate(),
    );
  }
}

class AdminAuthGate extends StatelessWidget {
  const AdminAuthGate({super.key});

  Future<_AdminIdentity> _identity(User user) async {
    final result = await user.getIdTokenResult(true);
    final claims = result.claims ?? const <String, dynamic>{};
    final role = (claims['adminRole'] ?? '').toString();
    final firebaseClaims = claims['firebase'];
    final secondFactor = firebaseClaims is Map
        ? firebaseClaims['sign_in_second_factor']
        : null;
    final mfaVerified = secondFactor == 'totp';
    if (!AdminRole.all.contains(role)) {
      return const _AdminIdentity.denied(
        'Akun ini belum memiliki custom claim adminRole yang sah.',
      );
    }
    // Keep the CS role aligned when the CS/F6 module becomes active.
    if ((role == AdminRole.superAdmin ||
            role == AdminRole.finance ||
            role == AdminRole.ops ||
            role == AdminRole.marketing) &&
        !mfaVerified) {
      return _AdminIdentity.mfaRequired(role);
    }
    return _AdminIdentity.allowed(role);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.idTokenChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _LoadingPage();
        }
        final user = snapshot.data;
        if (user == null) return const AdminLoginPage();
        return FutureBuilder<_AdminIdentity>(
          key: ValueKey(user.uid),
          future: _identity(user),
          builder: (context, identitySnapshot) {
            if (identitySnapshot.connectionState == ConnectionState.waiting) {
              return const _LoadingPage();
            }
            final identity = identitySnapshot.data;
            if (identity?.needsMfa == true) {
              return AdminMfaEnrollmentPage(user: user);
            }
            if (identity == null || !identity.allowed) {
              return _AccessDeniedPage(
                message: identity?.message ?? 'Identitas admin tidak dapat diverifikasi.',
                onSignOut: () => FirebaseAuth.instance.signOut(),
              );
            }
            return AdminShell(role: identity.role!, email: user.email ?? '');
          },
        );
      },
    );
  }
}

class _AdminIdentity {
  final bool allowed;
  final bool needsMfa;
  final String? role;
  final String? message;
  const _AdminIdentity.allowed(this.role) : allowed = true, needsMfa = false, message = null;
  const _AdminIdentity.denied(this.message) : allowed = false, needsMfa = false, role = null;
  const _AdminIdentity.mfaRequired(this.role) : allowed = false, needsMfa = true, message = null;
}

class AdminMfaEnrollmentPage extends StatefulWidget {
  final User user;
  const AdminMfaEnrollmentPage({super.key, required this.user});

  @override
  State<AdminMfaEnrollmentPage> createState() => _AdminMfaEnrollmentPageState();
}

class _AdminMfaEnrollmentPageState extends State<AdminMfaEnrollmentPage> {
  TotpSecret? _secret;
  bool _busy = false;
  bool _alreadyEnrolled = false;
  bool _checkingFactors = true;
  bool _emailVerified = false;
  bool _emailBusy = false;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    _emailVerified = widget.user.emailVerified;
    _loadEnrolledFactors();
  }

  Future<void> _loadEnrolledFactors() async {
    try {
      final factors = await widget.user.multiFactor.getEnrolledFactors();
      if (mounted) {
        setState(() {
          _alreadyEnrolled = factors.any((factor) => factor.factorId == 'totp');
          _checkingFactors = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Gagal memeriksa faktor keamanan: $error';
          _checkingFactors = false;
        });
      }
    }
  }

  Future<void> _sendVerificationEmail() async {
    setState(() { _emailBusy = true; _error = null; _success = null; });
    try {
      await widget.user.reload();
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        throw StateError('Sesi login berakhir. Silakan login kembali.');
      }
      if (currentUser.emailVerified) {
        if (mounted) setState(() {
          _emailVerified = true;
          _success = 'Email sudah terverifikasi. Kamu bisa melanjutkan aktivasi TOTP.';
        });
        return;
      }
      await currentUser.sendEmailVerification();
      if (mounted) setState(() {
        _success = 'Email verifikasi berhasil diminta untuk ${currentUser.email ?? 'akun admin'}. Periksa Kotak Masuk, Spam, dan Promosi.';
      });
    } on FirebaseAuthException catch (error) {
      if (mounted) setState(() {
        _error = switch (error.code) {
          'too-many-requests' => 'Terlalu banyak permintaan. Tunggu sebentar sebelum mengirim ulang.',
          'network-request-failed' => 'Koneksi internet bermasalah. Periksa jaringan lalu coba lagi.',
          _ => 'Gagal mengirim email verifikasi (${error.code}). Coba lagi beberapa saat.',
        };
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal mengirim email verifikasi: $error');
    } finally {
      if (mounted) setState(() => _emailBusy = false);
    }
  }

  Future<void> _refreshEmailVerification() async {
    setState(() { _emailBusy = true; _error = null; _success = null; });
    try {
      await widget.user.reload();
      final currentUser = FirebaseAuth.instance.currentUser;
      final verified = currentUser?.emailVerified ?? false;
      if (mounted) setState(() {
        _emailVerified = verified;
        _success = verified
            ? 'Email berhasil diverifikasi. Silakan lanjutkan aktivasi TOTP.'
            : 'Status belum terverifikasi. Buka tautan di email terlebih dahulu, lalu periksa lagi.';
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal memeriksa status email: $error');
    } finally {
      if (mounted) setState(() => _emailBusy = false);
    }
  }

  Future<void> _beginEnrollment() async {
    if (!_emailVerified) {
      setState(() => _error =
          'Verifikasi email akun admin terlebih dahulu sebelum mendaftarkan TOTP.');
      return;
    }
    setState(() { _busy = true; _error = null; _success = null; });
    try {
      final session = await widget.user.multiFactor.getSession();
      final secret = await TotpMultiFactorGenerator.generateSecret(session);
      if (mounted) setState(() => _secret = secret);
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            'Gagal membuat kunci TOTP. Pastikan Identity Platform dan TOTP sudah diaktifkan: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askTotpCode() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Verifikasi Authenticator'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(
              labelText: 'Kode 6 digit',
              helperText: 'Masukkan kode terbaru dari aplikasi Authenticator.',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('Verifikasi'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _finishEnrollment() async {
    final secret = _secret;
    if (secret == null) return;
    final code = await _askTotpCode();
    if (code == null) return;
    if (!RegExp(r'^\d{6}$').hasMatch(code.trim())) {
      setState(() => _error = 'Kode Authenticator harus terdiri dari 6 angka.');
      return;
    }
    setState(() { _busy = true; _error = null; _success = null; });
    try {
      final assertion = await TotpMultiFactorGenerator.getAssertionForEnrollment(
        secret,
        code.trim(),
      );
      await widget.user.multiFactor.enroll(
        assertion,
        displayName: 'DesaPay Admin Authenticator',
      );
      await widget.user.getIdToken(true);
      if (mounted) {
        setState(() {
          _secret = null;
          _alreadyEnrolled = true;
          _success =
              'TOTP berhasil didaftarkan. Keluar lalu login kembali dan masukkan kode Authenticator.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Pendaftaran TOTP gagal: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingFactors) return const _LoadingPage();
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.phonelink_lock_rounded, size: 52, color: _brand),
                    const SizedBox(height: 14),
                    const Text('Aktifkan TOTP Authenticator',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Text(
                      _alreadyEnrolled
                          ? 'Authenticator TOTP sudah terdaftar. Keluar lalu login kembali untuk menguji kode enam digit.'
                          : 'Gunakan Google Authenticator, Microsoft Authenticator, atau aplikasi TOTP kompatibel. Tidak membutuhkan nomor HP atau SMS.',
                      textAlign: TextAlign.center,
                    ),
                    if (!_emailVerified) ...[
                      const SizedBox(height: 20),
                      const Text(
                        'Verifikasi email diperlukan sebelum TOTP dapat diaktifkan.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.user.email ?? 'Email akun admin',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: _emailBusy ? null : _sendVerificationEmail,
                        icon: const Icon(Icons.mark_email_unread_outlined),
                        label: Text(_emailBusy ? 'Memproses...' : 'Kirim Ulang Email Verifikasi'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _emailBusy ? null : _refreshEmailVerification,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Saya Sudah Verifikasi, Periksa Lagi'),
                      ),
                    ],
                    if (_emailVerified && !_alreadyEnrolled && _secret == null) ...[
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: _busy ? null : _beginEnrollment,
                        icon: const Icon(Icons.key_rounded),
                        label: Text(_busy ? 'Membuat kunci...' : 'Buat kunci Authenticator'),
                      ),
                    ],
                    if (_emailVerified && !_alreadyEnrolled && _secret != null) ...[
                      const SizedBox(height: 18),
                      const Text(
                        'Tambahkan akun secara manual di aplikasi Authenticator. Pilih jenis kunci Time-based (TOTP).',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      const Text('Kunci rahasia — jangan bagikan kepada siapa pun',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      SelectableText(
                        _secret!.secretKey,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _finishEnrollment,
                        child: Text(_busy
                            ? 'Memverifikasi...'
                            : 'Verifikasi & aktifkan TOTP'),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                    ],
                    if (_success != null) ...[
                      const SizedBox(height: 14),
                      Text(_success!, style: const TextStyle(color: Colors.green)),
                    ],
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: () => FirebaseAuth.instance.signOut(),
                      icon: const Icon(Icons.logout),
                      label: const Text('Keluar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Email dan kata sandi wajib diisi.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      await credential.user?.getIdToken(true);
    } on FirebaseAuthMultiFactorException catch (error) {
      try {
        await _resolveTotpMfa(error.resolver);
      } catch (mfaError) {
        setState(() => _error = UserFacingError.message(mfaError, fallback: 'Verifikasi keamanan belum berhasil. Silakan coba lagi.'));
      }
    } on FirebaseAuthException {
      setState(() => _error = 'Login gagal. Periksa email, kata sandi, dan status akun.');
    } catch (_) {
      setState(() => _error = 'Login admin gagal. Silakan coba kembali.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resolveTotpMfa(MultiFactorResolver resolver) async {
    final totpHints = resolver.hints
        .where((hint) => hint.factorId == 'totp')
        .toList();
    if (totpHints.isEmpty) {
      throw StateError(
        'Akun Super Admin belum memiliki faktor TOTP. Selesaikan pendaftaran Authenticator terlebih dahulu.',
      );
    }

    final code = await _promptTotpCode();
    if (code == null || !RegExp(r'^\d{6}$').hasMatch(code.trim())) {
      throw StateError('Kode Authenticator harus terdiri dari 6 angka.');
    }

    final assertion = await TotpMultiFactorGenerator.getAssertionForSignIn(
      totpHints.first.uid,
      code.trim(),
    );
    await resolver.resolveSignIn(assertion);
  }

  Future<String?> _promptTotpCode() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Verifikasi dua langkah'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(
              labelText: 'Kode Authenticator',
              helperText: 'Masukkan kode TOTP 6 digit.',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('Verifikasi'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.admin_panel_settings_rounded, size: 54, color: _brand),
                    const SizedBox(height: 18),
                    const Text('DesaPay Command Center',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text('Masuk menggunakan akun admin resmi.',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                    const SizedBox(height: 26),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username],
                      decoration: const InputDecoration(
                        labelText: 'Email admin',
                        prefixIcon: Icon(Icons.mail_outline),
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _signIn(),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _password,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: 'Kata sandi',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                        ),
                      ),
                      onSubmitted: (_) => _signIn(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 22),
                    FilledButton(
                      onPressed: _busy ? null : _signIn,
                      child: _busy
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Masuk ke Dashboard'),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Akses dashboard ditentukan oleh custom claims Firebase, bukan oleh teks role yang dikirim dari browser.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminShell extends StatefulWidget {
  final String role;
  final String email;
  const AdminShell({super.key, required this.role, required this.email});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _selected = 0;
  String _search = '';
  Timer? _idleTimer;
  static const _idleLimit = Duration(minutes: 30);

  List<_AdminNavItem> get _items {
    final role = widget.role;
    final items = <_AdminNavItem>[
      const _AdminNavItem('Ringkasan', Icons.space_dashboard_rounded, 'Umum',
          {AdminRole.superAdmin, AdminRole.finance, AdminRole.cs, AdminRole.marketing, AdminRole.ops}, 'overview'),
    ];
    if (role == AdminRole.superAdmin) {
      items.addAll(const [
        _AdminNavItem('Konsol Operasional', Icons.dashboard_customize, 'Operasional', {AdminRole.superAdmin}, 'legacy'),
        _AdminNavItem('Produk PPOB', Icons.inventory_2_outlined, 'Operasional', {AdminRole.superAdmin}, 'products'),
        _AdminNavItem('Transaksi', Icons.receipt_long_outlined, 'Operasional', {AdminRole.superAdmin}, 'transactions'),
        _AdminNavItem('Pengguna', Icons.people_alt_outlined, 'Pengguna', {AdminRole.superAdmin}, 'users'),
        _AdminNavItem('Verifikasi KYC', Icons.verified_user_outlined, 'Pengguna', {AdminRole.superAdmin}, 'kyc'),
        _AdminNavItem('Perangkat', Icons.devices_outlined, 'Operasional', {AdminRole.superAdmin}, 'devices'),
        _AdminNavItem('Mutasi Bank', Icons.account_balance_outlined, 'Keuangan', {AdminRole.superAdmin}, 'bank'),
        _AdminNavItem('Penarikan', Icons.outbox_outlined, 'Keuangan', {AdminRole.superAdmin}, 'withdrawals'),
        _AdminNavItem('Pengumuman', Icons.campaign_outlined, 'Konten', {AdminRole.superAdmin}, 'announcements'),
        _AdminNavItem('Promo & Voucher', Icons.local_offer_outlined, 'Konten', {AdminRole.superAdmin}, 'promos'),
        _AdminNavItem('Banner', Icons.image_outlined, 'Konten', {AdminRole.superAdmin}, 'banners'),
        _AdminNavItem('Menu Beranda', Icons.dashboard_outlined, 'Konten', {AdminRole.superAdmin}, 'menus'),
        _AdminNavItem('Builder Beranda', Icons.view_quilt_outlined, 'Konten', {AdminRole.superAdmin}, 'home_layout'),
        _AdminNavItem('Builder Belanjaku', Icons.storefront_outlined, 'Belanjaku', {AdminRole.superAdmin}, 'belanjaku_layout'),
        _AdminNavItem('Tema Global', Icons.palette_outlined, 'Konten', {AdminRole.superAdmin}, 'theme_editor'),
        _AdminNavItem('Keluhan Pelanggan', Icons.support_agent, 'Layanan', {AdminRole.superAdmin}, 'complaints'),
        _AdminNavItem('Belanjaku', Icons.shopping_bag_outlined, 'Belanjaku', {AdminRole.superAdmin}, 'belanjaku'),
        _AdminNavItem('Audit Log', Icons.fact_check_outlined, 'Sistem', {AdminRole.superAdmin}, 'audit'),
        _AdminNavItem('Peran Admin', Icons.admin_panel_settings_outlined, 'Sistem', {AdminRole.superAdmin}, 'roles'),
        _AdminNavItem('Sahabat DesaPay', Icons.auto_awesome, 'Sistem', {AdminRole.superAdmin}, 'sahabat_ai'),
        _AdminNavItem('Mini Game & Koin', Icons.sports_esports_rounded, 'Sistem', {AdminRole.superAdmin}, 'games'),
        if (kDebugMode)
          _AdminNavItem('Tes Digiflazz (Dev)', Icons.science_outlined, 'Sistem', {AdminRole.superAdmin}, 'digiflazz_test'),
      ]);
    } else if (role == AdminRole.finance) {
      items.add(const _AdminNavItem('Keuangan', Icons.account_balance_wallet_outlined, 'Keuangan', {AdminRole.finance}, 'finance'));
    } else if (role == AdminRole.cs) {
      items.add(const _AdminNavItem('Layanan Pelanggan', Icons.support_agent, 'Layanan', {AdminRole.cs}, 'cs'));
    } else if (role == AdminRole.marketing) {
      items.addAll(const [
        _AdminNavItem('Menu Layanan', Icons.apps_rounded, 'Konten', {AdminRole.marketing}, 'menus'),
        _AdminNavItem('Promo & Voucher', Icons.local_offer_outlined, 'Marketing', {AdminRole.marketing}, 'promos'),
      ]);
    } else if (role == AdminRole.ops) {
      items.add(const _AdminNavItem('Manajemen Kurir', Icons.delivery_dining, 'Operasional', {AdminRole.ops}, 'couriers'));
      items.add(const _AdminNavItem('Operasional Belanjaku', Icons.shopping_bag_outlined, 'Belanjaku', {AdminRole.ops}, 'ops'));
    }
    return items;
  }

  @override
  void initState() {
    super.initState();
    _resetIdleTimer();
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleLimit, () async {
      await FirebaseAuth.instance.signOut();
    });
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _items.where((item) =>
        item.label.toLowerCase().contains(_search.toLowerCase()) ||
        item.group.toLowerCase().contains(_search.toLowerCase())).toList();
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 900;
    final selectedItem = _items[_selected.clamp(0, _items.length - 1)];
    return Listener(
      onPointerDown: (_) => _resetIdleTimer(),
      onPointerMove: (_) => _resetIdleTimer(),
      child: Scaffold(
        drawer: compact ? Drawer(child: _sidebar(visibleItems, selectedItem)) : null,
        body: Row(
          children: [
            if (!compact) SizedBox(width: 270, child: _sidebar(visibleItems, selectedItem)),
            Expanded(
              child: Column(
                children: [
                  _topbar(selectedItem, compact),
                  Expanded(child: _page(selectedItem)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sidebar(List<_AdminNavItem> visible, _AdminNavItem selected) {
    final groups = <String, List<_AdminNavItem>>{};
    for (final item in visible) { groups.putIfAbsent(item.group, () => []).add(item); }
    return Material(
      color: const Color(0xFF10243D),
      child: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 18),
              child: Row(children: [
                Icon(Icons.hub_rounded, color: Colors.white, size: 30),
                SizedBox(width: 12),
                Expanded(child: Text('DESAPAY\nADMIN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1.2))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TextField(
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Cari menu...',
                  hintStyle: const TextStyle(color: Colors.white60),
                  prefixIcon: const Icon(Icons.search, color: Colors.white60),
                  filled: true,
                  fillColor: Colors.white12,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (value) => setState(() => _search = value),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: groups.entries.expand((entry) => [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                    child: Text(entry.key.toUpperCase(), style: const TextStyle(color: Colors.white54, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 1.1)),
                  ),
                  ...entry.value.map((item) {
                    final index = _items.indexWhere((candidate) => candidate.key == item.key);
                    final active = item.key == selected.key;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: ListTile(
                        dense: true,
                        selected: active,
                        selectedTileColor: Colors.white.withValues(alpha: .13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        leading: Icon(item.icon, color: active ? Colors.white : Colors.white70, size: 20),
                        title: Text(item.label, style: TextStyle(color: active ? Colors.white : Colors.white70, fontWeight: active ? FontWeight.w700 : FontWeight.w500, fontSize: 13)),
                        onTap: () {
                          setState(() => _selected = index);
                          if (MediaQuery.sizeOf(context).width < 900) Navigator.pop(context);
                        },
                      ),
                    );
                  }),
                ]).toList(),
              ),
            ),
            const Divider(color: Colors.white24),
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person_outline)),
              title: Text(widget.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
              subtitle: Text(AdminRole.label(widget.role), style: const TextStyle(color: Colors.white60, fontSize: 11)),
              trailing: IconButton(
                tooltip: 'Keluar',
                onPressed: () => FirebaseAuth.instance.signOut(),
                icon: const Icon(Icons.logout, color: Colors.white70),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topbar(_AdminNavItem item, bool compact) {
    return Container(
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      color: Colors.white,
      child: Row(
        children: [
          if (compact)
            Builder(builder: (context) => IconButton(
              onPressed: () => Scaffold.of(context).openDrawer(),
              icon: const Icon(Icons.menu),
            )),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                Text('Beranda / ${item.group} / ${item.label}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
              ],
            ),
          ),
          const Icon(Icons.verified_user_outlined, color: _brand),
          const SizedBox(width: 8),
          Text(AdminRole.label(widget.role), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _page(_AdminNavItem item) {
    return switch (item.key) {
      'overview' => AdminOverviewPage(role: widget.role),
      'legacy' => const AdminDashboardScreen(),
      'belanjaku' => const BelanjakuAdminDashboardScreen(),
      'finance' => const AdminPricingPage(),
      'cs' => const AdminCsPage(),
      'ops' => AdminModulePendingPage(title: item.label, role: widget.role),
      'audit' => const AdminAuditPage(),
      'roles' => const AdminRoleManagementPage(),
      'sahabat_ai' => const AdminSahabatConfigPage(),
      'games' => const AdminGamesPage(),
      'digiflazz_test' => kDebugMode ? const DigiflazzTestPage() : AdminModulePendingPage(title: item.label, role: widget.role),
      'products' => const AdminDashboardScreen(initialMenu: 1, embedded: true),
      'transactions' => const AdminDashboardScreen(initialMenu: 2, embedded: true),
      'users' => const AdminDashboardScreen(initialMenu: 3, embedded: true),
      'kyc' => const AdminDashboardScreen(initialMenu: 4, embedded: true),
      'cs_users' => const AdminCustomerUsersPage(),
      'devices' => const AdminDashboardScreen(initialMenu: 5, embedded: true),
      'couriers' => const AdminCourierManagementPage(),
      'bank' => const AdminDashboardScreen(initialMenu: 6, embedded: true),
      'announcements' => const AdminDashboardScreen(initialMenu: 7, embedded: true),
      'promos' => const AdminVoucherPage(),
      'banners' => const AdminBannerEditorPage(),
      'menus' => const AdminMenuServicesPage(),
      'home_layout' => const AdminHomeLayoutPage(),
      'belanjaku_layout' => const AdminBelanjakuLayoutPage(),
      'theme_editor' => const AdminThemeEditorPage(),
      'withdrawals' => const AdminDashboardScreen(initialMenu: 8, embedded: true),
      'complaints' => const AdminComplaintsPage(),
      _ => AdminModulePendingPage(title: item.label, role: widget.role),
    };
  }
}

class _AdminNavItem {
  final String label;
  final IconData icon;
  final String group;
  final Set<String> roles;
  final String key;
  const _AdminNavItem(this.label, this.icon, this.group, this.roles, this.key);
}

class AdminOverviewPage extends StatefulWidget {
  final String role;
  const AdminOverviewPage({super.key, required this.role});

  @override
  State<AdminOverviewPage> createState() => _AdminOverviewPageState();
}

class _AdminOverviewPageState extends State<AdminOverviewPage> {
  late Future<Map<String, int>> _metrics;

  @override
  void initState() {
    super.initState();
    _metrics = _load();
  }

  Future<Map<String, int>> _load() async {
    final db = FirebaseFirestore.instance;
    final now = DateTime.now();
    final start = Timestamp.fromDate(DateTime(now.year, now.month, now.day));
    final end = Timestamp.fromDate(DateTime(now.year, now.month, now.day + 1));
    final metrics = <String, int>{};

    // Admin dashboard uses Firestore reads directly. This project deliberately
    // does not depend on deployed Firebase callable functions / Blaze.
    if (widget.role == AdminRole.finance || widget.role == AdminRole.superAdmin) {
      final day = await db.collection('transactions')
          .where('createdAt', isGreaterThanOrEqualTo: start)
          .where('createdAt', isLessThan: end)
          .limit(2000)
          .get();
      var failed = 0;
      var omzet = 0;
      var margin = 0;
      var fee = 0;
      for (final doc in day.docs) {
        final row = doc.data();
        if (row['status'] == 'FAILED') failed++;
        if (row['status'] == 'SUCCESS') {
          if (row['amount'] is num) omzet += (row['amount'] as num).round();
          if (row['margin'] is num) margin += (row['margin'] as num).round();
          if (row['fee'] is num) fee += (row['fee'] as num).round();
        }
      }
      metrics['transactionCount'] = day.size;
      metrics['failedCount'] = failed;
      metrics['omzet'] = omzet;
      metrics['marginNet'] = margin - fee;
      final withdrawals = await db.collection('withdrawal_requests')
          .where('status', isEqualTo: 'PENDING').count().get();
      metrics['withdrawalsPending'] = withdrawals.count ?? 0;
    }

    if (widget.role == AdminRole.cs || widget.role == AdminRole.superAdmin) {
      final results = await Future.wait([
        db.collection('keluhan_pelanggan')
            .where('status', isEqualTo: 'Pending').count().get(),
        db.collection('users')
            .where('kycStatus', isEqualTo: 'Pending').count().get(),
      ]);
      metrics['complaintsNew'] = results[0].count ?? 0;
      metrics['kycPending'] = results[1].count ?? 0;
    }

    if (widget.role == AdminRole.marketing || widget.role == AdminRole.superAdmin) {
      final results = await Future.wait([
        db.collection('promos').count().get(),
        db.collection('banners').count().get(),
      ]);
      metrics['promosTotal'] = results[0].count ?? 0;
      metrics['bannersTotal'] = results[1].count ?? 0;
    }

    if (widget.role == AdminRole.ops || widget.role == AdminRole.superAdmin) {
      final pending = await db.collection('belanjaku_orders')
          .where('status', whereIn: ['CONFIRMED', 'ASSIGNED', 'PREPARING'])
          .count().get();
      metrics['belanjakuOrdersPending'] = pending.count ?? 0;
    }
    return metrics;
  }

  String _rupiah(int value) => NumberFormat.currency(
        locale: 'id_ID',
        symbol: 'Rp ',
        decimalDigits: 0,
      ).format(value);

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => setState(() => _metrics = _load()),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const Text('Ringkasan operasional',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('KPI dibaca langsung dari Firestore sesuai role; dashboard tidak membutuhkan Firebase Cloud Functions.'),
          const SizedBox(height: 22),
          FutureBuilder<Map<String, int>>(
            future: _metrics,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text('Gagal memuat KPI: ${snapshot.error}');
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final m = snapshot.data!;
              final cards = <Widget>[];
              void addCount(String key, String label, IconData icon) {
                if (m.containsKey(key)) cards.add(_MetricCard(label, m[key]!.toString(), icon));
              }
              void addMoney(String key, String label, IconData icon) {
                if (m.containsKey(key)) cards.add(_MetricCard(label, _rupiah(m[key]!), icon));
              }

              addCount('transactionCount', 'Transaksi hari ini', Icons.receipt_long);
              addMoney('omzet', 'Omzet hari ini', Icons.payments_outlined);
              addMoney('marginNet', 'Margin netto hari ini', Icons.trending_up);
              addCount('failedCount', 'Transaksi gagal hari ini', Icons.error_outline);
              addMoney('digiflazzBalance', 'Saldo modal Digiflazz', Icons.account_balance_wallet_outlined);
              addCount('withdrawalsPending', 'Penarikan menunggu', Icons.account_balance);
              addCount('complaintsNew', 'Keluhan baru', Icons.support_agent);
              addCount('kycPending', 'KYC menunggu', Icons.verified_user_outlined);
              addCount('promosTotal', 'Promo terdaftar', Icons.local_offer_outlined);
              addCount('bannersTotal', 'Banner terdaftar', Icons.image_outlined);
              addCount('belanjakuOrdersPending', 'Pesanan Belanjaku aktif', Icons.shopping_bag_outlined);

              if (cards.isEmpty) {
                return const Text('Belum ada KPI yang tersedia untuk peran ini.');
              }
              return LayoutBuilder(builder: (context, constraints) {
                final columns = constraints.maxWidth > 1100
                    ? 4
                    : constraints.maxWidth > 650
                        ? 2
                        : 1;
                return GridView.count(
                  crossAxisCount: columns,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 2.4,
                  children: cards,
                );
              });
            },
          ),
          const SizedBox(height: 20),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Omzet dan margin hanya menghitung transaksi SUCCESS pada tanggal lokal dashboard. Saldo modal Digiflazz tidak ditampilkan di ringkasan ini karena kredensial provider tidak boleh diakses langsung dari browser. KPI yang tampil mengikuti hak akses role.',
                style: TextStyle(height: 1.45),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _MetricCard(this.label, this.value, this.icon);
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Row(children: [
        CircleAvatar(backgroundColor: _brand.withValues(alpha: .1), child: Icon(icon, color: _brand)),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(label, style: const TextStyle(color: Colors.black54, fontSize: 12)),
          const SizedBox(height: 5),
          Text(value, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
        ])),
      ]),
    ),
  );
}

final _adminDbPromos = FirebaseFirestore.instance.collection('promos');
final _adminDbBanners = FirebaseFirestore.instance.collection('banners');

class AdminCustomerUsersPage extends StatelessWidget {
  const AdminCustomerUsersPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AdminCursorTable(
      title: 'Pengguna',
      query: FirebaseFirestore.instance.collection('users'),
      initialSortField: 'createdAt',
      filterField: 'email',
      columns: const {
        'nama': 'Nama',
        'email': 'Email',
        'phone': 'Telepon',
        'status': 'Status',
        'kycStatus': 'KYC',
        'createdAt': 'Terdaftar',
      },
    );
  }
}

class AdminCourierManagementPage extends StatefulWidget {
  const AdminCourierManagementPage({super.key});

  @override
  State<AdminCourierManagementPage> createState() => _AdminCourierManagementPageState();
}

class _AdminCourierManagementPageState extends State<AdminCourierManagementPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _search = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _couriers = [];
  List<Map<String, dynamic>> _areas = [];
  final Set<String> _selectedAreas = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await AdminOperationsBackendService.invoke('courier_candidates');
      if (data is! Map) throw StateError('Format data kurir tidak valid.');
      List<Map<String, dynamic>> parseList(Object? value) {
        if (value is! List) return [];
        return value.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
      }
      if (!mounted) return;
      setState(() {
        _users = parseList(data['users']);
        _couriers = parseList(data['couriers']);
        _areas = parseList(data['areas']);
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = 'Gagal memuat daftar kurir: $error'; _loading = false; });
    }
  }

  List<Map<String, dynamic>> _filtered(List<Map<String, dynamic>> source) {
    final term = _search.text.trim().toLowerCase();
    if (term.isEmpty) return source;
    return source.where((user) =>
      (user['name'] ?? '').toString().toLowerCase().contains(term) ||
      (user['email'] ?? '').toString().toLowerCase().contains(term) ||
      (user['phone'] ?? '').toString().toLowerCase().contains(term) ||
      (user['uid'] ?? '').toString().toLowerCase().contains(term)
    ).toList();
  }

  Future<void> _changeRole(Map<String, dynamic> user, bool makeCourier) async {
    if (_busy) return;
    if (makeCourier && _selectedAreas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih minimal satu wilayah layanan.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(makeCourier ? 'Aktifkan sebagai kurir?' : 'Cabut role kurir?'),
        content: Text('${user['name']} • ${user['email']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Konfirmasi')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await AdminOperationsBackendService.invoke('set_courier_role', {
        'uid': user['uid'],
        'makeCourier': makeCourier,
        'serviceAreaIds': makeCourier ? _selectedAreas.toList() : <String>[],
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(makeCourier ? 'Role kurir berhasil diberikan.' : 'Role kurir berhasil dicabut.')),
        );
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Perubahan role kurir gagal.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _userList(List<Map<String, dynamic>> users, {required bool isCourier}) {
    final filtered = _filtered(users);
    if (filtered.isEmpty) return const Center(child: Text('Tidak ada data yang cocok.'));
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final user = filtered[index];
        final areas = (user['serviceAreaIds'] as List? ?? []).join(', ');
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Icon(isCourier ? Icons.delivery_dining : Icons.person_outline)),
            title: Text((user['name'] ?? 'Pengguna').toString()),
            subtitle: Text('${user['email'] ?? '-'} • ${user['phone'] ?? '-'}${isCourier ? '\nWilayah: $areas' : ''}'),
            isThreeLine: isCourier,
            trailing: FilledButton.tonal(
              onPressed: _busy ? null : () => _changeRole(user, !isCourier),
              child: Text(isCourier ? 'Cabut' : 'Jadikan Kurir'),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton(onPressed: _load, child: const Text('Coba lagi')),
      ]),
    ));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _search,
                decoration: const InputDecoration(
                  labelText: 'Cari nama, email, telepon, atau UID',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              const Text('Wilayah layanan untuk kurir baru'),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: _areas.map((area) {
                  final id = area['id'].toString();
                  return FilterChip(
                    label: Text((area['name'] ?? id).toString()),
                    selected: _selectedAreas.contains(id),
                    onSelected: _busy ? null : (selected) => setState(() {
                      if (selected) { _selectedAreas.add(id); } else { _selectedAreas.remove(id); }
                    }),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: 'Kandidat (${_users.length})'),
            Tab(text: 'Kurir Aktif (${_couriers.length})'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _userList(_users, isCourier: false),
              _userList(_couriers, isCourier: true),
            ],
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
      ],
    );
  }
}

class AdminComplaintsPage extends StatelessWidget {
  const AdminComplaintsPage({super.key});
  @override
  Widget build(BuildContext context) => const AdminCsPage();
}

class AdminAuditPage extends StatefulWidget {
  const AdminAuditPage({super.key});

  @override
  State<AdminAuditPage> createState() => _AdminAuditPageState();
}

class _AdminAuditPageState extends State<AdminAuditPage> {
  final _filter = TextEditingController();
  final List<Map<String, dynamic>?> _cursorStack = [null];
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _nextCursor;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await AdminOperationsBackendService.invoke(
        'audit_logs', {'cursor': _cursorStack.last},
      );
      if (data is! Map) throw StateError('Format audit log tidak valid.');
      final rawItems = data['items'];
      final items = rawItems is List
          ? rawItems.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
          : <Map<String, dynamic>>[];
      final rawCursor = data['nextCursor'];
      if (!mounted) return;
      setState(() {
        _items = items;
        _nextCursor = rawCursor is Map ? Map<String, dynamic>.from(rawCursor) : null;
        _loading = false;
      });
    } catch (error) {
      if (mounted) setState(() { _error = 'Gagal memuat audit log: $error'; _loading = false; });
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final term = _filter.text.trim().toLowerCase();
    if (term.isEmpty) return _items;
    return _items.where((item) =>
      (item['actorUid'] ?? '').toString().toLowerCase().contains(term) ||
      (item['action'] ?? '').toString().toLowerCase().contains(term) ||
      (item['resourcePath'] ?? '').toString().toLowerCase().contains(term) ||
      (item['targetUid'] ?? '').toString().toLowerCase().contains(term)
    ).toList();
  }

  String _csv(String value) {
    final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(value) ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }

  Future<void> _exportPage() async {
    final fields = ['action', 'actorUid', 'actorRole', 'targetUid', 'resourcePath', 'status', 'amount', 'reason', 'createdAtMs'];
    final lines = <String>[
      fields.map(_csv).join(','),
      for (final item in _filtered)
        fields.map((field) => _csv(item[field]?.toString() ?? '')).join(','),
    ];
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Ekspor audit log',
        fileName: 'desapay_audit_page_${_cursorStack.length}.csv',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        bytes: Uint8List.fromList(utf8.encode(lines.join('\r\n'))),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ekspor gagal: $error')),
      );
    }
  }

  Future<void> _showDetails(Map<String, dynamic> item) async {
    final json = const JsonEncoder.withIndent('  ').convert({
      'before': item['before'],
      'after': item['after'],
      'reason': item['reason'],
      'amount': item['amount'],
      'previousRole': item['previousRole'],
      'nextRole': item['nextRole'],
    });
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text((item['action'] ?? 'Audit detail').toString()),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(child: SelectableText(json)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _filtered;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton(onPressed: _load, child: const Text('Coba lagi')),
      ]),
    ));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filter,
                  decoration: const InputDecoration(
                    labelText: 'Cari aksi, aktor, target, atau resource',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: rows.isEmpty ? null : _exportPage,
                icon: const Icon(Icons.download_outlined),
                label: const Text('CSV'),
              ),
              IconButton(onPressed: _load, tooltip: 'Muat ulang', icon: const Icon(Icons.refresh)),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Belum ada audit log pada halaman ini.'))
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Waktu')),
                        DataColumn(label: Text('Aksi')),
                        DataColumn(label: Text('Aktor')),
                        DataColumn(label: Text('Role')),
                        DataColumn(label: Text('Target / Resource')),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: rows.map((item) {
                        final ms = item['createdAtMs'];
                        final time = ms is num
                            ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()).toLocal().toString()
                            : '-';
                        return DataRow(
                          onSelectChanged: (_) => _showDetails(item),
                          cells: [
                            DataCell(SelectableText(time)),
                            DataCell(SelectableText((item['action'] ?? '-').toString())),
                            DataCell(SelectableText((item['actorUid'] ?? '-').toString())),
                            DataCell(SelectableText((item['actorRole'] ?? '-').toString())),
                            DataCell(SelectableText((item['targetUid'] ?? item['resourcePath'] ?? item['resourceId'] ?? '-').toString())),
                            DataCell(SelectableText((item['status'] ?? 'SUCCESS').toString())),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Text('Halaman ${_cursorStack.length} • ${rows.length} baris'),
              const Spacer(),
              IconButton(
                onPressed: _cursorStack.length <= 1 || _loading
                    ? null
                    : () {
                        setState(() => _cursorStack.removeLast());
                        _load();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                onPressed: _nextCursor == null || _loading
                    ? null
                    : () {
                        setState(() => _cursorStack.add(_nextCursor));
                        _load();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AdminRoleManagementPage extends StatefulWidget {
  const AdminRoleManagementPage({super.key});
  @override
  State<AdminRoleManagementPage> createState() => _AdminRoleManagementPageState();
}

class _AdminRoleManagementPageState extends State<AdminRoleManagementPage> {
  final _uid = TextEditingController();
  String _role = AdminRole.finance;
  bool _busy = false;
  String? _message;

  @override
  void dispose() { _uid.dispose(); super.dispose(); }

  Future<void> _save() async {
    if (_uid.text.trim().isEmpty) {
      setState(() => _message = 'UID target wajib diisi.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      await AdminOperationsBackendService.invoke('set_role', {
        'uid': _uid.text.trim(), 'role': _role,
      });
      setState(() => _message = 'Peran berhasil diperbarui. Minta pengguna login ulang agar token diperbarui.');
    } catch (_) {
      setState(() => _message = 'Gagal memperbarui peran.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      const Text('Manajemen peran admin', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      const Text('Perubahan role diproses oleh backend Supabase yang memverifikasi Super Admin + TOTP. Jangan mengubah custom claims dari browser.'),
      const SizedBox(height: 20),
      TextField(controller: _uid, decoration: const InputDecoration(labelText: 'UID pengguna', border: OutlineInputBorder())),
      const SizedBox(height: 14),
      DropdownButtonFormField<String>(
        value: _role,
        decoration: const InputDecoration(labelText: 'Peran', border: OutlineInputBorder()),
        items: [
          for (final role in [AdminRole.superAdmin, AdminRole.finance, AdminRole.cs, AdminRole.marketing, AdminRole.ops, 'user'])
            DropdownMenuItem(value: role, child: Text(AdminRole.label(role))),
        ],
        onChanged: _busy ? null : (value) => setState(() => _role = value ?? AdminRole.finance),
      ),
      const SizedBox(height: 18),
      FilledButton.icon(onPressed: _busy ? null : _save, icon: const Icon(Icons.save), label: Text(_busy ? 'Menyimpan...' : 'Simpan Peran')),
      if (_message != null) ...[const SizedBox(height: 12), Text(_message!)],
    ],
  );
}


class AdminProductsReadOnlyPage extends StatefulWidget {
  const AdminProductsReadOnlyPage({super.key});

  @override
  State<AdminProductsReadOnlyPage> createState() => _AdminProductsReadOnlyPageState();
}

class _AdminProductsReadOnlyPageState extends State<AdminProductsReadOnlyPage> {
  final List<String?> _cursorStack = [null];
  List<Map<String, dynamic>> _items = [];
  String? _nextCursor;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await AdminOperationsBackendService.invoke('list_products', {
        'cursor': _cursorStack.last,
        'pageSize': 25,
      });
      final rawItems = data is Map ? data['items'] : null;
      final rawCursor = data is Map ? data['nextCursor'] : null;
      if (!mounted) return;
      setState(() {
        _items = rawItems is List
            ? rawItems.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
            : <Map<String, dynamic>>[];
        _nextCursor = rawCursor is String && rawCursor.isNotEmpty ? rawCursor : null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = 'Gagal memuat produk: $error'; _loading = false; });
    }
  }

  String _price(dynamic value) {
    if (value is! num) return '-';
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(value);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Text('Harga & Produk', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text('Mode baca-saja. Pengelolaan harga dan sinkronisasi produk dilakukan pada fase F4.'),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _items.isEmpty && !_loading
              ? const Center(child: Text('Belum ada data produk.'))
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('SKU')),
                        DataColumn(label: Text('Produk')),
                        DataColumn(label: Text('Kategori')),
                        DataColumn(label: Text('Brand')),
                        DataColumn(label: Text('Harga')),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: _items.map((item) => DataRow(cells: [
                        DataCell(SelectableText((item['sku'] ?? '-').toString())),
                        DataCell(SelectableText((item['name'] ?? '-').toString())),
                        DataCell(SelectableText((item['category'] ?? '-').toString())),
                        DataCell(SelectableText((item['brand'] ?? '-').toString())),
                        DataCell(SelectableText(_price(item['price']))),
                        DataCell(SelectableText((item['status'] ?? '-').toString())),
                      ])).toList(),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Text('Halaman ${_cursorStack.length} • ${_items.length} produk'),
            const Spacer(),
            IconButton(
              tooltip: 'Sebelumnya',
              onPressed: _cursorStack.length <= 1 || _loading ? null : () {
                setState(() { _cursorStack.removeLast(); });
                _load();
              },
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Berikutnya',
              onPressed: _nextCursor == null || _loading ? null : () {
                setState(() { _cursorStack.add(_nextCursor); });
                _load();
              },
              icon: const Icon(Icons.chevron_right),
            ),
          ]),
        ),
      ],
    );
  }
}

class AdminModulePendingPage extends StatelessWidget {
  final String title;
  final String role;
  const AdminModulePendingPage({super.key, required this.title, required this.role});
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.construction_rounded, size: 42, color: _brand),
              const SizedBox(height: 14),
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('Akses peran ${AdminRole.label(role)} sudah dikenali. Modul ini dijadwalkan untuk F${role == AdminRole.cs ? '6' : role == AdminRole.marketing ? '7' : '8'}. Belum ada aksi tulis yang dibuka dari halaman ini.', textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    ),
  );
}

class _AccessDeniedPage extends StatelessWidget {
  final String message;
  final VoidCallback onSignOut;
  const _AccessDeniedPage({required this.message, required this.onSignOut});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock_outline, size: 54, color: Colors.redAccent),
          const SizedBox(height: 14),
          const Text('Akses ditolak', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 18),
          FilledButton(onPressed: onSignOut, child: const Text('Keluar')),
        ]),
      ),
    ),
  );
}

class _LoadingPage extends StatelessWidget {
  const _LoadingPage();
  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}
