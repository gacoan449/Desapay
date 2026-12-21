import 'package:flutter/material.dart';

import '../../services/voucher_device_identity.dart';
import '../../services/voucher_backend_service.dart';
import '../../services/voucher_backend_service.dart';

class VoucherSayaScreen extends StatefulWidget {
  const VoucherSayaScreen({super.key});

  @override
  State<VoucherSayaScreen> createState() => _VoucherSayaScreenState();
}

class _VoucherSayaScreenState extends State<VoucherSayaScreen> {
  final _codeController = TextEditingController();
  bool _loading = true;
  bool _claiming = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      _items = await VoucherBackendService.listMine();
    } on VoucherBackendException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Voucher Saya belum dapat dimuat. Periksa koneksi lalu coba lagi.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _claim() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Masukkan kode voucher.')));
      return;
    }
    setState(() { _claiming = true; });
    try {
      final deviceKey = await VoucherDeviceIdentity.getKey();
      await VoucherBackendService.claim(code: code, deviceKey: deviceKey);
      _codeController.clear();
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Voucher berhasil diklaim.')));
    } on VoucherBackendException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gagal mengklaim voucher. Coba lagi.')));
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  String _benefit(Map<String, dynamic> voucher) {
    final type = (voucher['discountType'] ?? '').toString();
    final value = voucher['value'] ?? 0;
    if (type == 'PERCENT') return '$value% • Maks Rp ${voucher['maxDiscount'] ?? 0}';
    if (type == 'CASHBACK') return 'Cashback Rp $value';
    if (type == 'FREE_ADMIN_FEE') return 'Gratis biaya admin';
    return 'Potongan Rp $value';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Voucher Saya')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Klaim voucher', style: TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(child: TextField(
                        controller: _codeController,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          hintText: 'Masukkan kode voucher',
                        ),
                      )),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _claiming ? null : _claim,
                        child: _claiming
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Klaim'),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_loading) const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator()),
            ) else if (_error != null) Padding(
              padding: const EdgeInsets.all(20),
              child: Column(children: [
                Text(_error!, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Coba lagi')),
              ]),
            ) else if (_items.isEmpty) const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: Text('Belum ada voucher. Masukkan kode voucher untuk mulai mengklaim.')),
            ) else ..._items.map((item) {
              final voucher = Map<String, dynamic>.from(item['voucher'] as Map);
              final status = (item['status'] ?? 'CLAIMED').toString();
              final voucherStatus = (voucher['status'] ?? '').toString();
              final available = status == 'CLAIMED' && voucherStatus == 'ACTIVE';
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: available ? Colors.blue.withOpacity(.10) : Colors.grey.withOpacity(.12),
                    child: Icon(Icons.confirmation_num_outlined, color: available ? Colors.blue : Colors.grey),
                  ),
                  title: Text((voucher['title'] ?? voucher['code'] ?? 'Voucher').toString()),
                  subtitle: Text('${voucher['code']} • ${_benefit(voucher)}\nStatus klaim: $status • Promo: $voucherStatus'),
                  isThreeLine: true,
                  trailing: available ? const Icon(Icons.check_circle_outline, color: Colors.green) : null,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
