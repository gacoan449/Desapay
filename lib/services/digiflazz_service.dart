import 'package:flutter/foundation.dart';

import 'supabase_business_functions.dart';

/// ============================================================
/// DIGIFLAZZ SERVICE - DESAPAY (VERSI AMAN)
///
/// Seluruh kredensial provider tetap berada di Supabase Edge Functions.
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
  @override
  Future<List<dynamic>> ambilSemuaProduk() async {
    try {
      final data = await SupabaseBusinessFunctions.invoke(
        'digiflazz-admin',
        action: 'price_list',
      );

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
      final data = await SupabaseBusinessFunctions.invoke(
        'digiflazz-admin',
        action: 'balance',
      );
      if (data['data'] is Map && data['data']['deposit'] != null) {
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
      final data = await SupabaseBusinessFunctions.invoke(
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
      return Map<String, dynamic>.from(data);
    } on StateError catch (e) {
      debugPrint('Error fungsi ppob purchase: ${e.message}');
      return {
        'status': 'UNKNOWN',
        'request_id': requestId,
        'message': e.message.isNotEmpty
            ? e.message
            : 'Status transaksi sedang diverifikasi. Jangan ulangi transaksi dahulu.',
      };
    } catch (e) {
      debugPrint('Error fungsi ppob purchase: $e');
      return {
        'status': 'UNKNOWN',
        'request_id': requestId,
        'message': 'Koneksi terputus; status transaksi sedang diverifikasi. Jangan ulangi transaksi dahulu.',
      };
    }
  }

  Future<Map<String, dynamic>> transaction({required String refId}) async {
    try {
      final data = await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'check_status',
        data: {'ref_id': refId},
      );
      return Map<String, dynamic>.from(data);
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
      final data = await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'deposit',
        data: {
          'amount': jumlahNominal,
          'Bank': bank,
          'owner_name': namaPemilik,
          'request_id': requestId,
        },
      );
      if (data['data'] is Map) {
        final result = Map<String, dynamic>.from(data['data'] as Map);
        result['request_id'] ??= requestId;
        return result;
      }
      return {
        'status': 'UNKNOWN',
        'request_id': requestId,
        'message': 'Format data tiket deposit tidak sesuai.',
      };
    } catch (error) {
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
    if (requestId.trim().isEmpty) {
      return {
        'status': 'UNKNOWN',
        'message': 'ID permintaan deposit tidak tersedia.',
      };
    }
    try {
      final data = await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'check_deposit',
        data: {'request_id': requestId.trim()},
      );
      if (data['data'] is Map) {
        final result = Map<String, dynamic>.from(data['data'] as Map);
        result['request_id'] ??= requestId.trim();
        return result;
      }
      return {'status': 'UNKNOWN', 'request_id': requestId.trim()};
    } catch (_) {
      return {
        'status': 'UNKNOWN',
        'request_id': requestId.trim(),
        'message': 'Status deposit belum dapat diperiksa.',
      };
    }
  }
}
