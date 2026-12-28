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
          'pin_authorization_id': pinAuthorizationId,
        },
      );
      return Map<String, dynamic>.from(data);
    } on StateError catch (e) {
      debugPrint('Error fungsi ppob purchase: ${e.message}');
      return {
        'status': 'Pending',
        'message': e.message.isNotEmpty
            ? e.message
            : 'Status transaksi sedang diverifikasi. Jangan ulangi transaksi dahulu.',
      };
    } catch (e) {
      debugPrint('Error fungsi ppob purchase: $e');
      return {
        'status': 'Pending',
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
    try {
      final data = await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'deposit',
        data: {
          'amount': jumlahNominal,
          'Bank': bank,
          'owner_name': namaPemilik,
        },
      );
      if (data['data'] is Map) return Map<String, dynamic>.from(data['data'] as Map);
      return {'status': 'Gagal', 'message': 'Format data tiket deposit tidak sesuai.'};
    } catch (e) {
      return {'status': 'Gagal', 'message': 'Terjadi masalah jaringan deposit: $e'};
    }
  }

  @override
  Future<Map<String, dynamic>> cekStatusDeposit({
    required int jumlahNominal,
    String bank = '',
    String namaPemilik = '',
  }) async {
    try {
      final data = await SupabaseBusinessFunctions.invoke(
        'ppob',
        action: 'check_deposit',
        data: {
          'amount': jumlahNominal,
          'Bank': bank,
          'owner_name': namaPemilik,
        },
      );
      if (data['data'] is Map) return Map<String, dynamic>.from(data['data'] as Map);
      return {};
    } catch (_) {
      return {};
    }
  }
}
