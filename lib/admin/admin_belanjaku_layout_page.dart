import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../screens/belanjaku/belanjaku_home_screen.dart';
import 'layout_publish_panel.dart';

/// F7-1/2 builder for the Belanjaku storefront only.
/// Drafts are isolated in Supabase and are not published to the live storefront.
class AdminBelanjakuLayoutPage extends StatefulWidget {
  const AdminBelanjakuLayoutPage({super.key});

  @override
  State<AdminBelanjakuLayoutPage> createState() => _AdminBelanjakuLayoutPageState();
}

class _AdminBelanjakuLayoutPageState extends State<AdminBelanjakuLayoutPage> {
  static const _pageKey = 'belanjaku';
  static const _defaultSections = <String>['banner', 'categories', 'vouchers', 'products'];
  final _title = TextEditingController(text: 'Belanja mudah langsung di aplikasi');
  final _subtitle = TextEditingController(
    text: 'Sayur segar, frozen food, sembako, dan kebutuhan rumah tangga lainnya.',
  );
  final _primary = TextEditingController(text: '#0756D8');
  final _accent = TextEditingController(text: '#0798EA');
  List<String> _sections = List.of(_defaultSections);
  Set<String> _enabled = Set.of(_defaultSections);
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  int _version = 0;
  String? _loadError;

  SupabaseClient get _db => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _primary.dispose();
    _accent.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    try {
      final row = await _db
          .from('page_layout_drafts')
          .select('config,version')
          .eq('page_key', _pageKey)
          .maybeSingle();
      final raw = row?['config'];
      final storedVersion = row?['version'];
      if (storedVersion is num && storedVersion > 0) {
        _version = storedVersion.toInt();
      }
      if (raw is Map) {
        final config = Map<String, dynamic>.from(raw);
        _title.text = config['bannerTitle'] is String
            ? config['bannerTitle'] as String
            : _title.text;
        _subtitle.text = config['bannerSubtitle'] is String
            ? config['bannerSubtitle'] as String
            : _subtitle.text;
        _primary.text = config['primaryColor'] is String
            ? config['primaryColor'] as String
            : _primary.text;
        _accent.text = config['accentColor'] is String
            ? config['accentColor'] as String
            : _accent.text;
        final stored = (config['sections'] as List?)?.whereType<String>().toList();
        if (stored != null) {
          _sections = [
            ...stored.where(_defaultSections.contains).toSet(),
            ..._defaultSections.where((item) => !stored.contains(item)),
          ];
        }
        final enabled = (config['enabledSections'] as List?)?.whereType<String>();
        if (enabled != null) _enabled = enabled.toSet().intersection(_defaultSections.toSet());
      }
    } catch (error) {
      _loadError = 'Draft Belanjaku belum dapat dimuat: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyConfig(Map<String, dynamic> config) {
    _title.text = config['bannerTitle'] is String ? config['bannerTitle'] as String : 'Belanja mudah langsung di aplikasi';
    _subtitle.text = config['bannerSubtitle'] is String ? config['bannerSubtitle'] as String : 'Sayur segar, frozen food, sembako, dan kebutuhan rumah tangga lainnya.';
    _primary.text = config['primaryColor'] is String ? config['primaryColor'] as String : '#0756D8';
    _accent.text = config['accentColor'] is String ? config['accentColor'] as String : '#0798EA';
    final stored = (config['sections'] as List?)?.whereType<String>().toList() ?? _defaultSections;
    _sections = [
      ...stored.where(_defaultSections.contains).toSet(),
      ..._defaultSections.where((item) => !stored.contains(item)),
    ];
    final enabled = (config['enabledSections'] as List?)?.whereType<String>();
    _enabled = enabled == null
        ? Set<String>.of(_defaultSections)
        : enabled.toSet().intersection(_defaultSections.toSet());
  }

