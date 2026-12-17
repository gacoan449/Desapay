import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'admin/admin_app.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) {
    runApp(const _AdminConfigError(
      message: 'Portal admin hanya dapat dijalankan pada browser.',
    ));
    return;
  }

  try {
    final options = DefaultFirebaseOptions.web;
    if (options.apiKey.isEmpty ||
        options.appId.isEmpty ||
        options.projectId.isEmpty) {
      throw StateError(
        'Konfigurasi Firebase Web belum lengkap. Isi FIREBASE_WEB_API_KEY, FIREBASE_WEB_APP_ID, FIREBASE_PROJECT_ID, dan FIREBASE_AUTH_DOMAIN pada build.',
      );
    }
    await Firebase.initializeApp(options: options);
    const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
    const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    if (supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty) {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseKey,
        accessToken: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
      );
    }
    runApp(const AdminPortalApp());
  } catch (error) {
    runApp(_AdminConfigError(message: error.toString()));
  }
}

class _AdminConfigError extends StatelessWidget {
  final String message;
  const _AdminConfigError({required this.message});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.settings_suggest_outlined, size: 52),
                    const SizedBox(height: 16),
                    const Text(
                      'Konfigurasi Portal Admin Belum Lengkap',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    SelectableText(message, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
