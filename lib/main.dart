// =====================================================================
// FILE: lib/main.dart
// =====================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config/warna.dart';
import 'config/theme_controller.dart';
import 'design_system/dp_component_catalog_screen.dart';
import 'firebase_options.dart';
import 'services/hybrid_backend_service.dart';
import 'services/notification_navigation.dart';
import 'services/desapay_sound_service.dart';

import 'screens/splash/splash_screen.dart';
import 'screens/login/login_screen.dart';
import 'screens/auth/email_verification_screen.dart';
import 'widgets/bottom_nav.dart';
import 'screens/belanjaku/courier_home_screen.dart';


// =====================================================================
// MAIN
// =====================================================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DesaPaySoundService.instance.init();

  // PORTRAIT ONLY
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // FIREBASE
  FirebaseApp? firebaseApp;
  String? firebaseError;

  try {
    firebaseApp = await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    debugPrint(
      'DesaPay Firebase berhasil terhubung: ${firebaseApp.name}',
    );
  } catch (e, stackTrace) {
    firebaseError = e.toString();
    debugPrint('Firebase initialization gagal: $e');
    debugPrint(stackTrace.toString());
  }

  if (firebaseApp != null) {
    try {
      await HybridBackendService.initialize();
    } catch (error, stackTrace) {
      debugPrint('Supabase/pendamping Firebase gagal diinisialisasi: $error');
      HybridBackendService.recordError(
        error,
        stackTrace,
        reason: 'Optional backend initialization failed',
      );
    }
  }

  runApp(
    DesaPayApp(
      firebaseReady: firebaseApp != null,
      firebaseError: firebaseError,
    ),
  );
}


// =====================================================================
// DESAPAY APP
// =====================================================================

class DesaPayApp extends StatefulWidget {
  final bool firebaseReady;
  final String? firebaseError;

  const DesaPayApp({
    super.key,
    required this.firebaseReady,
    this.firebaseError,
  });

  @override
  State<DesaPayApp> createState() => _DesaPayAppState();
}

class _DesaPayAppState extends State<DesaPayApp> with WidgetsBindingObserver {
  late final ThemeController _themeController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _themeController = ThemeController();
    if (widget.firebaseReady) unawaited(_themeController.start());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationNavigation.flushPending();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.firebaseReady &&
        FirebaseAuth.instance.currentUser != null) {
      unawaited(HybridBackendService.registerCurrentDevice());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) => MaterialApp(
      title: 'DesaPay',
      navigatorKey: NotificationNavigation.navigatorKey,
      scaffoldMessengerKey: NotificationNavigation.scaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: _themeController.lightTheme,
      darkTheme: _themeController.darkTheme,
      themeMode: _themeController.themeMode,
      routes: kDebugMode
          ? {'/debug/design-system': (_) => const DpComponentCatalogScreen()}
          : const {},
      home: !widget.firebaseReady
          ? FirebaseErrorScreen(
              error: widget.firebaseError ?? 'Unknown Firebase error',
            )
          : const DesaPayHome(),
      ),
    );
  }
}


// =====================================================================
// FIREBASE ERROR SCREEN
// =====================================================================

class FirebaseErrorScreen extends StatelessWidget {
  final String error;

