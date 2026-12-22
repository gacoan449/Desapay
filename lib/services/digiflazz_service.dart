import 'package:flutter/foundation.dart';

import 'hybrid_backend_service.dart';
import 'supabase_business_functions.dart';

/// ============================================================
/// DIGIFLAZZ SERVICE - DESAPAY (VERSI AMAN)
///
/// Kredensial provider tetap berada di backend Supabase.
/// ============================================================

abstract class IDigiflazzService {
  Future<List<dynamic>> ambilSemuaProduk();

  Future<Map<String, dynamic>> kirimTransaksi({
    required String buyerSkuCode,
    required String customerNo,
    required String requestId,
    required String pinAuthorizationId,
  });

  Future<Map<String, dynamic>> mintaTiketDeposit({
    required int jumlahNominal,
    String bank = '',
    String namaPemilik = '',
  });

  Future<Map<String, dynamic>> cekStatusDeposit({
    required int jumlahNominal,
    String bank = '',
    String namaPemilik = '',
    String requestId = '',
  });

  Future<int> cekSaldoModal();
}

class DigiflazzService implements IDigiflazzService {

  Future<Map<String, dynamic>> _readOnlyProvider(String action) async {
    if (!HybridBackendService.isConfigured) {
      throw StateError('Backend Supabase belum dikonfigurasi.');
    }
    final response = await HybridBackendService.client.functions.invoke(
      'digiflazz-admin',
      body: {'action': action},
    );
    if (response.status < 200 || response.status >= 300 || response.data is! Map) {
      final error = response.data is Map ? response.data['error'] : null;
      throw StateError(error?.toString() ?? 'Respons Digiflazz tidak valid.');
    }
    return Map<String, dynamic>.from(response.data as Map);
  }

  @override
  Future<List<dynamic>> ambilSemuaProduk() async {
    try {
      final data = await _readOnlyProvider('price_list');

      if (data['data'] is List) {
        return List<dynamic>.from(data['data'] as List);
      }

      throw Exception('Data produk tidak valid.');
    } catch (e) {
      debugPrint('Gagal memuat produk dari Supabase Edge Function: $e');
      throw Exception('Gagal memuat daftar produk Digiflazz: $e');
    }
  }

  Future<Map<String, dynamic>> priceList() async => {'data': await ambilSemuaProduk()};

  @override
  Future<int> cekSaldoModal() async {
    try {
      final data = await _readOnlyProvider('balance');
      if (data is Map && data['data'] is Map && data['data']['deposit'] != null) {
        return int.tryParse(data['data']['deposit'].toString()) ?? 0;
      }
      return 0;
    } catch (e) {
      debugPrint('Gagal cek saldo dari Supabase Edge Function: $e');
      throw Exception('Gagal mengambil saldo Digiflazz: $e');
    }
  }

  Future<Map<String, dynamic>> saldo() async => {'data': {'deposit': await cekSaldoModal()}};

  @override
  Future<Map<String, dynamic>> kirimTransaksi({
    required String buyerSkuCode,
    required String customerNo,
    required String requestId,
    required String pinAuthorizationId,
  }) async {
    try {
      return await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'purchase',
        data: {
          'buyer_sku_code': buyerSkuCode,
          'customer_no': customerNo,
          'request_id': requestId,
        'idempotency_key': requestId,
          'pin_authorization_id': pinAuthorizationId,
        },
      );
    } catch (e) {
      // A transport error may occur after the provider received the request.
      // Never encourage a second purchase while the server reconciles UNKNOWN.
      return {
        'success': true,
        'status': 'UNKNOWN',
        'message': 'Status transaksi sedang diverifikasi. Jangan ulangi transaksi dahulu.',
        'ref_id': 'dp-${requestId}',
      };
    }
  }

  Future<Map<String, dynamic>> transaction({required String refId}) async {
    try {
      return await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'check_status',
        data: {'ref_id': refId},
      );
    } catch (e) {
      throw Exception('Gagal mengecek transaksi: $e');
    }
  }

  @override
  Future<Map<String, dynamic>> mintaTiketDeposit({
    required int jumlahNominal,
    String bank = '',
    String namaPemilik = '',
  }) async {
    final requestId = 'dep-${DateTime.now().microsecondsSinceEpoch}';
    try {
      return await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'deposit',
        data: {
          'amount': jumlahNominal,
          'Bank': bank,
          'owner_name': namaPemilik,
          'request_id': requestId,
        },
      );
    } catch (e) {
      return {
        'status': 'UNKNOWN',
        'request_id': requestId,
        'message': 'Hasil permintaan deposit belum pasti. Periksa status dengan ID permintaan ini; jangan kirim ulang.',
      };
    }
  }

  @override
  Future<Map<String, dynamic>> cekStatusDeposit({
    required int jumlahNominal,
    String bank = '',
    String namaPemilik = '',
    String requestId = '',
  }) async {
    if (requestId.trim().isEmpty) return {'status': 'UNKNOWN', 'message': 'ID permintaan deposit tidak tersedia.'};
    try {
      return await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'check_deposit',
        data: {'request_id': requestId.trim()},
      );
    } catch (e) {
      return {'status': 'UNKNOWN', 'request_id': requestId, 'message': 'Status deposit belum dapat diperiksa.'};
    }
  }
}
