import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

enum _Outcome { running, awaitingApproval, failed, cancelled, incomplete, done }

/// Compact execution trace for Sahabat's coding/agent responses.
class SahabatTaskCard extends StatefulWidget {
  const SahabatTaskCard({
    super.key,
    required this.steps,
    required this.running,
    this.status = '',
    this.runStatus = '',
  });

  final List<Map<String, dynamic>> steps;
  final bool running;
  final String status;

  /// Status run dari server: needs_approval, failed, cancelled, completed, dst.
  final String runStatus;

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

  int get _serverElapsedSeconds {
    final values = widget.steps.map((step) => step['elapsedMs']).whereType<num>();
    if (values.isEmpty) return _seconds;
    return (values.reduce((a, b) => a > b ? a : b) / 1000).round();
  }

  bool get _hasError => widget.steps.any((step) {
        final status = step['status']?.toString() ?? '';
        if (status == 'awaiting_approval' ||
            status == 'skipped' ||
            status == 'cancelled' ||
            status == 'running') {
          return false;
        }
        return status == 'error' || status == 'failed' || step['ok'] == false;
      });

  /// Deduplicates raw tool-name rows (e.g. `github_list_files`) when a
  /// localized Indonesian step for the same tool is present.
  List<Map<String, dynamic>> get _visibleSteps {
    final localizedTools = <String>{};
    for (final step in widget.steps) {
      final tool = (step['tool'] ?? '').toString().trim();
      final title = (step['title'] ?? '').toString().trim();
      if (tool.isNotEmpty && title.isNotEmpty && title != tool) {
        localizedTools.add(tool);
      }
    }
    return widget.steps.where((step) {
      final tool = (step['tool'] ?? '').toString().trim();
      final title = (step['title'] ?? '').toString().trim();
      final isRawToolRow = tool.isNotEmpty && (title.isEmpty || title == tool);
      return !(isRawToolRow && localizedTools.contains(tool));
    }).toList(growable: false);
  }

  _Outcome get _outcome {
    if (widget.running) return _Outcome.running;
    if (widget.runStatus == 'cancelled') return _Outcome.cancelled;
    if (widget.runStatus == 'failed') return _Outcome.failed;
    if (widget.runStatus == 'expired') return _Outcome.incomplete;
    final statuses = widget.steps.map((s) => (s['status'] ?? '').toString());
    // 'completed' menang atas baris awaiting_approval yang belum tersinkron.
    if (widget.runStatus != 'completed' &&
        (widget.runStatus == 'needs_approval' || statuses.contains('awaiting_approval'))) {
      return _Outcome.awaitingApproval;
    }
    if (statuses.contains('cancelled')) return _Outcome.cancelled;
    if (statuses.contains('failed') || _hasError) return _Outcome.failed;
    if (widget.steps.isEmpty) {
      return widget.runStatus == 'completed' ? _Outcome.done : _Outcome.incomplete;
    }
    final allDone = widget.steps.every((s) =>
        s['status'] == 'done' || s['status'] == 'success' || s['ok'] == true);
    return allDone || widget.runStatus == 'completed' ? _Outcome.done : _Outcome.incomplete;
  }

  String get _activeTitle {
    switch (_outcome) {
      case _Outcome.running:
        for (final step in widget.steps.reversed) {
          if ((step['status'] ?? '').toString() == 'running') {
            return (step['title'] ?? step['tool'] ?? 'Menjalankan langkah').toString();
          }
        }
        return widget.status.isNotEmpty ? widget.status : 'Sedang mengerjakan';
      case _Outcome.awaitingApproval:
        return 'Menunggu persetujuan';
      case _Outcome.failed:
        return 'Tugas gagal';
      case _Outcome.cancelled:
        return 'Tugas dibatalkan';
      case _Outcome.incomplete:
        return 'Tugas belum selesai';
      case _Outcome.done:
        return 'Tugas selesai';
    }
  }

  (IconData, Color) get _headerIcon => switch (_outcome) {
        _Outcome.running => (Icons.pending_outlined, const Color(0xFF3B82F6)),
        _Outcome.awaitingApproval => (Icons.hourglass_top_rounded, const Color(0xFFD97706)),
        _Outcome.failed => (Icons.error_rounded, const Color(0xFFDC2626)),
        _Outcome.cancelled => (Icons.cancel_outlined, const Color(0xFF718096)),
        _Outcome.incomplete => (Icons.radio_button_unchecked_rounded, const Color(0xFF718096)),
        _Outcome.done => (Icons.task_alt_rounded, const Color(0xFF16A36A)),
      };

