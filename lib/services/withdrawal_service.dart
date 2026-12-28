import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'pin_service.dart';

/// Pemanggil Supabase Edge Functions untuk alur penarikan saldo DesaPay.
/// requestId harus dibuat sekali per percobaan baru dan dipakai ulang
/// jika request yang sama diulang setelah timeout.
class WithdrawalService {
  WithdrawalService({PinService? pinService}) : _pinService = pinService ?? PinService();

  final PinService _pinService;

  String newIdempotencyKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<Map<String, dynamic>> _invoke(
    String functionName,
    Map<String, dynamic> body,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Silakan login kembali.');
    }
    final token = await user.getIdToken(true);
    if (token == null || token.isEmpty) {
      throw StateError('Token autentikasi tidak tersedia. Silakan login kembali.');
    }
    final response = await Supabase.instance.client.functions.invoke(
      functionName,
      headers: {'Authorization': 'Bearer $token'},
      body: body,
    );
    if (response.data is! Map) {
      throw StateError('Respons layanan penarikan Supabase tidak valid.');
    }
    final data = Map<String, dynamic>.from(response.data as Map);
    if (response.status < 200 || response.status >= 300 || data['error'] != null) {
      throw StateError((data['error'] ?? 'withdrawal_operation_failed').toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> requestWithdrawal({
    required String idempotencyKey,
    required int amount,
    required String destinationType,
    required String destinationName,
    required String destinationAccount,
    required String destinationAccountName,
    required String pin,
    String authorizationToken = '',
  }) async {
    final token = authorizationToken.trim().isNotEmpty
        ? authorizationToken.trim()
        : await _pinService.authorizeWithdrawal(
            pin: pin,
            amount: amount,
            destinationType: destinationType,
            destinationName: destinationName,
            destinationAccount: destinationAccount,
            destinationAccountName: destinationAccountName,
          );
    return _invoke(
      'request-withdrawal',
      <String, dynamic>{
        'idempotencyKey': idempotencyKey.trim(),
        'amount': amount,
        'destinationType': destinationType,
        'destinationName': destinationName,
        'destinationAccount': destinationAccount,
        'destinationAccountName': destinationAccountName,
        'authorizationToken': token,
      },
    );
  }

  Future<List<Map<String, dynamic>>> getMyWithdrawals() async {
    final rows = await Supabase.instance.client
        .from('withdrawal_requests')
        .select('id,amount,destination_name,destination_account,status,created_at,fee_amount')
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> reviewWithdrawal({
    required String requestId,
    required String action,
    String reason = '',
    String transferProofUrl = '',
    String transferReference = '',
  }) async {
    final String normalizedAction = action.trim().toUpperCase();
    if (normalizedAction != 'APPROVE' &&
        normalizedAction != 'REJECT') {
      throw ArgumentError.value(
        action,
        'action',
        'Gunakan APPROVE atau REJECT.',
      );
    }
    if (normalizedAction == 'APPROVE' &&
        transferProofUrl.trim().isEmpty &&
        transferReference.trim().isEmpty) {
      throw ArgumentError(
        'Bukti transfer atau nomor referensi wajib diisi untuk menyetujui penarikan.',
      );
    }

    return _invoke(
      'admin-wallet-operations',
      <String, dynamic>{
        'action': 'review_withdrawal',
        'request_id': requestId,
        'idempotency_key': 'review_${requestId}_$normalizedAction',
        'decision': normalizedAction,
        'reason': reason,
        if (transferProofUrl.trim().isNotEmpty)
          'transfer_proof_url': transferProofUrl.trim(),
        if (transferReference.trim().isNotEmpty)
          'transfer_reference': transferReference.trim(),
      },
    );
  }
}
