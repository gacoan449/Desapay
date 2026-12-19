import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../config/app_tokens.dart';
import '../features/home/models/home_menu.dart';
import '../services/hybrid_backend_service.dart';

/// F7-3: CRUD terbatas untuk katalog menu layanan Beranda.
class AdminMenuServicesPage extends StatefulWidget {
  const AdminMenuServicesPage({super.key});

  @override
  State<AdminMenuServicesPage> createState() => _AdminMenuServicesPageState();
}

class _AdminMenuServicesPageState extends State<AdminMenuServicesPage> {
  final _menus = FirebaseFirestore.instance.collection('home_menus');
  bool _busy = false;
  String? _error;

  static const _iconKeys = <String>[
    'shopping_cart', 'phone_android', 'wifi', 'phone', 'bolt',
    'sports_esports', 'gamepad', 'wallet', 'shopping_bag', 'play',
    'update', 'qr', 'sim', 'meter', 'router', 'water', 'health',
    'receipt', 'contact_phone', 'tv', 'account_balance', 'fire',
    'car', 'bus', 'grid',
  ];

  static const _tokenNames = <String, String>{
    'primary': 'Primary',
    'secondary': 'Secondary',
    'success': 'Success',
    'warning': 'Warning',
    'danger': 'Danger',
    'surface': 'Surface',
    'field': 'Field',
    'textSub': 'Text secondary',
    'border': 'Border',
  };

  AppTokens _tokens(BuildContext context) =>
      Theme.of(context).extension<AppTokens>() ?? AppTokens.light;

  Color _tokenColor(AppTokens tokens, String name) => switch (name) {
        'primary' => tokens.primary,
        'secondary' => tokens.secondary,
        'success' => tokens.success,
        'warning' => tokens.warning,
        'danger' => tokens.danger,
        'surface' => tokens.surface,
        'field' => tokens.field,
        'textSub' => tokens.textSub,
        'border' => tokens.border,
        _ => tokens.primary,
      };

  String _hex(Color color) =>
      '#${color.value.toRadixString(16).substring(2).toUpperCase()}';

  Map<String, dynamic> _toMap(HomeMenu menu) => {
        'id': menu.id,
        'title': menu.title,
        'iconKey': menu.iconKey,
        'badgeColor': _hex(menu.badgeColor),
        'iconColor': _hex(menu.iconColor),
        'target': menu.target,
        'enabled': menu.enabled,
        'order': menu.order,
        if (menu.imageUrl != null && menu.imageUrl!.isNotEmpty)
          'imageUrl': menu.imageUrl,
        if (menu.startAt != null) 'startAt': Timestamp.fromDate(menu.startAt!),
        if (menu.endAt != null) 'endAt': Timestamp.fromDate(menu.endAt!),
        'updatedBy': FirebaseAuth.instance.currentUser?.uid ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      };

