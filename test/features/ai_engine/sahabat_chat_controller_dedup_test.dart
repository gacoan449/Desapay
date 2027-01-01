import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_engine/data/desapay_edge_provider.dart';
import 'package:desapay/features/ai_engine/models/sahabat_stream_event.dart';
import 'package:desapay/features/ai_engine/state/sahabat_chat_controller.dart';

void main() {
  test('duplicate sequence, duplicate event ID and cumulative done are applied once', () async {
    final provider = _ScriptedProvider();
    final controller = SahabatChatController(provider);

    final task = controller.send(
      text: 'Halo',
      payload: const {'message': 'Halo'},
      payg: true,
    );
    await Future<void>.delayed(Duration.zero);

    final stream = provider.streams.single;
    stream.add(const TextDeltaEvent('Halo.', seq: 0));
    stream.add(const TextDeltaEvent(' INI_DUPLIKAT', seq: 0));
    stream.add(const TextDeltaEvent(' Saya ', seq: 1));
    stream.add(const TextDeltaEvent(' JUGA_DUPLIKAT', seq: 1));
    stream.add(const TextDeltaEvent('Sahabat...', eventId: 'evt-3'));
    stream.add(const TextDeltaEvent('Sahabat...DUPLIKAT', eventId: 'evt-3'));
    stream.add(TerminalStreamEvent.done({
      'content': 'Halo. Saya Sahabat...',
    }));
    await stream.close();
    await task;

    expect(controller.messages.last.content, 'Halo. Saya Sahabat...');
    expect(controller.messages.last.status, 'complete');
    controller.dispose();
  });

  test('callbacks from a cancelled stream cannot contaminate the next answer', () async {
    final provider = _ScriptedProvider();
    final controller = SahabatChatController(provider);

    final firstTask = controller.send(
      text: 'pertama',
      payload: const {'message': 'pertama'},
      payg: true,
    );
    await Future<void>.delayed(Duration.zero);
    final oldStream = provider.streams.first;
    oldStream.add(const TextDeltaEvent('TEKS_LAMA', seq: 0));

    controller.stop();
    oldStream.add(const TextDeltaEvent('MASIH_LAMA', seq: 1));
    await oldStream.close();
    await firstTask;

    final nextTask = controller.send(
      text: 'kedua',
      payload: const {'message': 'kedua'},
      payg: true,
    );
    await Future<void>.delayed(Duration.zero);
    final newStream = provider.streams.last;
    newStream.add(const TextDeltaEvent('Halo. Saya Sahabat...', seq: 0));
    newStream.add(TerminalStreamEvent.done({}));
    await newStream.close();
    await nextTask;

    expect(controller.messages.last.content, 'Halo. Saya Sahabat...');
    expect(controller.messages.last.content, isNot(contains('TEKS_LAMA')));
    expect(controller.messages.last.content, isNot(contains('MASIH_LAMA')));
    controller.dispose();
  });

  test('snapshot frames replace text instead of appending their full prefix', () async {
    final provider = _ScriptedProvider();
    final controller = SahabatChatController(provider);

    final task = controller.send(
      text: 'snapshot',
      payload: const {'message': 'snapshot'},
      payg: true,
    );
    await Future<void>.delayed(Duration.zero);
    final stream = provider.streams.single;
    stream.add(const TextDeltaEvent('Halo', seq: 0));
    stream.add(const TextDeltaEvent(
      'Halo. Saya',
      seq: 1,
      isSnapshot: true,
    ));
    stream.add(const TextDeltaEvent(' Sahabat.', seq: 2));
    stream.add(TerminalStreamEvent.done({}));
    await stream.close();
    await task;

    expect(controller.messages.last.content, 'Halo. Saya Sahabat.');
    controller.dispose();
  });
}

class _ScriptedProvider extends DesapayEdgeProvider {
  _ScriptedProvider()
      : super(
          supabaseUrl: 'https://example.supabase.co',
          publishableKey: 'test-key',
          tokenProvider: _token,
        );

  static Future<String> _token() async => 'test-token';

  final List<StreamController<SahabatStreamEvent>> streams = [];

  @override
  Stream<SahabatStreamEvent> streamMessage({
    required Map<String, Object?> payload,
    required bool payg,
    required Completer<void> abort,
  }) {
    final stream = StreamController<SahabatStreamEvent>(sync: true);
    streams.add(stream);
    return stream.stream;
  }

  @override
  void close() {}
}
