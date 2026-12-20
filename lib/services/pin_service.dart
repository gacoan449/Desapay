import 'package:supabase_flutter/supabase_flutter.dart';

class PinStatus {
  const PinStatus({required this.hasPin, this.lockedUntil});
  final bool hasPin;
  final DateTime? lockedUntil;
  bool get isLocked => lockedUntil != null && lockedUntil!.isAfter(DateTime.now());
}

/// PIN hashes never enter Flutter. Firebase ID tokens are supplied by the
/// Supabase client accessToken callback and verified inside the Edge Function.
class PinService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body) async {
    try {
      final response = await _client.functions.invoke('pin', body: body);
      final data = response.data;
    if (response.status < 200 || response.status >= 300 || data is! Map) {
      throw StateError(_message(data));
    }
    final result = Map<String, dynamic>.from(data);
    if (result['error'] != null) throw StateError(_message(result));
      return result;
    } on FunctionException catch (error) {
      throw StateError(_message(error.details));
    }
  }

  String _message(dynamic data) {
    final code = data is Map ? data['error']?.toString() : null;
    switch (code) {
      case 'pin_locked':
        return 'PIN terkunci sementara selama 15 menit karena terlalu banyak percobaan salah.';
      case 'invalid_pin':
        return 'PIN yang dimasukkan salah.';
      case 'pin_not_set':
        return 'PIN transaksi belum dibuat.';
      case 'pin_already_set':
      case 'pin_already_set_or_conflict':
        return 'PIN sudah dibuat. Silakan gunakan menu ubah PIN.';
      case 'pin_update_conflict':
        return 'PIN berubah di perangkat lain. Muat ulang lalu coba lagi.';
      case 'unauthorized':
        return 'Sesi login tidak valid. Silakan login kembali.';
      default:
        return 'Layanan PIN belum dapat dihubungi. Coba lagi beberapa saat.';
    }
  }

  Future<PinStatus> getStatus() async {
    final data = await _invoke({'action': 'status'});
    final raw = data['lockedUntil'];
    return PinStatus(
      hasPin: data['hasPin'] == true,
      lockedUntil: raw is String ? DateTime.tryParse(raw) : null,
    );
  }

  Future<bool> hasPin() async => (await getStatus()).hasPin;

  Future<String?> createPin({required String pin, required String confirmation}) async {
    if (pin != confirmation) return 'Konfirmasi PIN tidak cocok.';
    try {
      await _invoke({'action': 'create', 'pin': pin});
      return null;
    } catch (error) {
      return error.toString().replaceFirst('Bad state: ', '');
    }
  }

  Future<String?> changePin({
    required String oldPin,
    required String newPin,
    required String confirmation,
  }) async {
    if (newPin != confirmation) return 'Konfirmasi PIN tidak cocok.';
    try {
      await _invoke({'action': 'change', 'pin': oldPin, 'newPin': newPin});
      return null;
    } catch (error) {
      return error.toString().replaceFirst('Bad state: ', '');
    }
  }

  Future<bool> verifyPin(String pin) async {
    try {
      await _invoke({'action': 'verify', 'pin': pin});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> authorizeWithdrawal({
    required String pin,
    required int amount,
    required String destinationType,
    required String destinationName,
    required String destinationAccount,
    required String destinationAccountName,
  }) async {
    final data = await _invoke({
      'action': 'authorize_withdrawal',
      'pin': pin,
      'amount': amount,
      'destinationType': destinationType,
      'destinationName': destinationName,
      'destinationAccount': destinationAccount,
      'destinationAccountName': destinationAccountName,
    });
    final token = data['authorizationToken'];
    if (token is! String || token.length != 64) {
      throw StateError('Otorisasi PIN tidak valid.');
    }
    return token;
  }

  /// Legacy PPOB orders still consume PIN authorization documents in Firestore.
  /// The wallet PIN is now stored in Supabase, so issuing a Firestore token here
  /// would split the PIN authority and could authorize against stale credentials.
  /// Keep PPOB PIN authorization fail-closed until its order backend is migrated.
  Future<String> authorizePurchase({
    required String pin,
    required String requestId,
    required String sku,
    required String customerNo,
  }) async {
    throw StateError(
      'Transaksi PPOB sementara dinonaktifkan. '
      'Otorisasi PIN belum terintegrasi dengan aman ke backend transaksi.',
    );
  }

  /// Belanjaku still verifies legacy Firestore authorization records. The new
  /// wallet PIN is stored and verified by Supabase, so do not bridge these
  /// incompatible authorization systems or silently fall back to old PIN data.
  /// Keep the checkout fail-closed until its backend is migrated separately.
  Future<String> authorizeBelanjaku({
    required String pin,
    required String requestId,
    required String fingerprint,
  }) async {
    throw StateError(
      'Pembayaran saldo Belanjaku sementara dinonaktifkan. '
      'Otorisasi PIN Belanjaku belum terintegrasi dengan aman.',
    );
  }

}
