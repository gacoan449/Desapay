import 'package:flutter/widgets.dart';

enum SahabatAgentRunStatus {
  queued,
  running,
  needsApproval,
  completed,
  failed,
  cancelled,
}

class SahabatAgentRunState {
  const SahabatAgentRunState({required this.id, required this.status});

  final String id;
  final SahabatAgentRunStatus status;

  bool get isActive => status == SahabatAgentRunStatus.queued ||
      status == SahabatAgentRunStatus.running ||
      status == SahabatAgentRunStatus.needsApproval;

  SahabatAgentRunState transition(SahabatAgentRunStatus next) =>
      SahabatAgentRunState(id: id, status: next);

  static SahabatAgentRunStatus parse(Object? value) => switch (value) {
    'queued' => SahabatAgentRunStatus.queued,
    'running' => SahabatAgentRunStatus.running,
    'needs_approval' => SahabatAgentRunStatus.needsApproval,
    'completed' => SahabatAgentRunStatus.completed,
    'failed' => SahabatAgentRunStatus.failed,
    'cancelled' => SahabatAgentRunStatus.cancelled,
    _ => SahabatAgentRunStatus.failed,
  };
}

bool shouldResyncAgentRunOnLifecycle(AppLifecycleState state) =>
    state == AppLifecycleState.resumed;
