import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase coin checkout remains opt-in until the staged Edge Functions and
/// database migrations have been validated together.
class PostgresCoinCheckoutService {
  PostgresCoinCheckoutService._();

  static const bool enabled = bool.fromEnvironment(
    'DESAPAY_POSTGRES_COIN_CHECKOUT',
    defaultValue: false,
  );

  /// Stable for retries of one order, distinct for each newly-created requestId.
  static String idempotencyKey(String requestId) => 'belanjaku:$requestId';

  static Future<String> _firebaseToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Sesi login berakhir. Silakan login kembali.');
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw StateError('Token autentikasi tidak tersedia.');
    }
    return token;
  }

  static Map<String, dynamic> _mapResponse(dynamic value, String fallback) {
    if (value is! Map) throw StateError(fallback);
    return Map<String, dynamic>.from(value);
  }

  static Future<int> walletBalance() async {
    if (!enabled) throw StateError('Checkout koin PostgreSQL belum diaktifkan.');
    final token = await _firebaseToken();
    final response = await Supabase.instance.client.functions.invoke(
      'desapay-games',
      headers: {'Authorization': 'Bearer $token'},
      body: const {'action': 'wallet'},
    );
    final data = _mapResponse(response.data, 'Saldo koin tidak dapat dibaca.');
    if (response.status < 200 || response.status >= 300 || data['ok'] != true) {
      throw StateError((data['error'] ?? 'Saldo koin tidak dapat dibaca.').toString());
    }
    final balance = data['coinBalance'];
    if (balance is! num || !balance.isFinite || balance < 0) {
      throw StateError('Format saldo koin dari PostgreSQL tidak valid.');
    }
    return balance.toInt();
  }

  static Future<Map<String, dynamic>> createBelanjakuOrder(
    Map<String, dynamic> payload,
  ) async {
    if (!enabled) throw StateError('Checkout Supabase belum diaktifkan.');
    final token = await _firebaseToken();
    final response = await Supabase.instance.client.functions.invoke(
      'belanjaku',
      headers: {'Authorization': 'Bearer $token'},
      body: {'action': 'create_order', 'data': payload},
    );
    final data = _mapResponse(response.data, 'Format respons checkout tidak valid.');
    if (response.status < 200 || response.status >= 300 || data['success'] != true) {
      throw StateError((data['message'] ?? data['error'] ?? 'Checkout gagal diproses.').toString());
    }
    return data;
  }
}
