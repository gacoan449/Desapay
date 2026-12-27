import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// PIN dikelola sepenuhnya oleh backend; hash dan penghitung percobaan
/// tidak pernah dibaca atau ditulis langsung oleh aplikasi.
class PinService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'asia-southeast2');

  /// When enabled, every PIN operation is handled by the Supabase Edge
  /// Function "pin". Firebase remains the identity provider only.
  static const bool supabasePinEnabled =
      bool.fromEnvironment('DESAPAY_POSTGRES_COIN_CHECKOUT', defaultValue: false) &&
      String.fromEnvironment('FIREBASE_PROJECT_ID') == 'desapay-staging' &&
      String.fromEnvironment('SUPABASE_URL') ==
          'https://nvzfomcqjtfbuvdpfykg.supabase.co';

  bool _validPin(String pin) => RegExp(r'^\d{6}$').hasMatch(pin);
  bool _weakPin(String pin) =>
      RegExp(r'^(\d)\1{5}$').hasMatch(pin) ||
      pin == '123456' ||
      pin == '654321';

  String _friendlyPinError(Object error) {
    var code = error.toString();
    if (error is StateError) code = error.message.toString();
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map) {
        code = (details['error'] ?? details['message'] ?? details['details'] ?? code).toString();
      } else if (details is String && details.trim().isNotEmpty) {
        code = details.trim();
      }
    }
    code = code.replaceFirst('Exception: ', '').trim();
    switch (code) {
      case 'pin_not_set':
        return 'PIN lama Anda hanya tersimpan di Firebase. Buat PIN baru di sistem DesaPay agar checkout koin PostgreSQL dapat digunakan.';
      case 'pin_already_set':
      case 'pin_already_set_or_conflict':
        return 'PIN sudah terdaftar. Gunakan menu ubah PIN.';
      case 'invalid_pin':
        return 'PIN yang dimasukkan salah.';
      case 'pin_locked':
        return 'PIN dikunci sementara karena terlalu banyak percobaan. Coba lagi nanti.';
      case 'pin_must_be_six_digits_and_not_weak':
        return 'PIN harus 6 digit dan tidak boleh mudah ditebak.';
      case 'new_pin_invalid_or_weak':
        return 'PIN baru harus 6 digit, tidak mudah ditebak, dan berbeda dari PIN lama.';
      case 'pin_update_conflict':
        return 'PIN berubah di perangkat lain. Muat ulang status PIN lalu coba kembali.';
      case 'unauthorized':
        return 'Sesi login tidak valid. Silakan login kembali.';
      case 'wallet_backend_not_configured':
      case 'pin_operation_failed':
        return 'Layanan PIN Supabase belum siap. Silakan coba lagi nanti.';
      default:
        return code.isEmpty ? 'Operasi PIN gagal. Silakan coba lagi.' : code;
    }
  }

  Future<Map<String, dynamic>> _invokeSupabasePin(
    Map<String, dynamic> payload,
  ) async {
    if (_auth.currentUser == null) {
      throw StateError('Silakan login kembali.');
    }
    final token = await _auth.currentUser!.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw StateError('Token autentikasi tidak tersedia. Silakan login kembali.');
    }
    final response = await Supabase.instance.client.functions.invoke(
      'pin',
      headers: {'Authorization': 'Bearer $token'},
      body: payload,
    );
    if (response.data is! Map) {
      throw StateError('Respons layanan PIN Supabase tidak valid.');
    }
    final data = Map<String, dynamic>.from(response.data as Map);
    if (response.status < 200 || response.status >= 300 || data['error'] != null) {
      throw StateError(_friendlyPinError(
        StateError((data['error'] ?? 'pin_operation_failed').toString()),
      ));
    }
    return data;
  }

  Future<String> _supabaseAuthorization(Map<String, dynamic> payload) async {
    final data = await _invokeSupabasePin(payload);
    final authorizationId = data['authorizationId'];
    if (authorizationId is! String || authorizationId.length != 64) {
      throw StateError('Otorisasi PIN Supabase tidak valid.');
    }
    return authorizationId;
  }

  Future<bool> hasPin() async {
    if (_auth.currentUser == null) return false;
    if (supabasePinEnabled) {
      // Do not convert network/server errors into "PIN absent"; that could
      // incorrectly send an existing user into PIN creation.
      final data = await _invokeSupabasePin({'action': 'status'});
      if (data['hasPin'] is! bool) {
        throw StateError('Status PIN Supabase tidak valid.');
      }
      return data['hasPin'] as bool;
    }
    try {
      final result = await _functions.httpsCallable('pinHasPin').call();
      return result.data is Map && result.data['hasPin'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<String?> createPin({
    required String pin,
    required String confirmation,
  }) async {
    if (_auth.currentUser == null) return 'Silakan login kembali.';
    if (!_validPin(pin)) return 'PIN harus terdiri dari 6 digit angka.';
    if (pin != confirmation) return 'Konfirmasi PIN tidak cocok.';
    if (_weakPin(pin)) return 'PIN terlalu mudah ditebak.';
    try {
      if (supabasePinEnabled) {
        await _invokeSupabasePin({'action': 'create', 'pin': pin});
      } else {
        await _functions.httpsCallable('pinCreate').call({'pin': pin});
      }
      return null;
    } catch (error) {
      return _friendlyPinError(error);
    }
  }

  Future<String?> changePin({
    required String oldPin,
    required String newPin,
    required String confirmation,
  }) async {
    if (_auth.currentUser == null) return 'Silakan login kembali.';
    if (!_validPin(oldPin) || !_validPin(newPin)) {
      return 'PIN harus terdiri dari 6 digit angka.';
    }
    if (newPin != confirmation) return 'Konfirmasi PIN tidak cocok.';
    if (oldPin == newPin) return 'PIN baru harus berbeda dari PIN lama.';
    if (_weakPin(newPin)) return 'PIN terlalu mudah ditebak.';
    try {
      if (supabasePinEnabled) {
        await _invokeSupabasePin({
          'action': 'change',
          'pin': oldPin,
          'newPin': newPin,
        });
      } else {
        await _functions.httpsCallable('pinChange').call({
          'oldPin': oldPin,
          'newPin': newPin,
        });
      }
      return null;
    } catch (error) {
      return _friendlyPinError(error);
    }
  }

  Future<bool> verifyPin(String pin) async {
    if (_auth.currentUser == null || !_validPin(pin)) return false;
    try {
      if (supabasePinEnabled) {
        final data = await _invokeSupabasePin({'action': 'verify', 'pin': pin});
        return data['success'] == true;
      }
      await _functions.httpsCallable('pinVerify').call({'pin': pin});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Otorisasi terikat ke requestId, SKU dan nomor tujuan; hanya bisa dipakai
  /// sekali oleh backend dan kedaluwarsa dalam waktu singkat.
  Future<String> authorizePurchase({
    required String pin,
    required String requestId,
    required String sku,
    required String customerNo,
  }) async {
    if (_auth.currentUser == null) throw Exception('Silakan login kembali.');
    if (!_validPin(pin)) throw Exception('PIN harus terdiri dari 6 digit angka.');
    if (supabasePinEnabled) {
      return _supabaseAuthorization({
        'action': 'authorize_purchase',
        'pin': pin,
        'requestId': requestId,
        'sku': sku,
        'customerNo': customerNo,
      });
    }
    final result = await _functions.httpsCallable('pinAuthorizePurchase').call({
      'pin': pin,
      'requestId': requestId,
      'sku': sku,
      'customerNo': customerNo,
    });
    final data = result.data;
    if (data is! Map || data['authorizationId'] is! String) {
      throw Exception('Otorisasi PIN tidak valid.');
    }
    return data['authorizationId'] as String;
  }

  Future<String> authorizeBelanjaku({
    required String pin,
    required String requestId,
    required String fingerprint,
  }) async {
    if (_auth.currentUser == null) throw Exception('Silakan login kembali.');
    if (!_validPin(pin)) throw Exception('PIN harus terdiri dari 6 digit angka.');
    if (supabasePinEnabled) {
      return _supabaseAuthorization({
        'action': 'authorize_belanjaku',
        'pin': pin,
        'requestId': requestId,
        'fingerprint': fingerprint,
      });
    }
    final result = await _functions.httpsCallable('pinAuthorizeBelanjaku').call({
      'pin': pin,
      'requestId': requestId,
      'fingerprint': fingerprint,
    });
    final data = result.data;
    if (data is! Map || data['authorizationId'] is! String) {
      throw Exception('Otorisasi PIN tidak valid.');
    }
    return data['authorizationId'] as String;
  }
}
