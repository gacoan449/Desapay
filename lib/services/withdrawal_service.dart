import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pemanggil Supabase Edge Functions untuk alur penarikan saldo DesaPay.
/// requestId harus dibuat sekali per percobaan baru dan dipakai ulang
/// jika request yang sama diulang setelah timeout.
class WithdrawalService {
  WithdrawalService();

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
    required String requestId,
    required int amount,
    required String destinationType,
    required String destinationName,
    required String destinationAccount,
    required String destinationAccountName,
    required String pin,
    String authorizationToken = '',
  }) async {
    return _invoke(
      'request-withdrawal',
      <String, dynamic>{
        'idempotencyKey': requestId,
        'amount': amount,
        'destinationType': destinationType,
        'destinationName': destinationName,
        'destinationAccount': destinationAccount,
        'destinationAccountName': destinationAccountName,
        if (authorizationToken.trim().isNotEmpty)
          'authorizationToken': authorizationToken.trim()
        else
          'pin': pin,
      },
    );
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
