import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'pin_service.dart';

class WithdrawalService {
  WithdrawalService({SupabaseClient? client, PinService? pinService})
      : _client = client ?? Supabase.instance.client,
        _pinService = pinService ?? PinService();

  final SupabaseClient _client;
  final PinService _pinService;

  String newIdempotencyKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    return bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<Map<String, dynamic>> requestWithdrawal({
    required String pin,
    required int amount,
    required String destinationType,
    required String destinationName,
    required String destinationAccount,
    required String destinationAccountName,
    required String idempotencyKey,
  }) async {
    final authorizationToken = await _pinService.authorizeWithdrawal(
      pin: pin,
      amount: amount,
      destinationType: destinationType,
      destinationName: destinationName,
      destinationAccount: destinationAccount,
      destinationAccountName: destinationAccountName,
    );
    final response = await _client.functions.invoke(
      'request-withdrawal',
      body: {
        'amount': amount,
        'destinationType': destinationType,
        'destinationName': destinationName,
        'destinationAccount': destinationAccount,
        'destinationAccountName': destinationAccountName,
        'authorizationToken': authorizationToken,
        'idempotencyKey': idempotencyKey,
      },
    );
    final data = response.data;
    if (response.status < 200 || response.status >= 300 || data is! Map) {
      throw StateError(_friendlyError(data));
    }
    final result = Map<String, dynamic>.from(data);
    if (result['error'] != null) throw StateError(_friendlyError(result));
    return result;
  }

  String _friendlyError(dynamic data) {
    final code = data is Map ? data['error']?.toString() : null;
    switch (code) {
      case 'insufficient_balance':
        return 'Saldo tersedia tidak mencukupi.';
      case 'account_not_active':
        return 'Akun saldo belum aktif untuk penarikan. Hubungi CS DesaPay.';
      case 'pin_authorization_invalid':
        return 'Otorisasi PIN kedaluwarsa atau sudah digunakan. Ulangi proses dengan PIN.';
      case 'idempotency_conflict':
        return 'Permintaan sebelumnya berbeda. Periksa riwayat sebelum mengulang.';
      case 'unauthorized':
        return 'Sesi login tidak valid. Silakan login kembali.';
      default:
        return 'Penarikan belum dapat diproses. Periksa riwayat sebelum mencoba ulang.';
    }
  }

  Future<List<Map<String, dynamic>>> getMyWithdrawals() async {
    final rows = await _client
        .from('withdrawal_requests')
        .select('id,amount,destination_name,destination_account,status,created_at,fee_amount')
        .order('created_at', ascending: false)
        .limit(50);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }
}
