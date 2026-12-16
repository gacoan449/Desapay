import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Firestore table with cursor-based paging. It loads one page only; it never
/// downloads the full collection into the browser.
class AdminCursorTable extends StatefulWidget {
  final Query<Map<String, dynamic>> query;
  final Map<String, String> columns;
  final String initialSortField;
  final int pageSize;
  final String? filterField;
  final String title;

  const AdminCursorTable({
    super.key,
    required this.query,
    required this.columns,
    required this.initialSortField,
    this.pageSize = 25,
    this.filterField,
    this.title = 'Data',
  });

  @override
  State<AdminCursorTable> createState() => _AdminCursorTableState();
}

class _AdminCursorTableState extends State<AdminCursorTable> {
  late String _sortField;
  bool _descending = true;
  bool _loading = false;
  bool _hasMore = false;
  String _filterValue = '';
  String _pageSearch = '';
  final TextEditingController _pageSearchController = TextEditingController();
  String? _error;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _rows = [];
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _cursors = [];

  @override
  void dispose() {
    _pageSearchController.dispose();
    super.dispose();
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> get _visibleRows {
    final term = _pageSearch.trim().toLowerCase();
    if (term.isEmpty) return _rows;
    return _rows.where((doc) => widget.columns.keys.any((field) {
      final value = field == '__name__' ? doc.id : doc.data()[field];
      final text = value is Timestamp
          ? value.toDate().toLocal().toString()
          : value?.toString() ?? '';
      return text.toLowerCase().contains(term);
    })).toList();
  }

  @override
  void initState() {
    super.initState();
    _sortField = widget.initialSortField;
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      Query<Map<String, dynamic>> query = widget.query;
      if (widget.filterField != null && _filterValue.trim().isNotEmpty) {
        query = query.where(widget.filterField!, isEqualTo: _filterValue.trim());
      }
      query = query.orderBy(
        _sortField == '__name__' ? FieldPath.documentId() : _sortField,
        descending: _descending,
      ).limit(widget.pageSize);
      if (_cursors.isNotEmpty) query = query.startAfterDocument(_cursors.last);
      final snapshot = await query.get();
      if (!mounted) return;
      setState(() {
        _rows = snapshot.docs;
        _hasMore = snapshot.docs.length == widget.pageSize;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = 'Gagal memuat halaman data: $error'; _loading = false; });
    }
  }

  Future<void> _next() async {
    if (!_hasMore || _rows.isEmpty || _loading) return;
    setState(() => _cursors.add(_rows.last));
    await _load();
  }

  Future<void> _previous() async {
    if (_cursors.isEmpty || _loading) return;
    setState(() => _cursors.removeLast());
    await _load();
  }

  Future<void> _exportCurrentPage() async {
    final headers = widget.columns.values.map(_csv).join(',');
    final lines = <String>[headers];
    for (final row in _visibleRows) {
      lines.add(widget.columns.keys.map((field) {
        final value = field == '__name__' ? row.id : row.data()[field];
        if (value is Timestamp) return _csv(value.toDate().toIso8601String());
        return _csv(value?.toString() ?? '');
      }).join(','));
    }
    final bytes = Uint8List.fromList(utf8.encode('\uFEFF${lines.join('\r\n')}'));
    try {
      await FilePicker.saveFile(
        dialogTitle: 'Ekspor halaman data',
        fileName: '${widget.title.toLowerCase().replaceAll(' ', '_')}_halaman.csv',
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        bytes: bytes,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ekspor gagal: $error')),
      );
    }
  }

  String _csv(String value) => '"${value.replaceAll('"', '""')}"';

  @override
  Widget build(BuildContext context) {
    final visibleRows = _visibleRows;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _pageSearchController,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Cari di halaman ini',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) => setState(() => _pageSearch = value),
                ),
              ),
              DropdownButton<String>(
                value: _sortField,
                items: widget.columns.keys.map((field) => DropdownMenuItem(
                  value: field,
                  child: Text('Urut: ${widget.columns[field]}'),
                )).toList(),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() { _sortField = value; _cursors.clear(); });
                  _load();
                },
              ),
              FilterChip(
                label: Text(_descending ? 'Terbaru dahulu' : 'Terlama dahulu'),
                selected: _descending,
                onSelected: (value) {
                  setState(() { _descending = value; _cursors.clear(); });
                  _load();
                },
              ),
              if (widget.filterField != null)
                SizedBox(
                  width: 230,
                  child: TextField(
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: 'Filter ${widget.filterField}',
                      suffixIcon: IconButton(
                        tooltip: 'Terapkan filter',
                        onPressed: () { _cursors.clear(); _load(); },
                        icon: const Icon(Icons.search),
                      ),
                    ),
                    onChanged: (value) => _filterValue = value,
                    onSubmitted: (_) { _cursors.clear(); _load(); },
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _rows.isEmpty || _loading ? null : _exportCurrentPage,
                icon: const Icon(Icons.download_outlined),
                label: const Text('Ekspor CSV halaman ini'),
              ),
            ],
          ),
        ),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: _rows.isEmpty && !_loading
              ? const Center(child: Text('Tidak ada data pada halaman ini.'))
              : visibleRows.isEmpty && !_loading
                  ? const Center(child: Text('Tidak ada baris yang cocok dengan pencarian halaman ini.'))
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SingleChildScrollView(
                    child: DataTable(
                      columns: widget.columns.values.map((label) => DataColumn(label: Text(label))).toList(),
                      rows: visibleRows.map((doc) => DataRow(
                        cells: widget.columns.keys.map((field) {
                          final value = field == '__name__' ? doc.id : doc.data()[field];
                          final text = value is Timestamp
                              ? value.toDate().toLocal().toString()
                              : value?.toString() ?? '-';
                          return DataCell(SelectableText(text));
                        }).toList(),
                      )).toList(),
                    ),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Text('Halaman ${_cursors.length + 1} • ${visibleRows.length}/${_rows.length} baris'),
              const Spacer(),
              IconButton(onPressed: _cursors.isEmpty || _loading ? null : _previous, icon: const Icon(Icons.chevron_left)),
              IconButton(onPressed: !_hasMore || _loading ? null : _next, icon: const Icon(Icons.chevron_right)),
            ],
          ),
        ),
      ],
    );
  }
}
