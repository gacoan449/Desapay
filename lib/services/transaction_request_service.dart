import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../widgets/corporate/corporate_checkout_sheet.dart';
import '../widgets/corporate/corporate_pin_sheet.dart';
import 'desapay_sound_service.dart';
import 'supabase_business_functions.dart';

class TransactionRequestService {
  static String _requestId() {
    final random = Random.secure();
    return List<int>.generate(24, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static Future<String> authorizePurchase({
    required String pin,
    required String requestId,
    required String sku,
    required String customerNo,
  }) async {
    final data = await SupabaseBusinessFunctions.invoke(
      'pin',
      action: 'authorize_purchase',
      data: {'pin': pin, 'requestId': requestId, 'sku': sku, 'customerNo': customerNo},
    );
    if (data is! Map || data['authorizationId'] is! String) {
      throw StateError('Otorisasi PIN tidak valid.');
    }
    return data['authorizationId'] as String;
  }

  static Future<int> _fetchCoinBalance() async {
    try {
      final wallet = await SupabaseBusinessFunctions.invoke('desapay-games', action: 'wallet');
      return wallet is Map ? (wallet['coinBalance'] as num?)?.toInt() ?? 0 : 0;
    } catch (_) {
      return 0; // Coin lookup is optional; a wallet read outage must not block PPOB.
    }
  }

  static Future<String?> submit({
    required BuildContext context,
    required Map<String, dynamic> product,
    required String customerNo,
    required int expectedPrice,
    required String source,
  }) async {
    if (FirebaseAuth.instance.currentUser == null) {
      throw StateError('Sesi login berakhir. Silakan login kembali.');
    }
    final sku = (product['sku'] ?? '').toString().trim();
    if (sku.isEmpty || customerNo.trim().isEmpty || expectedPrice <= 0) {
      throw ArgumentError('SKU, nomor tujuan, atau harga transaksi tidak valid.');
    }
    if (!context.mounted) return null;

    final availableCoins = await _fetchCoinBalance();
    if (!context.mounted) return null;

    final productTitle = (product['name'] ?? product['nama'] ?? sku).toString().trim();
    int? selectedCoins;
    await CorporateCheckoutSheet.show(
      context,
      title: productTitle.isEmpty ? sku : productTitle,
      subtitle: customerNo.trim(),
      subtotal: expectedPrice,
      availableCoins: availableCoins > 0 ? availableCoins : 0,
      onPay: ({required int totalPay, required int coinsUsed}) async {
        DesaPaySoundService.instance.playClick();
        selectedCoins = coinsUsed;
        if (context.mounted) Navigator.pop(context);
      },
    );
    if (selectedCoins == null || !context.mounted) return null;
    final coinAmount = selectedCoins!;

    final requestId = _requestId();
    String? authorizationId;
    final authorized = await CorporatePinSheet.show(
      context,
      title: 'Verifikasi PIN Transaksi',
      subtitle: 'Masukkan 6 digit PIN untuk melanjutkan pembayaran PPOB',
      onSubmit: (pin) async {
        try {
          authorizationId = await authorizePurchase(
            pin: pin,
            requestId: requestId,
            sku: sku,
            customerNo: customerNo.trim(),
          );
          return true;
        } catch (_) {
          DesaPaySoundService.instance.playAlert();
          return false;
        }
      },
    );
    if (!authorized || authorizationId == null) return null;
    // The Edge Function re-reads trusted catalog pricing; client price is not charged.
    final dynamic result;
    try {
      result = await SupabaseBusinessFunctions.invoke(
      'ppob',
      action: 'purchase',
      data: {
        'buyer_sku_code': sku,
        'customer_no': customerNo.trim(),
        'request_id': requestId,
        'idempotency_key': requestId,
        'pin_authorization_id': authorizationId,
        'coin_amount': coinAmount,
        'source': source,
      },
      );
      if (result is! Map || result['ref_id'] is! String) {
        throw StateError('Respons transaksi PPOB tidak valid.');
      }
      return result['ref_id'] as String;
    } catch (_) {
      DesaPaySoundService.instance.playAlert();
      rethrow;
    }
  }

  static Future<void> showStatusDialog({
    required BuildContext context,
    required String requestId,
    required String productName,
    required String customerNo,
    required Future<void> Function() onPriceChanged,
  }) async {
    var priceChanged = false;
    var status = 'PENDING_PROVIDER';
    var message = 'Permintaan sedang diverifikasi. Mohon tunggu.';
    var finished = false;
    var soundPlayed = false;
    Timer? poller;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> refresh() async {
            try {
              final result = await SupabaseBusinessFunctions.invoke(
                'ppob', action: 'check_status', data: {'ref_id': requestId},
              );
              if (result is! Map || !dialogContext.mounted) return;
              final next = (result['status'] ?? 'UNKNOWN').toString().toUpperCase();
              final providerMessage = (result['providerMessage'] ?? result['message'] ?? '').toString();
              setDialogState(() {
                status = next;
                if (providerMessage.isNotEmpty) message = providerMessage;
                finished = ['SUCCEEDED', 'SUCCESS', 'FAILED', 'REVERSED', 'MANUAL_REVIEW'].contains(next);
                priceChanged = result['providerRc'] == 'PRICE_CHANGED';
              });
              if (finished) {
                poller?.cancel();
                if (!soundPlayed) {
                  soundPlayed = true;
                  if (next == 'SUCCEEDED' || next == 'SUCCESS') {
                    DesaPaySoundService.instance.playSuccess();
                  } else if (next == 'FAILED' || next == 'REVERSED') {
                    DesaPaySoundService.instance.playAlert();
                  }
                }
              }
            } catch (_) {
              // Never retry purchase on a status transport failure.
            }
          }

          poller ??= Timer.periodic(const Duration(seconds: 3), (_) => refresh());
          if (status == 'PENDING_PROVIDER') {
            WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
          }
          final success = status == 'SUCCEEDED' || status == 'SUCCESS';
          final failed = status == 'FAILED' || status == 'REVERSED';
          return AlertDialog(
            title: Text(finished
                ? (success ? 'Transaksi Berhasil' : failed ? 'Transaksi Gagal' : 'Perlu Pemeriksaan')
                : 'Memproses Transaksi'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!finished) const CircularProgressIndicator(),
                if (finished) Icon(success ? Icons.check_circle : Icons.info,
                    color: success ? Colors.green : Colors.orange, size: 52),
                const SizedBox(height: 12),
                Text(success ? productName : (failed ? message : 'Status: $status. $message'),
                    textAlign: TextAlign.center),
                if (success) Text('Tujuan: $customerNo'),
              ],
            ),
            actions: [
              if (finished)
                TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup')),
            ],
          );
        },
      ),
    );
    poller?.cancel();
    if (priceChanged) await onPriceChanged();
  }
}
