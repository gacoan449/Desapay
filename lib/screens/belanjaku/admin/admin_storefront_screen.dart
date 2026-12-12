import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class BelanjakuAdminStorefrontScreen extends StatelessWidget {
  const BelanjakuAdminStorefrontScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Atur Tampilan Belanjaku')),
        body: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          future: FirebaseFirestore.instance
              .collection('settings')
              .doc('belanjaku')
              .get(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Pengaturan tampilan gagal dimuat.'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final settings = snapshot.data!.data() ?? <String, dynamic>{};
            final layout = Map<String, dynamic>.from(
              settings['homeLayout'] as Map? ?? const {},
            );
            return _StorefrontEditor(layout: layout);
          },
        ),
      );
}

class _StorefrontEditor extends StatefulWidget {
  const _StorefrontEditor({required this.layout});
  final Map<String, dynamic> layout;

  @override
  State<_StorefrontEditor> createState() => _StorefrontEditorState();
}

class _StorefrontEditorState extends State<_StorefrontEditor> {
  late final TextEditingController _title;
  late final TextEditingController _subtitle;
  late final TextEditingController _primaryColor;
  late final TextEditingController _accentColor;
  late List<String> _sections;
  late Set<String> _enabledSections;
  bool _saving = false;

  static const _allSections = <String>[
    'banner',
    'categories',
    'vouchers',
    'products',
  ];

  @override
  void initState() {
    super.initState();
    final layout = widget.layout;
    _title = TextEditingController(
      text: layout['bannerTitle'] as String? ?? 'Belanja mudah langsung di aplikasi',
    );
    _subtitle = TextEditingController(
      text: layout['bannerSubtitle'] as String? ??
          'Sayur segar, frozen food, sembako, dan kebutuhan rumah tangga lainnya.',
    );
    _primaryColor = TextEditingController(
      text: layout['primaryColor'] as String? ?? '#0756D8',
    );
    _accentColor = TextEditingController(
      text: layout['accentColor'] as String? ?? '#0798EA',
    );
    final stored = (layout['sections'] as List?)?.whereType<String>().toList();
    _sections = [
      ...?stored?.where(_allSections.contains),
      ..._allSections.where((section) => !(stored ?? []).contains(section)),
    ];
    _enabledSections =
        (layout['enabledSections'] as List?)?.whereType<String>().toSet() ??
            _allSections.toSet();
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _primaryColor.dispose();
    _accentColor.dispose();
    super.dispose();
  }

  Color? _parseColor(String input) {
    final value = input.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(value)) return null;
    return Color(int.parse('FF$value', radix: 16));
  }

  String _label(String section) => switch (section) {
        'banner' => 'Banner utama',
        'categories' => 'Kategori',
        'vouchers' => 'Voucher spesial',
        _ => 'Produk pilihan',
      };

  Future<void> _save() async {
    final primary = _parseColor(_primaryColor.text);
    final accent = _parseColor(_accentColor.text);
    if (primary == null || accent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Warna harus berupa kode HEX, contoh #0756D8.')),
      );
      return;
    }
    if (_title.text.trim().isEmpty || _subtitle.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Judul dan deskripsi banner wajib diisi.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('settings')
          .doc('belanjaku')
          .set({
        'homeLayout': {
          'bannerTitle': _title.text.trim(),
          'bannerSubtitle': _subtitle.text.trim(),
          'primaryColor': _primaryColor.text.trim().toUpperCase(),
          'accentColor': _accentColor.text.trim().toUpperCase(),
          'sections': _sections,
          'enabledSections': _enabledSections.toList(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tampilan Belanjaku berhasil diperbarui.')),
        );
      }
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Pengaturan gagal disimpan.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Identitas toko',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: const InputDecoration(
              labelText: 'Judul banner',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _subtitle,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Deskripsi banner',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _primaryColor,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Warna utama',
                    hintText: '#0756D8',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _accentColor,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Warna aksen',
                    hintText: '#0798EA',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 72,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                colors: [
                  _parseColor(_primaryColor.text) ?? const Color(0xFF0756D8),
                  _parseColor(_accentColor.text) ?? const Color(0xFF0798EA),
                ],
              ),
            ),
            child: const Text(
              'Pratinjau warna',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Susunan halaman',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const Text(
            'Aktifkan blok dan atur urutannya. Perubahan langsung tampil di Belanjaku.',
            style: TextStyle(color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 8),
          ...List.generate(_sections.length, (index) {
            final section = _sections[index];
            return Card(
              child: ListTile(
                leading: const Icon(Icons.drag_handle),
                title: Text(_label(section)),
                subtitle: Text('Urutan ${index + 1}'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: _enabledSections.contains(section),
                      onChanged: (value) => setState(() {
                        if (value) {
                          _enabledSections.add(section);
                        } else {
                          _enabledSections.remove(section);
                        }
                      }),
                    ),
                    IconButton(
                      tooltip: 'Naikkan',
                      onPressed: index == 0
                          ? null
                          : () => setState(() {
                                final item = _sections.removeAt(index);
                                _sections.insert(index - 1, item);
                              }),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                    IconButton(
                      tooltip: 'Turunkan',
                      onPressed: index == _sections.length - 1
                          ? null
                          : () => setState(() {
                                final item = _sections.removeAt(index);
                                _sections.insert(index + 1, item);
                              }),
                      icon: const Icon(Icons.arrow_downward),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.publish_outlined),
            label: Text(_saving ? 'Menyimpan...' : 'Simpan & publikasikan'),
          ),
        ],
      );
}