  @override
  Widget build(BuildContext context) {
    final visibleSteps = _visibleSteps;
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
                  Icon(_headerIcon.$1, size: 17, color: _headerIcon.$2),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(_activeTitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: ink)),
                  ),
                  if (visibleSteps.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: dark ? const Color(0xFF1B2638) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${visibleSteps.where((s) => (s['status']?.toString() == 'done') || s['ok'] == true).length}/${visibleSteps.length}',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: muted, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text('${_serverElapsedSeconds}s', style: TextStyle(fontSize: 11.5, color: muted, fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(width: 8),
                  Icon(_expanded ? Icons.keyboard_arrow_up_rounded : Icons.chevron_right_rounded,
                      size: 19, color: muted),
                ],
              ),
            ),
          ),
          if (_expanded && visibleSteps.isNotEmpty) ...[
            Divider(height: 1, color: border),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
              child: Column(
                children: [
                  for (int i = 0; i < visibleSteps.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _stepRow(visibleSteps[i], muted, ink),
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
    final waitingApproval = status == 'awaiting_approval';
    final cancelled = status == 'cancelled' || status == 'skipped';
    final failed = status == 'error' || status == 'failed' ||
        (step['ok'] == false && !active && !waitingApproval && !cancelled);
    final title = (step['title'] ?? step['tool'] ?? 'Langkah').toString();
    final summary = (step['summary'] ?? '').toString();
    final errorMessage = (step['message'] ?? step['error'] ?? step['hint'] ?? '').toString().trim();
    final errorCode = (step['code'] ?? '').toString().trim();
    final targetLabel = _formatTargetLabel(step);
    final targetIcon = _targetIcon(step);
    final bytes = step['bytesReturned'];
    final sizeLabel = bytes is num && bytes > 0
        ? (bytes >= 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '${bytes.toInt()} B')
        : '';

    Widget marker;
    if (done) {
      marker = const Icon(Icons.check_circle_rounded, color: Color(0xFF16A36A), size: 17);
    } else if (active) {
      marker = const SizedBox(width: 16, height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF3B82F6)));
    } else if (waitingApproval) {
      marker = const Icon(Icons.hourglass_top_rounded, color: Color(0xFFD97706), size: 17);
    } else if (cancelled) {
      marker = Icon(Icons.cancel_outlined, color: muted, size: 17);
    } else if (failed) {
      marker = const Icon(Icons.error_rounded, color: Color(0xFFDC2626), size: 17);
    } else {
      marker = Icon(Icons.radio_button_unchecked_rounded, color: muted, size: 17);
    }

    final dark = Theme.of(context).brightness == Brightness.dark;
    final chipBg = dark ? const Color(0xFF1B2638) : const Color(0xFFF1F5F9);
    final chipBorder = dark ? const Color(0xFF2E3F57) : const Color(0xFFDDE3EC);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 19, height: 19, child: Center(child: marker)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 12, height: 1.25,
                fontWeight: active || failed || waitingApproval ? FontWeight.w700 : FontWeight.w500,
                color: failed
                    ? const Color(0xFFDC2626)
                    : (waitingApproval
                        ? const Color(0xFFD97706)
                        : (active ? const Color(0xFF3B82F6) : ink)))),
            if (targetLabel.isNotEmpty) Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: chipBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(targetIcon, size: 12, color: active ? const Color(0xFF3B82F6) : muted),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        targetLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    if (sizeLabel.isNotEmpty && done) ...[
                      const SizedBox(width: 6),
                      Text(
                        sizeLabel,
                        style: TextStyle(fontSize: 9.5, color: muted, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (failed) Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('Gagal${errorCode.isNotEmpty ? ' · $errorCode' : ''}${errorMessage.isNotEmpty ? ': $errorMessage' : ''}',
                maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, height: 1.35, color: Color(0xFFDC2626))),
            ),
            if (summary.isNotEmpty) Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(summary, style: TextStyle(fontSize: 11, height: 1.35, color: muted)),
            ),
          ]),
        ),
        if (step['elapsedMs'] is num)
          Text('${((step['elapsedMs'] as num) / 1000).toStringAsFixed(1)}s',
              style: TextStyle(fontSize: 10.5, color: muted, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }

  String _formatTargetLabel(Map<String, dynamic> step) {
    final target = step['target'];
    if (target is! Map) return '';
    final repo = (target['repo'] ?? '').toString().trim();
    final path = (target['path'] ?? '').toString().trim();
    final branch = (target['branch'] ?? '').toString().trim();
    final query = (target['query'] ?? '').toString().trim();
    final workflow = (target['workflow'] ?? '').toString().trim();
    final service = (target['service'] ?? '').toString().trim();

    if (repo.isNotEmpty && path.isNotEmpty) {
      return '$repo · $path${branch.isNotEmpty ? ' ($branch)' : ''}';
    }
    if (repo.isNotEmpty && workflow.isNotEmpty) {
      return '$repo · $workflow';
    }
    if (repo.isNotEmpty && branch.isNotEmpty) {
      return '$repo ($branch)';
    }
    if (repo.isNotEmpty) return repo;
    if (path.isNotEmpty) return path;
    if (query.isNotEmpty) {
      return service.isNotEmpty ? '$service · $query' : query;
    }
    return service;
  }

  IconData _targetIcon(Map<String, dynamic> step) {
    final tool = (step['tool'] ?? '').toString();
    if (tool.contains('read_file') || tool.contains('create_or_update_file')) {
      return Icons.description_outlined;
    }
    if (tool.contains('list_files')) return Icons.folder_outlined;
    if (tool.contains('branch') || tool.contains('create_pr')) {
      return Icons.account_tree_rounded;
    }
    if (tool.contains('workflow')) return Icons.play_circle_outline_rounded;
    if (tool.contains('gmail')) return Icons.email_outlined;
    if (tool.contains('calendar')) return Icons.calendar_today_rounded;
    if (tool.contains('drive')) return Icons.cloud_outlined;
    if (tool.contains('supabase')) return Icons.storage_rounded;
    return Icons.code_rounded;
  }
}
