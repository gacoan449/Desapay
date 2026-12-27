import 'dart:math';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import '../../services/belanjaku/cart_service.dart';
import '../../services/pin_service.dart';
import '../../services/postgres_coin_checkout_service.dart';
import 'delivery_area_screen.dart';

class BelanjakuCheckoutScreen extends StatefulWidget {
  const BelanjakuCheckoutScreen({super.key});
  @override State<BelanjakuCheckoutScreen> createState() => _BelanjakuCheckoutScreenState();
}
class _BelanjakuCheckoutScreenState extends State<BelanjakuCheckoutScreen> {
  final cart = BelanjakuCartService.instance;
  final addressController = TextEditingController();
  final phoneController = TextEditingController();
  final voucherController = TextEditingController();
  Map<String, String>? area;
  String? appliedVoucherCode;
  int voucherDiscount = 0;
  String payment = 'COD';
  bool submitting = false;
  String? _requestId;
  int? _postgresCoinBalance;
  int _coinToIdrRate = 10;
  int _maxCoinUsagePercent = 20;
  int _coinAmount = 0;
  bool _coinBalanceLoading = false;

  int get _maxSelectableCoins => PostgresCoinCheckoutService.maxUsableCoins(
    balance: _postgresCoinBalance ?? 0,
    grossIdr: (cart.total - voucherDiscount).clamp(0, 9000000000000000).toInt(),
    coinToIdrRate: _coinToIdrRate,
    maxCoinUsagePercent: _maxCoinUsagePercent,
  );
  int get _selectedCoinAmount => _coinAmount.clamp(0, _maxSelectableCoins).toInt();

  @override
  void initState() {
    super.initState();
    if (PostgresCoinCheckoutService.enabled) _loadPostgresCoinBalance();
  }

  Future<void> _loadPostgresCoinBalance() async {
    if (!PostgresCoinCheckoutService.enabled) return;
    setState(() => _coinBalanceLoading = true);
    try {
      final wallet = await PostgresCoinCheckoutService.walletSnapshot();
      if (mounted) setState(() {
        _postgresCoinBalance = wallet.balance;
        _coinToIdrRate = wallet.coinToIdrRate;
        _maxCoinUsagePercent = wallet.maxCoinUsagePercent;
        _coinAmount = _coinAmount.clamp(0, _maxSelectableCoins).toInt();
      });
    } catch (error) {
      debugPrint('PostgreSQL coin wallet read failed: $error');
    } finally {
      if (mounted) setState(() => _coinBalanceLoading = false);
    }
  }

