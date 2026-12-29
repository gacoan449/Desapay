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
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.diff));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.diff.split('\n');
    final count = _showAll ? lines.length : lines.length.clamp(0, widget.previewLines).toInt();
    var oldLine = 0, newLine = 0;
    var added = 0, removed = 0;
    final rows = <_DiffLine>[];
    for (final line in lines) {
      if (line.startsWith('+') && !line.startsWith('+++')) added++;
      if (line.startsWith('-') && !line.startsWith('---')) removed++;
    }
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
    final headerBg = dark ? const Color(0xFF141E30) : const Color(0xFFF8FAFC);
    final listHeight = (rows.length * 22.0).clamp(80.0, 360.0);
    return Container(
      decoration: BoxDecoration(border: Border.all(color: border), borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: headerBg,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(children: [
            const Icon(Icons.compare_arrows_rounded, size: 15),
            const SizedBox(width: 6),
            const Text('Unified diff', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            const SizedBox(width: 8),
            if (added > 0)
              Text('+$added', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D))),
            if (added > 0 && removed > 0) const SizedBox(width: 4),
            if (removed > 0)
              Text('-$removed', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: dark ? const Color(0xFFF87171) : const Color(0xFFB91C1C))),
            const Spacer(),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: _copy,
              icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded, size: 13),
              label: Text(_copied ? 'Tersalin' : 'Copy diff', style: const TextStyle(fontSize: 11)),
            ),
          ]),
        ),
        Divider(height: 1, color: border),
        SizedBox(
          height: listHeight,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth, maxWidth: constraints.maxWidth < 680 ? 680 : constraints.maxWidth),
                child: ListView.builder(
                  key: const ValueKey('sahabat-diff-list'),
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final bg = switch (row.kind) {
                      0 => dark ? const Color(0xFF1D3556) : const Color(0xFFEAF2FF),
                      1 => dark ? const Color(0xFF1B2638) : const Color(0xFFF1F5F9),
                      2 => dark ? const Color(0xFF122C20) : const Color(0xFFE8F7EC),
                      3 => dark ? const Color(0xFF33181C) : const Color(0xFFFFECEC),
                      _ => dark ? const Color(0xFF111B2B) : Colors.white,
                    };
                    final fg = switch (row.kind) {
                      0 => dark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
                      2 => dark ? const Color(0xFF86EFAC) : const Color(0xFF166534),
                      3 => dark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                      _ => dark ? const Color(0xFFD8E2F0) : const Color(0xFF334155),
                    };
                    return Container(
                      color: bg,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      child: Row(
                        children: [
                          SizedBox(width: 30, child: Text(row.oldNo?.toString() ?? '', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, color: fg.withOpacity(.6)))),
                          const SizedBox(width: 6),
                          SizedBox(width: 30, child: Text(row.newNo?.toString() ?? '', textAlign: TextAlign.right, style: TextStyle(fontSize: 10, color: fg.withOpacity(.6)))),
                          const SizedBox(width: 10),
                          Expanded(child: SelectableText(row.text, style: TextStyle(fontFamily: 'monospace', fontSize: 11.5, height: 1.45, color: fg))),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        if (!_showAll && lines.length > widget.previewLines)
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: () => setState(() => _showAll = true),
              child: Text('Tampilkan semua (${lines.length} baris)'),
            ),
          ),
      ]),
    );
  }
}

class _DiffLine {
  const _DiffLine(this.text, this.kind, this.oldNo, this.newNo);
  final String text;
  final int kind;
  final int? oldNo;
  final int? newNo;
}
