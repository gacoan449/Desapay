import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/transaksi.dart';
import 'wallet_account_service.dart';

/// Riwayat transaksi resmi dibaca langsung dari ledger PostgreSQL.
/// Aplikasi tidak memiliki izin untuk membuat atau mengubah riwayat keuangan.
abstract class IRiwayatService {
  Future<bool> simpan(Transaksi transaksi);

  Stream<List<Transaksi>> streamRiwayatTransaksi({
    required String uid,
    required String filter,
  });
}

class RiwayatService implements IRiwayatService {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<bool> simpan(Transaksi transaksi) async => false;

  /// Polling singkat mempertahankan UI terbarui tanpa mensyaratkan
  /// tabel production sudah dimasukkan ke Supabase Realtime publication.
  @override
  Stream<List<Transaksi>> streamRiwayatTransaksi({
    required String uid,
    required String filter,
  }) async* {
    final userId = uid.trim();
    if (userId.isEmpty) {
      yield const <Transaksi>[];
      return;
    }

    await WalletAccountService.ensureCurrentUserAccount(expectedUid: userId);
    while (true) {
      final rows = await _loadRows(userId);
      final ordered = rows
        ..sort((a, b) {
          final aTime = a.waktu;
          final bTime = b.waktu;
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return bTime.compareTo(aTime);
        });

      if (filter == 'berhasil') {
        yield ordered.where((tx) => tx.status == StatusTransaksi.sukses).toList();
      } else if (filter == 'pending_gagal') {
        yield ordered.where((tx) => tx.status != StatusTransaksi.sukses).toList();
      } else {
        yield ordered;
      }
      await Future<void>.delayed(const Duration(seconds: 15));
    }
  }

  Future<List<Transaksi>> _loadRows(String uid) async {
    final rows = <Transaksi>[];
    final seenReferences = <String>{};

    void add(Transaksi tx) {
      final ref = tx.refId.trim();
      final key = ref.isNotEmpty ? ref : (tx.id ?? '');
      if (key.isEmpty || seenReferences.add(key)) rows.add(tx);
    }

    // Provider transactions contain the most complete PPOB display data.
    final providerRows = await _db
        .from('wallet_provider_transactions')
        .select('id,user_id,ref_id,sku,customer_no,product_name,amount,status,provider_reference,provider_message,created_at,completed_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(100);
    for (final row in providerRows) {
      add(_providerTransaction(row, uid));
    }

    // Legacy/server-recorded transactions are still authoritative PostgreSQL data.
    final transactionRows = await _db
        .from('transactions')
        .select('id,user_id,provider_ref,amount,status,provider_message,provider_sn,created_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(100);
    for (final row in transactionRows) {
      add(_transaction(row, uid));
    }

    // Withdrawal history uses the same PostgreSQL request and settlement states.
    final withdrawalRows = await _db
        .from('withdrawal_requests')
        .select('id,user_id,amount,destination_type,destination_name,destination_account,status,transfer_reference,created_at,paid_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(100);
    for (final row in withdrawalRows) {
      add(_withdrawal(row, uid));
    }

    // Append-only account ledger is the canonical record of wallet movements.
    final ledgerRows = await _db
        .from('wallet_ledger')
        .select('entry_id,user_id,amount,entry_type,reference_type,reference_id,idempotency_key,metadata,created_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(100);
    for (final row in ledgerRows) {
      add(_ledgerEntry(row, uid));
    }

    return rows;
  }

  Transaksi _providerTransaction(Map<String, dynamic> row, String uid) {
    final reference = _text(row['ref_id']).isNotEmpty
        ? _text(row['ref_id'])
        : _text(row['id']);
    return Transaksi(
      id: _text(row['id']),
      uid: uid,
      kodeProduk: _text(row['sku']),
      namaProduk: _text(row['product_name']).isNotEmpty
          ? _text(row['product_name'])
          : 'Transaksi PPOB',
      nomorTujuan: _text(row['customer_no']),
      hargaNominal: _toInt(row['amount']),
      refId: reference,
      status: _status(row['status']),
      waktu: _toDate(row['created_at']),
      metodePembayaran: 'SALDO',
    );
  }

  Transaksi _transaction(Map<String, dynamic> row, String uid) {
    final id = _text(row['id']);
    return Transaksi(
      id: id,
      uid: uid,
      kodeProduk: '',
      namaProduk: _text(row['provider_message']).isNotEmpty
          ? _text(row['provider_message'])
          : 'Transaksi DesaPay',
      nomorTujuan: _text(row['provider_sn']),
      hargaNominal: _toInt(row['amount']),
      refId: _text(row['provider_ref']).isNotEmpty
          ? _text(row['provider_ref'])
          : id,
      status: _status(row['status']),
      waktu: _toDate(row['created_at']),
      metodePembayaran: 'SALDO',
    );
  }

  Transaksi _withdrawal(Map<String, dynamic> row, String uid) {
    final id = _text(row['id']);
    final destination = _text(row['destination_name']);
    final type = _text(row['destination_type']);
    return Transaksi(
      id: id,
      uid: uid,
      kodeProduk: 'WITHDRAWAL',
      namaProduk: 'Penarikan Saldo${destination.isEmpty ? '' : ' • $destination'}',
      nomorTujuan: _text(row['destination_account']),
      hargaNominal: _toInt(row['amount']),
      refId: id,
      status: _status(row['status']),
      waktu: _toDate(row['created_at']),
      metodePembayaran: type.isEmpty ? 'PENARIKAN' : type.toUpperCase(),
    );
  }

  Transaksi _ledgerEntry(Map<String, dynamic> row, String uid) {
    final metadata = row['metadata'] is Map
        ? Map<String, dynamic>.from(row['metadata'] as Map)
        : <String, dynamic>{};
    final amount = _toInt(row['amount']);
    final entryType = _text(row['entry_type']).toUpperCase();
    final referenceId = _text(row['reference_id']);
    final idempotencyKey = _text(row['idempotency_key']);
    final displayName = _text(metadata['product_name']).isNotEmpty
        ? _text(metadata['product_name'])
        : _ledgerLabel(entryType);

    return Transaksi(
      id: _text(row['entry_id']),
      uid: uid,
      kodeProduk: entryType,
      namaProduk: displayName,
      nomorTujuan: _text(metadata['customer_no']),
      hargaNominal: amount.abs(),
      refId: referenceId.isNotEmpty
          ? referenceId
          : idempotencyKey.isNotEmpty
              ? idempotencyKey
              : _text(row['entry_id']),
      status: StatusTransaksi.sukses,
      waktu: _toDate(row['created_at']),
      metodePembayaran: 'SALDO',
    );
  }

  static StatusTransaksi _status(dynamic rawValue) {
    final value = _text(rawValue).toUpperCase();
    if (const {'SUCCESS', 'SUCCEEDED', 'SUKSES', 'BERHASIL', 'PAID', 'COMPLETED', 'SETTLED'}.contains(value)) {
      return StatusTransaksi.sukses;
    }
    if (const {'FAILED', 'FAILURE', 'GAGAL', 'REJECTED', 'CANCELLED', 'EXPIRED'}.contains(value)) {
      return StatusTransaksi.gagal;
    }
    return StatusTransaksi.pending;
  }

  static String _ledgerLabel(String entryType) {
    switch (entryType) {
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
        return entryType.replaceAll('_', ' ').toLowerCase();
    }
  }

  static String _text(dynamic value) => value?.toString().trim() ?? '';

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
}
