import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'sahabat_diff_view.dart';

class SahabatArtifactCard extends StatefulWidget {
  const SahabatArtifactCard({super.key, required this.artifact});
  final Map<String, dynamic> artifact;
  @override
  State<SahabatArtifactCard> createState() => _SahabatArtifactCardState();
}
class _SahabatArtifactCardState extends State<SahabatArtifactCard> {
  bool _expanded = true;
  bool _copied = false;

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final type = (widget.artifact['type'] ?? 'walkthrough').toString();
    final title = (widget.artifact['title'] ?? _title(type)).toString();
    final content = (widget.artifact['content'] ?? '').toString();
    final meta = widget.artifact['metadata'] is Map ? Map<String,dynamic>.from(widget.artifact['metadata'] as Map) : <String,dynamic>{};
    final kind = (meta['kind'] ?? '').toString();
    final badge = kind.isNotEmpty ? kind.toUpperCase() : type.toUpperCase();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final border = dark ? const Color(0xFF29364A) : const Color(0xFFE2E8F0);
    final ink = dark ? const Color(0xFFE6EDF7) : const Color(0xFF17243A);
    final muted = dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final icon = switch (kind.isNotEmpty ? kind : type) {
      'commit' => Icons.commit_rounded,
      'branch' => Icons.account_tree_outlined,
      'pr' => Icons.merge_type_rounded,
      'plan' => Icons.account_tree_outlined,
      'checklist' => Icons.checklist_rounded,
      'diff' => Icons.difference_outlined,
      _ => Icons.route_outlined,
    };
    return Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(border: Border.all(color: border), borderRadius: BorderRadius.circular(14), color: dark ? const Color(0xFF111B2B) : const Color(0xFFFAFBFD)), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(borderRadius: BorderRadius.circular(14), onTap: () => setState(() => _expanded = !_expanded), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11), child: Row(children: [
        Icon(icon, size: 17, color: const Color(0xFF2874D0)), const SizedBox(width: 8),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: ink))),
        const SizedBox(width: 6),
        Text(badge, style: TextStyle(fontSize: 9, letterSpacing: .5, color: muted, fontWeight: FontWeight.w700)),
        Icon(_expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: muted),
      ]))),
      if (_expanded) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: _body(type, content, meta, ink, muted, border, dark)),
    ]));
  }

  Widget _metaChips(Map<String, dynamic> meta, Color muted, Color border, bool dark) {
    final chips = <String>[];
    if (meta['repo'] is String && (meta['repo'] as String).isNotEmpty) chips.add(meta['repo'] as String);
    if (meta['branch'] is String && (meta['branch'] as String).isNotEmpty) chips.add('@${meta['branch']}');
    if (meta['commit_sha'] is String && (meta['commit_sha'] as String).isNotEmpty) {
      final sha = meta['commit_sha'] as String;
      chips.add('#${sha.length > 7 ? sha.substring(0, 7) : sha}');
    }
    if (meta['number'] is num) chips.add('PR #${meta['number']}');
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final label in chips)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF1B2638) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: border),
              ),
              child: Text(label, style: TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: muted, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }

  Widget _body(String type, String content, Map<String,dynamic> meta, Color ink, Color muted, Color border, bool dark) {
    if (type == 'diff') return SahabatDiffView(diff: content);
    if (type == 'checklist') {
      final raw = meta['items'];
      final items = raw is List ? raw.whereType<Map>().map((e) => Map<String,dynamic>.from(e)).toList() : content.split('\n').where((s) => s.trim().isNotEmpty).map((s) {
        final m = RegExp(r'^\s*[-*]\s*\[([ xX])\]\s*(.*)$').firstMatch(s);
        return <String,dynamic>{'title': m?.group(2) ?? s.replaceFirst(RegExp(r'^\s*[-*]\s*'), ''), 'status': m?.group(1)?.trim().toLowerCase() == 'x' ? 'done' : 'pending'};
      }).toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for(final item in items) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _status((item['status'] ?? 'pending').toString()), const SizedBox(width: 8), Expanded(child: Text((item['title'] ?? item['text'] ?? '').toString(), style: TextStyle(fontSize: 12, height: 1.35, color: ink))),
      ]))]);
    }
    if (type == 'plan') return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for(final point in content.split('\n').where((s) => s.trim().isNotEmpty)) Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(Icons.circle, size: 5, color: muted), const SizedBox(width: 9), Expanded(child: Text(point.replaceFirst(RegExp(r'^\s*(?:[-*•]|\d+[.)])\s*'), ''), style: TextStyle(fontSize: 12, height: 1.4, color: ink))),
    ]))]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _metaChips(meta, muted, border, dark),
      Text(content, style: TextStyle(fontSize: 12, height: 1.45, color: ink)),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => _copy(content),
          icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 14),
          label: Text(_copied ? 'Tersalin' : 'Salin ringkasan', style: const TextStyle(fontSize: 11)),
        ),
      ),
    ]);
  }
  Widget _status(String value) => switch(value) {
    'done' => const Icon(Icons.check_circle_rounded, size: 17, color: Color(0xFF16A36A)),
    'running' => const Icon(Icons.pending_rounded, size: 17, color: Color(0xFF2874D0)),
    'error' => const Icon(Icons.error_rounded, size: 17, color: Color(0xFFDC2626)),
    _ => const Icon(Icons.radio_button_unchecked_rounded, size: 17, color: Color(0xFF94A3B8)),
  };
  String _title(String type) => switch(type) { 'plan' => 'Rencana kerja', 'checklist' => 'Checklist tugas', 'diff' => 'Perubahan kode', _ => 'Ringkasan perubahan' };
}
