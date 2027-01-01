import '../models/ai_message.dart';

class StreamReduction {
  StreamReduction(List<AiMessage> messages, Set<String> changedMessageIds)
      : messages = List<AiMessage>.unmodifiable(messages),
        changedMessageIds = Set<String>.unmodifiable(changedMessageIds);
  StreamReduction.identity(this.messages) : changedMessageIds = const {};
  final List<AiMessage> messages;
  final Set<String> changedMessageIds;
}

/// Copy-on-write reducer. Every changed message and list is a new immutable snapshot.
class ImmutableStreamReducer {
  List<AiMessage> _messages = const [];
  List<AiMessage> get messages => _messages;
  StreamReduction replaceAll(Iterable<AiMessage> messages) {
    _messages = List<AiMessage>.unmodifiable(messages);
    return StreamReduction(_messages, _messages.map((m) => m.id).toSet());
  }
  StreamReduction append(AiMessage message) {
    _messages = List<AiMessage>.unmodifiable([..._messages, message]);
    return StreamReduction(_messages, {message.id});
  }
  StreamReduction appendText(String messageId, String delta, {String? status}) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index < 0 || delta.isEmpty && status == null) return StreamReduction.identity(_messages);
    final previous = _messages[index];
    final updated = previous.copyWith(content: previous.content + delta, status: status);
    final next = List<AiMessage>.of(_messages)..[index] = updated;
    _messages = List<AiMessage>.unmodifiable(next);
    return StreamReduction(_messages, {messageId});
  }
  StreamReduction updatePart(String messageId, AiPart part) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index < 0) return StreamReduction(_messages, const {});
    final previous = _messages[index];
    final parts = [...previous.parts];
    final partIndex = parts.indexWhere((p) => p.id == part.id && part.id.isNotEmpty);
    if (partIndex < 0) { parts.add(part); } else { parts[partIndex] = part; }
    final next = List<AiMessage>.of(_messages)..[index] = previous.copyWith(parts: parts);
    _messages = List<AiMessage>.unmodifiable(next);
    return StreamReduction(_messages, {messageId});
  }
}
