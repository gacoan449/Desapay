import 'dart:math';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../services/belanjaku/cart_service.dart';
import '../../services/pin_service.dart';
import '../../services/supabase_business_functions.dart';
import '../../features/games/services/game_backend_service.dart';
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
  final coinAmountController = TextEditingController(text: '0');
  Map<String, String>? area;
  String? appliedVoucherCode;
  int voucherDiscount = 0;
  String payment = 'COD';
  bool submitting = false;
  bool _useCoins = false;
  int _coinBalance = 0;
  String? _requestId;

  @override
  void initState() {
    super.initState();
    _loadCoinWallet();
  }

  Future<void> _loadCoinWallet() async {
    try {
      final wallet = await GameBackendService.wallet();
      if (!mounted) return;
      setState(() => _coinBalance = (wallet['coinBalance'] as num?)?.toInt() ?? 0);
    } catch (_) {
      if (mounted) setState(() => _coinBalance = 0);
    }
  }

  int get _requestedCoins => _useCoins ? (int.tryParse(coinAmountController.text.trim()) ?? 0).clamp(0, _coinBalance).toInt() : 0;

  String _newRequestId() {
    final random = Random.secure();
    return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
  }
  String rp(int n) => 'Rp ' + n.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => m[1]! + '.');
  @override void dispose() { addressController.dispose(); phoneController.dispose(); voucherController.dispose(); coinAmountController.dispose(); super.dispose(); }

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
        final fingerprint = sha256.convert(utf8.encode(jsonEncode(<String, dynamic>{
          'paymentMethod': payment, 'areaId': areaId, 'address': address, 'phone': phone, 'items': items,
          if (voucherCode.isNotEmpty) 'voucherCode': voucherCode,
          if (_useCoins) 'coinAmount': _requestedCoins,
        }))).toString();
        pinAuthorizationId = await PinService().authorizeBelanjaku(
          pin: pin, requestId: _requestId!, fingerprint: fingerprint,
        );
      }
      final data = await SupabaseBusinessFunctions.invoke(
        'belanjaku',
        action: 'create_order',
        data: <String, dynamic>{
          'requestId': _requestId,
          'idempotencyKey': 'belanjaku:${_requestId!}',
          'coinAmount': _requestedCoins,
          'paymentMethod': payment,
          'areaId': areaId,
          'address': address,
          'phone': phone,
          'items': items,
          'voucherCode': voucherCode,
          if (pinAuthorizationId != null) 'pinAuthorizationId': pinAuthorizationId,
        },
      );
      cart.clear();
      _requestId = null;
      if (!mounted) return;
      await showDialog<void>(context: context, barrierDismissible: false, builder: (context) => AlertDialog(
        title: const Text('Pesanan berhasil dibuat'),
        content: Text('Nomor pesanan: ${data['orderId']}\nSubtotal: ${rp((data['subtotal'] as num).toInt())}\nDiskon: ${rp((data['discount'] as num? ?? 0).toInt())}\nOngkir: ${rp((data['shippingFee'] as num).toInt())}\nTotal: ${rp((data['total'] as num).toInt())}\nPembayaran: ${payment == 'COD' ? 'COD — belum dibayar' : 'Saldo DesaPay — lunas'}'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Selesai'))],
      ));
      if (mounted) Navigator.pop(context, true);
    } on StateError catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pesanan gagal diproses. Coba lagi.')));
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
      // Keep legacy Firestore balance debit unavailable until Supabase migration is complete.
      RadioListTile<String>(value: 'BALANCE', groupValue: payment, onChanged: (v) => setState(() => payment = v!), title: const Text('Saldo DesaPay'), subtitle: const Text('Pembayaran aman dengan PIN dan ledger Supabase.'), contentPadding: EdgeInsets.zero),
      if (payment == 'BALANCE' && _coinBalance > 0) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _useCoins,
          onChanged: (value) => setState(() => _useCoins = value),
          title: const Text('Pakai Koin DesaPay', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('Saldo koin: $_coinBalance • diskon maksimum mengikuti batas server.'),
        ),
        if (_useCoins)
          TextField(
            controller: coinAmountController,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Jumlah koin yang digunakan',
              helperText: 'Server menghitung batas diskon dan memotong koin secara atomik.',
            ),
          ),
      ],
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
