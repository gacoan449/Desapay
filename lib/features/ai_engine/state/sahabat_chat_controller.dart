import 'dart:async';
import 'package:flutter/foundation.dart';
import '../data/desapay_edge_provider.dart';
import '../models/ai_message.dart';
import '../models/sahabat_stream_event.dart';
import '../streaming/immutable_stream_reducer.dart';

class SahabatChatController extends ChangeNotifier {
  SahabatChatController(this.provider);
  final DesapayEdgeProvider provider;
  final ImmutableStreamReducer _reducer = ImmutableStreamReducer();
  Timer? _frameBatch;
  String _pendingDelta = '';
  String? _streamMessageId;
  Completer<void>? _abort;
  bool _sending = false;
  bool get sending => _sending;
  List<AiMessage> get messages => _reducer.messages;
  String? lastError;
  int? lastStatusCode;
  String lastErrorCode = '';
  List<String> lastMissingScopes = const [];
  Map<String, dynamic> lastTerminalData = const <String, dynamic>{};

  void hydrate(Iterable<AiMessage> messages) {
    _reducer.replaceAll(messages);
    notifyListeners();
  }

  Future<void> send({required String text, required Map<String, Object?> payload,
    required bool payg}) async {
    if (_sending || text.trim().isEmpty) return;
    _sending = true;
    lastError = null;
    lastStatusCode = null;
    lastErrorCode = '';
    lastMissingScopes = const [];
    lastTerminalData = const <String, dynamic>{};
    final userId = DateTime.now().microsecondsSinceEpoch.toString();
    final assistantId = '$userId-assistant';
    _reducer.append(AiMessage(id: userId, role: AiMessageRole.user, content: text.trim()));
    _reducer.append(AiMessage(id: assistantId, role: AiMessageRole.assistant, status: 'streaming'));
    _streamMessageId = assistantId;
    _abort = Completer<void>();
    notifyListeners();
    var terminal = false;
    try {
      await for (final event in provider.streamMessage(payload: payload, payg: payg, abort: _abort!)) {
        if (event is TextDeltaEvent) {
          _pendingDelta += event.text;
          _scheduleFlush();
        } else if (event is TerminalStreamEvent) {
          terminal = true;
          lastTerminalData = Map<String, dynamic>.unmodifiable(event.data);
          _flush();
          _reducer.appendText(assistantId, '', status: event.isError ? 'error' : 'complete');
          if (event.isError) {
            lastError = (event.data['message'] ?? 'Jawaban tidak dapat diselesaikan.').toString();
            lastErrorCode = (event.data['error'] ?? event.data['code'] ?? '').toString();
            final missing = event.data['missing_scopes'] ?? event.data['missing'];
            if (missing is List) lastMissingScopes = List<String>.unmodifiable(missing.map((value) => value.toString()));
          }
        } else if (event is ToolStreamEvent) {
          _reducer.updatePart(assistantId, AiPart(type: event.kind,
            id: (event.data['id'] ?? '').toString(), data: event.data));
          _notifyBatched();
        } else if (event is ReasoningSummaryEvent) {
          _reducer.updatePart(assistantId, AiPart(type: 'reasoning_summary', data: {'summary': event.summary}));
          _notifyBatched();
        } else if (event is SourceStreamEvent) {
          _reducer.updatePart(assistantId, AiPart(type: 'source', data: event.data));
          _notifyBatched();
        } else if (event is StructuredStreamEvent) {
          _reducer.updatePart(assistantId, AiPart(type: event.kind,
            id: (event.data['id'] ?? '').toString(), data: event.data));
          _notifyBatched();
        }
      }
      if (!terminal && _abort?.isCompleted != true) {
        _flush();
        _reducer.appendText(assistantId, '', status: 'interrupted');
        lastError = 'Aliran berhenti sebelum event selesai diterima.';
      }
    } catch (error) {
      _flush();
      _reducer.appendText(assistantId, '', status: 'error');
      if (error is SahabatRequestException) {
        lastError = error.safeMessage;
        lastStatusCode = error.statusCode;
        lastErrorCode = error.code;
        lastMissingScopes = List<String>.unmodifiable(error.missingScopes);
      } else {
        lastError = 'Sahabat tidak dapat tersambung.';
      }
    } finally {
      _frameBatch?.cancel();
      _frameBatch = null;
      _flush();
      _sending = false;
      _abort = null;
      _streamMessageId = null;
      notifyListeners();
    }
  }

  void stop() {
    if (!_sending) return;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    _flush();
    if (_streamMessageId case final id?) {
      _reducer.appendText(id, '', status: 'cancelled');
    }
    _sending = false;
    notifyListeners();
  }

  void _scheduleFlush() {
    _frameBatch ??= Timer(const Duration(milliseconds: 16), () {
      _frameBatch = null; _flush(); notifyListeners();
    });
  }
  void _flush() {
    final id = _streamMessageId;
    if (id != null && _pendingDelta.isNotEmpty) {
      _reducer.appendText(id, _pendingDelta);
      _pendingDelta = '';
    }
  }
  void _notifyBatched() {
    _frameBatch ??= Timer(const Duration(milliseconds: 16), () {
      _frameBatch = null; notifyListeners();
    });
  }
  @override
  void dispose() {
    _frameBatch?.cancel();
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    provider.close();
    super.dispose();
  }
}
