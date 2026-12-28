import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Renderer Markdown ringan tanpa dependensi eksternal untuk balasan Sahabat DesaPay.
final Map<String, List<_MdBlock>> _markdownPrefixCache = <String, List<_MdBlock>>{};
/// Mendukung heading, bold, italic, inline code, code block, list, dan tabel.
class SahabatMarkdownView extends StatelessWidget {
  const SahabatMarkdownView({
    super.key,
    required this.text,
    required this.textColor,
    required this.mutedColor,
    required this.codeBgColor,
    required this.borderColor,
    required this.accentColor,
  });

  final String text;
  final Color textColor;
  final Color mutedColor;
  final Color codeBgColor;
  final Color borderColor;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocksIncremental(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < blocks.length; i++) ...[
          blocks[i].build(this),
          if (i < blocks.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }

  List<_MdBlock> _parseBlocksIncremental(String raw) {
    final normalized = raw.replaceAll('\\r\\n', '\\n');
    final boundary = _lastSafeBlockBoundary(normalized);
    if (boundary < 0) return _parseBlocks(normalized);
    final stablePrefix = normalized.substring(0, boundary + 2);
    final cached = _markdownPrefixCache[stablePrefix];
    if (cached != null) return <_MdBlock>[...cached, ..._parseBlocks(normalized.substring(boundary + 2))];
    final blocks = _parseBlocks(stablePrefix);
    if (_markdownPrefixCache.length >= 24) _markdownPrefixCache.remove(_markdownPrefixCache.keys.first);
    _markdownPrefixCache[stablePrefix] = blocks;
    return <_MdBlock>[...blocks, ..._parseBlocks(normalized.substring(boundary + 2))];
  }

  int _lastSafeBlockBoundary(String raw) {
    var offset = 0;
    var boundary = -1;
    var insideFence = false;
    for (final line in raw.split('\\n')) {
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('```')) insideFence = !insideFence;
      if (!insideFence && line.trim().isEmpty) boundary = offset - 1;
      offset += line.length + 1;
    }
    return boundary;
  }

  List<_MdBlock> _parseBlocks(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    final blocks = <_MdBlock>[];
    int i = 0;

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();

      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // Fenced code block
      if (trimmed.startsWith('```')) {
        final lang = trimmed.substring(3).trim();
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(_CodeBlock(code: codeLines.join('\n'), language: lang));
        continue;
      }

      // Table block
      if (trimmed.contains('|') &&
          i + 1 < lines.length &&
          lines[i + 1].trim().contains('|') &&
          RegExp(r'^[\s|:\-]+$').hasMatch(lines[i + 1].trim())) {
        final headers = _splitTableRow(trimmed);
        i += 2;
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().contains('|')) {
          rows.add(_splitTableRow(lines[i].trim()));
          i++;
        }
        blocks.add(_TableBlock(headers: headers, rows: rows));
        continue;
      }

      // Heading
      final headingMatch = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(trimmed);
      if (headingMatch != null) {
        final level = headingMatch.group(1)!.length;
        blocks.add(_HeadingBlock(text: headingMatch.group(2)!, level: level));
        i++;
        continue;
      }

      // Tip / Callout block (Tips Cepat:, Tips:, Catatan:, or markdown >)
      final tipMatch = RegExp(r'^(?:>\s*|💡\s*)?(?:Tips\s*Cepat|Tips|Catatan)\s*:\s*(.*)$', caseSensitive: false).firstMatch(trimmed);
      if (tipMatch != null || trimmed.startsWith('> ')) {
        final content = tipMatch != null
            ? (tipMatch.group(1) ?? '').trim()
            : trimmed.substring(2).trim();
        final label = tipMatch != null ? 'Tips Cepat' : 'Catatan';
        blocks.add(_TipBlock(label: label, text: content));
        i++;
        continue;
      }

      // Bullet list
      final bulletMatch = RegExp(r'^[-*•]\s+(.*)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        final items = <String>[];
        while (i < lines.length) {
          final m = RegExp(r'^[-*•]\s+(.*)$').firstMatch(lines[i].trim());
          if (m == null) break;
          items.add(m.group(1)!);
          i++;
        }
        blocks.add(_ListBlock(items: items, ordered: false));
        continue;
      }

      // Ordered list -> Step-by-Step Cards
      final orderedMatch = RegExp(r'^\d+[.)]\s+(.*)$').firstMatch(trimmed);
      if (orderedMatch != null) {
        final items = <String>[];
        while (i < lines.length) {
          final m = RegExp(r'^\d+[.)]\s+(.*)$').firstMatch(lines[i].trim());
          if (m == null) break;
          items.add(m.group(1)!);
          i++;
        }
        blocks.add(_ListBlock(items: items, ordered: true));
        continue;
      }

