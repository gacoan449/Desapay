import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_engine/streaming/smooth_text_reveal_pacer.dart';

void main() {
  test('reveals incremental target text and flushes without duplicate frames', () async {
    final frames = <String>[];
    final pacer = SmoothTextRevealPacer(onFrame: frames.add);
    addTearDown(pacer.dispose);

    pacer.updateTarget('Halo');
    await Future<void>.delayed(const Duration(milliseconds: 22));
    pacer.updateTarget('Halo Sahabat');
    await Future<void>.delayed(const Duration(milliseconds: 28));
    pacer.flush();

    expect(frames.last, 'Halo Sahabat');
    expect(frames.every((frame) => 'Halo Sahabat'.startsWith(frame)), isTrue);
    expect(frames.toSet().length, frames.length);
  });

  test('keeps UTF-16 surrogate pairs and reset cancels pending timer', () async {
    final frames = <String>[];
    final pacer = SmoothTextRevealPacer(onFrame: frames.add);
    addTearDown(pacer.dispose);

    pacer.updateTarget('A🙂B🙂C');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    for (final frame in frames) {
      final units = frame.codeUnits;
      for (var index = 0; index < units.length; index++) {
        if (units[index] >= 0xD800 && units[index] <= 0xDBFF) {
          expect(index + 1, lessThan(units.length));
          expect(units[index + 1], inInclusiveRange(0xDC00, 0xDFFF));
        }
        if (units[index] >= 0xDC00 && units[index] <= 0xDFFF) {
          expect(index, greaterThan(0));
          expect(units[index - 1], inInclusiveRange(0xD800, 0xDBFF));
        }
      }
    }

    final count = frames.length;
    pacer.reset();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(frames.length, count);
    pacer.updateTarget('selesai', immediate: true);
    expect(frames.last, 'selesai');
  });
}