  Future<void> _persist(List<HomeMenu> items) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final batch = FirebaseFirestore.instance.batch();
      // Saat koleksi kosong, seluruh 25 fallback disimpan sekaligus supaya
      // perubahan pertama tidak membuat menu default lain menghilang.
      for (final item in items) {
        batch.set(_menus.doc(item.id), _toMap(item));
      }
      await batch.commit();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Menu layanan berhasil disimpan.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Gagal menyimpan menu: $error');
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _uploadIcon(String menuId) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,47}$').hasMatch(menuId)) {
      throw StateError('Isi ID menu yang valid sebelum mengunggah ikon.');
    }
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('File gambar tidak dapat dibaca oleh perangkat.');
    }
    if (bytes.length > 1024 * 1024) {
      throw StateError('Ukuran ikon maksimal 1 MB.');
    }
    final extension = (file.extension ?? '').toLowerCase();
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'png' => 'image/png',
      _ => throw StateError('Format ikon harus PNG, JPG, atau WebP.'),
    };
    final path =
        '${FirebaseAuth.instance.currentUser?.uid ?? ''}/$menuId/${DateTime.now().microsecondsSinceEpoch}.$extension';
    if (!HybridBackendService.isConfigured) {
      throw StateError('Supabase belum dikonfigurasi; ikon belum dapat diunggah.');
    }
    final storage = HybridBackendService.client.storage.from('home-menu-icons');
    await storage.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(
        contentType: contentType,
        cacheControl: '86400',
        upsert: false,
      ),
    );
    return storage.getPublicUrl(path);
  }

  String _tokenForColor(AppTokens tokens, Color? color, String fallback) {
    if (color == null) return fallback;
    for (final key in _tokenNames.keys) {
      if (_tokenColor(tokens, key).value == color.value) return key;
    }
    return fallback;
  }

  Future<void> _editMenu({
    HomeMenu? existing,
    required List<HomeMenu> current,
  }) async {
    if (existing == null && current.length >= 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maksimal 100 menu layanan.')),
      );
      return;
    }

    final title = TextEditingController(text: existing?.title ?? '');
    final target = TextEditingController(text: existing?.target ?? 'ppob:');
    final idController = TextEditingController(text: existing?.id ?? '');
    final tokensAtOpen = _tokens(context);
    String iconKey = existing?.iconKey ?? 'grid';
    String badgeToken = _tokenForColor(tokensAtOpen, existing?.badgeColor, 'surface');
    String iconToken = _tokenForColor(tokensAtOpen, existing?.iconColor, 'primary');
    String? imageUrl = existing?.imageUrl;
    bool enabled = existing?.enabled ?? true;
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<HomeMenu>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final tokens = _tokens(context);
          final selectedBadge = _tokenColor(tokens, badgeToken);
          final selectedIcon = _tokenColor(tokens, iconToken);
          return AlertDialog(
            title: Text(existing == null ? 'Tambah menu layanan' : 'Ubah menu layanan'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (existing == null)
                        TextFormField(
                          controller: idController,
                          decoration: const InputDecoration(
                            labelText: 'ID menu',
                            helperText: 'Huruf kecil, angka, tanda - atau _',
                          ),
                          validator: (value) {
                            final v = value?.trim() ?? '';
                            if (!RegExp(r'^[a-z0-9][a-z0-9_-]{1,47}$').hasMatch(v)) {
                              return 'ID 2–48 karakter, gunakan huruf kecil/angka/-/_.';
                            }
                            if (current.any((item) => item.id == v)) {
                              return 'ID sudah digunakan.';
                            }
                            return null;
                          },
                        ),
                      TextFormField(
                        controller: title,
                        maxLength: 40,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(labelText: 'Nama layanan'),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                                ? 'Nama wajib diisi.'
                                : null,
                      ),
                      TextFormField(
                        controller: target,
                        maxLength: 120,
                        decoration: const InputDecoration(
                          labelText: 'Tujuan navigasi',
                          helperText: 'Gunakan ppob:NamaKategori atau screen:pulsa / belanjaku / semua_layanan / topup_saldo / notifikasi.',
                        ),
                        validator: (value) {
                          final v = value?.trim() ?? '';
                          if (v.startsWith('ppob:') &&
                              v.substring(5).trim().isNotEmpty) {
                            return null;
                          }
                          const screens = {
                            'pulsa', 'belanjaku', 'semua_layanan',
                            'topup_saldo', 'notifikasi',
                          };
                          if (v.startsWith('screen:') &&
                              screens.contains(v.substring(7).trim().toLowerCase())) {
                            return null;
                          }
                          return 'Tujuan tidak didukung. Gunakan ppob: atau screen: yang tersedia.';
                        },
                      ),
                      const SizedBox(height: 8),
                      const Text('Pilih ikon dari galeri'),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _iconKeys.map((key) => ChoiceChip(
                          label: Icon(HomeMenuIconRegistry.resolve(key), size: 20),
                          tooltip: key,
                          selected: iconKey == key,
                          onSelected: (_) => setDialogState(() {
                            iconKey = key;
                            imageUrl = null;
                          }),
                        )).toList(),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            final uploaded = await _uploadIcon(
                              existing?.id ?? idController.text.trim(),
                            );
                            if (uploaded != null) {
                              setDialogState(() => imageUrl = uploaded);
                            }
                          } catch (error) {
                            if (dialogContext.mounted) {
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(content: Text('Ikon gagal diunggah: $error')),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.upload_file_outlined),
                        label: const Text('Unggah ikon PNG/JPG/WebP (maks. 1 MB)'),
                      ),
                      if (imageUrl != null)
                        Row(children: [
                          Image.network(
                            imageUrl!,
                            width: 42,
                            height: 42,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.broken_image),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text('Ikon gambar digunakan menggantikan ikon galeri.'),
                          ),
                          TextButton(
                            onPressed: () => setDialogState(() => imageUrl = null),
                            child: const Text('Hapus pilihan'),
                          ),
                        ]),
                      const SizedBox(height: 12),
                      _tokenDropdown(
                        tokens: tokens,
                        value: badgeToken,
                        label: 'Warna latar ikon (token)',
                        onChanged: (value) => setDialogState(
                          () => badgeToken = value,
                        ),
                      ),
                      _tokenDropdown(
                        tokens: tokens,
                        value: iconToken,
                        label: 'Warna ikon (token)',
                        onChanged: (value) => setDialogState(
                          () => iconToken = value,
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Tampilkan di Beranda'),
                        value: enabled,
                        onChanged: (value) =>
                            setDialogState(() => enabled = value),
                      ),
                      Text(
                        'Warna disimpan sebagai HEX dari token tema aktif. F7-4 nantinya menyatukan token tema global.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: selectedBadge,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: imageUrl != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.network(
                                    imageUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Icon(
                                      HomeMenuIconRegistry.resolve(iconKey),
                                      color: selectedIcon,
                                    ),
                                  ),
                                )
                              : Icon(
                                  HomeMenuIconRegistry.resolve(iconKey),
                                  color: selectedIcon,
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            title.text.isEmpty ? 'Pratinjau menu' : title.text,
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  final id = existing?.id ?? idController.text.trim();
                  Navigator.pop(dialogContext, HomeMenu(
                    id: id,
                    title: title.text.trim(),
                    iconKey: iconKey,
                    badgeColor: selectedBadge,
                    iconColor: selectedIcon,
                    target: target.text.trim(),
                    order: existing?.order ?? current.length,
                    enabled: enabled,
                    imageUrl: imageUrl,
                    startAt: existing?.startAt,
                    endAt: existing?.endAt,
                  ));
                },
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );

    title.dispose();
    target.dispose();
    idController.dispose();
    if (result == null || !mounted) return;
    final items = [...current];
    final index = items.indexWhere((item) => item.id == result.id);
    if (index >= 0) {
      items[index] = result;
    } else {
      items.add(result);
    }
    try {
      await _persist(items);
    } catch (_) {
      // Kegagalan tetap ditampilkan melalui pesan pada halaman.
    }
  }

  Widget _tokenDropdown({
    required AppTokens tokens,
    required String value,
    required String label,
    required ValueChanged<String> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(labelText: label),
      items: _tokenNames.entries.map((entry) => DropdownMenuItem(
        value: entry.key,
        child: Row(children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: _tokenColor(tokens, entry.key),
              border: Border.all(color: tokens.border),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 8),
          Text(entry.value),
        ]),
      )).toList(),
      onChanged: (next) {
        if (next != null) onChanged(next);
      },
    );
  }

  Future<void> _reorder(
    List<HomeMenu> items,
    int oldIndex,
    int newIndex,
  ) async {
    if (newIndex > oldIndex) newIndex--;
    final reordered = [...items];
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    final normalized = [
      for (var i = 0; i < reordered.length; i++)
        HomeMenu(
          id: reordered[i].id,
          title: reordered[i].title,
          iconKey: reordered[i].iconKey,
          badgeColor: reordered[i].badgeColor,
          iconColor: reordered[i].iconColor,
          target: reordered[i].target,
          order: i,
          enabled: reordered[i].enabled,
          imageUrl: reordered[i].imageUrl,
          startAt: reordered[i].startAt,
          endAt: reordered[i].endAt,
        ),
    ];
    try {
      await _persist(normalized);
    } catch (_) {}
  }

  Future<void> _toggle(
    HomeMenu menu,
    List<HomeMenu> items,
    bool enabled,
  ) async {
    final updated = items.map((item) => item.id == menu.id
        ? HomeMenu(
            id: item.id,
            title: item.title,
            iconKey: item.iconKey,
            badgeColor: item.badgeColor,
            iconColor: item.iconColor,
            target: item.target,
            order: item.order,
            enabled: enabled,
            imageUrl: item.imageUrl,
            startAt: item.startAt,
            endAt: item.endAt,
          )
        : item).toList();
    try {
      await _persist(updated);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _menus.orderBy('order').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Menu layanan tidak dapat dimuat: ${snapshot.error}'),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = <HomeMenu>[];
        for (final doc in snapshot.data?.docs ?? const []) {
          try {
            items.add(HomeMenu.fromMap({...doc.data(), 'id': doc.id}, documentId: doc.id));
          } on FormatException {
            // Data rusak dilewati tanpa memutus pengelolaan menu lain.
          }
        }
        if (items.isEmpty) items.addAll(HomeMenuDefaults.build());
        items.sort((a, b) {
          final byOrder = a.order.compareTo(b.order);
          return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
        });

        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Menu Layanan',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Tambah, ubah, urutkan, dan sembunyikan layanan Beranda. Perubahan tersimpan ke katalog menu.',
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _editMenu(current: items),
                  icon: const Icon(Icons.add),
                  label: const Text('Tambah menu'),
                ),
              ]),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_error!, style: const TextStyle(color: Colors.red)),
                  ),
                ),
              if (_busy) const LinearProgressIndicator(),
              const SizedBox(height: 14),
              Expanded(
                child: Card(
                  child: ReorderableListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: items.length,
                    onReorder: _busy
                        ? (_, __) {}
                        : (oldIndex, newIndex) =>
                            _reorder(items, oldIndex, newIndex),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return ListTile(
                        key: ValueKey(item.id),
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: item.badgeColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: item.imageUrl != null &&
                                  item.imageUrl!.startsWith('https://')
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.network(
                                    item.imageUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Icon(
                                      HomeMenuIconRegistry.resolve(item.iconKey),
                                      color: item.iconColor,
                                    ),
                                  ),
                                )
                              : Icon(
                                  HomeMenuIconRegistry.resolve(item.iconKey),
                                  color: item.iconColor,
                                ),
                        ),
                        title: Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${item.id} • ${item.target} • ${item.enabled ? 'Tampil' : 'Tersembunyi'}',
                        ),
                        trailing: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Switch(
                              value: item.enabled,
                              onChanged: _busy
                                  ? null
                                  : (value) => _toggle(item, items, value),
                            ),
                            IconButton(
                              tooltip: 'Ubah menu',
                              onPressed: _busy
                                  ? null
                                  : () => _editMenu(
                                        existing: item,
                                        current: items,
                                      ),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
