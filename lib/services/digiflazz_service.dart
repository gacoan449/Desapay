import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hybrid_backend_service.dart';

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
  });

  Future<int> cekSaldoModal();
}

class DigiflazzService implements IDigiflazzService {
  final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(region: 'asia-southeast2');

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

      if (data is Map && data['data'] is List) {
        return List<dynamic>.from(data['data']);
      } else if (data is List) {
        return List<dynamic>.from(data);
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
      final result = await _functions.httpsCallable('digiflazzKirimTransaksi').call({
        'buyer_sku_code': buyerSkuCode,
        'customer_no': customerNo,
        'request_id': requestId,
        'pin_authorization_id': pinAuthorizationId,
      });
      final data = result.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      return {'status': 'Gagal', 'message': 'Format respon transaksi tidak valid.'};
    } on FirebaseFunctionsException catch (e) {
      debugPrint('Error fungsi digiflazzKirimTransaksi: ${e.code} ${e.message}');
      const terminalCodes = {
        'invalid-argument',
        'unauthenticated',
        'permission-denied',
        'not-found',
        'already-exists',
        'failed-precondition',
        'resource-exhausted',
      };
      if (terminalCodes.contains(e.code)) {
        return {
          'status': 'Gagal',
          'message': e.message ?? 'Permintaan transaksi ditolak oleh server.',
        };
      }
      // Timeout/internal error bisa terjadi setelah provider menerima transaksi.
      // Jangan laporkan gagal atau mendorong pembelian ulang; backend merekonsiliasi.
      return {
        'status': 'Pending',
        'message': 'Status transaksi sedang diverifikasi. Jangan ulangi transaksi dahulu.',
      };
    } catch (e) {
      debugPrint('Error fungsi digiflazzKirimTransaksi: $e');
      return {
        'status': 'Pending',
        'message': 'Koneksi terputus; status transaksi sedang diverifikasi. Jangan ulangi transaksi dahulu.',
      };
    }
  }

  Future<Map<String, dynamic>> transaction({required String refId}) async {
    try {
      final result = await _functions.httpsCallable('digiflazzCekTransaksi').call({'ref_id': refId});
      final data = result.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw Exception('Format respon tidak valid');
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
      final result = await _functions.httpsCallable('digiflazzMintaDeposit').call({
        'amount': jumlahNominal,
        'Bank': bank,
        'owner_name': namaPemilik,
      });
      final data = result.data;
      if (data is Map && data['data'] is Map) return Map<String, dynamic>.from(data['data']);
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
      final result = await _functions.httpsCallable('digiflazzMintaDeposit').call({
        'amount': jumlahNominal,
        'Bank': bank,
        'owner_name': namaPemilik,
      });
      final data = result.data;
      if (data is Map && data['data'] is Map) return Map<String, dynamic>.from(data['data']);
      return {};
    } catch (_) {
      return {};
    }
  }
}
