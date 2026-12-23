import 'package:flutter/material.dart';
import '../../config/app_tokens.dart';
import '../../core/errors/user_facing_error.dart';
import '../../services/pin_service.dart';

class UbahPinScreen extends StatefulWidget {
  const UbahPinScreen({super.key});
  @override
  State<UbahPinScreen> createState() => _UbahPinScreenState();
}

class _UbahPinScreenState extends State<UbahPinScreen> {
  final PinService _service = PinService();
  final _oldPin = TextEditingController();
  final _newPin = TextEditingController();
  final _confirmPin = TextEditingController();
  bool _loading = true, _saving = false, _hasPin = false;
  bool _obscureOld = true, _obscureNew = true, _obscureConfirm = true;
  DateTime? _lockedUntil;
  String? _loadError;
  AppTokens get _tokens => Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  @override
  void initState() { super.initState(); _loadStatus(); }
  @override
  void dispose() { _oldPin.dispose(); _newPin.dispose(); _confirmPin.dispose(); super.dispose(); }

  Future<void> _loadStatus() async {
    setState(() { _loading = true; _loadError = null; });
    try {
      final status = await _service.getStatus();
      if (!mounted) return;
      setState(() { _hasPin = status.hasPin; _lockedUntil = status.lockedUntil; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _loadError = UserFacingError.message(error, fallback: 'Status PIN belum dapat dimuat. Silakan coba lagi.'); });
    }
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    final oldPin = _oldPin.text.trim(), newPin = _newPin.text.trim(), confirm = _confirmPin.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(newPin)) { _message('PIN baru harus terdiri dari 6 digit angka.'); return; }
    if (newPin != confirm) { _message('Konfirmasi PIN tidak cocok.'); return; }
    if (_hasPin && !RegExp(r'^\d{6}$').hasMatch(oldPin)) { _message('Masukkan PIN lama 6 digit.'); return; }
    if (_lockedUntil != null && _lockedUntil!.isAfter(DateTime.now())) { _message('PIN terkunci sementara. Tunggu masa penguncian berakhir.'); return; }
    setState(() => _saving = true);
    final error = _hasPin
        ? await _service.changePin(oldPin: oldPin, newPin: newPin, confirmation: confirm)
        : await _service.createPin(pin: newPin, confirmation: confirm);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) { _message(error); if (error.contains('terkunci')) await _loadStatus(); return; }
    _message(_hasPin ? 'PIN transaksi berhasil diubah.' : 'PIN transaksi berhasil dibuat.');
    Navigator.pop(context);
  }

  void _message(String value) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Widget _pinField(TextEditingController controller, String label, bool obscure, VoidCallback toggle) {
    return TextField(
      controller: controller, obscureText: obscure, keyboardType: TextInputType.number,
      maxLength: 6, enabled: !_saving,
      decoration: InputDecoration(
        labelText: label, counterText: '', border: const OutlineInputBorder(),
        suffixIcon: IconButton(onPressed: toggle, icon: Icon(obscure ? Icons.visibility : Icons.visibility_off)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final locked = _lockedUntil != null && _lockedUntil!.isAfter(DateTime.now());
    return Scaffold(
      backgroundColor: _tokens.background,
      appBar: AppBar(title: Text(_hasPin ? 'Ubah PIN Transaksi' : 'Buat PIN Transaksi'),
        backgroundColor: _tokens.primary, foregroundColor: Theme.of(context).colorScheme.onPrimary),
      body: _loading ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(_loadError!, textAlign: TextAlign.center), const SizedBox(height: 12),
                  OutlinedButton(onPressed: _loadStatus, child: const Text('Coba lagi')),
                ])))
              : ListView(padding: const EdgeInsets.all(20), children: [
                  Card(color: locked ? Theme.of(context).colorScheme.errorContainer : null,
                    child: Padding(padding: const EdgeInsets.all(14), child: Text(
                      locked
                        ? 'PIN terkunci sementara sampai ' + _lockedUntil!.toLocal().toString() + '. Percobaan PIN dinonaktifkan selama masa ini.'
                        : (_hasPin ? 'Masukkan PIN lama untuk memverifikasi identitas sebelum membuat PIN baru.' : 'Buat PIN transaksi 6 digit. Hindari angka berurutan atau berulang.'),
                    ))),
                  const SizedBox(height: 18),
                  if (_hasPin) ...[
                    _pinField(_oldPin, 'PIN lama', _obscureOld, () => setState(() => _obscureOld = !_obscureOld)),
                    const SizedBox(height: 14),
                  ],
                  _pinField(_newPin, 'PIN baru (6 digit)', _obscureNew, () => setState(() => _obscureNew = !_obscureNew)),
                  const SizedBox(height: 14),
                  _pinField(_confirmPin, 'Konfirmasi PIN baru', _obscureConfirm, () => setState(() => _obscureConfirm = !_obscureConfirm)),
                  const SizedBox(height: 22),
                  FilledButton(onPressed: _saving || locked ? null : _save,
                    child: _saving ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_hasPin ? 'Simpan PIN Baru' : 'Buat PIN')),
                  TextButton(onPressed: _saving ? null : _loadStatus, child: const Text('Perbarui status PIN')),
                ]),
    );
  }
}
