import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Compact execution trace for Sahabat's coding/agent responses.
class SahabatTaskCard extends StatefulWidget {
  const SahabatTaskCard({
    super.key,
    required this.steps,
    required this.running,
    this.status = '',
  });

  final List<Map<String, dynamic>> steps;
  final bool running;
  final String status;

  @override
  State<SahabatTaskCard> createState() => _SahabatTaskCardState();
}

class _SahabatTaskCardState extends State<SahabatTaskCard> {
  bool _expanded = true;
  late DateTime _startedAt;
  Timer? _ticker;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _startedAt = DateTime.now();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.running) {
        setState(() => _seconds = DateTime.now().difference(_startedAt).inSeconds);
      }
    });
  }

  @override
  void didUpdateWidget(covariant SahabatTaskCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.running && widget.running) {
      _startedAt = DateTime.now();
      _seconds = 0;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String get _activeTitle {
    for (final step in widget.steps.reversed) {
      if ((step['status'] ?? '').toString() == 'running') {
        return (step['title'] ?? step['tool'] ?? 'Menjalankan langkah').toString();
      }
    }
    return widget.status.isNotEmpty
        ? widget.status
        : (widget.running ? 'Sedang mengerjakan' : 'Tugas selesai');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final border = dark ? const Color(0xFF29364A) : const Color(0xFFE3E8EF);
    final muted = dark ? const Color(0xFF9AA8BA) : const Color(0xFF718096);
    final ink = dark ? const Color(0xFFE7EDF5) : const Color(0xFF243247);
    final surface = dark ? const Color(0xFF111B2B) : const Color(0xFFFAFBFD);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              child: Row(
                children: [
                  Icon(widget.running ? Icons.pending_outlined : Icons.task_alt_rounded,
                      size: 17, color: widget.running ? const Color(0xFF3B82F6) : const Color(0xFF16A36A)),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(_activeTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ink)),
                  ),
                  Text('${_seconds}s', style: TextStyle(fontSize: 11.5, color: muted, fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(width: 8),
                  Icon(_expanded ? Icons.keyboard_arrow_up_rounded : Icons.chevron_right_rounded,
                      size: 19, color: muted),
                ],
              ),
            ),
          ),
          if (_expanded && widget.steps.isNotEmpty) ...[
            Divider(height: 1, color: border),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
              child: Column(
                children: [
                  for (int i = 0; i < widget.steps.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _stepRow(widget.steps[i], muted, ink),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepRow(Map<String, dynamic> step, Color muted, Color ink) {
    final status = (step['status'] ?? (step['ok'] == true ? 'done' : 'pending')).toString();
    final done = status == 'done' || status == 'success' || step['ok'] == true;
    final active = status == 'running';
    final title = (step['title'] ?? step['tool'] ?? 'Langkah').toString();
    final summary = (step['summary'] ?? '').toString();
    Widget marker;
    if (done) {
      marker = const Icon(Icons.check_circle_rounded, color: Color(0xFF16A36A), size: 17);
    } else if (active) {
      marker = const SizedBox(width: 16, height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF3B82F6)));
    } else {
      marker = Icon(Icons.radio_button_unchecked_rounded, color: muted, size: 17);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 19, height: 19, child: Center(child: marker)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 12, height: 1.25,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? const Color(0xFF3B82F6) : ink)),
            if (summary.isNotEmpty) Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(summary, style: TextStyle(fontSize: 11, height: 1.35, color: muted)),
            ),
          ]),
        ),
        if (step['elapsedMs'] is num)
          Text('${((step['elapsedMs'] as num) / 1000).toStringAsFixed(1)}s',
              style: TextStyle(fontSize: 10.5, color: muted)),
      ],
    );
  }
}
