import 'dart:async';

/// Reveals streamed text at a steady frame cadence without splitting UTF-16 pairs.
class SmoothTextRevealPacer {
  SmoothTextRevealPacer({required this.onFrame});

  final void Function(String visibleText) onFrame;

  Timer? _timer;
  String _target = '';
  int _visibleLength = 0;
  int _epoch = 0;

  bool get isRevealing => _visibleLength < _target.length;

  void updateTarget(String fullText, {bool immediate = false}) {
    final safeVisibleLength = _visibleLength.clamp(0, _target.length).toInt();
    final visiblePrefix = _target.substring(0, safeVisibleLength);
    if (immediate || !fullText.startsWith(visiblePrefix)) {
      _epoch++;
      _stopTimer();
      _target = fullText;
      _visibleLength = fullText.length;
      onFrame(_target);
      return;
    }

    _target = fullText;
    if (_visibleLength < _target.length) {
      final epoch = _epoch;
      _timer ??= Timer.periodic(
        const Duration(milliseconds: 16),
        (_) {
          if (epoch != _epoch) return;
          _tick(epoch);
        },
      );
    }
  }

  void _tick(int epoch) {
    if (epoch != _epoch) return;
    final backlog = _target.length - _visibleLength;
    if (backlog <= 0) {
      _stopTimer();
      return;
    }

    final step = backlog <= 20
        ? 2
        : backlog <= 80
            ? 4
            : backlog <= 240
                ? 10
                : (backlog / 12).ceil();
    var next = (_visibleLength + step).clamp(0, _target.length).toInt();

    // A boundary between a high and low surrogate would render a broken emoji.
    if (next > 0 && next < _target.length) {
      final previousUnit = _target.codeUnitAt(next - 1);
      final nextUnit = _target.codeUnitAt(next);
      final splitsSurrogatePair = previousUnit >= 0xD800 &&
          previousUnit <= 0xDBFF &&
          nextUnit >= 0xDC00 &&
          nextUnit <= 0xDFFF;
      if (splitsSurrogatePair) next++;
    }

    _visibleLength = next;
    onFrame(_target.substring(0, _visibleLength));
    if (_visibleLength >= _target.length) _stopTimer();
  }

  void flush() {
    _epoch++;
    _stopTimer();
    if (_visibleLength >= _target.length) return;
    _visibleLength = _target.length;
    onFrame(_target);
  }

  void reset() {
    _epoch++;
    _stopTimer();
    _target = '';
    _visibleLength = 0;
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _epoch++;
    _stopTimer();
  }
}
