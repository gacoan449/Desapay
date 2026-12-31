import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/mutasi_saldo.dart';
import 'wallet_account_service.dart';

/// Hasil operasi perubahan saldo.
class SaldoUpdateResult {
  final bool isSuccess;
  final String message;
  final int saldoAkhir;

  const SaldoUpdateResult({
    required this.isSuccess,
    required this.message,
    this.saldoAkhir = 0,
  });
}

/// Kontrak layanan saldo DesaPay. Semua saldo dan mutasi dibaca dari PostgreSQL.
abstract class ISaldoService {
  Future<SaldoUpdateResult> updateSaldo({
    required String uid,
    required int nominal,
    required bool isTambah,
    String keterangan = 'Transaksi',
    String? idempotencyKey,
  });

  Stream<int> streamSaldo(String uid);
  Stream<List<MutasiSaldo>> streamMutasiUser(String uid);
}

/// PostgreSQL/Supabase adalah satu-satunya sumber saldo dan ledger.
/// Client hanya boleh membaca; semua perubahan saldo dilakukan oleh RPC/Edge Function.
class SaldoService implements ISaldoService {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<SaldoUpdateResult> updateSaldo({
    required String uid,
    required int nominal,
    required bool isTambah,
    String keterangan = 'Transaksi',
    String? idempotencyKey,
  }) async {
    // Jangan pernah menulis balance, ledger, atau idempotency record dari aplikasi.
    return const SaldoUpdateResult(
      isSuccess: false,
      message: 'Perubahan saldo hanya dapat diproses melalui layanan transaksi Supabase.',
    );
  }

  /// Saldo tersedia = ledger_balance - reserved_balance.
  /// Polling dipakai agar tidak bergantung pada publikasi Realtime tabel production.
  @override
  Stream<int> streamSaldo(String uid) async* {
    final userId = uid.trim();
    if (userId.isEmpty) {
      yield 0;
      return;
    }

    await WalletAccountService.ensureCurrentUserAccount(expectedUid: userId);
    while (true) {
      final row = await _db
          .from('accounts')
          .select('ledger_balance,reserved_balance')
          .eq('user_id', userId)
          .maybeSingle();

      if (row == null) {
        yield 0;
      } else {
        final ledger = _toInt(row['ledger_balance']);
        final reserved = _toInt(row['reserved_balance']);
        yield (ledger - reserved).clamp(0, 0x1FFFFFFFFFFFFF).toInt();
      }
      await Future<void>.delayed(const Duration(seconds: 10));
    }
  }

  /// Mutasi resmi diambil dari wallet_ledger yang bersifat append-only.
  @override
  Stream<List<MutasiSaldo>> streamMutasiUser(String uid) async* {
    final userId = uid.trim();
    if (userId.isEmpty) {
      yield const <MutasiSaldo>[];
      return;
    }

    await WalletAccountService.ensureCurrentUserAccount(expectedUid: userId);
    while (true) {
      final rows = await _db
          .from('wallet_ledger')
          .select('entry_id,amount,entry_type,reference_type,reference_id,metadata,created_at')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(100);

      yield rows.map<MutasiSaldo>((row) {
        final metadata = row['metadata'] is Map
            ? Map<String, dynamic>.from(row['metadata'] as Map)
            : <String, dynamic>{};
        final amount = _toInt(row['amount']);
        final entryType = (row['entry_type'] ?? 'TRANSACTION').toString();
        final note = (metadata['reason'] ??
                metadata['product_name'] ??
                metadata['description'] ??
                _label(entryType))
            .toString();

        return MutasiSaldo(
          id: (row['entry_id'] ?? '').toString(),
          uid: userId,
          tipe: amount >= 0 ? TipeMutasi.masuk : TipeMutasi.keluar,
          nominal: amount.abs(),
          saldoAwal: _toInt(metadata['balance_before']),
          saldoAkhir: _toInt(metadata['balance_after']),
          keterangan: note,
          waktu: _toDate(row['created_at']),
        );
      }).toList(growable: false);

      await Future<void>.delayed(const Duration(seconds: 15));
    }
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num && value.isFinite) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static DateTime? _toDate(dynamic value) {
    if (value is DateTime) return value;
    if (value == null) return null;
    return DateTime.tryParse(value.toString())?.toLocal();
  }

  static String _label(String raw) {
    switch (raw.toUpperCase()) {
      case 'WITHDRAWAL_PAID':
        return 'Penarikan saldo';
      case 'ADMIN_ADJUSTMENT':
        return 'Penyesuaian saldo';
      case 'PPOB_DEBIT':
      case 'PPOB_PURCHASE':
        return 'Pembayaran PPOB';
      case 'WALLET_TOPUP':
      case 'TOPUP':
      case 'DEPOSIT':
        return 'Top up saldo';
      default:
        return raw.replaceAll('_', ' ').toLowerCase();
    }
  }
}
