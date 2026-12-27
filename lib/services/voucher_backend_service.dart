import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hybrid_backend_service.dart';

class VoucherBackendException implements Exception {
  const VoucherBackendException(this.message, {this.errorCode, this.statusCode});
  final String message;
  final String? errorCode;
  final int? statusCode;
  @override
  String toString() => message;
}

class VoucherBackendService {
  VoucherBackendService._();

  static Future<Map<String, dynamic>> _invoke(
    String action, {
    Map<String, dynamic> body = const {},
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const VoucherBackendException('Silakan login terlebih dahulu.');
    }
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) {
      throw const VoucherBackendException('Sesi login tidak tersedia. Silakan masuk kembali.');
    }
    if (!HybridBackendService.isConfigured) {
      throw const VoucherBackendException('Layanan voucher belum dikonfigurasi. Perbarui aplikasi atau hubungi bantuan.');
    }

    try {
      final response = await HybridBackendService.client.functions.invoke(
        'vouchers',
        headers: {'Authorization': 'Bearer $token'},
        body: {'action': action, ...body},
      );
      final data = response.data;
      if (response.status < 200 || response.status >= 300) {
        final message = data is Map
            ? (data['message'] ?? data['error'] ?? 'Permintaan voucher gagal.').toString()
            : 'Permintaan voucher gagal.';
        final code = data is Map ? (data['error_code'] ?? data['error'])?.toString() : null;
        throw VoucherBackendException(message, errorCode: code, statusCode: response.status);
      }
      if (data is! Map) {
        throw const VoucherBackendException('Respons layanan voucher tidak valid.');
      }
      return Map<String, dynamic>.from(data);
    } on FunctionException catch (error) {
      final details = error.details;
      final message = details is Map
          ? (details['message'] ?? details['error'] ?? 'Permintaan voucher gagal.').toString()
          : 'Layanan voucher sedang tidak tersedia.';
      final code = details is Map ? (details['error_code'] ?? details['error'])?.toString() : null;
      throw VoucherBackendException(message, errorCode: code, statusCode: error.status);
    } on VoucherBackendException {
      rethrow;
    } catch (_) {
      throw const VoucherBackendException('Layanan voucher belum dapat dihubungi. Coba lagi.');
    }
  }

  /// Format angka Rupiah bertitik (contoh: 50000 -> Rp50.000).
  static String formatRupiah(num amount) {
    final rounded = amount.round();
    final neg = rounded < 0;
    final digits = rounded.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buf.write('.');
      buf.write(digits[i]);
    }
    return '${neg ? '-' : ''}Rp$buf';
  }

  /// Preview potongan harga di sisi client (server tetap menghitung ulang secara otoritatif).
  static int calculatePreviewDiscount({
    required String discountType,
    required int discountValue,
    required int subtotal,
    int? maxDiscount,
  }) {
    if (subtotal <= 0 || discountValue <= 0) return 0;
    final type = discountType.trim().toUpperCase();
    if (type == 'PERCENT') {
      var raw = (subtotal * discountValue) ~/ 100;
      if (maxDiscount != null && maxDiscount > 0 && raw > maxDiscount) {
        raw = maxDiscount;
      }
      return raw.clamp(0, subtotal);
    }
    return discountValue.clamp(0, subtotal);
  }

  static Future<Map<String, dynamic>> atomicClaim({
    String? code,
    String? voucherId,
    required String deviceKey,
  }) =>
      _invoke('atomic_claim', body: {
        if (code != null && code.trim().isNotEmpty) 'code': code.trim().toUpperCase(),
        if (voucherId != null && voucherId.trim().isNotEmpty) 'voucherId': voucherId.trim(),
        'deviceKey': deviceKey,
      });

  static Future<Map<String, dynamic>> atomicRedeem({
    required String category,
    required int subtotal,
    required String orderRef,
    required String idempotencyKey,
    String? userVoucherId,
    String? voucherCode,
    String mode = 'REDEEM',
  }) =>
      _invoke('atomic_redeem', body: {
        'category': category.toUpperCase(),
        'subtotal': subtotal,
        'orderRef': orderRef,
        'idempotencyKey': idempotencyKey,
        if (userVoucherId != null && userVoucherId.isNotEmpty) 'userVoucherId': userVoucherId,
        if (voucherCode != null && voucherCode.isNotEmpty) 'voucherCode': voucherCode.toUpperCase(),
        'mode': mode,
      });

  static Future<Map<String, dynamic>> atomicRelease({
    required String userVoucherId,
    required String orderRef,
    required String idempotencyKey,
  }) =>
      _invoke('atomic_release', body: {
        'userVoucherId': userVoucherId,
        'orderRef': orderRef,
        'idempotencyKey': idempotencyKey,
      });

  static Future<Map<String, dynamic>> listCatalog() => _invoke('list_catalog');

  static Future<void> claim({
    required String code,
    required String deviceKey,
  }) async {
    await _invoke('claim', body: {'code': code, 'deviceKey': deviceKey});
  }

  static Future<Map<String, dynamic>> upsert(Map<String, dynamic> voucher) =>
      _invoke('admin_upsert', body: {'voucher': voucher});

  static Future<Map<String, dynamic>> generateCodes({
    required String prefix,
    required int count,
    required Map<String, dynamic> template,
  }) => _invoke('admin_generate', body: {
        'prefix': prefix,
        'count': count,
        'template': template,
      });

  static Future<List<Map<String, dynamic>>> listAdmin() async {
    final data = await _invoke('admin_list');
    final raw = data['items'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  static Future<Map<String, dynamic>> report() => _invoke('admin_report');

  static Future<List<Map<String, dynamic>>> listMine() async {
    final data = await _invoke('list_my');
    final raw = data['items'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }
}
