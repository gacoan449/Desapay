import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminOperationsBackendService {
  AdminOperationsBackendService._();

  static const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const _publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured =>
      _supabaseUrl.isNotEmpty && _publishableKey.isNotEmpty;

  static Future<void> initialize() async {
    if (!isConfigured) {
      throw StateError(
        'Konfigurasi Supabase admin belum tersedia pada build web. Periksa SUPABASE_URL dan SUPABASE_PUBLISHABLE_KEY.',
      );
    }
    if (Supabase.instance.isInitialized) return;
    await Supabase.initialize(
      url: _supabaseUrl,
      publishableKey: _publishableKey,
      accessToken: () async => FirebaseAuth.instance.currentUser?.getIdToken(),
    );
  }

  static Future<Map<String, dynamic>> invoke(
    String action, [
    Map<String, dynamic> arguments = const {},
  ]) async {
    if (!isConfigured || !Supabase.instance.isInitialized) {
      throw StateError('Backend administrasi belum dikonfigurasi.');
    }
    final response = await HybridBackendService.client.functions.invoke(
      'admin-operations',
      body: {'action': action, ...arguments},
    );
    if (response.data is! Map) {
      throw StateError('Respons backend administrasi tidak valid.');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }
}
