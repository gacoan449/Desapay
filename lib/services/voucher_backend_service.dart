import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hybrid_backend_service.dart';

class VoucherBackendException implements Exception {
  const VoucherBackendException(this.message);
  final String message;
  @override
  String toString() => message;
}

class VoucherBackendService {
  VoucherBackendService._();

  static Future<Map<String, dynamic>> _invoke(
    String action, {
    Map<String, dynamic> data = const {},
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const VoucherBackendException('Silakan login terlebih dahulu.');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw const VoucherBackendException('Sesi login tidak tersedia. Silakan masuk kembali.');
    if (!HybridBackendService.isConfigured) throw const VoucherBackendException('Layanan voucher belum dikonfigurasi. Perbarui aplikasi atau hubungi bantuan.');
    try {
      final response = await HybridBackendService.client.functions.invoke(
        'voucher-api',
        headers: {'Authorization': 'Bearer $token'},
        body: {'action': action, 'data': data},
      );
      final payload = response.data;
      if (response.status < 200 || response.status >= 300) {
        final message = payload is Map ? (payload['error'] ?? payload['message'] ?? 'Permintaan voucher gagal.').toString() : 'Permintaan voucher gagal.';
        throw VoucherBackendException(message);
      }
      if (payload is! Map) throw const VoucherBackendException('Respons layanan voucher tidak valid.');
      return Map<String, dynamic>.from(payload);
    } on FunctionException catch (error) {
      final details = error.details;
      final message = details is Map ? (details['error'] ?? details['message'] ?? 'Permintaan voucher gagal.').toString() : 'Layanan voucher sedang tidak tersedia.';
      throw VoucherBackendException(message);
    } on VoucherBackendException {
      rethrow;
    } catch (_) {
      throw const VoucherBackendException('Layanan voucher belum dapat dihubungi. Coba lagi.');
    }
  }

  static Future<void> claim({required String code, required String deviceKey}) async {
    await _invoke('claimVoucher', data: {'code': code, 'deviceKey': deviceKey});
  }

  static Future<Map<String, dynamic>> upsert(Map<String, dynamic> voucher) =>
      _invoke('adminUpsertVoucher', data: {'voucher': voucher});

  static Future<Map<String, dynamic>> generateCodes({
    required String prefix,
    required int count,
    required Map<String, dynamic> template,
  }) => _invoke('adminGenerateVoucherCodes', data: {
        'prefix': prefix,
        'count': count,
        'template': template,
      });

  static Future<List<Map<String, dynamic>>> listAdmin() async {
    final response = await _invoke('adminListVouchers');
    final raw = response['items'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  static Future<Map<String, dynamic>> report() => _invoke('adminGetVoucherReport');

  static Future<List<Map<String, dynamic>>> listMine() async {
    final response = await _invoke('listMyVouchers');
    final raw = response['items'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }
}