      // Paragraph
      final paraLines = <String>[line];
      i++;
      while (i < lines.length) {
        final next = lines[i].trim();
        if (next.isEmpty ||
            next.startsWith('```') ||
            next.startsWith('> ') ||
            RegExp(r'^#{1,3}\s+').hasMatch(next) ||
            RegExp(r'^[-*•]\s+').hasMatch(next) ||
            RegExp(r'^\d+[.)]\s+').hasMatch(next)) {
          break;
        }
        paraLines.add(lines[i]);
        i++;
      }
      blocks.add(_ParagraphBlock(text: paraLines.join(' ')));
    }

    return blocks;
  }

  List<String> _splitTableRow(String row) {
    final cleaned = row.trim().replaceAll(RegExp(r'^\||\|$'), '');
    return cleaned.split('|').map((c) => c.trim()).toList();
  }

  TextSpan _buildInline(String input, TextStyle baseStyle) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'(`[^`]+`|\*\*[^*]+\*\*|\*[^*]+\*)',
    );
    int lastEnd = 0;

    for (final match in pattern.allMatches(input)) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(
            text: input.substring(lastEnd, match.start),
            style: baseStyle,
          ),
        );
      }
      final token = match.group(0)!;
      if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: codeBgColor,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: borderColor, width: 0.6),
              ),
              child: Text(
                token.substring(1, token.length - 1),
                style: baseStyle.copyWith(
                  fontFamily: 'monospace',
                  fontSize: (baseStyle.fontSize ?? 15) - 1.5,
                  color: accentColor,
                ),
              ),
            ),
          ),
        );
      } else if (token.startsWith('**') && token.endsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      }
      lastEnd = match.end;
    }

    if (lastEnd < input.length) {
      spans.add(TextSpan(text: input.substring(lastEnd), style: baseStyle));
    }

    return TextSpan(children: spans, style: baseStyle);
  }
}

abstract class _MdBlock {
  Widget build(SahabatMarkdownView v);
}

class _CodeBlock extends _MdBlock {
  _CodeBlock({required this.code, required this.language});
  final String code;
  final String language;

  @override
  Widget build(SahabatMarkdownView v) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: v.codeBgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: v.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (language.isNotEmpty)
                Expanded(child: Text(language, style: TextStyle(color: v.mutedColor, fontSize: 11, fontWeight: FontWeight.w600)))
              else
                const Spacer(),
              IconButton(
                tooltip: 'Salin kode',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                onPressed: () => Clipboard.setData(ClipboardData(text: code)),
                icon: Icon(Icons.copy_rounded, size: 15, color: v.mutedColor),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              code,
              style: TextStyle(
                color: v.textColor,
                fontFamily: 'monospace',
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ParagraphBlock extends _MdBlock {
  _ParagraphBlock({required this.text});
  final String text;

  @override
  Widget build(SahabatMarkdownView v) {
    final style = TextStyle(color: v.textColor, fontSize: 15.5, height: 1.55);
    return SelectableText.rich(v._buildInline(text, style));
  }
}

class _HeadingBlock extends _MdBlock {
  _HeadingBlock({required this.text, required this.level});
  final String text;
  final int level;

  @override
  Widget build(SahabatMarkdownView v) {
    final size = level == 1 ? 25.0 : (level == 2 ? 21.0 : 18.0);
    final style = TextStyle(
      color: v.textColor,
      fontSize: size,
      fontWeight: FontWeight.w600,
      height: 1.35,
    );
    return SelectableText.rich(v._buildInline(text, style));
  }
}

class _TipBlock extends _MdBlock {
  _TipBlock({required this.label, required this.text});
  final String label;
  final String text;

  @override
  Widget build(SahabatMarkdownView v) {
    final isDark = v.textColor.computeLuminance() > 0.5;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF172554).withOpacity(0.55) : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF1D4ED8).withOpacity(0.5) : const Color(0xFFBFDBFE),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lightbulb_rounded,
            size: 18,
            color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFF59E0B),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText.rich(
              TextSpan(
                style: TextStyle(color: v.textColor, fontSize: 15.5, height: 1.55),
                children: [
                  TextSpan(
                    text: '$label: ',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  v._buildInline(
                    text,
                    TextStyle(color: v.textColor, fontSize: 13.5, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ListBlock extends _MdBlock {
  _ListBlock({required this.items, required this.ordered});
  final List<String> items;
  final bool ordered;

  @override
  Widget build(SahabatMarkdownView v) {
    final style = TextStyle(color: v.textColor, fontSize: 15.5, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: ordered ? 24 : 17,
                  child: Text(
                    ordered ? '${i + 1}.' : '•',
                    style: style.copyWith(
                      color: v.accentColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: SelectableText.rich(v._buildInline(items[i], style))),
              ],
            ),
          ),
      ],
    );
  }
}

class _TableBlock extends _MdBlock {
  _TableBlock({required this.headers, required this.rows});
  final List<String> headers;
  final List<List<String>> rows;

  @override
  Widget build(SahabatMarkdownView v) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: v.borderColor),
          borderRadius: BorderRadius.circular(10),
        ),
        child: DataTable(
          headingRowHeight: 38,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 56,
          columnSpacing: 16,
          horizontalMargin: 12,
          headingRowColor: WidgetStateProperty.all(v.codeBgColor),
          columns: [
            for (final h in headers)
              DataColumn(
                label: Text(
                  h,
                  style: TextStyle(
                    color: v.textColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
          rows: [
            for (final row in rows)
              DataRow(
                cells: [
                  for (int c = 0; c < headers.length; c++)
                    DataCell(
                      Text(
                        c < row.length ? row[c] : '',
                        style: TextStyle(color: v.textColor, fontSize: 13),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
