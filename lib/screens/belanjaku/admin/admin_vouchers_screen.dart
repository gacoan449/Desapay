import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../../core/errors/user_facing_error.dart';
import '../../../services/app_notification_service.dart';

class BelanjakuAdminVouchersScreen extends StatelessWidget {
  const BelanjakuAdminVouchersScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Voucher Belanjaku')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _editVoucher(context),
          icon: const Icon(Icons.add),
          label: const Text('Buat voucher'),
        ),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('belanjaku_vouchers')
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Voucher tidak dapat dimuat.'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final vouchers = snapshot.data!.docs.toList()
              ..sort((a, b) => a.id.compareTo(b.id));
            if (vouchers.isEmpty) {
              return const Center(child: Text('Belum ada voucher.'));
            }
            return ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: vouchers.length,
              itemBuilder: (context, index) {
                final doc = vouchers[index];
                final data = doc.data();
                final percent = data['discountType'] == 'PERCENT';
                final active = data['isActive'] == true;
                final used = data['usedCount'] ?? 0;
                final limit = data['usageLimit'] ?? 0;
                final value = data['value'] ?? 0;
                return Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.confirmation_number_outlined,
                      color: active ? Colors.deepOrange : Colors.grey,
                    ),
                    title: Text(
                      doc.id,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '${percent ? '$value% (maks. Rp ${data['maxDiscount']})' : 'Potongan Rp $value'}'
                      ' • min. Rp ${data['minSubtotal'] ?? 0}\n'
                      'Terpakai $used/$limit • ${active ? 'Aktif' : 'Nonaktif'}',
                    ),
                    isThreeLine: true,
                    trailing: IconButton(
                      tooltip: 'Edit voucher',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _editVoucher(context, doc: doc),
                    ),
                  ),
                );
              },
            );
          },
        ),
      );

  Future<void> _editVoucher(
    BuildContext context, {
    QueryDocumentSnapshot<Map<String, dynamic>>? doc,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _VoucherEditor(voucher: doc),
    );
  }
}

class _VoucherEditor extends StatefulWidget {
  const _VoucherEditor({this.voucher});
  final QueryDocumentSnapshot<Map<String, dynamic>>? voucher;

  @override
  State<_VoucherEditor> createState() => _VoucherEditorState();
}

