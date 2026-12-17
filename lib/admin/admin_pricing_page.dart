import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:excel/excel.dart' as xls;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AdminPricingPage extends StatefulWidget {
  const AdminPricingPage({super.key});

  @override
  State<AdminPricingPage> createState() => _AdminPricingPageState();
}

class _AdminPricingPageState extends State<AdminPricingPage> {
  final _functions = FirebaseFunctions.instanceFor(region: 'asia-southeast2');
  final _skuFilter = TextEditingController();
  final _categoryFilter = TextEditingController();
  final _brandFilter = TextEditingController();
  final _statusFilter = TextEditingController();
  final List<String?> _cursorStack = [null];
  final Set<String> _selected = {};
  List<Map<String, dynamic>> _items = [];
  String? _nextCursor;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  String? _message;

  String _money(dynamic value) {
    if (value is! num) return '—';
    return NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0).format(value);
  }

  Future<dynamic> _call(String name, Map<String, dynamic> data) async {
    final response = await _functions.httpsCallable(name).call(data);
    return response.data;
  }

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    await _load();
    await _syncIfDue();
  }

  Future<void> _syncIfDue() async {
    if (!mounted) return;
    setState(() { _busy = true; });
    try {
      final result = await _call("adminSyncDigiflazzProducts", {"force": false});
      if (result is Map && result["skipped"] == true) return;
      final received = result is Map ? result["received"] ?? 0 : 0;
      await _load(reset: true);
      if (mounted) setState(() => _message = "Sinkron otomatis selesai: $received produk diperiksa.");
    } catch (error) {
      if (mounted) setState(() => _error = "Sinkron otomatis belum berhasil: $error");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _skuFilter.dispose();
    _categoryFilter.dispose();
    _brandFilter.dispose();
    _statusFilter.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _cursorStack
        ..clear()
        ..add(null);
      _selected.clear();
    }
    setState(() { _loading = true; _error = null; _message = null; });
    try {
      final data = await _call('adminListPricingProducts', {
        'cursor': _cursorStack.last,
        'pageSize': 25,
        'skuPrefix': _skuFilter.text.trim(),
        'category': _categoryFilter.text.trim(),
        'brand': _brandFilter.text.trim(),
        'status': _statusFilter.text.trim(),
      });
      if (!mounted) return;
      final rawItems = data is Map ? data['items'] : null;
      final cursor = data is Map ? data['nextCursor'] : null;
      setState(() {
        _items = rawItems is List
            ? rawItems.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
        _nextCursor = cursor is String && cursor.isNotEmpty ? cursor : null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'Gagal memuat katalog: $error'; });
    }
  }

  Future<void> _sync() async {
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final result = await _call('adminSyncDigiflazzProducts', {'force': true});
      if (!mounted) return;
      final received = result is Map ? result['received'] ?? 0 : 0;
      final created = result is Map ? result['created'] ?? 0 : 0;
      final updated = result is Map ? result['updated'] ?? 0 : 0;
      await _load(reset: true);
      if (mounted) setState(() => _message = 'Sinkron selesai: $received diterima, $created baru, $updated diperbarui. Margin dan aturan harga tetap dipertahankan.');
    } catch (error) {
      if (mounted) setState(() => _error = 'Sinkronisasi gagal: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editMargin() async {
    final scopeController = TextEditingController(text: 'category');
    final keyController = TextEditingController(text: _categoryFilter.text.trim());
    final valueController = TextEditingController(text: '1000');
    final goldController = TextEditingController();
    final platinumController = TextEditingController();
    final diamondController = TextEditingController();
    String mode = 'fixed';
    int rounding = 100;
    int minimumMargin = 0;
    bool disableLoss = false;
    DateTime? startsAt;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Aturan margin & pratinjau'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: scopeController.text,
                    decoration: const InputDecoration(labelText: 'Cakupan aturan'),
                    items: const [
                      DropdownMenuItem(value: 'global', child: Text('Global')),
                      DropdownMenuItem(value: 'category', child: Text('Kategori')),
                      DropdownMenuItem(value: 'brand', child: Text('Brand')),
                      DropdownMenuItem(value: 'sku', child: Text('SKU')), 
                      DropdownMenuItem(value: 'selection', child: Text('SKU terpilih (massal)')),
                    ],
                    onChanged: (v) => refresh(() {
                      scopeController.text = v ?? 'category';
                      if (v == 'global' || v == 'selection') {
                        keyController.clear();
                      } else if (v == 'brand') {
                        keyController.text = _brandFilter.text.trim();
                      } else if (v == 'category') {
                        keyController.text = _categoryFilter.text.trim();
                      }
                    }),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: keyController, decoration: const InputDecoration(labelText: 'Nama kategori / brand / SKU (kosong untuk global)')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: mode,
                    decoration: const InputDecoration(labelText: 'Jenis margin'),
                    items: const [
                      DropdownMenuItem(value: 'fixed', child: Text('Nominal rupiah')),
                      DropdownMenuItem(value: 'percent', child: Text('Persentase dari modal')),
                    ],
                    onChanged: (v) => refresh(() => mode = v ?? 'fixed'),
                  ),
                  TextField(controller: valueController, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: mode == 'fixed' ? 'Margin (rupiah)' : 'Margin (persen × 100; contoh: 5 untuk 5%)')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    value: rounding,
                    decoration: const InputDecoration(labelText: 'Pembulatan harga jual'),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Tanpa pembulatan')),
                      DropdownMenuItem(value: 100, child: Text('Ke atas Rp100')),
                      DropdownMenuItem(value: 500, child: Text('Ke atas Rp500')),
                    ],
                    onChanged: (v) => refresh(() => rounding = v ?? 0),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: goldController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Margin khusus Gold (opsional, nominal)')),
                  TextField(controller: platinumController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Margin khusus Platinum (opsional, nominal)')),
                  TextField(controller: diamondController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Margin khusus Diamond (opsional, nominal)')),
                  TextField(
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Batas margin minimum (rupiah)', helperText: 'Hanya untuk memberi peringatan saat pratinjau.'),
                    onChanged: (v) { final parsed = int.tryParse(v) ?? 0; minimumMargin = parsed < 0 ? 0 : parsed; },
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: context,
                        firstDate: DateTime.now().subtract(const Duration(days: 1)),
                        lastDate: DateTime.now().add(const Duration(days: 3650)),
                        initialDate: DateTime.now(),
                      );
                      if (selected != null) refresh(() => startsAt = selected);
                    },
                    icon: const Icon(Icons.schedule),
                    label: Text(startsAt == null ? 'Berlaku sekarang' : 'Berlaku mulai ${DateFormat('dd MMM yyyy').format(startsAt!)}'),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: disableLoss,
                    onChanged: (v) => refresh(() => disableLoss = v ?? false),
                    title: const Text('Nonaktifkan SKU bila harga jual tidak menutup modal'),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                  const SizedBox(height: 8),
                  const Text('Semua harga dihitung ulang di server. Perubahan baru disimpan setelah pratinjau ditinjau dan dikonfirmasi.', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Lihat pratinjau')),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) {
      scopeController.dispose(); keyController.dispose(); valueController.dispose();
      goldController.dispose(); platinumController.dispose(); diamondController.dispose();
      return;
    }
    final scope = scopeController.text;
    final key = (scope == 'global' || scope == 'selection') ? '' : keyController.text.trim();
    final value = int.tryParse(valueController.text.trim());
    if ((scope != 'global' && scope != 'selection' && key.isEmpty) ||
        (scope == 'selection' && _selected.isEmpty) || value == null || value < 0) {
      setState(() => _error = 'Cakupan dan nilai margin harus valid.');
      return;
    }
    final memberMargins = <String, dynamic>{};
    for (final entry in {'Gold': goldController, 'Platinum': platinumController, 'Diamond': diamondController}.entries) {
      final rawValue = entry.value.text.trim();
      if (rawValue.isEmpty) continue;
      final memberValue = int.tryParse(rawValue);
      if (memberValue == null || memberValue < 0) {
        setState(() => _error = 'Margin khusus ${entry.key} harus berupa angka rupiah positif atau nol.');
        scopeController.dispose(); keyController.dispose(); valueController.dispose();
        goldController.dispose(); platinumController.dispose(); diamondController.dispose();
        return;
      }
      memberMargins[entry.key] = {'mode': 'fixed', 'value': memberValue};
    }
    final rule = {
      'mode': mode,
      'value': value,
      'rounding': rounding,
      'memberMargins': memberMargins,
      'startsAtMs': startsAt?.millisecondsSinceEpoch ?? 0,
    };
    final affectedCountController = TextEditingController();
    try {
      setState(() { _busy = true; _error = null; });
      final preview = await _call('adminPreviewPricing', {
        'scope': scope, 'key': key, 'rule': rule,
        'skus': scope == 'selection' ? _selected.toList() : <String>[],
        'minimumMargin': minimumMargin,
      });
      if (!mounted) return;
      final rows = preview is Map && preview['items'] is List
          ? (preview['items'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final affectedCount = preview is Map ? (preview['affectedCount'] as num?)?.toInt() ?? rows.length : rows.length;
      final requiresTypedCount = scope == 'global' || affectedCount > 150;
      var allowLargePriceChange = false;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, refreshDialog) => AlertDialog(
          title: Text('Pratinjau harga (${rows.length} SKU)'),
          content: SizedBox(
            width: 650,
            height: 420,
            child: rows.isEmpty
                ? const Center(child: Text('Tidak ada SKU yang cocok.'))
                : Column(
                    children: [
                      const Text('Periksa modal, harga lama, harga baru, dan peringatan sebelum menerapkan.'),
                      if (preview is Map && preview['largePriceChange'] == true)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'PERINGATAN: perubahan harga rata-rata melewati batas 30%.',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.red),
                          ),
                        ),
                      if (preview is Map && preview['largePriceChange'] == true)
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: allowLargePriceChange,
                          onChanged: (value) => refreshDialog(() => allowLargePriceChange = value == true),
                          title: const Text('Saya memahami perubahan harga rata-rata di atas 30%.'),
                        ),
                      if (requiresTypedCount)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Cakupan ini berdampak pada $affectedCount SKU. Ketik angka tersebut untuk konfirmasi.'),
                              TextField(controller: affectedCountController, keyboardType: TextInputType.number,
                                onChanged: (_) => refreshDialog(() {}),
                                decoration: const InputDecoration(labelText: 'Jumlah SKU terdampak')),
                            ],
                          ),
                        ),
                      if (preview is Map && preview['sampleOnly'] == true)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Pratinjau menampilkan 150 SKU sampel. Aturan akan berlaku ke seluruh cakupan; harga SKU lain dihitung ulang saat katalog dimuat atau transaksi diproses.',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final row = rows[index];
                            final tiers = row['memberPrices'] is Map
                                ? row['memberPrices'] as Map
                                : const <String, dynamic>{};
                            final tierSummary = tiers.isEmpty
                                ? ''
                                : 'Gold ${_money(tiers['Gold'])} • Platinum ${_money(tiers['Platinum'])} • Diamond ${_money(tiers['Diamond'])}';
                            return ListTile(
                              dense: true,
                              title: Text('${row['sku']} • ${row['name'] ?? ''}'),
                              subtitle: Text(
                                '${_money(row['oldPrice'])} → ${_money(row['newPrice'])}'
                                '${tierSummary.isEmpty ? '' : '\n$tierSummary'}'
                                '${(row['warning'] ?? '').toString().isEmpty ? '' : '\n⚠ ${row['warning']}'}',
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Kembali')),
            FilledButton(
              onPressed: rows.isEmpty || rows.any((row) => row['newPrice'] == null) ||
                  (requiresTypedCount && affectedCountController.text.trim() != affectedCount.toString()) ||
                  (preview is Map && preview['largePriceChange'] == true && !allowLargePriceChange)
                  ? null : () => Navigator.pop(dialogContext, true),
              child: const Text('Konfirmasi & simpan'),
            ),
          ],
          ),
        ),
      );
      if (confirm == true) {
        final result = await _call('adminApplyPricing', {
          'scope': scope, 'key': key, 'rule': rule,
          'skus': rows.map((e) => e['sku'].toString()).toList(),
          'disableLossProducts': disableLoss,
          'allowLargePriceChange': allowLargePriceChange,
          'confirmed': true,
          if (requiresTypedCount) 'confirmAffectedCount': int.tryParse(affectedCountController.text.trim()),
        });
        if (mounted) setState(() => _message = 'Aturan harga tersimpan. ${result is Map ? result['updated'] ?? 0 : 0} SKU tercatat di riwayat.');
        await _load(reset: true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Perubahan margin gagal: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
      scopeController.dispose(); keyController.dispose(); valueController.dispose();
      goldController.dispose(); platinumController.dispose(); diamondController.dispose();
      affectedCountController.dispose();
    }
  }

  Future<void> _setActive(Map<String, dynamic> product, bool active) async {
    final sku = product['sku'].toString();
    try {
      await _call('adminSetProductActive', {'sku': sku, 'active': active});
      if (mounted) setState(() => _message = active ? 'Produk $sku diaktifkan.' : 'Produk $sku dinonaktifkan.');
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = 'Status produk tidak berubah: $error');
    }
  }

  Future<void> _editDisplay(Map<String, dynamic> product) async {
    final sku = product['sku'].toString();
    final labelController = TextEditingController(text: (product['label'] ?? '').toString());
    final orderController = TextEditingController(text: (product['displayOrder'] ?? 0).toString());
    final promoController = TextEditingController(text: product['promoPrice']?.toString() ?? '');
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Tampilan $sku'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: ['Terlaris', 'Promo', 'Baru'].contains(labelController.text) ? labelController.text : '',
              decoration: const InputDecoration(labelText: 'Label'),
              items: const [
                DropdownMenuItem(value: '', child: Text('Tanpa label')),
                DropdownMenuItem(value: 'Terlaris', child: Text('Terlaris')),
                DropdownMenuItem(value: 'Promo', child: Text('Promo')),
                DropdownMenuItem(value: 'Baru', child: Text('Baru')),
              ],
              onChanged: (v) => labelController.text = v ?? '',
            ),
            TextField(controller: orderController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Urutan tampil')),
            TextField(controller: promoController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga coret (harus di atas harga jual)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Simpan')),
        ],
      ),
    );
    if (save == true) {
      try {
        await _call('adminUpdateProductDisplay', {
          'sku': sku,
          'label': labelController.text,
          'displayOrder': int.tryParse(orderController.text) ?? 0,
          'promoPrice': promoController.text.trim().isEmpty ? null : int.tryParse(promoController.text),
        });
        if (mounted) setState(() => _message = 'Tampilan produk $sku diperbarui.');
        await _load();
      } catch (error) {
        if (mounted) setState(() => _error = 'Gagal memperbarui tampilan: $error');
      }
    }
    labelController.dispose(); orderController.dispose(); promoController.dispose();
  }

  Future<void> _showHistory() async {
    try {
      final result = await _call('adminListPriceHistory', {'pageSize': 30});
      final rows = result is Map && result['items'] is List
          ? (result['items'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Riwayat perubahan harga'),
          content: SizedBox(
            width: 600,
            height: 430,
            child: rows.isEmpty ? const Center(child: Text('Belum ada riwayat harga.')) :
              ListView.builder(
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final canRollback = row['action'] == 'MARGIN_RULE_UPDATED';
                  return ListTile(
                    title: Text('${row['sku']} • ${row['action']}'),
                     subtitle: Text(
                       '${_money(row['oldPrice'])} → ${_money(row['newPrice'])}'
                       '${(row['warning'] ?? '').toString().isEmpty ? '' : '\n⚠ ${row['warning']}'}',
                     ),
                    trailing: canRollback ? IconButton(
                      tooltip: 'Kembalikan aturan',
                      icon: const Icon(Icons.undo),
                      onPressed: () async {
                        try {
                          await _call('adminRollbackPricing', {'historyId': row['id']});
                          if (dialogContext.mounted) Navigator.pop(dialogContext);
                          if (mounted) setState(() => _message = 'Aturan harga berhasil dikembalikan.');
                          await _load(reset: true);
                        } catch (error) {
                          if (mounted) setState(() => _error = 'Rollback ditolak: $error');
                        }
                      },
                    ) : null,
                  );
                },
              ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Tutup'))],
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal memuat riwayat: $error');
    }
  }

  Future<void> _exportExcel() async {
    setState(() { _busy = true; _error = null; });
    try {
      final allItems = <Map<String, dynamic>>[];
      String? cursor;
      do {
        final data = await _call('adminListPricingProducts', {
          'cursor': cursor,
          'pageSize': 50,
          'skuPrefix': _skuFilter.text.trim(),
          'category': _categoryFilter.text.trim(),
          'brand': _brandFilter.text.trim(),
          'status': _statusFilter.text.trim(),
        });
        final rawItems = data is Map ? data['items'] : null;
        if (rawItems is List) {
          allItems.addAll(rawItems.whereType<Map>().map((e) => Map<String, dynamic>.from(e)));
        }
        final next = data is Map ? data['nextCursor'] : null;
        cursor = next is String && next.isNotEmpty ? next : null;
        if (allItems.length > 5000) {
          throw StateError('Ekspor dibatasi 5.000 produk per file. Persempit filter kategori/brand.');
        }
      } while (cursor != null);

      final excel = xls.Excel.createExcel();
      final sheet = excel['Produk'];
      sheet.appendRow([
        xls.TextCellValue('SKU'), xls.TextCellValue('Nama'), xls.TextCellValue('Kategori'),
        xls.TextCellValue('Brand'), xls.TextCellValue('Modal'), xls.TextCellValue('Status'),
        xls.TextCellValue('Label'), xls.TextCellValue('Urutan'), xls.TextCellValue('Harga Coret'),
        xls.TextCellValue('Harga Jual (read-only)'), xls.TextCellValue('Margin Nominal'),
      ]);
      for (final item in allItems) {
        sheet.appendRow([
          xls.TextCellValue(item['sku'].toString()),
          xls.TextCellValue((item['name'] ?? '').toString()),
          xls.TextCellValue((item['category'] ?? '').toString()),
          xls.TextCellValue((item['brand'] ?? '').toString()),
          xls.IntCellValue((item['cost'] as num?)?.toInt() ?? 0),
          xls.TextCellValue((item['status'] ?? '').toString()),
          xls.TextCellValue((item['label'] ?? '').toString()),
          xls.IntCellValue((item['displayOrder'] as num?)?.toInt() ?? 0),
          xls.IntCellValue((item['promoPrice'] as num?)?.toInt() ?? 0),
          xls.IntCellValue((item['sellingPrice'] as num?)?.toInt() ?? 0),
          xls.IntCellValue((item['margin'] as num?)?.toInt() ?? 0),
        ]);
      }
      final bytes = excel.encode();
      if (bytes == null) throw StateError('Gagal membuat file Excel.');
      await FilePicker.saveFile(
        fileName: 'desapay_produk_${DateTime.now().millisecondsSinceEpoch}.xlsx',
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        bytes: Uint8List.fromList(bytes),
      );
      if (mounted) setState(() => _message = 'Ekspor selesai: ${allItems.length} produk.');
    } catch (error) {
      if (mounted) setState(() => _error = 'Ekspor Excel gagal: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importExcel() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (picked.isEmpty) return;
    final bytes = await picked.first.readAsBytes();
    if (bytes == null) {
      setState(() => _error = 'File Excel tidak dapat dibaca.');
      return;
    }
    try {
      final workbook = xls.Excel.decodeBytes(bytes);
      final sheet = workbook.tables.values.first;
      final rows = sheet.rows.skip(1).where((row) => row.isNotEmpty && row.first?.value != null);
      final changes = <Map<String, dynamic>>[];
      for (final row in rows) {
        String valueAt(int index) => index < row.length ? (row[index]?.value?.toString() ?? '').trim() : '';
        final sku = valueAt(0);
        if (sku.isEmpty) continue;
        final orderText = valueAt(7);
        final promoText = valueAt(8);
        final marginText = valueAt(10);
        final displayOrder = orderText.isEmpty ? 0 : int.tryParse(orderText);
        final promoPrice = promoText.isEmpty || promoText == '0' ? null : int.tryParse(promoText);
        final margin = marginText.isEmpty ? null : int.tryParse(marginText);
        if (displayOrder == null ||
            (promoText.isNotEmpty && promoText != '0' && promoPrice == null) ||
            (marginText.isNotEmpty && margin == null)) {
          throw FormatException('Baris SKU $sku memiliki nilai angka yang tidak valid.');
        }
        changes.add({
          'sku': sku,
          'label': valueAt(6),
          'displayOrder': displayOrder,
          'promoPrice': promoPrice,
          'margin': margin,
        });
      }
      if (changes.isEmpty || changes.length > 150) {
        setState(() => _error = 'Excel harus berisi 1–150 baris produk dengan SKU pada kolom pertama.');
        return;
      }
      final preview = await _call('adminPreviewProductImport', {'items': changes});
      final previewRows = preview is Map && preview['items'] is List
          ? (preview['items'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final importUnsafe = previewRows.any((row) =>
          row['newPrice'] == null || (row['warning'] ?? '').toString().contains('tidak melebihi modal'));
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Pratinjau impor Excel (${previewRows.length} SKU)'),
          content: SizedBox(
            width: 620,
            height: 420,
            child: Column(
              children: [
                const Text('Margin yang diisi menjadi aturan khusus SKU. Ini menggantikan override margin tier untuk SKU tersebut. Kosongkan kolom margin bila tidak ingin mengubah harga.'),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: previewRows.length,
                    itemBuilder: (context, index) {
                      final row = previewRows[index];
                      final warning = (row['warning'] ?? '').toString();
                      return ListTile(
                        dense: true,
                        title: Text(row['sku'].toString()),
                        subtitle: Text('${_money(row['oldPrice'])} → ${_money(row['newPrice'])}${warning.isEmpty ? '' : '\\n⚠ $warning'}'),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
            FilledButton(onPressed: previewRows.isEmpty || importUnsafe ? null : () => Navigator.pop(context, true), child: const Text('Konfirmasi impor')),
          ],
        ),
      );
      if (confirm != true) return;
      setState(() { _busy = true; _error = null; });
      final result = await _call('adminApplyProductImport', {'items': changes, 'confirmed': true});
      if (mounted) setState(() => _message = '${result is Map ? result['imported'] ?? 0 : 0} baris Excel berhasil diimpor secara atomik.');
      await _load(reset: true);
    } catch (error) {
      if (mounted) setState(() => _error = 'Impor Excel gagal: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Row(
            children: [
              const Expanded(child: Text('Harga & Produk', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
              IconButton(onPressed: _busy ? null : _sync, tooltip: 'Sinkron Digiflazz', icon: const Icon(Icons.sync)),
              IconButton(onPressed: _busy ? null : _editMargin, tooltip: 'Atur margin', icon: const Icon(Icons.price_change_outlined)),
              IconButton(onPressed: _busy ? null : _showHistory, tooltip: 'Riwayat harga', icon: const Icon(Icons.history)),
              IconButton(onPressed: _busy ? null : _importExcel, tooltip: 'Impor Excel', icon: const Icon(Icons.upload_file)),
              IconButton(onPressed: _busy ? null : _exportExcel, tooltip: 'Ekspor Excel halaman ini', icon: const Icon(Icons.download)),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text('Atur margin, jadwal harga, label, dan sinkronisasi modal. Harga transaksi tetap divalidasi di server.'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(width: 180, child: TextField(controller: _skuFilter, decoration: const InputDecoration(labelText: 'Cari awalan SKU', isDense: true))),
              SizedBox(width: 150, child: TextField(controller: _categoryFilter, decoration: const InputDecoration(labelText: 'Kategori tepat', isDense: true))),
              SizedBox(width: 150, child: TextField(controller: _brandFilter, decoration: const InputDecoration(labelText: 'Brand tepat', isDense: true))),
              SizedBox(width: 130, child: DropdownButtonFormField<String>(
                value: _statusFilter.text.isEmpty ? '' : _statusFilter.text,
                decoration: const InputDecoration(labelText: 'Status', isDense: true),
                items: const [
                  DropdownMenuItem(value: '', child: Text('Semua')),
                  DropdownMenuItem(value: 'available', child: Text('Tersedia')),
                  DropdownMenuItem(value: 'unavailable', child: Text('Gangguan')),
                ],
                onChanged: (v) => setState(() => _statusFilter.text = v ?? ''),
              )),
              FilledButton(onPressed: _loading || _busy ? null : () => _load(reset: true), child: const Text('Filter')),
              OutlinedButton(onPressed: _selected.isEmpty ? null : () => setState(() => _selected.clear()), child: Text('Hapus pilihan (${_selected.length})')),
            ],
          ),
        ),
        if (_message != null) Padding(padding: const EdgeInsets.all(12), child: Text(_message!, style: const TextStyle(color: Colors.green))),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (_loading || _busy) const LinearProgressIndicator(),
        Expanded(
          child: _items.isEmpty && !_loading
              ? const Center(child: Text('Tidak ada produk pada filter ini. Gunakan tombol sinkron untuk mengambil price-list Digiflazz.'))
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Pilih')),
                        DataColumn(label: Text('SKU')),
                        DataColumn(label: Text('Produk')),
                        DataColumn(label: Text('Kategori')),
                        DataColumn(label: Text('Brand')),
                        DataColumn(label: Text('Modal')),
                        DataColumn(label: Text('Harga Jual')),
                        DataColumn(label: Text('Margin')),
                        DataColumn(label: Text('Status provider')),
                        DataColumn(label: Text('Aktif')),
                        DataColumn(label: Text('Label')),
                        DataColumn(label: Text('Urutan')),
                        DataColumn(label: Text('Harga promo')),
                        DataColumn(label: Text('Aksi')),
                      ],
                      rows: _items.map((item) {
                        final sku = item['sku'].toString();
                        return DataRow(
                          selected: _selected.contains(sku),
                          cells: [
                            DataCell(Checkbox(value: _selected.contains(sku), onChanged: (v) => setState(() {
                              if (v == true) { _selected.add(sku); } else { _selected.remove(sku); }
                            }))),
                            DataCell(SelectableText(sku)),
                            DataCell(SelectableText((item['name'] ?? '').toString())),
                            DataCell(SelectableText((item['category'] ?? '').toString())),
                            DataCell(SelectableText((item['brand'] ?? '').toString())),
                            DataCell(Text(_money(item['cost']))),
                            DataCell(Text(_money(item['sellingPrice']))),
                            DataCell(Text(_money(item['margin']))),
                            DataCell(Text(item['status'] == 'available' ? 'Tersedia' : 'Gangguan')),
                            DataCell(Switch(value: item['active'] == true, onChanged: _busy ? null : (v) => _setActive(item, v))),
                            DataCell(Text((item['label'] ?? '').toString())),
                            DataCell(Text((item['displayOrder'] ?? 0).toString())),
                            DataCell(Text(_money(item['promoPrice']))),
                            DataCell(IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Edit label/urutan/promo', onPressed: _busy ? null : () => _editDisplay(item))),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Text('Halaman ${_cursorStack.length} • ${_items.length} produk'),
              const Spacer(),
              IconButton(
                tooltip: 'Sebelumnya',
                onPressed: _cursorStack.length <= 1 || _loading || _busy ? null : () {
                  setState(() { _cursorStack.removeLast(); });
                  _load();
                },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Berikutnya',
                onPressed: _nextCursor == null || _loading || _busy ? null : () {
                  setState(() { _cursorStack.add(_nextCursor); });
                  _load();
                },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
