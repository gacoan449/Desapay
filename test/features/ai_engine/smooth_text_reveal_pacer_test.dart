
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
  testWidgets('uses adaptive 2, 10, and proportional reveal steps', (tester) async {
    final small = <String>[];
    final smallPacer = SmoothTextRevealPacer(onFrame: small.add);
    smallPacer.updateTarget('a' * 20);
    await tester.pump(const Duration(milliseconds: 16));
    expect(small.last.length, 2);
    smallPacer.dispose();

    final medium = <String>[];
    final mediumPacer = SmoothTextRevealPacer(onFrame: medium.add);
    mediumPacer.updateTarget('b' * 81);
    await tester.pump(const Duration(milliseconds: 16));
    expect(medium.last.length, 10);
    mediumPacer.dispose();

    final long = <String>[];
    final longPacer = SmoothTextRevealPacer(onFrame: long.add);
    longPacer.updateTarget('c' * 241);
    await tester.pump(const Duration(milliseconds: 16));
    expect(long.last.length, 21);
    longPacer.dispose();
  });

  test('flush emits the complete tail and reset starts a clean reveal', () {
    final frames = <String>[];
    final pacer = SmoothTextRevealPacer(onFrame: frames.add);
    pacer.updateTarget('jawaban akhir');
    pacer.flush();
    expect(frames.last, 'jawaban akhir');
    expect(pacer.isRevealing, isFalse);
    pacer.reset();
    expect(pacer.isRevealing, isFalse);
    pacer.updateTarget('baru', immediate: true);
    expect(frames.last, 'baru');
    pacer.dispose();
  });

}