class _VoucherEditorState extends State<_VoucherEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _code;
  late final TextEditingController _value;
  late final TextEditingController _minimum;
  late final TextEditingController _maximumDiscount;
  late final TextEditingController _usageLimit;
  late String _discountType;
  late bool _active;
  late DateTime _startsAt;
  late DateTime _endsAt;
  bool _saving = false;
  bool _showInInbox = false;
  bool _sendPush = false;

  @override
  void initState() {
    super.initState();
    final data = widget.voucher?.data() ?? <String, dynamic>{};
    _code = TextEditingController(text: widget.voucher?.id ?? '');
    _value = TextEditingController(text: '${data['value'] ?? ''}');
    _minimum = TextEditingController(text: '${data['minSubtotal'] ?? 0}');
    _maximumDiscount =
        TextEditingController(text: '${data['maxDiscount'] ?? ''}');
    _usageLimit = TextEditingController(text: '${data['usageLimit'] ?? 100}');
    _discountType = data['discountType'] as String? ?? 'AMOUNT';
    _active = data['isActive'] as bool? ?? true;
    final now = DateTime.now();
    _startsAt = (data['startsAt'] as Timestamp?)?.toDate() ??
        DateTime(now.year, now.month, now.day);
    _endsAt = (data['endsAt'] as Timestamp?)?.toDate() ??
        DateTime(now.year, now.month, now.day + 30, 23, 59, 59);
  }

  @override
  void dispose() {
    _code.dispose();
    _value.dispose();
    _minimum.dispose();
    _maximumDiscount.dispose();
    _usageLimit.dispose();
    super.dispose();
  }

  String? _positiveInteger(String? value, {bool allowZero = false}) {
    final number = int.tryParse(value ?? '');
    if (number == null || number < (allowZero ? 0 : 1)) {
      return allowZero ? 'Masukkan angka 0 atau lebih.' : 'Masukkan angka valid.';
    }
    return null;
  }

  Future<void> _pickDate({required bool start}) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: start ? _startsAt : _endsAt,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (start) {
        _startsAt = DateTime(selected.year, selected.month, selected.day);
      } else {
        _endsAt = DateTime(selected.year, selected.month, selected.day, 23, 59, 59);
      }
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final code = _code.text.trim().toUpperCase();
    if (_endsAt.isBefore(_startsAt)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tanggal berakhir harus setelah tanggal mulai.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final now = FieldValue.serverTimestamp();
      final voucherRef = FirebaseFirestore.instance
          .collection('belanjaku_vouchers')
          .doc(code);
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        if (widget.voucher == null) {
          final existing = await transaction.get(voucherRef);
          if (existing.exists) {
            throw StateError('Kode voucher sudah digunakan. Gunakan kode lain.');
          }
        }
        transaction.set(voucherRef, {
          'code': code,
          'discountType': _discountType,
          'value': int.parse(_value.text),
          'minSubtotal': int.parse(_minimum.text),
          'maxDiscount':
              _discountType == 'PERCENT' ? int.parse(_maximumDiscount.text) : 0,
          'usageLimit': int.parse(_usageLimit.text),
          if (widget.voucher == null) 'usedCount': 0,
          'startsAt': Timestamp.fromDate(_startsAt),
          'endsAt': Timestamp.fromDate(_endsAt),
          'isActive': _active,
          'updatedAt': now,
          if (widget.voucher == null) 'createdAt': now,
        }, SetOptions(merge: true));
      });
      Map<String, dynamic>? notificationResult;
      String? notificationError;
      if (_active && (_showInInbox || _sendPush)) {
        final discountLabel = _discountType == 'PERCENT' ? '${_value.text}%' : 'Rp ${_value.text}';
        try {
          notificationResult = await AppNotificationService.publish(
            category: 'voucher',
            title: 'Voucher Belanjaku: $code',
            body: 'Voucher $code tersedia di Belanjaku. Diskon $discountLabel',
            idempotencyKey: 'belanjaku-voucher-$code-${DateTime.now().microsecondsSinceEpoch}',
            showInInbox: _showInInbox,
            sendPush: _sendPush,
            routeTarget: 'belanjaku',
          );
        } catch (error) {
          notificationError = UserFacingError.message(error, fallback: 'Notifikasi belum dapat dikirim. Voucher tetap tersimpan.');
        }
      }
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context);
        if (notificationError != null) {
          messenger.showSnackBar(SnackBar(content: Text('Voucher tersimpan, tetapi notifikasi gagal: $notificationError')));
        } else if (_sendPush) {
          final sent = notificationResult?['sent'] ?? 0;
          final failed = notificationResult?['failed'] ?? 0;
          messenger.showSnackBar(SnackBar(content: Text('Voucher tersimpan. Push terkirim ke $sent perangkat; gagal $failed.')));
        } else if (_showInInbox) {
          messenger.showSnackBar(const SnackBar(content: Text('Voucher tersimpan dan masuk ke Inbox Promo & Info.')));
        }
      }
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      }
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Voucher gagal disimpan.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.voucher == null ? 'Buat voucher' : 'Edit voucher'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: _code,
                    enabled: widget.voucher == null,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Kode voucher'),
                    validator: (value) {
                      final code = (value ?? '').trim().toUpperCase();
                      if (!RegExp(r'^[A-Z0-9-]{3,24}$').hasMatch(code)) {
                        return 'Gunakan 3-24 huruf, angka, atau tanda hubung.';
                      }
                      return null;
                    },
                  ),
                  DropdownButtonFormField<String>(
                    value: _discountType,
                    decoration: const InputDecoration(labelText: 'Jenis diskon'),
                    items: const [
                      DropdownMenuItem(value: 'AMOUNT', child: Text('Potongan nominal')),
                      DropdownMenuItem(value: 'PERCENT', child: Text('Persentase')),
                    ],
                    onChanged: (value) => setState(() => _discountType = value!),
                  ),
                  TextFormField(
                    controller: _value,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _discountType == 'PERCENT'
                          ? 'Persentase (maks. 100)'
                          : 'Potongan (rupiah)',
                    ),
                    validator: (value) {
                      final error = _positiveInteger(value);
                      final number = int.tryParse(value ?? '');
                      if (error != null) return error;
                      if (_discountType == 'PERCENT' && number! > 100) {
                        return 'Maksimal 100%.';
                      }
                      return null;
                    },
                  ),
                  if (_discountType == 'PERCENT')
                    TextFormField(
                      controller: _maximumDiscount,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Maksimal potongan (rupiah)',
                      ),
                      validator: _positiveInteger,
                    ),
                  TextFormField(
                    controller: _minimum,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Minimum belanja (rupiah)',
                    ),
                    validator: (value) =>
                        _positiveInteger(value, allowZero: true),
                  ),
                  TextFormField(
                    controller: _usageLimit,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Batas pemakaian total',
                    ),
                    validator: _positiveInteger,
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mulai'),
                    subtitle: Text('${_startsAt.year}-${_startsAt.month.toString().padLeft(2, '0')}-${_startsAt.day.toString().padLeft(2, '0')}'),
                    trailing: const Icon(Icons.calendar_month_outlined),
                    onTap: () => _pickDate(start: true),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Berakhir'),
                    subtitle: Text('${_endsAt.year}-${_endsAt.month.toString().padLeft(2, '0')}-${_endsAt.day.toString().padLeft(2, '0')}'),
                    trailing: const Icon(Icons.calendar_month_outlined),
                    onTap: () => _pickDate(start: false),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Voucher aktif'),
                    value: _active,
                    onChanged: (value) => setState(() => _active = value),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tampilkan di Inbox Notifikasi'),
                    value: _showInInbox,
                    onChanged: _saving ? null : (value) => setState(() => _showInInbox = value == true),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Kirim Push FCM ke HP pengguna'),
                    value: _sendPush,
                    onChanged: _saving ? null : (value) => setState(() => _sendPush = value == true),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Menyimpan...' : 'Simpan'),
          ),
        ],
      );
}
