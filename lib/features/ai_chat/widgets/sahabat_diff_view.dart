import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SahabatDiffView extends StatefulWidget {
  const SahabatDiffView({super.key, required this.diff, this.previewLines = 120});
  final String diff;
  final int previewLines;
  @override
  State<SahabatDiffView> createState() => _SahabatDiffViewState();
}
class _SahabatDiffViewState extends State<SahabatDiffView> {
  bool _showAll = false;
  @override
  Widget build(BuildContext context) {
    final lines = widget.diff.split('\n');
    final count = _showAll ? lines.length : lines.length.clamp(0, widget.previewLines).toInt();
    var oldLine = 0, newLine = 0;
    final rows = <_DiffLine>[];
    for (final line in lines.take(count)) {
      if (line.startsWith('@@')) {
        final m = RegExp(r'-(\d+)(?:,\d+)? \+(\d+)(?:,\d+)?').firstMatch(line);
        if (m != null) { oldLine = int.tryParse(m.group(1)!) ?? oldLine; newLine = int.tryParse(m.group(2)!) ?? newLine; }
        rows.add(_DiffLine(line, 0, null, null));
      } else if (line.startsWith('+++') || line.startsWith('---')) {
        rows.add(_DiffLine(line, 1, null, null));
      } else if (line.startsWith('+')) { rows.add(_DiffLine(line, 2, null, newLine++)); }
      else if (line.startsWith('-')) { rows.add(_DiffLine(line, 3, oldLine++, null)); }
      else { rows.add(_DiffLine(line, 4, oldLine++, newLine++)); }
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final border = dark ? const Color(0xFF29364A) : const Color(0xFFE2E8F0);
    return Container(
      decoration: BoxDecoration(border: Border.all(color: border), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7), child: Row(children: [
          const Icon(Icons.compare_arrows_rounded, size: 15), const SizedBox(width: 6),
          const Expanded(child: Text('Unified diff', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
          TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: widget.diff)), icon: const Icon(Icons.copy_rounded, size: 13), label: const Text('Copy diff', style: TextStyle(fontSize: 11))),
        ])),
        Divider(height: 1, color: border),
        SizedBox(height: 360, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SizedBox(width: 760, child: ListView.builder(
          key: const ValueKey('sahabat-diff-list'), itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            final bg = switch(row.kind) { 0 => dark ? const Color(0xFF1D3556) : const Color(0xFFEAF2FF), 1 => dark ? const Color(0xFF1B2638) : const Color(0xFFF1F5F9), 2 => const Color(0xFFE8F7EC), 3 => const Color(0xFFFFECEC), _ => dark ? const Color(0xFF111B2B) : Colors.white };
            final fg = row.kind == 2 ? const Color(0xFF166534) : row.kind == 3 ? const Color(0xFFB91C1C) : dark ? const Color(0xFFD8E2F0) : const Color(0xFF334155);
            return Container(color: bg, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), child: Row(children: [
              SizedBox(width: 34, child: Text(row.oldNo?.toString() ?? '', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, color: fg.withOpacity(.65)))),
              const SizedBox(width: 6),
              SizedBox(width: 34, child: Text(row.newNo?.toString() ?? '', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, color: fg.withOpacity(.65)))),
              const SizedBox(width: 10),
              SelectableText(row.text, style: TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.45, color: fg)),
            ]));
          },
        )))),
        if (!_showAll && lines.length > widget.previewLines) Align(alignment: Alignment.center, child: TextButton(onPressed: () => setState(() => _showAll = true), child: Text('Tampilkan semua (' + lines.length.toString() + ' baris)'))),
      ]),
    );
  }
}
class _DiffLine {
  const _DiffLine(this.text, this.kind, this.oldNo, this.newNo);
  final String text; final int kind; final int? oldNo; final int? newNo;
}
