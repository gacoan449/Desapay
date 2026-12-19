import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Publikasi/rollback dilakukan langsung melalui SECURITY INVOKER SQL RPC.
class LayoutPublishPanel extends StatefulWidget {
  const LayoutPublishPanel({
    super.key,
    required this.pageKey,
    required this.draftVersion,
    required this.hasUnsavedChanges,
    this.onChanged,
  });

  final String pageKey;
  final int draftVersion;
  final bool hasUnsavedChanges;
  final VoidCallback? onChanged;

  @override
  State<LayoutPublishPanel> createState() => _LayoutPublishPanelState();
}

class _LayoutPublishPanelState extends State<LayoutPublishPanel> {
  late Future<Map<String, dynamic>> _state;
  bool _busy = false;

  SupabaseClient get _db => Supabase.instance.client;

  @override
  void initState() {
    super.initState();
    _state = _load();
  }

  @override
  void didUpdateWidget(covariant LayoutPublishPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageKey != widget.pageKey ||
        oldWidget.draftVersion != widget.draftVersion) {
      _state = _load();
    }
  }

  Future<Map<String, dynamic>> _load() async {
    final live = await _db.from('page_layout_live')
        .select('version,published_at,published_by')
        .eq('page_key', widget.pageKey).maybeSingle();
    final history = await _db.from('page_layout_history')
        .select('version,published_at,published_by,note')
        .eq('page_key', widget.pageKey)
        .order('version', ascending: false).limit(20);
    return {
      'liveVersion': live?['version'] ?? 0,
      'history': history,
    };
  }

  Future<void> _refresh() async {
    setState(() => _state = _load());
    await _state;
  }

  void _notice(String value) {
    if (mounted) ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> _publish(int liveVersion) async {
    if (widget.hasUnsavedChanges) {
      _notice('Simpan draft terlebih dahulu sebelum menerbitkan.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Terbitkan layout?'),
        content: Text(
          'Versi live saat ini: v$liveVersion\n'
          'Versi draft yang akan diterbitkan: v${widget.draftVersion}.\n'
          'Setelah diterbitkan, pengguna akan menerima layout baru.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Terbitkan')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _db.rpc('publish_page_layout', params: {
        'p_page_key': widget.pageKey,
        'p_expected_version': widget.draftVersion,
        'p_note': 'Terbit dari Admin Dashboard',
      });
      await _refresh();
      widget.onChanged?.call();
      _notice('Layout berhasil diterbitkan.');
    } catch (error) {
      _notice('Publikasi ditolak atau draft berubah. Muat ulang dan periksa versi: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rollback(int version) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Rollback ke versi v$version?'),
        content: const Text(
          'Rollback membuat versi live baru dengan isi snapshot lama. '
          'Riwayat sebelumnya tidak dihapus.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Rollback')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await _db.rpc('rollback_page_layout', params: {
        'p_page_key': widget.pageKey,
        'p_to_version': version,
      });
      await _refresh();
      widget.onChanged?.call();
      _notice('Rollback selesai sebagai versi live baru.');
    } catch (error) {
      _notice('Rollback gagal: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _state,
    builder: (context, snapshot) {
      final data = snapshot.data;
      final liveVersion = (data?['liveVersion'] as num?)?.toInt() ?? 0;
      final history = (data?['history'] as List?) ?? const [];
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Terbit & riwayat versi',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Live: v$liveVersion  •  Draft: v${widget.draftVersion}'),
              if (widget.hasUnsavedChanges)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Ada perubahan yang belum disimpan. Simpan draft sebelum terbit.',
                      style: TextStyle(color: Colors.deepOrange)),
                ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _busy || snapshot.connectionState == ConnectionState.waiting ||
                    widget.hasUnsavedChanges || widget.draftVersion < 1
                    ? null : () => _publish(liveVersion),
                icon: const Icon(Icons.publish),
                label: Text(_busy ? 'Memproses...' : 'Terbitkan'),
              ),
              const Divider(height: 24),
              Row(children: [
                const Expanded(child: Text('Riwayat versi', style: TextStyle(fontWeight: FontWeight.w700))),
                IconButton(onPressed: _busy ? null : _refresh,
                    tooltip: 'Muat ulang riwayat', icon: const Icon(Icons.refresh)),
              ]),
              if (snapshot.hasError)
                Text('Riwayat tidak dapat dimuat: ${snapshot.error}'),
              if (snapshot.connectionState == ConnectionState.waiting)
                const LinearProgressIndicator(),
              if (data != null && history.isEmpty)
                const Text('Belum ada versi yang diterbitkan.'),
              for (final row in history)
                if (row is Map)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Versi v${row['version']}'),
                    subtitle: Text(
                      '${row['note'] ?? 'Tanpa catatan'} • ${row['published_at'] ?? ''}',
                    ),
                    trailing: TextButton(
                      onPressed: _busy ? null : () => _rollback((row['version'] as num).toInt()),
                      child: const Text('Rollback'),
                    ),
                  ),
            ],
          ),
        ),
      );
    },
  );
}
