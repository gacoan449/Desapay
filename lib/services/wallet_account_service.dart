import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Ensures the authenticated user's PostgreSQL wallet account exists.
/// Legacy Firestore balance is imported only once by the trusted Edge Function;
/// after that, all wallet reads and writes use PostgreSQL exclusively.
class WalletAccountService {
  WalletAccountService._();

  static Future<void> ensureCurrentUserAccount({String? expectedUid}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Silakan login kembali untuk memuat dompet.');
    }
    if (expectedUid != null && expectedUid != user.uid) {
      throw StateError('Sesi pengguna berubah. Silakan muat ulang dompet.');
    }

    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw StateError('Token autentikasi tidak tersedia.');
    }

    final response = await Supabase.instance.client.functions.invoke(
      'wallet-account',
      headers: {'Authorization': 'Bearer $token'},
      body: const {'action': 'ensure'},
    );

    if (response.status < 200 || response.status >= 300 ||
        response.data is! Map || (response.data as Map)['error'] != null) {
      final payload = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : const <String, dynamic>{};
      throw StateError(
        (payload['error'] ?? 'wallet_account_initialization_failed').toString(),
      );
    }
  }
}