  Future<void> _reloadFromLive() async {
    if (_saving) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Buang perubahan draft?'),
          content: const Text('Memuat ulang layout live akan mengganti perubahan yang belum disimpan.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Muat ulang')),
          ],
        ),
      );
      if (discard != true) return;
    }
    setState(() { _saving = true; _loadError = null; });
    try {
      final row = await _db.from('page_layout_live')
          .select('config,version').eq('page_key', _pageKey).maybeSingle();
      final raw = row?['config'];
      if (raw is! Map) {
        _notice('Belum ada layout Belanjaku yang diterbitkan.');
        return;
      }
      _applyConfig(Map<String, dynamic>.from(raw));
      _dirty = false;
      _notice('Layout live Belanjaku v${row?['version'] ?? '-'} dimuat ulang ke editor.');
    } catch (error) {
      _loadError = 'Gagal memuat layout live Belanjaku: $error';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _resetToDefault() {
    setState(() {
      _applyConfig({
        'bannerTitle': 'Belanja mudah langsung di aplikasi',
        'bannerSubtitle': 'Sayur segar, frozen food, sembako, dan kebutuhan rumah tangga lainnya.',
        'primaryColor': '#0756D8',
        'accentColor': '#0798EA',
        'sections': _defaultSections,
        'enabledSections': _defaultSections,
      });
      _dirty = true;
    });
  }

  Color? _parseColor(String value) {
    final hex = value.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
    return Color(int.parse('FF$hex', radix: 16));
  }

  Map<String, dynamic> get _config => {
        'bannerTitle': _title.text.trim(),
        'bannerSubtitle': _subtitle.text.trim(),
        'primaryColor': _primary.text.trim().toUpperCase(),
        'accentColor': _accent.text.trim().toUpperCase(),
        'sections': _sections,
        'enabledSections': _enabled.toList()..sort(),
      };

  Future<void> _saveDraft() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _notice('Sesi Firebase tidak ditemukan. Silakan masuk kembali.');
      return;
    }
    if (_title.text.trim().isEmpty || _subtitle.text.trim().isEmpty ||
        _parseColor(_primary.text) == null || _parseColor(_accent.text) == null) {
      _notice('Judul/deskripsi wajib diisi dan warna harus HEX 6 digit.');
      return;
    }
    setState(() => _saving = true);
    try {
      await _db.from('page_layout_drafts').upsert({
        'page_key': _pageKey,
        'config': _config,
        'version': _version + 1,
        'updated_by': user.uid,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'page_key');
      _version++;
      _dirty = false;
      _notice('Draft Belanjaku v$_version tersimpan di Supabase. Belum dipublikasikan.');
    } catch (error) {
      _notice('Gagal menyimpan draft: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _label(String key) => switch (key) {
        'banner' => 'Banner utama',
        'categories' => 'Kategori',
        'vouchers' => 'Voucher spesial',
        _ => 'Produk pilihan',
      };

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex--;
      final moved = _sections.removeAt(oldIndex);
      _sections.insert(newIndex, moved);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final previewConfig = _config;
    final width = MediaQuery.sizeOf(context).width;
    final editor = _buildEditor();
    final preview = _buildPreview(previewConfig);
    if (width < 1050) {
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [editor, const SizedBox(height: 18), preview],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 6, child: editor),
          const SizedBox(width: 18),
          Expanded(flex: 5, child: preview),
        ],
      ),
    );
  }

  Widget _buildEditor() => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Expanded(child: Text('Builder Belanjaku', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
                TextButton.icon(
                  onPressed: _saving ? null : _resetToDefault,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Reset ke default'),
                ),
                TextButton.icon(
                  onPressed: _saving ? null : _reloadFromLive,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Muat ulang dari live'),
                ),
                FilledButton.icon(
                  onPressed: _saving ? null : _saveDraft,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_saving ? 'Menyimpan' : 'Simpan draft'),
                ),
              ]),
              const SizedBox(height: 6),
              const Text('Atur etalase Belanjaku. Draft tersimpan di Supabase dan tidak mengubah halaman live.',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              if (_loadError != null) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_loadError!, style: const TextStyle(color: Colors.red)),
              ),
              LayoutPublishPanel(pageKey: _pageKey, draftVersion: _version, hasUnsavedChanges: _dirty),
              const Divider(height: 24),
              TextField(controller: _title, onChanged: (_) => setState(() => _dirty = true), decoration: const InputDecoration(labelText: 'Judul banner')),
              const SizedBox(height: 10),
              TextField(controller: _subtitle, onChanged: (_) => setState(() => _dirty = true), maxLines: 2, decoration: const InputDecoration(labelText: 'Deskripsi banner')),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: _primary, onChanged: (_) => setState(() => _dirty = true),
                    decoration: const InputDecoration(labelText: 'Warna utama HEX'))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _accent, onChanged: (_) => setState(() => _dirty = true),
                    decoration: const InputDecoration(labelText: 'Warna aksen HEX'))),
              ]),
              const SizedBox(height: 14),
              const Text('Urutan dan visibilitas bagian', style: TextStyle(fontWeight: FontWeight.w800)),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: _sections.length,
                onReorder: _reorder,
                itemBuilder: (context, index) {
                  final key = _sections[index];
                  return ListTile(
                    key: ValueKey(key),
                    contentPadding: EdgeInsets.zero,
                    leading: ReorderableDragStartListener(index: index, child: const Icon(Icons.drag_indicator)),
                    title: Text(_label(key)),
                    trailing: Switch(
                      value: _enabled.contains(key),
                      onChanged: (value) => setState(() {
                        if (value) {
                          _dirty = true;
                          _enabled.add(key);
                        } else {
                          _dirty = true;
                          _enabled.remove(key);
                        }
                      }),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );

  Widget _buildPreview(Map<String, dynamic> config) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              const Text('Pratinjau etalase pengguna', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Widget Belanjaku asli; interaksi dinonaktifkan selama pratinjau.',
                  style: TextStyle(fontSize: 11, color: Colors.black54)),
              const SizedBox(height: 12),
              Container(
                width: 390,
                height: 700,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(30)),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(23),
                  child: IgnorePointer(
                    child: BelanjakuHomeScreen(previewLayout: config),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
