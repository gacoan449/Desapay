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
  Completer<void>? _streamFinished;
  StreamSubscription<SahabatStreamEvent>? _activeSub;
  final Set<String> _seenDeltaKeys = <String>{};
  final Map<String, int> _lastSeqByMsg = <String, int>{};

  int _activeRunEpoch = 0;
  bool _sending = false;
  bool _disposed = false;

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

  Future<void> send({
    required String text,
    required Map<String, Object?> payload,
    required bool payg,
  }) async {
    if (_sending || _disposed || text.trim().isEmpty) return;

    // Invalidate callbacks first, then await cancellation before opening a new SSE request.
    final epoch = ++_activeRunEpoch;
    final previous = _activeSub;
    _activeSub = null;
    await previous?.cancel();
    if (epoch != _activeRunEpoch || _disposed) return;

    _frameBatch?.cancel();
    _frameBatch = null;
    _pendingDelta = '';
    _seenDeltaKeys.clear();
    _lastSeqByMsg.clear();

    _sending = true;
    lastError = null;
    lastStatusCode = null;
    lastErrorCode = '';
    lastMissingScopes = const [];
    lastTerminalData = const <String, dynamic>{};

    final userId = DateTime.now().microsecondsSinceEpoch.toString();
    final assistantId = '$userId-assistant';
    _reducer.append(
      AiMessage(id: userId, role: AiMessageRole.user, content: text.trim()),
    );
    _reducer.append(
      AiMessage(
        id: assistantId,
        role: AiMessageRole.assistant,
        status: 'streaming',
      ),
    );
    _streamMessageId = assistantId;

    final abort = Completer<void>();
    final finished = Completer<void>();
    _abort = abort;
    _streamFinished = finished;
    notifyListeners();

    var terminal = false;

    void completeStream() {
      if (!finished.isCompleted) finished.complete();
    }

    void recordFailure(Object error) {
      if (epoch != _activeRunEpoch || _disposed || terminal) return;
      terminal = true;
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
      notifyListeners();
      completeStream();
    }

    try {
      final stream = provider.streamMessage(
        payload: payload,
        payg: payg,
        abort: abort,
      );
      _activeSub = stream.listen(
        (event) {
          if (epoch != _activeRunEpoch || _disposed || terminal) return;

          if (event is TextDeltaEvent) {
            if (!_acceptTextEvent(assistantId, event)) return;
            if (event.isSnapshot) {
              _pendingDelta = '';
              _frameBatch?.cancel();
              _frameBatch = null;
              _reducer.replaceText(assistantId, event.text);
              _notifyBatched(epoch);
            } else {
              _pendingDelta += event.text;
              _scheduleFlush(epoch);
            }
          } else if (event is TerminalStreamEvent) {
            terminal = true;
            lastTerminalData = Map<String, dynamic>.unmodifiable(event.data);
            final finalText = event.data['content'] ?? event.data['reply'];
            if (!event.isError && finalText is String && finalText.isNotEmpty) {
              _pendingDelta = '';
              _frameBatch?.cancel();
              _frameBatch = null;
              _reducer.replaceText(
                assistantId,
                finalText,
                status: event.isError ? 'error' : 'complete',
              );
            } else {
              _flush();
              _reducer.appendText(
                assistantId,
                '',
                status: event.isError ? 'error' : 'complete',
              );
            }

            if (event.isError) {
              lastError = (event.data['message'] ??
                      'Jawaban tidak dapat diselesaikan.')
                  .toString();
              lastErrorCode =
                  (event.data['error'] ?? event.data['code'] ?? '').toString();
              final missing =
                  event.data['missing_scopes'] ?? event.data['missing'];
              if (missing is List) {
                lastMissingScopes = List<String>.unmodifiable(
                  missing.map((value) => value.toString()),
                );
              }
            }
            notifyListeners();
            completeStream();
          } else if (event is ToolStreamEvent) {
            _reducer.updatePart(
              assistantId,
              AiPart(
                type: event.kind,
                id: (event.data['id'] ?? '').toString(),
                data: event.data,
              ),
            );
            _notifyBatched(epoch);
          } else if (event is ReasoningSummaryEvent) {
            _reducer.updatePart(
              assistantId,
              AiPart(
                type: 'reasoning_summary',
                data: {'summary': event.summary},
              ),
            );
            _notifyBatched(epoch);
          } else if (event is SourceStreamEvent) {
            _reducer.updatePart(
              assistantId,
              AiPart(type: 'source', data: event.data),
            );
            _notifyBatched(epoch);
          } else if (event is StructuredStreamEvent) {
            _reducer.updatePart(
              assistantId,
              AiPart(
                type: event.kind,
                id: (event.data['id'] ?? '').toString(),
                data: event.data,
              ),
            );
            _notifyBatched(epoch);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          recordFailure(error);
        },
        onDone: () {
          if (epoch != _activeRunEpoch || _disposed) return;
          if (!terminal && !abort.isCompleted) {
            _flush();
            _reducer.appendText(
              assistantId,
              '',
              status: 'interrupted',
            );
            lastError = 'Aliran berhenti sebelum event selesai diterima.';
            notifyListeners();
          }
          completeStream();
        },
        cancelOnError: false,
      );

      await finished.future;
    } catch (error) {
      recordFailure(error);
      completeStream();
    } finally {
      // A stopped or superseded request must never clean up the newer request's state.
      if (epoch == _activeRunEpoch && !_disposed) {
        _frameBatch?.cancel();
        _frameBatch = null;
        _flush();
        _activeSub = null;
        _sending = false;
        _abort = null;
        _streamFinished = null;
        _streamMessageId = null;
        _seenDeltaKeys.clear();
        _lastSeqByMsg.clear();
        notifyListeners();
      }
    }
  }

  bool _acceptTextEvent(String messageId, TextDeltaEvent event) {
    final eventId = event.eventId?.trim();
    if (eventId != null && eventId.isNotEmpty) {
      if (!_seenDeltaKeys.add('$messageId:$eventId')) return false;
    }
    final seq = event.seq;
    if (seq != null) {
      final previous = _lastSeqByMsg[messageId] ?? -1;
      if (seq <= previous) return false;
      _lastSeqByMsg[messageId] = seq;
    }
    return true;
  }

  void stop() {
    if (!_sending) return;

    // Invalidate already queued callbacks before signalling cancellation.
    ++_activeRunEpoch;
    final subscription = _activeSub;
    _activeSub = null;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();

    _frameBatch?.cancel();
    _frameBatch = null;
    _flush();
    if (_streamMessageId case final id?) {
      _reducer.appendText(id, '', status: 'cancelled');
    }

    _pendingDelta = '';
    _streamMessageId = null;
    _sending = false;
    _abort = null;
    final finished = _streamFinished;
    _streamFinished = null;
    if (finished != null && !finished.isCompleted) finished.complete();
    if (subscription != null) unawaited(subscription.cancel());
    notifyListeners();
  }

  void _scheduleFlush(int epoch) => _scheduleFrameUpdate(epoch);

  void _notifyBatched(int epoch) => _scheduleFrameUpdate(epoch);

  void _scheduleFrameUpdate(int epoch) {
    _frameBatch ??= Timer(const Duration(milliseconds: 16), () {
      _frameBatch = null;
      if (epoch != _activeRunEpoch || _disposed) return;
      // One batched frame flushes text before notifying listeners.
      _flush();
      notifyListeners();
    });
  }

  void _flush() {
    final id = _streamMessageId;
    final delta = _pendingDelta;
    // Clear before reducing/notifying so a later frame cannot append this batch twice.
    _pendingDelta = '';
    if (id != null && delta.isNotEmpty) {
      _reducer.appendText(id, delta);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_activeRunEpoch;
    _frameBatch?.cancel();
    _frameBatch = null;
    final abort = _abort;
    if (abort != null && !abort.isCompleted) abort.complete();
    final finished = _streamFinished;
    if (finished != null && !finished.isCompleted) finished.complete();
    final subscription = _activeSub;
    _activeSub = null;
    if (subscription != null) unawaited(subscription.cancel());
    provider.close();
    super.dispose();
  }
}
