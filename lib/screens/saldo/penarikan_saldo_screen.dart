import 'package:flutter/material.dart';
import '../../services/withdrawal_service.dart';
import '../../services/desapay_sound_service.dart';
import '../../core/errors/user_facing_error.dart';

class PenarikanSaldoScreen extends StatefulWidget {
  const PenarikanSaldoScreen({super.key});
  @override
  State<PenarikanSaldoScreen> createState() => _PenarikanSaldoScreenState();
}

class _PenarikanSaldoScreenState extends State<PenarikanSaldoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _provider = TextEditingController();
  final _account = TextEditingController();
  final _accountName = TextEditingController();
  final _service = WithdrawalService();
  String _type = 'bank';
  String? _idempotencyKey;
  bool _busy = false, _historyLoading = true;
  String? _historyError;
  List<Map<String, dynamic>> _history = const [];

  @override
  void initState() { super.initState(); _loadHistory(); }
  @override
  void dispose() {
    _amount.dispose(); _provider.dispose(); _account.dispose(); _accountName.dispose(); super.dispose();
  }
  void _invalidateRequest() => _idempotencyKey = null;

  Future<void> _loadHistory() async {
    setState(() { _historyLoading = true; _historyError = null; });
    try {
      final rows = await _service.getMyWithdrawals();
      if (!mounted) return;
      setState(() { _history = rows; _historyLoading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() { _historyLoading = false; _historyError = 'Riwayat penarikan belum dapat dimuat.'; });
    }
  }

  Future<String?> _askPin() async {
    final controller = TextEditingController();
    var obscure = true;
    final value = await showDialog<String>(
      context: context, barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: const Text('Verifikasi PIN transaksi'),
        content: TextField(
          controller: controller, autofocus: true, obscureText: obscure,
          keyboardType: TextInputType.number, maxLength: 6,
          decoration: InputDecoration(labelText: 'PIN 6 digit', counterText: '',
            suffixIcon: IconButton(onPressed: () => setDialogState(() => obscure = !obscure),
              icon: Icon(obscure ? Icons.visibility : Icons.visibility_off))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Batal')),
          FilledButton(onPressed: () {
            if (RegExp(r'^\d{6}$').hasMatch(controller.text.trim())) {
              Navigator.pop(dialogContext, controller.text.trim());
            }
          }, child: const Text('Verifikasi')),
        ],
      )),
    );
    controller.dispose();
    return value;
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) return;
    final pin = await _askPin();
    if (pin == null || !mounted) return;
    setState(() => _busy = true);
    _idempotencyKey ??= _service.newIdempotencyKey();
    DesaPaySoundService.instance.playClick();
    try {
      final result = await _service.requestWithdrawal(
        pin: pin, amount: amount, destinationType: _type,
        destinationName: _provider.text.trim(), destinationAccount: _account.text.trim(),
        destinationAccountName: _accountName.text.trim(), idempotencyKey: _idempotencyKey!,
      );
      if (!mounted) return;
      _idempotencyKey = null;
      DesaPaySoundService.instance.playSuccess();
      _amount.clear();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Permintaan penarikan ' + (result['status'] ?? 'REQUESTED').toString() + ' berhasil dikirim.'),
      ));
      await _loadHistory();
    } catch (error) {
      DesaPaySoundService.instance.playAlert();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(UserFacingError.message(error, fallback: 'Permintaan penarikan belum dapat diproses. Silakan coba lagi.')),
      ));
      // Retain the key for safe retry of an identical request after a timeout.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _rupiah(dynamic value) {
    final digits = (value is num ? value.toInt() : 0).toString();
    final out = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write('.');
      out.write(digits[i]);
    }
    return 'Rp ' + out.toString();
  }

  String _statusLabel(String status) {
    switch (status.toUpperCase()) {
      case 'REQUESTED': return 'Menunggu pemeriksaan';
      case 'APPROVED': return 'Disetujui';
      case 'PAID': return 'Sudah dibayar';
      case 'REJECTED': return 'Ditolak';
      case 'CANCELLED': return 'Dibatalkan';
      default: return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Penarikan Saldo')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Form(
          key: _formKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Ajukan penarikan', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Permintaan diverifikasi dengan PIN. Saldo hanya ditahan setelah server menerima permintaan yang valid.'),
            const SizedBox(height: 16),
            TextFormField(controller: _amount, keyboardType: TextInputType.number,
              onChanged: (_) => _invalidateRequest(),
              decoration: const InputDecoration(labelText: 'Nominal (Rp)', border: OutlineInputBorder()),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n < 10000 || n > 100000000 ? 'Nominal Rp10.000–Rp100.000.000.' : null;
              }),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _type, decoration: const InputDecoration(labelText: 'Jenis tujuan', border: OutlineInputBorder()),
              items: const [DropdownMenuItem(value: 'bank', child: Text('Transfer Bank')),
                DropdownMenuItem(value: 'ewallet', child: Text('E-Wallet'))],
              onChanged: _busy ? null : (v) => setState(() { _type = v ?? 'bank'; _invalidateRequest(); }),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _provider, onChanged: (_) => _invalidateRequest(),
              decoration: InputDecoration(labelText: _type == 'bank' ? 'Nama bank' : 'Nama e-wallet', border: const OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi.' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _account, onChanged: (_) => _invalidateRequest(),
              decoration: const InputDecoration(labelText: 'Nomor rekening / akun', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().length < 3 ? 'Periksa nomor rekening / akun.' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _accountName, onChanged: (_) => _invalidateRequest(),
              decoration: const InputDecoration(labelText: 'Nama pemilik rekening / akun', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi.' : null),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _submit,
              child: _busy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Verifikasi PIN & Ajukan')),
          ]),
        ))),
        const SizedBox(height: 20),
        Row(children: [
          const Expanded(child: Text('Riwayat penarikan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          IconButton(onPressed: _historyLoading ? null : _loadHistory, icon: const Icon(Icons.refresh)),
        ]),
        if (_historyLoading)
          const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
        else if (_historyError != null)
          ListTile(title: Text(_historyError!), trailing: TextButton(onPressed: _loadHistory, child: const Text('Ulangi')))
        else if (_history.isEmpty)
          const ListTile(title: Text('Belum ada permintaan penarikan.'))
        else
          ..._history.map((item) {
            final status = (item['status'] ?? 'REQUESTED').toString();
            final created = DateTime.tryParse((item['created_at'] ?? '').toString());
            final destination = (item['destination_name'] ?? '-').toString() + ' • ' +
                (item['destination_account'] ?? '-').toString();
            final subtitle = destination + '\n' + _statusLabel(status) +
                (created == null ? '' : ' • ' + created.toLocal().toString());
            return Card(child: ListTile(
              leading: Icon(status == 'REJECTED' ? Icons.cancel_outlined :
                status == 'PAID' ? Icons.check_circle_outline : Icons.hourglass_top),
              title: Text(_rupiah(item['amount'])), subtitle: Text(subtitle),
            ));
          }),
      ]),
    );
  }
}
