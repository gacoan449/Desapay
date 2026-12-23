import 'dart:async';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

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

  static Future<int?> _askCoinAmount(BuildContext context) async {
    dynamic wallet;
    try {
      wallet = await SupabaseBusinessFunctions.invoke('desapay-games', action: 'wallet');
    } catch (_) {
      return 0; // Coin lookup is optional; a wallet read outage must not block PPOB.
    }
    final balance = wallet is Map ? (wallet['coinBalance'] as num?)?.toInt() ?? 0 : 0;
    if (balance <= 0 || !context.mounted) return 0;
    final controller = TextEditingController(text: '0');
    try {
      return await showDialog<int>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Gunakan Koin DesaPay?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Saldo tersedia: $balance koin. Batas diskon akan dihitung ulang oleh server.'),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah koin yang ingin dipakai', border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, 0), child: const Text('Tanpa koin')),
            FilledButton(
              onPressed: () {
                final amount = int.tryParse(controller.text.trim());
                if (amount != null && amount >= 0 && amount <= balance) {
                  Navigator.pop(dialogContext, amount);
                }
              },
              child: const Text('Lanjutkan'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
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

    final coinAmount = await _askCoinAmount(context);
    if (coinAmount == null || !context.mounted) return null;

    final requestId = _requestId();
    final pinController = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Verifikasi PIN Transaksi'),
        content: TextField(
          controller: pinController,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 6,
          decoration: const InputDecoration(labelText: 'PIN transaksi 6 digit', counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              if (RegExp(r'^\d{6}$').hasMatch(pinController.text)) {
                Navigator.pop(dialogContext, pinController.text);
              }
            },
            child: const Text('Verifikasi & Bayar'),
          ),
        ],
      ),
    );
    pinController.dispose();
    if (pin == null) return null;

    final authorizationId = await authorizePurchase(
      pin: pin, requestId: requestId, sku: sku, customerNo: customerNo.trim(),
    );
    // The Edge Function re-reads trusted catalog pricing; client price is not charged.
    final result = await SupabaseBusinessFunctions.invoke(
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
              if (finished) poller?.cancel();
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