  String _newRequestId() {
    final random = Random.secure();
    return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  }
  String rp(int n) => 'Rp ' + n.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => m[1]! + '.');
  @override void dispose() { addressController.dispose(); phoneController.dispose(); voucherController.dispose(); super.dispose(); }

  Future<void> applyVoucher() async {
    final code = voucherController.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9-]{3,24}$').hasMatch(code)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Masukkan kode voucher yang valid.')));
      return;
    }
    try {
      final snapshot = await FirebaseFirestore.instance.collection('belanjaku_vouchers').doc(code).get();
      final data = snapshot.data();
      if (!snapshot.exists || data == null || data['isActive'] != true) {
        throw StateError('Voucher tidak ditemukan atau tidak aktif.');
      }
      final now = DateTime.now();
      final startsAt = (data['startsAt'] as Timestamp?)?.toDate();
      final endsAt = (data['endsAt'] as Timestamp?)?.toDate();
      final usageLimit = data['usageLimit'] as int? ?? 0;
      final usedCount = data['usedCount'] as int? ?? 0;
      final minSubtotal = data['minSubtotal'] as int? ?? 0;
      final value = data['value'] as int? ?? 0;
      if ((startsAt != null && now.isBefore(startsAt)) ||
          (endsAt != null && now.isAfter(endsAt)) ||
          usedCount >= usageLimit ||
          cart.total < minSubtotal) {
        throw StateError('Voucher belum berlaku atau syarat belanja belum terpenuhi.');
      }
      final int discount;
      if (data['discountType'] == 'AMOUNT') {
        discount = value.clamp(0, cart.total).toInt();
      } else if (data['discountType'] == 'PERCENT' && value > 0 && value <= 100) {
        final maxDiscount = data['maxDiscount'] as int? ?? 0;
        if (maxDiscount < 1) throw StateError('Pengaturan voucher tidak valid.');
        discount = (cart.total * value ~/ 100).clamp(0, maxDiscount).clamp(0, cart.total).toInt();
      } else {
        throw StateError('Pengaturan voucher tidak valid.');
      }
      if (!mounted) return;
      setState(() {
        if (appliedVoucherCode != code) _requestId = null;
        appliedVoucherCode = code;
        voucherDiscount = discount;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Voucher $code digunakan.')));
    } on FirebaseException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message ?? 'Voucher tidak dapat diperiksa.')));
    } on StateError catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> submitOrder() async {
    if (area == null) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pilih wilayah pengiriman.'))); return; }
    if (addressController.text.trim().length < 8 || phoneController.text.trim().length < 8) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Isi alamat lengkap dan nomor HP yang valid.'))); return; }
    if (cart.items.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Keranjang kosong.'))); return; }
    setState(() => submitting = true);
    try {
      // Reuse this key when retrying after a timeout to prevent duplicate orders/charges.
      _requestId ??= _newRequestId();
      final items = cart.items.map((item) => <String, dynamic>{'productId': item.product.id, 'quantity': item.quantity}).toList();
      final areaId = area!['id']!;
      final address = addressController.text.trim();
      final phone = phoneController.text.trim();
      final voucherCode = appliedVoucherCode ?? '';
      String? pinAuthorizationId;
      if (payment == 'BALANCE') {
        final pin = await _askPaymentPin();
        if (pin == null) return;
        final fingerprintData = <String, dynamic>{
          'paymentMethod': payment,
          'areaId': areaId,
          'address': address,
          'phone': phone,
          'items': items,
          if (PostgresCoinCheckoutService.enabled) 'coinAmount': _selectedCoinAmount,
          if (voucherCode.isNotEmpty) 'voucherCode': voucherCode,
        };
        final fingerprint = sha256.convert(utf8.encode(jsonEncode(fingerprintData))).toString();
        pinAuthorizationId = PostgresCoinCheckoutService.enabled
            ? await PostgresCoinCheckoutService.authorizeBelanjaku(
                pin: pin, requestId: _requestId!, fingerprint: fingerprint,
              )
            : await PinService().authorizeBelanjaku(
                pin: pin, requestId: _requestId!, fingerprint: fingerprint,
              );
      }
      final checkoutPayload = <String, dynamic>{
        'requestId': _requestId,
        'paymentMethod': payment,
        'areaId': areaId,
        'address': address,
        'phone': phone,
        'items': items,
        'voucherCode': voucherCode,
        if (pinAuthorizationId != null) 'pinAuthorizationId': pinAuthorizationId,
      };

      final Map<String, dynamic> data;
      if (PostgresCoinCheckoutService.enabled) {
        final idempotencyKey = PostgresCoinCheckoutService.idempotencyKey(_requestId!);
        data = await PostgresCoinCheckoutService.createBelanjakuOrder({
          ...checkoutPayload,
          'idempotency_key': idempotencyKey,
          'idempotencyKey': idempotencyKey,
          'coinAmount': _selectedCoinAmount,
        });
      } else {
        // Preserve the legacy Firebase request shape while the flag is off.
        final callable = FirebaseFunctions.instanceFor(region: 'asia-southeast2')
            .httpsCallable('belanjakuCreateOrder');
        final result = await callable.call(checkoutPayload);
        data = Map<String, dynamic>.from(result.data as Map);
      }
      cart.clear();
      _requestId = null;
      if (!mounted) return;
      await showDialog<void>(context: context, barrierDismissible: false, builder: (context) => AlertDialog(
        title: const Text('Pesanan berhasil dibuat'),
        content: Text('Nomor pesanan: ${data['orderId']}\nSubtotal: ${rp((data['subtotal'] as num).toInt())}\nDiskon: ${rp((data['discount'] as num? ?? 0).toInt())}\nOngkir: ${rp((data['shippingFee'] as num).toInt())}\nTotal: ${rp((data['total'] as num).toInt())}\nPembayaran: ${payment == 'COD' ? 'COD — belum dibayar' : 'Saldo DesaPay — lunas'}'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai'))],
      ));
      if (mounted) Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message ?? 'Pesanan gagal diproses.')));
    } catch (error) {
      if (mounted) {
        final message = PostgresCoinCheckoutService.enabled
            ? PostgresCoinCheckoutService.readableError(error)
            : PostgresCoinCheckoutService.readableError(error);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 5),
        ));
      }
    } finally { if (mounted) setState(() => submitting = false); }
  }

  Future<String?> _askPaymentPin() async {
    final controller = TextEditingController();
    try {
      return await showDialog<String>(context: context, barrierDismissible: false, builder: (dialogContext) => AlertDialog(
        title: const Text('PIN Pembayaran'),
        content: TextField(controller: controller, autofocus: true, obscureText: true, keyboardType: TextInputType.number, maxLength: 6, decoration: const InputDecoration(labelText: 'Masukkan PIN 6 digit', counterText: '')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('Lanjutkan')),
        ],
      ));
    } finally { controller.dispose(); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Checkout'), flexibleSpace: Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0756D8), Color(0xFF0798EA)])))),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Wilayah Pengiriman', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Card(child: ListTile(leading: const Icon(Icons.location_on_outlined, color: Color(0xFF0866D9)), title: Text(area?['name'] ?? 'Pilih wilayah pengiriman'), subtitle: Text(area?['subdistrict'] ?? 'Pilih desa/kelurahan secara manual'), trailing: const Icon(Icons.chevron_right), onTap: () async { final selected = await Navigator.push<Map<String, String>>(context, MaterialPageRoute(builder: (_) => const BelanjakuDeliveryAreaScreen())); if (selected != null && mounted) setState(() => area = selected); })),
      const SizedBox(height: 12),
      TextField(controller: addressController, maxLines: 3, decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Alamat lengkap', hintText: 'Nama jalan, nomor rumah, RT/RW, patokan')),
      const SizedBox(height: 12),
      TextField(controller: phoneController, keyboardType: TextInputType.phone, decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Nomor HP penerima')),
      const SizedBox(height: 20),
      if (PostgresCoinCheckoutService.enabled)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.monetization_on_outlined, color: Color(0xFFB7791F)),
                  title: const Text('Saldo Koin PostgreSQL'),
                  subtitle: const Text('Koin dapat dipakai sebagai potongan COD maupun Saldo.'),
                  trailing: _coinBalanceLoading
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(
                          _postgresCoinBalance == null ? 'Tidak tersedia' : '${_postgresCoinBalance!} koin',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Gunakan koin', style: TextStyle(fontWeight: FontWeight.w700)),
                    Text('$_selectedCoinAmount koin', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
                Slider(
                  value: _selectedCoinAmount.toDouble(),
                  min: 0,
                  max: _maxSelectableCoins > 0 ? _maxSelectableCoins.toDouble() : 1,
                  divisions: _maxSelectableCoins > 0 ? _maxSelectableCoins : null,
                  onChanged: _maxSelectableCoins > 0 && !_coinBalanceLoading
                      ? (value) => setState(() => _coinAmount = value.round())
                      : null,
                ),
                Text(
                  'Potongan perkiraan ${rp(_selectedCoinAmount * _coinToIdrRate)} • Maks. $_maxCoinUsagePercent% dari belanja',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_maxSelectableCoins == 0)
                  const Text('Belum ada koin yang dapat digunakan untuk pesanan ini.'),
              ],
            ),
          ),
        ),
      const Text('Voucher Belanja', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: voucherController, textCapitalization: TextCapitalization.characters, onChanged: (_) { if (appliedVoucherCode != null) setState(() { appliedVoucherCode = null; voucherDiscount = 0; _requestId = null; }); }, decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Kode voucher'))),
        const SizedBox(width: 8),
        OutlinedButton(onPressed: applyVoucher, child: const Text('Gunakan')),
      ]),
      if (appliedVoucherCode != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Voucher $appliedVoucherCode • potongan ${rp(voucherDiscount)}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w700))),
      const SizedBox(height: 16),
      const Text('Metode Pembayaran', style: TextStyle(fontWeight: FontWeight.w800)),
      RadioListTile<String>(value: 'COD', groupValue: payment, onChanged: (v) => setState(() => payment = v!), title: const Text('Bayar saat barang diterima (COD)'), contentPadding: EdgeInsets.zero),
      RadioListTile<String>(value: 'BALANCE', groupValue: payment, onChanged: (v) => setState(() => payment = v!), title: const Text('Saldo DesaPay'), subtitle: const Text('Saldo dipotong di server hanya jika pesanan berhasil dibuat.'), contentPadding: EdgeInsets.zero),
      const SizedBox(height: 16),
      const Text('Ringkasan Belanja', style: TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      ...cart.items.map((i) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Expanded(child: Text('${i.product.name} × ${i.quantity}')), Text(rp(i.lineTotal))]))),
      const Divider(height: 24),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Subtotal perkiraan'), Text(rp(cart.total), style: const TextStyle(fontWeight: FontWeight.w800))]),
      if (voucherDiscount > 0) Padding(padding: const EdgeInsets.only(top: 7), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Diskon voucher'), Text('-${rp(voucherDiscount)}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w700))])),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Total sementara'), Text(rp((cart.total - voucherDiscount).clamp(0, cart.total).toInt()), style: const TextStyle(fontWeight: FontWeight.w800))]),
      const SizedBox(height: 8),
      const Text('Ongkir mengikuti pengaturan admin. Harga dan stok akhir selalu diperiksa ulang di server.', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
      const SizedBox(height: 20),
      SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: submitting ? null : submitOrder, icon: submitting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.lock_outline), label: Text(submitting ? 'Memproses pesanan...' : 'Buat Pesanan'))),
    ]),
  );
}
