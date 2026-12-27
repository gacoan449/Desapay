import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../core/errors/user_facing_error.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/home/models/home_block.dart';
import '../screens/home/home_screen.dart';
import 'layout_publish_panel.dart';

/// F7-1/2 editor draft beranda. Tidak melakukan publish ke pengguna.
class AdminHomeLayoutPage extends StatefulWidget {
  const AdminHomeLayoutPage({super.key});

  @override
  State<AdminHomeLayoutPage> createState() => _AdminHomeLayoutPageState();
}

class _AdminHomeLayoutPageState extends State<AdminHomeLayoutPage> {
  static const _pageKey = 'home';
  HomeLayout _layout = HomeLayout.defaultLayout();
  bool _loading = true;
  bool _saving = false;
  int _draftVersion = 0;
  bool _dirty = false;
  String _audience = 'all';
  String _memberLevel = 'Gold';
  String? _loadError;

  SupabaseClient get _db => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  Future<void> _loadDraft() async {
    try {
      final row = await _db
          .from('page_layout_drafts')
          .select('config,version')
          .eq('page_key', _pageKey)
          .maybeSingle();
      final storedVersion = row?['version'];
      if (storedVersion is num && storedVersion > 0) _draftVersion = storedVersion.toInt();
      if (row != null && row['config'] is Map) {
        final raw = Map<String, dynamic>.from(row['config'] as Map);
        final parsed = HomeLayout.fromMap(raw);
        if (parsed.blocks.isNotEmpty) _layout = parsed;
      }
    } catch (error) {
      _loadError = 'Draft belum dapat dimuat. ' + UserFacingError.message(error, fallback: 'Silakan coba lagi beberapa saat.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveDraft() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _notice('Sesi Firebase tidak ditemukan. Silakan masuk kembali.');
      return;
    }
    setState(() => _saving = true);
    try {
      final now = DateTime.now().toUtc();
      await _db.from('page_layout_drafts').upsert({
        'page_key': _pageKey,
        'config': _layout.toMap(),
        'version': _draftVersion + 1,
        'updated_by': user.uid,
        'updated_at': now.toIso8601String(),
      }, onConflict: 'page_key');
      _draftVersion++;
      _dirty = false;
      _notice('Draft Beranda v$_draftVersion berhasil disimpan. Belum dipublikasikan.');
    } catch (error) {
      _notice('Gagal menyimpan draft: ' + error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _title(HomeBlock block) {
    final configured = (block.config['title'] ?? '').toString().trim();
    if (configured.isNotEmpty) return configured;
    return block.type.split('_').map((part) {
      if (part.isEmpty) return part;
      return part[0].toUpperCase() + part.substring(1);
    }).join(' ');
  }

  void _replace(HomeBlock original, HomeBlock replacement) {
    final blocks = _layout.blocks
        .map((block) => block.id == original.id ? replacement : block)
        .toList(growable: false);
    setState(() { _dirty = true; _layout = HomeLayout(
      version: _layout.version + 1,
      blocks: blocks,
    ); });
  }

  void _reorder(int oldIndex, int newIndex) {
    final blocks = [..._layout.blocks];
    if (newIndex > oldIndex) newIndex--;
    final moved = blocks.removeAt(oldIndex);
    blocks.insert(newIndex, moved);
    setState(() { _dirty = true; _layout = HomeLayout(
      version: _layout.version + 1,
      blocks: [
        for (var index = 0; index < blocks.length; index++)
          HomeBlock(
            id: blocks[index].id,
            type: blocks[index].type,
            enabled: blocks[index].enabled,
            order: (index + 1) * 10,
            config: blocks[index].config,
            audience: blocks[index].audience,
            startAt: blocks[index].startAt,
            endAt: blocks[index].endAt,
          ),
      ],
    ); });
  }

  Future<void> _edit(HomeBlock block) async {
    final title = TextEditingController(text: (block.config['title'] ?? '').toString());
    final columns = TextEditingController(text: (block.config['columns'] ?? 4).toString());
    final spacing = TextEditingController(text: (block.config['spacing'] ?? 0).toString());
    final radius = TextEditingController(text: (block.config['radius'] ?? 0).toString());
    final background = TextEditingController(text: (block.config['backgroundColor'] ?? '').toString());
    final levels = TextEditingController();
    final rawAudience = block.audience;
    var segment = rawAudience is String
        ? rawAudience
        : rawAudience is Map
            ? (rawAudience['segment'] ?? 'all').toString()
            : 'all';
    if (rawAudience is Map && rawAudience['levels'] is List) {
      levels.text = (rawAudience['levels'] as List).join(',');
    }
    var startAt = block.startAt;
    var endAt = block.endAt;

    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('Atur ' + _title(block)),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: title, decoration: const InputDecoration(labelText: 'Judul blok')),
                    if (block.type == 'menu_grid')
                      TextField(controller: columns, keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Kolom (1–6)')),
                    TextField(controller: spacing, keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Jarak (0–48)')),
                    TextField(controller: radius, keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Radius (0–48)')),
                    TextField(controller: background,
                      decoration: const InputDecoration(labelText: 'Warna latar HEX, contoh #FFFFFF')),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: segment,
                      decoration: const InputDecoration(labelText: 'Target pengguna'),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('Semua pengguna')),
                        DropdownMenuItem(value: 'new_user', child: Text('Pengguna baru')),
                        DropdownMenuItem(value: 'kyc_pending', child: Text('KYC menunggu')),
                        DropdownMenuItem(value: 'member_level', child: Text('Level member')),
                      ],
                      onChanged: (value) => setDialogState(() => segment = value ?? 'all'),
                    ),
                    if (segment == 'member_level')
                      TextField(controller: levels,
                        decoration: const InputDecoration(labelText: 'Level member, pisahkan koma')),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Mulai tayang'),
                      subtitle: Text(startAt?.toLocal().toString().split('.').first ?? 'Tidak dijadwalkan'),
                      trailing: IconButton(
                        icon: const Icon(Icons.calendar_month),
                        onPressed: () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: startAt ?? DateTime.now(),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (date != null) setDialogState(() => startAt = date);
                        },
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Akhir tayang'),
                      subtitle: Text(endAt?.toLocal().toString().split('.').first ?? 'Tidak dijadwalkan'),
                      trailing: IconButton(
                        icon: const Icon(Icons.event_available),
                        onPressed: () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: endAt ?? DateTime.now().add(const Duration(days: 7)),
                            firstDate: DateTime(2020),
                            lastDate: DateTime(2100),
                          );
                          if (date != null) {
                            setDialogState(() => endAt = DateTime(date.year, date.month, date.day, 23, 59, 59));
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
              FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Terapkan')),
            ],
          ),
        ),
      );
      if (accepted != true) return;

      final columnCount = int.tryParse(columns.text) ?? 4;
      final gap = int.tryParse(spacing.text) ?? 0;
      final corner = int.tryParse(radius.text) ?? 0;
      final color = background.text.trim();
      final validColor = color.isEmpty ||
          RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(color);
      if (columnCount < 1 || columnCount > 6 || gap < 0 || gap > 48 ||
          corner < 0 || corner > 48 || !validColor ||
          (startAt != null && endAt != null && !endAt!.isAfter(startAt!))) {
        _notice('Nilai kolom, jarak, radius, warna, atau jadwal tidak valid.');
        return;
      }

      final config = <String, dynamic>{
        ...block.config,
        'title': title.text.trim(),
        'columns': columnCount,
        'spacing': gap,
        'radius': corner,
        'backgroundColor': color.isEmpty ? null : color,
      };
      final audience = segment == 'member_level'
          ? <String, dynamic>{
              'segment': segment,
              'levels': levels.text.split(',').map((value) => value.trim())
                  .where((value) => value.isNotEmpty).toList(),
            }
          : segment;
      _replace(block, HomeBlock(
        id: block.id,
        type: block.type,
        enabled: block.enabled,
        order: block.order,
        config: config,
        audience: audience,
        startAt: startAt,
        endAt: endAt,
      ));
    } finally {
      title.dispose();
      columns.dispose();
      spacing.dispose();
      radius.dispose();
      background.dispose();
      levels.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final width = MediaQuery.sizeOf(context).width;
    final editor = _editor();
    final preview = _preview();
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

  Widget _editor() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Expanded(child: Text('Builder Beranda', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
            TextButton.icon(
              onPressed: () => setState(() { _layout = HomeLayout.defaultLayout(); _dirty = true; }),
              icon: const Icon(Icons.restart_alt),
              label: const Text('Reset'),
            ),
            FilledButton.icon(
              onPressed: _saving ? null : _saveDraft,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Menyimpan' : 'Simpan draft'),
            ),
          ]),
          const SizedBox(height: 6),
          const Text(
            'F7-1: urutkan blok, aktif/nonaktif, judul, tata letak, segmen, dan jadwal. Draft tersimpan di Supabase; belum mengubah halaman live.',
            style: TextStyle(color: Colors.black54, fontSize: 12),
          ),
          if (_loadError != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_loadError!, style: const TextStyle(color: Colors.red)),
          ),
          LayoutPublishPanel(pageKey: _pageKey, draftVersion: _draftVersion, hasUnsavedChanges: _dirty),
          const Divider(height: 24),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: _layout.blocks.length,
            onReorder: _reorder,
            itemBuilder: (context, index) {
              final block = _layout.blocks[index];
              return ListTile(
                key: ValueKey(block.id),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: ReorderableDragStartListener(
                  index: index,
                  child: const Icon(Icons.drag_indicator),
                ),
                title: Text(_title(block), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(block.type + ' • ' + (block.enabled ? 'Aktif' : 'Disembunyikan')),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: block.enabled,
                      onChanged: (value) => _replace(block, HomeBlock(
                        id: block.id,
                        type: block.type,
                        enabled: value,
                        order: block.order,
                        config: block.config,
                        audience: block.audience,
                        startAt: block.startAt,
                        endAt: block.endAt,
                      )),
                    ),
                    IconButton(
                      tooltip: 'Atur blok',
                      onPressed: () => _edit(block),
                      icon: const Icon(Icons.tune),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    ),
  );

  Widget _preview() => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          const Text('Pratinjau aplikasi asli', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Menggunakan HomeScreen dan HomeBlockRenderer yang dipakai pengguna.',
              style: TextStyle(fontSize: 11, color: Colors.black54)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _audience,
            decoration: const InputDecoration(labelText: 'Simulasi segmen'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('Pengguna biasa')),
              DropdownMenuItem(value: 'new_user', child: Text('Pengguna baru')),
              DropdownMenuItem(value: 'kyc_pending', child: Text('KYC menunggu')),
              DropdownMenuItem(value: 'member_level', child: Text('Member level')),
            ],
            onChanged: (value) => setState(() => _audience = value ?? 'all'),
          ),
          if (_audience == 'member_level')
            DropdownButtonFormField<String>(
              value: _memberLevel,
              decoration: const InputDecoration(labelText: 'Level member'),
              items: const ['Silver', 'Gold', 'Platinum']
                  .map((value) => DropdownMenuItem(value: value, child: Text(value)))
                  .toList(),
              onChanged: (value) => setState(() => _memberLevel = value ?? 'Gold'),
            ),
          const SizedBox(height: 12),
          Container(
            width: 390,
            height: 700,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: Colors.black, width: 7),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(23),
              child: IgnorePointer(
                child: HomeScreen(
                  previewMode: true,
                  previewLayout: _layout,
                  previewIsNewUser: _audience == 'new_user',
                  previewIsKycPending: _audience == 'kyc_pending',
                  previewMemberLevel: _audience == 'member_level' ? _memberLevel : 'regular',
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
