import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_engine/models/ai_message.dart';
import 'package:desapay/features/ai_engine/streaming/immutable_stream_reducer.dart';

void main() {
  test('stream deltas use immutable copy-on-write snapshots', () {
    final reducer = ImmutableStreamReducer();
    reducer.append(AiMessage(id: 'assistant-1', role: AiMessageRole.assistant, content: 'Halo'));
    final before = reducer.messages;
    final result = reducer.appendText('assistant-1', ' dunia');
    expect(before.single.content, 'Halo');
    expect(result.messages.single.content, 'Halo dunia');
    expect(result.changedMessageIds, {'assistant-1'});
    expect(identical(before, result.messages), isFalse);
    expect(identical(before.single, result.messages.single), isFalse);
  });

  test('replaceText overwrites cumulative snapshots instead of appending', () {
    final reducer = ImmutableStreamReducer();
    reducer.append(AiMessage(
      id: 'assistant-2',
      role: AiMessageRole.assistant,
      content: 'Halo',
    ));
    final result = reducer.replaceText('assistant-2', 'Halo. Saya Sahabat...');
    expect(result.messages.single.content, 'Halo. Saya Sahabat...');
  });

  test('unknown message id does not mutate the snapshot', () {
    final reducer = ImmutableStreamReducer();
    final before = reducer.messages;
    final result = reducer.appendText('missing', 'x');
    expect(identical(before, result.messages), isTrue);
    expect(result.changedMessageIds, isEmpty);
  });
}