  const FirebaseErrorScreen({
    super.key,
    required this.error,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WarnaDesaPay.lightBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.cloud_off,
                  size: 72,
                  color: Colors.red,
                ),
                const SizedBox(height: 20),
                const Text(
                  'DesaPay gagal memulai',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Firebase tidak berhasil diinisialisasi.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SelectableText(
                    error,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


// =====================================================================
// DESAPAY HOME / AUTH GATE
// =====================================================================

class DesaPayHome extends StatefulWidget {
  const DesaPayHome({super.key});

  @override
  State<DesaPayHome> createState() => _DesaPayHomeState();
}

class _DesaPayHomeState extends State<DesaPayHome> {
  String? _loadedUid;
  bool? _loadedEmailVerified;
  Future<_AccountDestination>? _destinationFuture;

  Stream<User?> get _authStream =>
      FirebaseAuth.instance.idTokenChanges();

  Future<_AccountDestination> _loadAccountDestination(User user) async {
    try {
      // Firebase Auth emits the newly-created user immediately. The
      // registration flow writes users/{uid} just after that event, so the
      // first Firestore read can legitimately race the profile write.
      // Retry briefly before showing a hard account error.
      DocumentSnapshot<Map<String, dynamic>>? snapshot;
      // Keep the auth gate in its loading state while the profile write
      // catches up. Two short automatic retries avoid a premature error page.
      const retryDelays = <Duration>[
        Duration(milliseconds: 700),
        Duration(milliseconds: 1000),
      ];
      for (var attempt = 0; attempt <= retryDelays.length; attempt++) {
        snapshot = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        if (snapshot.exists) break;
        if (attempt < retryDelays.length) {
          await Future.delayed(retryDelays[attempt]);
        }
      }

      if (snapshot == null || !snapshot.exists) {
        return _AccountDestination.error(
          'Profil akun belum tersedia. Periksa koneksi internet lalu coba lagi.',
        );
      }

      final Map<String, dynamic> data =
          snapshot.data() ?? <String, dynamic>{};

      final String accountStatus =
          (data['status'] ?? data['accountStatus'] ?? '')
              .toString()
              .trim()
              .toLowerCase();
      if (data['disabled'] == true ||
          data['isDisabled'] == true ||
          data['isBlocked'] == true ||
          data['isActive'] == false ||
          const <String>{
            'disabled',
            'inactive',
            'blocked',
            'banned',
            'suspended',
            'nonaktif',
            'non-aktif',
            'tidak aktif',
            'diblokir'
          }.contains(accountStatus)) {
        await HybridBackendService.unregisterCurrentDevice();
        await FirebaseAuth.instance.signOut();
        return const _AccountDestination.error(
          'Akun dinonaktifkan. Hubungi administrator DesaPay.',
        );
      }

      final String role =
          (data['role'] ?? '').toString().trim().toLowerCase();


      if (role == 'admin') {
        return const _AccountDestination.admin();
      }
      if (role == 'courier') {
        return const _AccountDestination.courier();
      }
      if (role == 'user' && !user.emailVerified) {
        return const _AccountDestination.emailVerification();
      }
      if (role == 'user') {
        return const _AccountDestination.user();
      }

      return _AccountDestination.error(
        'Role akun tidak valid. Hubungi administrator DesaPay.',
      );
    } on FirebaseException catch (e) {
      debugPrint('Firestore account check gagal: ${e.code} - ${e.message}');
      return _AccountDestination.error(
        'Gagal memverifikasi akun DesaPay.\n\n'
        'Kode: ${e.code}\n'
        '${e.message ?? 'Tidak ada pesan tambahan.'}',
      );
    } catch (e, stackTrace) {
      debugPrint('Account routing error: $e');
      debugPrint(stackTrace.toString());
      return const _AccountDestination.error(
        'Terjadi kesalahan saat memverifikasi akun.',
      );
    }
  }

  void _resetDestination() {
    if (!mounted) return;
    setState(() {
      _loadedUid = null;
      _loadedEmailVerified = null;
      _destinationFuture = null;
    });
  }

  void _prepareDestination(User user) {
    if (_loadedUid == user.uid &&
        _loadedEmailVerified == user.emailVerified &&
        _destinationFuture != null) return;
    _loadedUid = user.uid;
    _loadedEmailVerified = user.emailVerified;
    _destinationFuture = _loadAccountDestination(user);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SplashScreen();
        }

        final User? user = snapshot.data;
        if (user == null) {
          _loadedUid = null;
          _destinationFuture = null;
          return const LoginScreen();
        }

        _prepareDestination(user);
        final Future<_AccountDestination>? future = _destinationFuture;
        if (future == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        return FutureBuilder<_AccountDestination>(
          future: future,
          builder: (context, accountSnapshot) {
            if (accountSnapshot.connectionState == ConnectionState.waiting) {
              return const _AccountLoadingScreen();
            }

            if (accountSnapshot.hasError) {
              return _AccountErrorScreen(
                message:
                    'Gagal memverifikasi akun:\n\n${accountSnapshot.error}',
                onRetry: _resetDestination,
              );
            }

            final _AccountDestination? destination = accountSnapshot.data;
            if (destination == null) {
              return _AccountErrorScreen(
                message: 'Sistem tidak menerima hasil verifikasi akun.',
                onRetry: _resetDestination,
              );
            }

            if (destination.isAdmin) {
              return const AdminWebOnlyScreen();
            }
            if (destination.isEmailVerification) {
              return const EmailVerificationScreen();
            }
            if (destination.isCourier) {
              return const BelanjakuCourierHomeScreen();
            }
            if (destination.isUser) {
              debugPrint('Routing ke BottomNav');
              return const BottomNav();
            }

            return _AccountErrorScreen(
              message: destination.errorMessage ??
                  'Akun tidak dapat diverifikasi.',
              onRetry: _resetDestination,
            );
          },
        );
      },
    );
  }
}


// =====================================================================
// ACCOUNT DESTINATION
// =====================================================================

class _AccountDestination {
  final bool isAdmin;
  final bool isUser;
  final bool isCourier;
  final bool isEmailVerification;
  final String? errorMessage;

  const _AccountDestination({
    this.isAdmin = false,
    this.isUser = false,
    this.isCourier = false,
    this.isEmailVerification = false,
    this.errorMessage,
  });

  const _AccountDestination.admin()
      : isAdmin = true,
        isUser = false,
        isCourier = false,
        isEmailVerification = false,
        errorMessage = null;

  const _AccountDestination.user()
      : isAdmin = false,
        isUser = true,
        isCourier = false,
        isEmailVerification = false,
        errorMessage = null;

  const _AccountDestination.courier()
      : isAdmin = false,
        isUser = false,
        isCourier = true,
        isEmailVerification = false,
        errorMessage = null;

  const _AccountDestination.emailVerification()
      : isAdmin = false,
        isUser = false,
        isCourier = false,
        isEmailVerification = true,
        errorMessage = null;

  const _AccountDestination.error(String message)
      : isAdmin = false,
        isUser = false,
        isCourier = false,
        isEmailVerification = false,
        errorMessage = message;
}


// =====================================================================
// ACCOUNT LOADING SCREEN
// =====================================================================

class _AccountLoadingScreen extends StatefulWidget {
  const _AccountLoadingScreen();

  @override
  State<_AccountLoadingScreen> createState() => _AccountLoadingScreenState();
}

class _AccountLoadingScreenState extends State<_AccountLoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _runnerController;
  late final Animation<double> _runnerPosition;

  @override
  void initState() {
    super.initState();
    _runnerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    _runnerPosition = Tween<double>(begin: -20, end: 20).animate(
      CurvedAnimation(parent: _runnerController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _runnerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WarnaDesaPay.lightBg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 116,
                  height: 116,
                  decoration: BoxDecoration(
                    color: WarnaDesaPay.primary.withOpacity(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: AnimatedBuilder(
                    animation: _runnerPosition,
                    builder: (context, child) {
                      final double progress = _runnerController.value;
                      final double bounce =
                          (progress < 0.5 ? progress : 1 - progress) * 12;
                      return Transform.translate(
                        offset: Offset(_runnerPosition.value, -bounce),
                        child: Transform.scale(
                          scaleX: progress < 0.5 ? 1 : -1,
                          child: child,
                        ),
                      );
                    },
                    child: const Center(
                      child: Text(
                        '🏃‍♂️',
                        style: TextStyle(fontSize: 58),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                const Text(
                  'Menyiapkan akun...',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: WarnaDesaPay.textMain,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Mohon tunggu sebentar, kami sedang memeriksa data akun Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Colors.black54,
                  ),
                ),
                const SizedBox(height: 24),
                const SizedBox(
                  width: 190,
                  child: LinearProgressIndicator(
                    minHeight: 5,
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                    color: WarnaDesaPay.primary,
                    backgroundColor: Color(0xFFE3EAF7),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


// =====================================================================
// ACCOUNT ERROR SCREEN
// =====================================================================

class _AccountErrorScreen extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _AccountErrorScreen({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WarnaDesaPay.lightBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    color: Colors.orange.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.manage_accounts_rounded,
                    size: 38,
                    color: Colors.orange,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Akun Belum Dapat Diverifikasi',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: Colors.black54,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Coba Lagi'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await HybridBackendService.unregisterCurrentDevice();
                      await FirebaseAuth.instance.signOut();
                    } catch (e) {
                      debugPrint('Logout error: $e');
                    }
                  },
                  icon: const Icon(Icons.logout),
                  label: const Text('Keluar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


class AdminWebOnlyScreen extends StatelessWidget {
  const AdminWebOnlyScreen({super.key});

  static const String _adminUrl = String.fromEnvironment('ADMIN_WEB_URL');
  static const String _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

  String get _resolvedAdminUrl => _adminUrl.startsWith('https://')
      ? _adminUrl
      : (_projectId.isNotEmpty ? 'https://$_projectId.web.app' : '');

  @override
  Widget build(BuildContext context) {
    final adminUrl = _resolvedAdminUrl;
    return Scaffold(
      backgroundColor: WarnaDesaPay.lightBg,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.admin_panel_settings_rounded,
                      size: 64, color: WarnaDesaPay.primary),
                  const SizedBox(height: 18),
                  const Text('Dashboard admin dipisah',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center),
                  const SizedBox(height: 10),
                  const Text(
                    'Untuk keamanan, panel pengelola DesaPay hanya tersedia melalui dashboard web khusus.',
                    textAlign: TextAlign.center,
                  ),
                  if (adminUrl.startsWith('https://')) ...[
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: () => launchUrl(Uri.parse(adminUrl),
                          mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Buka Dashboard Admin'),
                    ),
                  ],
                  const SizedBox(height: 12),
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
    );
  }
}
