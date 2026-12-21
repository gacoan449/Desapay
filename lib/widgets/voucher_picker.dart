import 'package:flutter/material.dart';

import '../services/voucher_device_identity.dart';
import '../services/voucher_backend_service.dart';
import '../services/voucher_backend_service.dart';

/// Optional picker for a claimed voucher. Eligibility and pricing remain
/// authoritative in the server-side transaction processor.
Future<Map<String, String>?> showVoucherPicker(BuildContext context) async {
  final codeController = TextEditingController();
  var loading = true;
  var claiming = false;
  String? error;
  List<Map<String, dynamic>> items = [];

  Future<void> load() async {
    loading = true;
    try {
      items = (await VoucherBackendService.listMine())
          .where((item) {
            if (item['status'] != 'CLAIMED') return false;
            final voucher = Map<String, dynamic>.from(item['voucher'] as Map);
            return voucher['status'] == 'ACTIVE';
          })
          .toList();
      error = null;
    } catch (_) {
      items = [];
      error = 'Voucher Saya belum dapat dimuat. Kamu tetap bisa lanjut tanpa voucher.';
    } finally {
      loading = false;
    }
  }

  await load();
  if (!context.mounted) {
    codeController.dispose();
    return null;
  }

  final result = await showDialog<Map<String, String>?>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Gunakan Voucher'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Belum ada voucher yang siap digunakan. Klaim kode voucher di bawah.'),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView(
                    shrinkWrap: true,
                    children: items.map((item) {
                      final voucher = Map<String, dynamic>.from(item['voucher'] as Map);
                      final code = (voucher['code'] ?? '').toString();
                      final title = (voucher['title'] ?? code).toString();
                      final type = (voucher['discountType'] ?? '').toString();
                      final value = voucher['value'];
                      final description = type == 'PERCENT'
                          ? '$value% • ${voucher['maxDiscount'] ?? 0} maks.'
                          : type == 'FREE_ADMIN_FEE'
                              ? 'Gratis biaya admin'
                              : type == 'CASHBACK'
                                  ? 'Cashback Rp $value'
                                  : 'Potongan Rp $value';
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.confirmation_num_outlined),
                        title: Text(title),
                        subtitle: Text('$code • $description'),
                        onTap: () => Navigator.pop(dialogContext, {
                          'voucherCode': code,
                          'voucherClaimId': (item['claimId'] ?? '').toString(),
                        }),
                      );
                    }).toList(),
                  ),
                ),
              const Divider(height: 22),
              TextField(
                controller: codeController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Punya kode voucher?',
                  hintText: 'Masukkan kode',
                  border: OutlineInputBorder(),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: claiming ? null : () => Navigator.pop(dialogContext),
            child: const Text('Tanpa voucher'),
          ),
          FilledButton(
            onPressed: claiming
                ? null
                : () async {
                    final code = codeController.text.trim().toUpperCase();
                    if (code.isEmpty) {
                      setState(() => error = 'Masukkan kode voucher terlebih dahulu.');
                      return;
                    }
                    setState(() { claiming = true; error = null; });
                    try {
                      final deviceKey = await VoucherDeviceIdentity.getKey();
                      await VoucherBackendService.claim(code: code, deviceKey: deviceKey);
                      await load();
                      setState(() {});
                    } on VoucherBackendException catch (e) {
                      setState(() => error = e.message);
                    } catch (_) {
                      setState(() => error = 'Gagal mengklaim voucher. Coba lagi.');
                    } finally {
                      setState(() => claiming = false);
                    }
                  },
            child: claiming ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Klaim kode'),
          ),
        ],
      ),
    ),
  );
  codeController.dispose();
  return result;
}
