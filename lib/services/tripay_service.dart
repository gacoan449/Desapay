// TriPay integration through authenticated Supabase Edge Functions only.
// Provider credentials never leave Supabase.
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/payment_channel.dart';

class TriPayInvoiceResult {
  final bool isSukses;
  final String pesan;
  final String? reference;
  final String? merchantRef;
  final String? paymentMethod;
  final String? paymentCode;
  final String? qrUrl;
  final String? qrString;
  final String? checkoutUrl;
  final String? status;
  final int? totalAmount;
  final int? feeAdmin;
  final int? expiredTimeTimestamp;

  const TriPayInvoiceResult({
    required this.isSukses,
    required this.pesan,
    this.reference,
    this.merchantRef,
    this.paymentMethod,
    this.paymentCode,
    this.qrUrl,
    this.qrString,
    this.checkoutUrl,
    this.status,
    this.totalAmount,
    this.feeAdmin,
    this.expiredTimeTimestamp,
  });

  factory TriPayInvoiceResult.fromJson(Map<String, dynamic> json) {
    return TriPayInvoiceResult(
      isSukses: json['success'] == true,
      pesan: json['message']?.toString() ?? json['error']?.toString() ?? 'Tidak ada informasi.',
      reference: json['reference']?.toString(),
      merchantRef: json['merchant_ref']?.toString(),
      paymentMethod: (json['payment_method'] ?? json['payment_name'])?.toString(),
      paymentCode: (json['payment_code'] ?? json['pay_code'])?.toString(),
      qrUrl: json['qr_url']?.toString(),
      qrString: json['qr_string']?.toString(),
      checkoutUrl: json['checkout_url']?.toString(),
      status: json['status']?.toString(),
      totalAmount: _toInt(json['total_amount'] ?? json['amount']),
      feeAdmin: _toInt(json['fee_customer'] ?? json['fee_merchant']),
      expiredTimeTimestamp: _toInt(json['expired_time']),
    );
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }
}

abstract class ITriPayService {
  Future<TriPayInvoiceResult> buatTagihanClosedPayment({
    required String uid,
    required String method,
    required int amount,
  });
}

class TriPayService implements ITriPayService {
  SupabaseClient get _client => Supabase.instance.client;
  String? _retryFingerprint;
  String? _retryIdempotencyKey;

  Future<String> _authorizationToken(String expectedUid) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != expectedUid) {
      throw StateError('Sesi login tidak valid. Silakan login kembali.');
    }
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw StateError('Token login tidak tersedia. Silakan login kembali.');
    }
    return token;
  }

  String _friendlyError(Object error) {
    final raw = error.toString();
    if (raw.contains('401') || raw.contains('unauthorized')) {
      return 'Sesi login berakhir. Silakan login kembali.';
    }
    if (raw.contains('timeout') || raw.contains('SocketException')) {
      return 'Koneksi sedang bermasalah. Periksa internet lalu coba lagi.';
    }
    return raw.replaceFirst('Exception: ', '').replaceFirst('FunctionException: ', '');
  }

  String _newIdempotencyKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }

  @override
  Future<TriPayInvoiceResult> buatTagihanClosedPayment({
    required String uid,
    required String method,
    required int amount,
  }) async {
    if (uid.trim().isEmpty) {
      return const TriPayInvoiceResult(isSukses: false, pesan: 'Sesi pengguna tidak valid.');
    }
    if (amount < 10000) {
      return const TriPayInvoiceResult(isSukses: false, pesan: 'Minimal top up adalah Rp 10.000.');
    }
    if (method.trim().isEmpty) {
      return const TriPayInvoiceResult(isSukses: false, pesan: 'Metode pembayaran belum dipilih.');
    }

    try {
      final token = await _authorizationToken(uid);
      final fingerprint = '$uid|' + method.trim().toUpperCase() + '|$amount';
      if (_retryFingerprint != fingerprint || _retryIdempotencyKey == null) {
        _retryFingerprint = fingerprint;
        _retryIdempotencyKey = _newIdempotencyKey();
      }
      final response = await _client.functions.invoke(
        'tripay-create-topup',
        headers: {'Authorization': 'Bearer $token'},
        body: {
          'method': method.trim().toUpperCase(),
          'amount': amount,
          'idempotency_key': _retryIdempotencyKey,
        },
      );
      final data = response.data;
      if (data is! Map) {
        return const TriPayInvoiceResult(isSukses: false, pesan: 'Respons layanan pembayaran tidak valid.');
      }
      final result = TriPayInvoiceResult.fromJson(Map<String, dynamic>.from(data));
      if (response.status < 200 || response.status >= 300 || !result.isSukses) {
        if (response.status >= 400 && response.status < 500) {
          _retryFingerprint = null;
          _retryIdempotencyKey = null;
        }
        return TriPayInvoiceResult(isSukses: false, pesan: result.pesan);
      }
      _retryFingerprint = null;
      _retryIdempotencyKey = null;
      return result;
    } catch (error) {
      return TriPayInvoiceResult(isSukses: false, pesan: _friendlyError(error));
    }
  }

  Future<List<PaymentChannel>> getPaymentChannels() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Silakan login untuk melihat metode pembayaran.');
      final token = await _authorizationToken(user.uid);
      final response = await _client.functions.invoke(
        'tripay-channels',
        method: HttpMethod.get,
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.status < 200 || response.status >= 300 || response.data is! Map) {
        throw StateError('Daftar metode pembayaran belum tersedia.');
      }
      final payload = Map<String, dynamic>.from(response.data as Map);
      final rows = payload['data'];
      if (payload['success'] != true || rows is! List) {
        throw StateError(payload['error']?.toString() ?? 'Daftar metode pembayaran belum tersedia.');
      }
      return rows.whereType<Map>().map((row) =>
        PaymentChannel.fromJson(Map<String, dynamic>.from(row))).toList(growable: false);
    } catch (error) {
      throw StateError(_friendlyError(error));
    }
  }

  Future<TriPayInvoiceResult> cekStatusInvoice(String merchantRef) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Silakan login kembali.');
      final token = await _authorizationToken(user.uid);
      final response = await _client.functions.invoke(
        'tripay-create-topup',
        headers: {'Authorization': 'Bearer $token'},
        body: {'action': 'status', 'merchant_ref': merchantRef},
      );
      if (response.data is! Map) throw StateError('Status invoice tidak valid.');
      final result = TriPayInvoiceResult.fromJson(Map<String, dynamic>.from(response.data as Map));
      if (response.status < 200 || response.status >= 300 || !result.isSukses) {
        throw StateError(result.pesan);
      }
      return result;
    } catch (error) {
      throw StateError(_friendlyError(error));
    }
  }
}

/// Backward-compatible class name used by existing screens.
class TripayService extends TriPayService {}
