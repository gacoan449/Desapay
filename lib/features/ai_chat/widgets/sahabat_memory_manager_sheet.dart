import 'package:flutter/material.dart';
import '../../ai_engine/data/sahabat_memory_client.dart';
import '../../ai_engine/models/sahabat_memory_item.dart';

class SahabatMemoryManagerSheet extends StatefulWidget {
  const SahabatMemoryManagerSheet({super.key, required this.client});
  final SahabatMemoryClient client;

  @override
  State<SahabatMemoryManagerSheet> createState() => _SahabatMemoryManagerSheetState();
}

class _SahabatMemoryManagerSheetState extends State<SahabatMemoryManagerSheet> {
  List<SahabatMemoryItem> _items = const [];
  bool _loading = true;
  String? _error;
  bool _saving = false;
  final List<TextEditingController> _retainedControllers = [];
  final List<ValueNotifier<String>> _retainedCategories = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final items = await widget.client.list();
      if (mounted) setState(() { _items = items; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _error = error.toString().replaceFirst('Bad state: ', ''); _loading = false; });
    }
  }

  Future<void> _edit([SahabatMemoryItem? existing]) async {
    final controller = TextEditingController(text: existing?.content ?? '');
    final category = ValueNotifier<String>(existing?.category ?? 'general');
    _retainedControllers.add(controller);
    _retainedCategories.add(category);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(existing == null ? 'Tambah memori' : 'Ubah memori'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: controller, autofocus: true, minLines: 2, maxLines: 5,
            decoration: const InputDecoration(labelText: 'Hal yang perlu diingat')),
          const SizedBox(height: 12),
          ValueListenableBuilder<String>(valueListenable: category, builder: (context, value, _) =>
            DropdownButtonFormField<String>(value: value, decoration: const InputDecoration(labelText: 'Kategori'),
              items: const [
                DropdownMenuItem(value: 'general', child: Text('Umum')),
                DropdownMenuItem(value: 'preference', child: Text('Preferensi')),
                DropdownMenuItem(value: 'project', child: Text('Proyek')),
              ], onChanged: (next) { if (next != null) category.value = next; })),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Simpan')),
        ],
      ),
    );
    final text = controller.text.trim();
    final selectedCategory = category.value;
    if (saved != true || text.isEmpty || !mounted) return;
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.upsert(SahabatMemoryItem(
        id: existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        content: text, category: selectedCategory,
      ));
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(SahabatMemoryItem item) async {
    setState(() { _saving = true; _error = null; });
    try {
      await widget.client.delete(item.id);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in _retainedControllers) { controller.dispose(); }
    for (final category in _retainedCategories) { category.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Memori Sahabat', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          IconButton(onPressed: _saving ? null : () => _edit(), icon: const Icon(Icons.add_rounded), tooltip: 'Tambah memori'),
        ]),
        const Text('Kelola informasi yang boleh digunakan Sahabat untuk membantu percakapan berikutnya.',
          style: TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 12),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (_loading) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else if (_items.isEmpty) const Padding(padding: EdgeInsets.all(22), child: Center(child: Text('Belum ada memori tersimpan.')))
        else ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .55),
          child: ListView.separated(
          shrinkWrap: true, itemCount: _items.length, separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final item = _items[index];
            return ListTile(contentPadding: EdgeInsets.zero, title: Text(item.content),
              subtitle: Text(item.category), trailing: PopupMenuButton<String>(
                enabled: !_saving, onSelected: (value) => value == 'edit' ? _edit(item) : _delete(item),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Ubah')),
                  PopupMenuItem(value: 'delete', child: Text('Hapus')),
                ],
              ));
          },
        ),
        ),
        if (_saving) const LinearProgressIndicator(),
      ]),
    ),
  );
}
