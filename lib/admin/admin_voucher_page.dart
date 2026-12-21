import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_notification_service.dart';

class AdminVoucherPage extends StatefulWidget {
  const AdminVoucherPage({super.key});

  @override
  State<AdminVoucherPage> createState() => _AdminVoucherPageState();
}

class _AdminVoucherPageState extends State<AdminVoucherPage> {
  final _db = FirebaseFirestore.instance;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _report = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final snapshot = await _db.collection('vouchers').orderBy('updatedAt', descending: true).limit(500).get();
      _items = snapshot.docs.map((doc) => <String, dynamic>{...doc.data(), 'code': doc.id}).toList();
      _report = {
        'vouchers': _items.length,
        'claimed': _items.fold<int>(0, (sum, item) => sum + _intValue('${item['claimedCount'] ?? 0}')),
        'redeemed': _items.fold<int>(0, (sum, item) => sum + _intValue('${item['redeemedCount'] ?? 0}')),
        'cashbackIssued': _items.fold<int>(0, (sum, item) => sum + _intValue('${item['cashbackIssued'] ?? 0}')),
        'discountIssued': _items.fold<int>(0, (sum, item) => sum + _intValue('${item['discountIssued'] ?? 0}')),
        'budget': _items.fold<int>(0, (sum, item) => sum + _intValue('${item['budget'] ?? 0}')),
        'budgetRemaining': _items.fold<int>(0, (sum, item) {
          final budget = _intValue('${item['budget'] ?? 0}');
          final spent = _intValue('${item['cashbackIssued'] ?? 0}') + _intValue('${item['discountIssued'] ?? 0}');
          final reserved = _intValue('${item['reservedBudget'] ?? 0}');
          return sum + (budget > 0 ? max(0, budget - spent - reserved) : 0);
        }),
        'totalPromoCost': _items.fold<int>(0, (sum, item) => sum + _intValue('${item['cashbackIssued'] ?? 0}') + _intValue('${item['discountIssued'] ?? 0}')),
      };
    } catch (e) {
      _error = 'Gagal memuat voucher dari Firestore: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _intValue(String value, {int fallback = 0}) =>
      int.tryParse(value.trim()) ?? fallback;

  Future<void> _editVoucher([Map<String, dynamic>? existing]) async {
    final code = TextEditingController(text: (existing?['code'] ?? '').toString());
    final title = TextEditingController(text: (existing?['title'] ?? '').toString());
    final description = TextEditingController(text: (existing?['description'] ?? '').toString());
    final type = ValueNotifier<String>((existing?['discountType'] ?? 'AMOUNT').toString());
    final value = TextEditingController(text: (existing?['value'] ?? 1000).toString());
    final maxDiscount = TextEditingController(text: (existing?['maxDiscount'] ?? 5000).toString());
    final cashbackCap = TextEditingController(text: (existing?['cashbackCap'] ?? existing?['value'] ?? 1000).toString());
    final minSubtotal = TextEditingController(text: (existing?['minSubtotal'] ?? 0).toString());
    final budget = TextEditingController(text: (existing?['budget'] ?? 0).toString());
    final totalQuota = TextEditingController(text: (existing?['totalQuota'] ?? 100).toString());
    final perUserQuota = TextEditingController(text: (existing?['perUserQuota'] ?? 1).toString());
    final skus = TextEditingController(text: ((existing?['skus'] as List?) ?? []).join(','));
    final categories = TextEditingController(text: ((existing?['categories'] as List?) ?? []).join(','));
    final levels = TextEditingController(text: ((existing?['memberLevels'] as List?) ?? []).join(','));
    final brands = TextEditingController(text: ((existing?['brands'] as List?) ?? []).join(','));
    final kycRequirement = ValueNotifier<String>((existing?['kycRequirement'] ?? (existing?['requireKyc'] == true ? 'VERIFIED' : 'ANY')).toString());
    final days = TextEditingController(text: ((existing?['daysOfWeek'] as List?) ?? []).join(','));
    final startMinute = TextEditingController(text: (existing?['startMinute'] ?? '').toString());
    final endMinute = TextEditingController(text: (existing?['endMinute'] ?? '').toString());
    final startAtMs = ValueNotifier<int>((existing?['startsAtMs'] as num?)?.toInt() ?? 0);
    final endAtMs = ValueNotifier<int>((existing?['endsAtMs'] as num?)?.toInt() ?? 0);
    final status = ValueNotifier<String>((existing?['status'] ?? 'DRAFT').toString());
    final requireKyc = ValueNotifier<bool>(existing?['requireKyc'] == true);
    final newUsersOnly = ValueNotifier<bool>(existing?['newUsersOnly'] == true);
    bool showInInbox = false;
    bool sendPush = false;

    List<String> csv(String input) => input.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    List<int> csvInts(String input) => csv(input).map(int.parse).toList();

    try {
      try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(existing == null ? 'Buat Voucher' : 'Ubah Voucher'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: code, enabled: existing == null, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Kode voucher')),
                    TextField(controller: title, decoration: const InputDecoration(labelText: 'Nama promo')),
                    TextField(controller: description, maxLines: 2, decoration: const InputDecoration(labelText: 'Deskripsi')),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<String>(valueListenable: type, builder: (_, selected, __) => DropdownButtonFormField<String>(
                      value: selected,
                      decoration: const InputDecoration(labelText: 'Jenis benefit'),
                      items: const [
                        DropdownMenuItem(value: 'AMOUNT', child: Text('Potongan nominal')),
                        DropdownMenuItem(value: 'PERCENT', child: Text('Potongan persentase')),
                        DropdownMenuItem(value: 'CASHBACK', child: Text('Cashback')),
                        DropdownMenuItem(value: 'FREE_ADMIN_FEE', child: Text('Gratis biaya admin')),
                      ],
                      onChanged: (v) { if (v != null) type.value = v; },
                    )),
                    TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Nilai (Rp atau persen; 0 untuk gratis admin)')),
                    TextField(controller: maxDiscount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Maksimum potongan persen')),
                    TextField(controller: cashbackCap, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Batas cashback')),
                    TextField(controller: minSubtotal, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minimum transaksi')),
                    TextField(controller: budget, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Anggaran promo (Rp, 0 = tanpa batas)')),
                    Row(children: [
                      Expanded(child: TextField(controller: totalQuota, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kuota total'))),
                      const SizedBox(width: 12),
                      Expanded(child: TextField(controller: perUserQuota, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kuota per akun'))),
                    ]),
                    TextField(controller: skus, decoration: const InputDecoration(labelText: 'SKU (pisahkan koma, kosong = semua)')),
                    TextField(controller: categories, decoration: const InputDecoration(labelText: 'Kategori (pisahkan koma)')),
                    TextField(controller: brands, decoration: const InputDecoration(labelText: 'Brand (pisahkan koma)')),
                    TextField(controller: levels, decoration: const InputDecoration(labelText: 'Level member (pisahkan koma)')),
                    TextField(controller: days, decoration: const InputDecoration(labelText: 'Hari aktif 0-6 (Minggu-Sabtu)')),
                    Row(children: [
                      Expanded(child: TextField(controller: startMinute, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Mulai menit 0-1439'))),
                      const SizedBox(width: 12),
                      Expanded(child: TextField(controller: endMinute, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Akhir menit 1-1440'))),
                    ]),
                    ValueListenableBuilder<int>(valueListenable: startAtMs, builder: (_, ms, __) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Mulai promo'),
                      subtitle: Text(ms == 0 ? 'Tanpa batas mulai' : DateTime.fromMillisecondsSinceEpoch(ms).toLocal().toString().split('.').first),
                      trailing: IconButton(
                        icon: const Icon(Icons.calendar_month_outlined),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: ms == 0 ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(ms).toLocal(),
                            firstDate: DateTime(2020), lastDate: DateTime(2100),
                          );
                          if (picked != null) startAtMs.value = DateTime(picked.year, picked.month, picked.day).millisecondsSinceEpoch;
                        },
                      ),
                    )),
                    ValueListenableBuilder<int>(valueListenable: endAtMs, builder: (_, ms, __) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Akhir promo'),
                      subtitle: Text(ms == 0 ? 'Tanpa batas akhir' : DateTime.fromMillisecondsSinceEpoch(ms).toLocal().toString().split('.').first),
                      trailing: IconButton(
                        icon: const Icon(Icons.event_available_outlined),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: ms == 0 ? DateTime.now().add(const Duration(days: 7)) : DateTime.fromMillisecondsSinceEpoch(ms).toLocal(),
                            firstDate: DateTime(2020), lastDate: DateTime(2100),
                          );
                          if (picked != null) endAtMs.value = DateTime(picked.year, picked.month, picked.day, 23, 59, 59).millisecondsSinceEpoch;
                        },
                      ),
                    )),
                    ValueListenableBuilder<String>(valueListenable: kycRequirement, builder: (_, v, __) => DropdownButtonFormField<String>(
                      value: v,
                      decoration: const InputDecoration(labelText: 'Syarat KYC'),
                      items: const [
                        DropdownMenuItem(value: 'ANY', child: Text('Semua status KYC')),
                        DropdownMenuItem(value: 'VERIFIED', child: Text('Harus terverifikasi')),
                        DropdownMenuItem(value: 'UNVERIFIED', child: Text('Belum terverifikasi')),
                      ],
                      onChanged: (n) { if (n != null) kycRequirement.value = n; },
                    )),
                    ValueListenableBuilder<bool>(valueListenable: newUsersOnly, builder: (_, v, __) => CheckboxListTile(contentPadding: EdgeInsets.zero, value: v, onChanged: (n) => newUsersOnly.value = n ?? false, title: const Text('Khusus pengguna baru'))),
                    ValueListenableBuilder<String>(valueListenable: status, builder: (_, v, __) => DropdownButtonFormField<String>(
                      value: v,
                      decoration: const InputDecoration(labelText: 'Status'),
                      items: const [
                        DropdownMenuItem(value: 'DRAFT', child: Text('Draft')),
                        DropdownMenuItem(value: 'SCHEDULED', child: Text('Terjadwal')),
                        DropdownMenuItem(value: 'ACTIVE', child: Text('Aktif')),
                        DropdownMenuItem(value: 'PAUSED', child: Text('Dijeda')),
                        DropdownMenuItem(value: 'COMPLETED', child: Text('Selesai')),
                        DropdownMenuItem(value: 'ARCHIVED', child: Text('Arsip')),
                      ],
                      onChanged: (n) { if (n != null) status.value = n; },
                    )),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tampilkan di Inbox Notifikasi'),
                      value: showInInbox,
                      onChanged: (value) => setDialogState(() => showInInbox = value == true),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Kirim Push FCM ke HP pengguna'),
                      value: sendPush,
                      onChanged: (value) => setDialogState(() => sendPush = value == true),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Simpan')),
            ],
          ),
        ),
      );
      if (saved != true) return;
      final selectedType = type.value;
      final selectedStatus = status.value;
      final numericValue = _intValue(value.text, fallback: selectedType == 'FREE_ADMIN_FEE' ? 0 : -1);
      if (code.text.trim().isEmpty || title.text.trim().isEmpty ||
          _intValue(totalQuota.text) < 1 || _intValue(perUserQuota.text) < 1 ||
          (selectedType != 'FREE_ADMIN_FEE' && numericValue < 1)) {
        throw StateError('Lengkapi kode, nama, nilai, dan kuota dengan benar.');
      }
      setState(() => _saving = true);
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw StateError('Sesi admin berakhir. Login kembali.');
      final voucherCode = code.text.trim().toUpperCase();
      final quotaValue = _intValue(totalQuota.text);
      final perUserValue = _intValue(perUserQuota.text);
      if (!RegExp(r'^[A-Z0-9-]{3,24}$').hasMatch(voucherCode) ||
          (selectedType == 'PERCENT' && (numericValue > 100 || _intValue(maxDiscount.text) < 1)) ||
          (selectedType == 'CASHBACK' && _intValue(cashbackCap.text, fallback: numericValue) < 1) ||
          _intValue(minSubtotal.text) < 0 || _intValue(budget.text) < 0 ||
          (startAtMs.value > 0 && endAtMs.value > 0 && endAtMs.value <= startAtMs.value) ||
          perUserValue > quotaValue ||
          (startMinute.text.trim().isNotEmpty && (_intValue(startMinute.text) < 0 || _intValue(startMinute.text) > 1439)) ||
          (endMinute.text.trim().isNotEmpty && (_intValue(endMinute.text) < 1 || _intValue(endMinute.text) > 1440)) ||
          (startMinute.text.trim().isNotEmpty && endMinute.text.trim().isNotEmpty && _intValue(endMinute.text) <= _intValue(startMinute.text))) {
        throw StateError('Konfigurasi voucher tidak valid. Periksa kode, nilai, kuota, anggaran, dan jadwal.');
      }
      final voucherData = <String, dynamic>{
        'title': title.text.trim(), 'description': description.text.trim(),
        'discountType': selectedType, 'value': numericValue,
        'maxDiscount': _intValue(maxDiscount.text, fallback: 5000),
        'cashbackCap': _intValue(cashbackCap.text, fallback: numericValue),
        'minSubtotal': _intValue(minSubtotal.text), 'budget': _intValue(budget.text),
        'startsAtMs': startAtMs.value, 'endsAtMs': endAtMs.value,
        'totalQuota': quotaValue, 'perUserQuota': perUserValue,
        'skus': csv(skus.text), 'categories': csv(categories.text),
        'memberLevels': csv(levels.text), 'brands': csv(brands.text),
        'kycRequirement': kycRequirement.value, 'daysOfWeek': csvInts(days.text),
        if (startMinute.text.trim().isNotEmpty) 'startMinute': _intValue(startMinute.text),
        if (endMinute.text.trim().isNotEmpty) 'endMinute': _intValue(endMinute.text),
        'requireKyc': requireKyc.value, 'newUsersOnly': newUsersOnly.value,
      };
      setState(() => _saving = true);
      final ref = _db.collection('vouchers').doc(voucherCode);
      await _db.runTransaction((transaction) async {
        final snapshot = await transaction.get(ref);
        final previous = snapshot.data() ?? <String, dynamic>{};
        final used = _intValue('${previous['usedCount'] ?? 0}');
        final reserved = _intValue('${previous['reservedCount'] ?? 0}');
        final reservedBudget = _intValue('${previous['reservedBudget'] ?? 0}');
        final spent = _intValue('${previous['discountIssued'] ?? 0}') + _intValue('${previous['cashbackIssued'] ?? 0}');
        final newBudget = _intValue('${voucherData['budget']}');
        if (snapshot.exists && newBudget > 0 && newBudget < spent + reservedBudget) {
          throw StateError('Anggaran lebih kecil dari biaya yang sudah terpakai dan direservasi.');
        }
        if (snapshot.exists && quotaValue < used + reserved) {
          throw StateError('Kuota lebih kecil dari voucher terpakai atau sedang diproses.');
        }
        final effectiveStatus = used >= quotaValue ? 'EXHAUSTED' : selectedStatus;
        transaction.set(ref, {
          ...voucherData, 'code': voucherCode, 'status': effectiveStatus,
          'isActive': effectiveStatus == 'ACTIVE',
          'claimedCount': _intValue('${previous['claimedCount'] ?? 0}'),
          'usedCount': used, 'reservedCount': reserved, 'reservedBudget': reservedBudget,
          'redeemedCount': _intValue('${previous['redeemedCount'] ?? 0}'),
          'cashbackIssued': _intValue('${previous['cashbackIssued'] ?? 0}'),
          'discountIssued': _intValue('${previous['discountIssued'] ?? 0}'),
          'createdAt': snapshot.exists ? previous['createdAt'] : FieldValue.serverTimestamp(),
          'createdBy': snapshot.exists ? previous['createdBy'] : uid,
          'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': uid,
        }, SetOptions(merge: true));
      });
      await _load();
      if (selectedStatus == 'ACTIVE' && (showInInbox || sendPush)) {
        try {
          final result = await AppNotificationService.publish(
            category: 'promo',
            title: title.text.trim(),
            body: description.text.trim().isEmpty ? 'Promo DesaPay tersedia. Buka aplikasi untuk melihat detail.' : description.text.trim(),
            idempotencyKey: 'promo-voucher-$voucherCode-${DateTime.now().microsecondsSinceEpoch}',
            showInInbox: showInInbox,
            sendPush: sendPush,
            routeTarget: 'notifications',
          );
          if (mounted) {
            final sent = result['sent'] ?? 0;
            final failed = result['failed'] ?? 0;
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(sendPush
                ? 'Promo tersimpan. Push terkirim ke $sent perangkat; gagal $failed.'
                : 'Promo tersimpan dan masuk ke Inbox Promo & Info.')));
          }
        } catch (error) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Promo tersimpan, tetapi notifikasi gagal: $error')));
        }
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    } finally {
      code.dispose(); title.dispose(); description.dispose(); type.dispose(); value.dispose();
      maxDiscount.dispose(); cashbackCap.dispose(); minSubtotal.dispose(); budget.dispose(); totalQuota.dispose();
      perUserQuota.dispose(); skus.dispose(); categories.dispose(); brands.dispose(); levels.dispose(); days.dispose();
      startMinute.dispose(); endMinute.dispose(); startAtMs.dispose(); endAtMs.dispose(); status.dispose(); requireKyc.dispose(); kycRequirement.dispose(); newUsersOnly.dispose();
    }
  }

  Future<void> _setVoucherStatus(Map<String, dynamic> item, String status) async {
    final code = (item['code'] ?? '').toString().toUpperCase();
    final ref = _db.collection('vouchers').doc(code);
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    setState(() => _saving = true);
    try {
      await _db.runTransaction((transaction) async {
        final snapshot = await transaction.get(ref);
        if (!snapshot.exists) throw StateError('Voucher tidak ditemukan.');
        final data = snapshot.data()!;
        final used = _intValue('${data['usedCount'] ?? 0}');
        final quota = _intValue('${data['totalQuota'] ?? 0}');
        final effective = used >= quota ? 'EXHAUSTED' : status;
        transaction.update(ref, {'status': effective, 'isActive': effective == 'ACTIVE',
          'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': uid});
      });
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Status voucher gagal diubah: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _generateCodes(Map<String, dynamic> item, {int defaultCount = 1}) async {
    final rawPrefix = (item['code'] ?? '').toString().replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    final prefixController = TextEditingController(text: rawPrefix.substring(0, min(6, rawPrefix.length)));
    final countController = TextEditingController(text: defaultCount.toString());
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Buat kode voucher unik'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: prefixController, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Prefix (2-10 huruf/angka)')),
            TextField(controller: countController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah kode (maks. 200)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Buat')),
          ],
        ),
      );
      if (confirmed != true) return;
      final prefix = prefixController.text.trim().toUpperCase();
      final count = _intValue(countController.text);
      if (!RegExp(r'^[A-Z0-9]{2,10}$').hasMatch(prefix) || count < 1 || count > 200) {
        throw StateError('Prefix harus 2-10 huruf/angka dan jumlah 1-200.');
      }
      setState(() => _saving = true);
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw StateError('Sesi admin berakhir. Login kembali.');
      final template = Map<String, dynamic>.from(item)
        ..remove('code') ..remove('claimedCount') ..remove('usedCount')
        ..remove('reservedCount') ..remove('reservedBudget') ..remove('redeemedCount')
        ..remove('cashbackIssued') ..remove('discountIssued') ..remove('isActive')
        ..remove('createdAt') ..remove('createdBy') ..remove('updatedAt') ..remove('updatedBy')
        ..['status'] = 'DRAFT';
      final random = Random.secure();
      final codes = <String>[];
      final refs = <DocumentReference<Map<String, dynamic>>>[];
      for (var i = 0; i < count; i++) {
        String candidate;
        var attempts = 0;
        do {
          final suffix = List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join().toUpperCase();
          candidate = '$prefix$suffix';
          attempts++;
          if (attempts > 30) throw StateError('Tidak dapat membuat kode unik. Coba ulangi.');
        } while (codes.contains(candidate) || (await _db.collection('vouchers').doc(candidate).get()).exists);
        codes.add(candidate);
        refs.add(_db.collection('vouchers').doc(candidate));
      }
      final batch = _db.batch();
      for (final ref in refs) {
        batch.set(ref, {...template, 'code': ref.id, 'status': 'DRAFT', 'isActive': false,
          'claimedCount': 0, 'usedCount': 0, 'reservedCount': 0, 'reservedBudget': 0,
          'redeemedCount': 0, 'cashbackIssued': 0, 'discountIssued': 0,
          'createdBy': uid, 'updatedBy': uid,
          'createdAt': FieldValue.serverTimestamp(), 'updatedAt': FieldValue.serverTimestamp()});
      }
      await batch.commit();
      await Clipboard.setData(ClipboardData(text: codes.join('\\n')));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${codes.length} kode unik dibuat dan disalin.')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal membuat kode voucher: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
      prefixController.dispose();
      countController.dispose();
    }
  }

  Future<void> _exportCodes() async {
    final csv = [
      'code,title,status,claimedCount,usedCount',
      ..._items.map((item) => [
        item['code'], item['title'], item['status'],
        item['claimedCount'] ?? 0, item['usedCount'] ?? 0,
      ].map((value) => '"${value.toString().replaceAll('"', '""')}"').join(',')),
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: csv));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Data voucher CSV disalin. Tempel ke Excel atau Sheets untuk disimpan.')),
    );
  }

  Widget _metric(String label, dynamic value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.black54)),
          const SizedBox(height: 3),
          Text((value ?? 0).toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
      );

  String _formatBenefit(Map<String, dynamic> item) {
    final type = (item['discountType'] ?? '').toString();
    final value = item['value'] ?? 0;
    if (type == 'PERCENT') return '$value% (maks Rp ${item['maxDiscount'] ?? 0})';
    if (type == 'CASHBACK') return 'Cashback Rp $value';
    if (type == 'FREE_ADMIN_FEE') return 'Gratis biaya admin';
    return 'Potongan Rp $value';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FB),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Voucher & Promo', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                SizedBox(height: 4),
                Text('Kelola benefit, syarat, kuota, dan segmen pelanggan.'),
              ])),
              IconButton(onPressed: _loading || _saving ? null : _load, icon: const Icon(Icons.refresh)),
              TextButton.icon(onPressed: _saving || _items.isEmpty ? null : _exportCodes, icon: const Icon(Icons.file_download_outlined), label: const Text('Ekspor CSV')),
              FilledButton.icon(onPressed: _saving ? null : () => _editVoucher(null), icon: const Icon(Icons.add), label: const Text('Buat voucher')),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 10, runSpacing: 10, children: [
              _metric('Voucher', _report['vouchers']),
              _metric('Klaim', _report['claimed']),
              _metric('Terpakai', _report['redeemed']),
              _metric('Cashback (Rp)', _report['cashbackIssued']),
              _metric('Diskon (Rp)', _report['discountIssued']),
              _metric('Total biaya promo (Rp)', _report['totalPromoCost']),
              _metric('Anggaran (Rp)', _report['budget']),
              _metric('Sisa anggaran (Rp)', _report['budgetRemaining']),
            ]),
            const SizedBox(height: 16),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_loading) const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_items.isEmpty) const Expanded(child: Center(child: Text('Belum ada voucher. Buat voucher pertama.')))
            else Expanded(child: ListView.separated(
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final item = _items[index];
                final status = (item['status'] ?? 'DRAFT').toString();
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.confirmation_num_outlined)),
                    title: Text('${item['title'] ?? item['code']}'),
                    subtitle: Text('${item['code']} • ${_formatBenefit(item)}\nStatus: $status • Klaim: ${item['claimedCount'] ?? 0}/${item['totalQuota'] ?? 0} • Terpakai: ${item['usedCount'] ?? 0}'),
                    isThreeLine: true,
                    trailing: Wrap(spacing: 0, children: [
                      IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: _saving ? null : () => _editVoucher(item)),
                      IconButton(tooltip: 'Gandakan / buat kode unik', icon: const Icon(Icons.copy_all_outlined), onPressed: _saving ? null : () => _generateCodes(item)),
                      IconButton(tooltip: 'Buat 20 kode', icon: const Icon(Icons.qr_code_2_outlined), onPressed: _saving ? null : () => _generateCodes(item, defaultCount: 20)),
                      IconButton(tooltip: status == 'ACTIVE' ? 'Jeda' : 'Aktifkan', icon: Icon(status == 'ACTIVE' ? Icons.pause_circle_outline : Icons.play_circle_outline), onPressed: _saving ? null : () => _setVoucherStatus(item, status == 'ACTIVE' ? 'PAUSED' : 'ACTIVE')),
                    ]),
                  ),
                );
              },
            )),
          ],
        ),
      ),
    );
  }
}
