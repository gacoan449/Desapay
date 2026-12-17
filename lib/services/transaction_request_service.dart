import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class TransactionRequestService {
  static Future<String> authorizePurchase({
    required String pin,
    required String requestId,
    required String sku,
    required String customerNo,
  }) async {
    final result = await FirebaseFunctions.instanceFor(
      region: 'asia-southeast2',
    ).httpsCallable('pinAuthorizePurchase').call({
      'pin': pin,
      'requestId': requestId,
      'sku': sku,
      'customerNo': customerNo,
    });
    final data = result.data;
    if (data is! Map || data['authorizationId'] is! String) {
      throw StateError('Otorisasi PIN tidak valid.');
    }
    return data['authorizationId'] as String;
  }

  static Future<String?> submit({
    required BuildContext context,
    required Map<String, dynamic> product,
    required String customerNo,
    required int expectedPrice,
    required String source,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Sesi login berakhir. Silakan login kembali.');
    final sku = (product['sku'] ?? '').toString().trim();
    if (sku.isEmpty || customerNo.trim().isEmpty || expectedPrice <= 0) {
      throw ArgumentError('SKU, nomor tujuan, atau harga transaksi tidak valid.');
    }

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

    final requestRef = FirebaseFirestore.instance.collection('transaction_requests').doc();
    final authorizationId = await authorizePurchase(
      pin: pin,
      requestId: requestRef.id,
      sku: sku,
      customerNo: customerNo.trim(),
    );
    final category = (product['category'] ?? source).toString().toUpperCase();
    await requestRef.set({
      'requestId': requestRef.id,
      'transactionId': requestRef.id,
      'uid': user.uid,
      'pinAuthorizationId': authorizationId,
      'type': category,
      'category': category,
      'sku': sku,
      'buyer_sku_code': sku,
      'productName': (product['name'] ?? product['product_name'] ?? '-').toString(),
      'brand': (product['brand'] ?? '').toString(),
      'customerNo': customerNo.trim(),
      'customer_no': customerNo.trim(),
      'amount': expectedPrice,
      'expectedPrice': expectedPrice,
      'sellingPrice': expectedPrice,
      'paymentMethod': 'SALDO_UTAMA',
      'source': source,
      'status': 'WAITING',
      'isTest': false,
      'testMode': false,
      'digiflazzSent': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return requestRef.id;
  }

  static Future<void> showStatusDialog({
    required BuildContext context,
    required String requestId,
    required String productName,
    required String customerNo,
    required Future<void> Function() onPriceChanged,
  }) async {
    var priceChanged = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('transaction_requests').doc(requestId).snapshots(),
        builder: (context, snapshot) {
          final data = snapshot.data?.data() ?? <String, dynamic>{};
          final status = (data['status'] ?? 'WAITING').toString().toUpperCase();
          final rc = (data['providerRc'] ?? data['rc'] ?? '').toString();
          final message = rc == 'PRICE_CHANGED'
              ? 'Harga berubah, muat ulang'
              : (data['providerMessage'] ?? data['failureReason'] ?? data['message'] ?? 'Transaksi tidak dapat diproses.').toString();
          if (status == 'SUCCESS' || status == 'FAILED') {
            priceChanged = rc == 'PRICE_CHANGED';
            final success = status == 'SUCCESS';
            return AlertDialog(
              title: Text(success ? 'Transaksi Berhasil' : 'Transaksi Gagal'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(success ? Icons.check_circle : Icons.cancel,
                      color: success ? Colors.green : Colors.red, size: 52),
                  const SizedBox(height: 12),
                  Text(success ? productName : message, textAlign: TextAlign.center),
                  if (success) Text('Tujuan: $customerNo'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Tutup'),
                ),
              ],
            );
          }
          return AlertDialog(
            title: const Text('Memproses Transaksi'),
            content: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 14),
                Text('Permintaan sedang diverifikasi. Mohon tunggu.', textAlign: TextAlign.center),
              ],
            ),
          );
        },
      ),
    );
    if (priceChanged) await onPriceChanged();
  }
}
).hasMatch(pinController.text)) {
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

    final requestRef = FirebaseFirestore.instance.collection('transaction_requests').doc();
    final authorizationId = await PinService().authorizePurchase(
      pin: pin,
      requestId: requestRef.id,
      sku: sku,
      customerNo: customerNo.trim(),
    );
    final category = (product['category'] ?? source).toString().toUpperCase();
    await requestRef.set({
      'requestId': requestRef.id,
      'transactionId': requestRef.id,
      'uid': user.uid,
      'pinAuthorizationId': authorizationId,
      'type': category,
      'category': category,
      'sku': sku,
      'buyer_sku_code': sku,
      'productName': (product['name'] ?? product['product_name'] ?? '-').toString(),
      'brand': (product['brand'] ?? '').toString(),
      'customerNo': customerNo.trim(),
      'customer_no': customerNo.trim(),
      'amount': expectedPrice,
      'expectedPrice': expectedPrice,
      'sellingPrice': expectedPrice,
      'paymentMethod': 'SALDO_UTAMA',
      'source': source,
      'status': 'WAITING',
      'isTest': false,
      'testMode': false,
      'digiflazzSent': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return requestRef.id;
  }

  static Future<void> showStatusDialog({
    required BuildContext context,
    required String requestId,
    required String productName,
    required String customerNo,
    required Future<void> Function() onPriceChanged,
  }) async {
    var priceChanged = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('transaction_requests').doc(requestId).snapshots(),
        builder: (context, snapshot) {
          final data = snapshot.data?.data() ?? <String, dynamic>{};
          final status = (data['status'] ?? 'WAITING').toString().toUpperCase();
          final rc = (data['providerRc'] ?? data['rc'] ?? '').toString();
          final message = rc == 'PRICE_CHANGED'
              ? 'Harga berubah, muat ulang'
              : (data['providerMessage'] ?? data['failureReason'] ?? data['message'] ?? 'Transaksi tidak dapat diproses.').toString();
          if (status == 'SUCCESS' || status == 'FAILED') {
            priceChanged = rc == 'PRICE_CHANGED';
            final success = status == 'SUCCESS';
            return AlertDialog(
              title: Text(success ? 'Transaksi Berhasil' : 'Transaksi Gagal'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(success ? Icons.check_circle : Icons.cancel,
                      color: success ? Colors.green : Colors.red, size: 52),
                  const SizedBox(height: 12),
                  Text(success ? productName : message, textAlign: TextAlign.center),
                  if (success) Text('Tujuan: $customerNo'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Tutup'),
                ),
              ],
            );
          }
          return AlertDialog(
            title: const Text('Memproses Transaksi'),
            content: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 14),
                Text('Permintaan sedang diverifikasi. Mohon tunggu.', textAlign: TextAlign.center),
              ],
            ),
          );
        },
      ),
    );
    if (priceChanged) await onPriceChanged();
  }
}
