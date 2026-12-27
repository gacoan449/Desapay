import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class CoinWalletSnapshot {
  const CoinWalletSnapshot({
    required this.balance,
    required this.coinToIdrRate,
    required this.maxCoinUsagePercent,
  });

  final int balance;
  final int coinToIdrRate;
  final int maxCoinUsagePercent;
}

/// Supabase coin checkout remains opt-in until staging verification is complete.
class PostgresCoinCheckoutService {
  PostgresCoinCheckoutService._();

  static const bool enabled =
      bool.fromEnvironment('DESAPAY_POSTGRES_COIN_CHECKOUT', defaultValue: false) &&
      String.fromEnvironment('FIREBASE_PROJECT_ID') == 'desapay-staging' &&
      String.fromEnvironment('SUPABASE_URL') ==
          'https://nvzfomcqjtfbuvdpfykg.supabase.co';

  static String idempotencyKey(String requestId) => 'belanjaku:$requestId';

  static int maxUsableCoins({
    required int balance,
    required int grossIdr,
    required int coinToIdrRate,
    required int maxCoinUsagePercent,
  }) {
    if (balance <= 0 || grossIdr <= 0 || coinToIdrRate <= 0 ||
        maxCoinUsagePercent <= 0) return 0;
    final maxDiscount = grossIdr * maxCoinUsagePercent ~/ 100;
    return balance < maxDiscount ~/ coinToIdrRate
        ? balance
        : maxDiscount ~/ coinToIdrRate;
  }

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

  static String _friendlyCode(String code) {
    switch (code.trim()) {
      case 'pin_not_set':
        return 'PIN lama Anda hanya tersimpan di Firebase. Buat PIN baru melalui Pengaturan Keamanan sebelum checkout dengan koin.';
      case 'pin_locked':
        return 'PIN dikunci sementara karena terlalu banyak percobaan. Coba lagi nanti.';
      case 'invalid_pin':
        return 'PIN yang dimasukkan salah.';
      case 'unauthorized':
        return 'Sesi login tidak valid. Silakan login kembali.';
      default:
        return code.trim().isEmpty ? 'Permintaan Supabase gagal.' : code.trim();
    }
  }

  static String readableError(Object error) {
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map) {
        for (final key in ['message', 'error', 'details', 'hint']) {
          final value = details[key];
          if (value is String && value.trim().isNotEmpty) {
            return _friendlyCode(value);
          }
        }
      } else if (details is String && details.trim().isNotEmpty) {
        return _friendlyCode(details);
      }
      return 'Supabase menolak permintaan (HTTP ${error.status}).';
    }
    if (error is StateError) return _friendlyCode(error.message);
    final text = error.toString().replaceFirst('Exception: ', '').trim();
    return text.isEmpty ? 'Permintaan gagal. Silakan coba lagi.' : _friendlyCode(text);
  }

  static Future<CoinWalletSnapshot> walletSnapshot() async {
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
    final rate = data['coinToIdrRate'];
    final maxPercent = data['maxCoinUsagePercent'];
    if (balance is! num || !balance.isFinite || balance < 0 ||
        rate is! num || !rate.isFinite || rate < 1 ||
        maxPercent is! num || !maxPercent.isFinite || maxPercent < 0) {
      throw StateError('Pengaturan dompet koin PostgreSQL tidak valid.');
    }
    return CoinWalletSnapshot(
      balance: balance.toInt(),
      coinToIdrRate: rate.toInt(),
      maxCoinUsagePercent: maxPercent.toInt(),
    );
  }

  static Future<int> walletBalance() async => (await walletSnapshot()).balance;

  /// PIN is verified by the Supabase Edge Function "pin", never by the
  /// legacy Firebase callable while the PostgreSQL checkout flag is enabled.
  static Future<String> authorizeBelanjaku({
    required String pin,
    required String requestId,
    required String fingerprint,
  }) async {
    if (!enabled) throw StateError('Otorisasi PIN Supabase belum diaktifkan.');
    final token = await _firebaseToken();
    final response = await Supabase.instance.client.functions.invoke(
      'pin',
      headers: {'Authorization': 'Bearer $token'},
      body: {
        'action': 'authorize_belanjaku',
        'pin': pin,
        'requestId': requestId,
        'fingerprint': fingerprint,
      },
    );
    final data = _mapResponse(response.data, 'Respons otorisasi PIN tidak valid.');
    final authorizationId = data['authorizationId'];
    if (response.status < 200 || response.status >= 300 ||
        authorizationId is! String || authorizationId.length != 64) {
      throw StateError(_friendlyCode(
        (data['error'] ?? 'Otorisasi PIN Supabase gagal.').toString(),
      ));
    }
    return authorizationId;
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
