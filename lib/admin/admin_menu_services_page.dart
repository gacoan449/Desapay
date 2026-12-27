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
  String _searchQuery = '';
  String _categoryFilter = 'Semua';
  String _sortMode = 'Urutan';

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
        if (menu.highlight != null) 'highlight': menu.highlight,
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
    String? highlight = existing?.highlight;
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
                      DropdownButtonFormField<String?>(
                        value: highlight,
                        decoration: const InputDecoration(labelText: 'Label highlight di aplikasi'),
                        items: const [
                          DropdownMenuItem<String?>(value: null, child: Text('Tanpa label')),
                          DropdownMenuItem<String?>(value: 'HOT', child: Text('HOT')),
                          DropdownMenuItem<String?>(value: 'BARU', child: Text('BARU')),
                          DropdownMenuItem<String?>(value: 'PROMO', child: Text('PROMO')),
                        ],
                        onChanged: (value) => setDialogState(() => highlight = value),
                      ),
                      const SizedBox(height: 8),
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
                    highlight: highlight,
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
          highlight: reordered[i].highlight,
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
            highlight: item.highlight,
            startAt: item.startAt,
            endAt: item.endAt,
          )
        : item).toList();
    try {
      await _persist(updated);
    } catch (_) {}
  }

  String _category(HomeMenu item) =>
      item.target.startsWith('screen:belanjaku')
          ? 'Belanjaku'
          : item.target.startsWith('ppob:')
              ? 'PPOB'
              : 'Layanan';

  Widget _metricCard(String label, String value, String detail, IconData icon,
      Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [
            BoxShadow(color: Color(0x080F172A), blurRadius: 14, offset: Offset(0, 5)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const Spacer(),
              Icon(Icons.more_horiz, color: Colors.blueGrey.shade300),
            ]),
            const SizedBox(height: 14),
            Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
            const SizedBox(height: 3),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF334155))),
            const SizedBox(height: 3),
            Text(detail, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
          ],
        ),
      ),
    );
  }

  Widget _tag(String label, Color background, Color foreground) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: foreground.withOpacity(0.12)),
    ),
    child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: foreground)),
  );

  Widget _mobilePreview(List<HomeMenu> items) {
    final visible = items.where((item) => item.enabled).toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return Container(
      width: 300,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.smartphone_rounded, color: Color(0xFF155EEF)),
            const SizedBox(width: 8),
            const Expanded(child: Text('Live mobile preview', style: TextStyle(fontWeight: FontWeight.w900))),
            _tag('LIVE', const Color(0xFFDCFCE7), const Color(0xFF15803D)),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFCBD5E1), width: 5),
            ),
            child: Column(
              children: [
                Container(
                  height: 10,
                  width: 70,
                  decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(10)),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFF155EEF), borderRadius: BorderRadius.circular(14)),
                  child: const Text('DesaPay', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: visible.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 5, childAspectRatio: 0.9,
                  ),
                  itemBuilder: (context, index) {
                    final item = visible[index];
                    return Column(children: [
                      Stack(clipBehavior: Clip.none, children: [
                        Container(
                          width: 40, height: 40,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [item.badgeColor, Color.lerp(item.badgeColor, item.iconColor, 0.14)!]),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [BoxShadow(color: item.iconColor.withOpacity(0.12), blurRadius: 7, offset: const Offset(0, 3))],
                          ),
                          child: item.imageUrl != null && item.imageUrl!.startsWith('https://')
                              ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(item.imageUrl!, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Icon(HomeMenuIconRegistry.resolve(item.iconKey), color: item.iconColor, size: 20)))
                              : Icon(HomeMenuIconRegistry.resolve(item.iconKey), color: item.iconColor, size: 20),
                        ),
                        if (item.highlight != null)
                          Positioned(right: -8, top: -5, child: _tag(item.highlight!, const Color(0xFFFFE4E6), const Color(0xFFBE123C))),
                      ]),
                      const SizedBox(height: 5),
                      Text(item.title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700)),
                    ]);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text('${visible.length} menu tampil • mengikuti data Firestore', textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _menus.orderBy('order').limit(100).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Menu layanan tidak dapat dimuat: ${snapshot.error}'));
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = <HomeMenu>[];
        for (final doc in snapshot.data?.docs ?? const []) {
          try {
            items.add(HomeMenu.fromMap({...doc.data(), 'id': doc.id}, documentId: doc.id));
          } on FormatException {
            // Lewati data tidak valid agar katalog lain tetap dapat dikelola.
          }
        }
        if (items.isEmpty) items.addAll(HomeMenuDefaults.build());
        items.sort((a, b) => a.order.compareTo(b.order));
        final active = items.where((item) => item.enabled).length;
        final hidden = items.length - active;
        final ppob = items.where((item) => item.target.startsWith('ppob:')).length;
        final query = _searchQuery.trim().toLowerCase();
        final filtered = items.where((item) {
          final matchesQuery = query.isEmpty ||
              item.title.toLowerCase().contains(query) ||
              item.id.toLowerCase().contains(query) ||
              item.target.toLowerCase().contains(query);
          final matchesCategory = _categoryFilter == 'Semua' ||
              (_categoryFilter == 'Nonaktif' && !item.enabled) ||
              (_categoryFilter == 'Aktif' && item.enabled) ||
              (_categoryFilter == 'PPOB' && _category(item) == 'PPOB') ||
              (_categoryFilter == 'Belanjaku' && _category(item) == 'Belanjaku');
          return matchesQuery && matchesCategory;
        }).toList();
        if (_sortMode == 'Nama A–Z') {
          filtered.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        } else if (_sortMode == 'Kategori') {
          filtered.sort((a, b) => _category(a).compareTo(_category(b)));
        } else {
          filtered.sort((a, b) => a.order.compareTo(b.order));
        }

        final width = MediaQuery.sizeOf(context).width;
        final preview = _mobilePreview(items);
        final list = Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                const Expanded(child: Text('Katalog layanan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
                _tag('${filtered.length} hasil', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
              ]),
            ),
            const Divider(height: 1),
            if (filtered.isEmpty)
              const Padding(padding: EdgeInsets.all(28), child: Text('Tidak ada menu yang cocok dengan filter.'))
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: filtered.length,
                onReorder: _busy || _searchQuery.isNotEmpty || _categoryFilter != 'Semua' || _sortMode != 'Urutan'
                    ? (_, __) {}
                    : (oldIndex, newIndex) => _reorder(items, oldIndex, newIndex),
                itemBuilder: (context, index) {
                  final item = filtered[index];
                  final category = _category(item);
                  final categoryColor = category == 'PPOB' ? const Color(0xFF6D28D9) : category == 'Belanjaku' ? const Color(0xFF047857) : const Color(0xFF1D4ED8);
                  return Container(
                    key: ValueKey(item.id),
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: item.enabled ? Colors.white : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFFE8EDF4)),
                    ),
                    child: Row(children: [
                      ReorderableDragStartListener(index: index, child: Icon(Icons.drag_indicator_rounded, color: Colors.blueGrey.shade300)),
                      const SizedBox(width: 8),
                      Container(
                        width: 46, height: 46,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [item.badgeColor, Color.lerp(item.badgeColor, item.iconColor, 0.14)!]),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: item.iconColor.withOpacity(0.12)),
                          boxShadow: [BoxShadow(color: item.iconColor.withOpacity(0.12), blurRadius: 9, offset: const Offset(0, 3))],
                        ),
                        child: item.imageUrl != null && item.imageUrl!.startsWith('https://')
                            ? ClipRRect(borderRadius: BorderRadius.circular(13), child: Image.network(item.imageUrl!, fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Icon(HomeMenuIconRegistry.resolve(item.iconKey), color: item.iconColor)))
                            : Icon(HomeMenuIconRegistry.resolve(item.iconKey), color: item.iconColor),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Flexible(child: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w800, color: item.enabled ? const Color(0xFF0F172A) : const Color(0xFF94A3B8)))),
                            if (item.highlight != null) ...[
                              const SizedBox(width: 7),
                              _tag(item.highlight!, const Color(0xFFFFF1F2), const Color(0xFFBE123C)),
                            ],
                          ]),
                          const SizedBox(height: 6),
                          Wrap(spacing: 5, runSpacing: 4, children: [
                            _tag(category, categoryColor.withOpacity(0.09), categoryColor),
                            _tag(item.target, const Color(0xFFF1F5F9), const Color(0xFF475569)),
                            _tag(item.enabled ? 'TAMPIL' : 'NONAKTIF',
                              item.enabled ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                              item.enabled ? const Color(0xFF15803D) : const Color(0xFF64748B)),
                          ]),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Switch(value: item.enabled, onChanged: _busy ? null : (value) => _toggle(item, items, value)),
                      IconButton(tooltip: 'Ubah menu', onPressed: _busy ? null : () => _editMenu(existing: item, current: items),
                        icon: const Icon(Icons.edit_outlined)),
                    ]),
                  );
                },
              ),
            if (_busy) const LinearProgressIndicator(minHeight: 3),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                const Icon(Icons.info_outline, size: 16, color: Color(0xFF64748B)),
                const SizedBox(width: 7),
                const Expanded(child: Text('Tarik ikon untuk mengubah urutan. Perubahan urutan tersimpan otomatis.',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)))),
                TextButton.icon(onPressed: _busy ? null : () => _persist(items),
                  icon: const Icon(Icons.save_outlined, size: 16), label: const Text('Simpan urutan')),
              ]),
            ),
          ]),
        );

        return Container(
          color: const Color(0xFFF1F5F9),
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Menu Beranda', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                SizedBox(height: 4),
                Text('Command Center • Kelola katalog layanan aplikasi DesaPay', style: TextStyle(color: Color(0xFF64748B), fontSize: 12)),
              ])),
              FilledButton.icon(onPressed: _busy ? null : () => _editMenu(current: items),
                icon: const Icon(Icons.add_rounded), label: const Text('Tambah menu')),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              _metricCard('Total menu', '${items.length}', 'Seluruh katalog', Icons.grid_view_rounded, const Color(0xFF2563EB)),
              const SizedBox(width: 10),
              _metricCard('Menu aktif', '$active', 'Tampil di beranda', Icons.check_circle_outline, const Color(0xFF059669)),
              const SizedBox(width: 10),
              _metricCard('Menu nonaktif', '$hidden', 'Disembunyikan', Icons.visibility_off_outlined, const Color(0xFF64748B)),
              const SizedBox(width: 10),
              _metricCard('Layanan PPOB', '$ppob', 'Target kategori PPOB', Icons.bolt_rounded, const Color(0xFF7C3AED)),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 260, child: TextField(
                onChanged: (value) => setState(() => _searchQuery = value),
                decoration: InputDecoration(
                  hintText: 'Cari nama, ID, atau target...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true, fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                ),
              )),
              SizedBox(width: 160, child: DropdownButtonFormField<String>(
                value: _categoryFilter, decoration: const InputDecoration(labelText: 'Filter'),
                items: const ['Semua','PPOB','Belanjaku','Aktif','Nonaktif'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: (v) => setState(() => _categoryFilter = v ?? 'Semua'),
              )),
              SizedBox(width: 170, child: DropdownButtonFormField<String>(
                value: _sortMode, decoration: const InputDecoration(labelText: 'Urutkan'),
                items: const ['Urutan','Nama A–Z','Kategori'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: (v) => setState(() => _sortMode = v ?? 'Urutan'),
              )),
              if (_searchQuery.isNotEmpty || _categoryFilter != 'Semua' || _sortMode != 'Urutan')
                TextButton.icon(onPressed: () => setState(() { _searchQuery = ''; _categoryFilter = 'Semua'; _sortMode = 'Urutan'; }),
                  icon: const Icon(Icons.filter_alt_off), label: const Text('Reset filter')),
            ]),
            const SizedBox(height: 14),
            if (_error != null)
              Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF1F2), borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFBE123C)))),
            Expanded(
              child: width >= 1280
                  ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: SingleChildScrollView(child: list)),
                      const SizedBox(width: 16),
                      SingleChildScrollView(child: preview),
                    ])
                  : ListView(children: [list, const SizedBox(height: 14), Center(child: preview)]),
            ),
          ]),
        );
      },
    );
  }
}
