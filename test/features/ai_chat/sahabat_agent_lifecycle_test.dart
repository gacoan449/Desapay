import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_chat/models/sahabat_agent_run_state.dart';

void main() {
  test('agent run moves running to needs approval to completed', () {
    final running = SahabatAgentRunState(
      id: 'run-1',
      status: SahabatAgentRunStatus.running,
    );
    final waiting = running.transition(SahabatAgentRunStatus.needsApproval);
    final completed = waiting.transition(SahabatAgentRunStatus.completed);

    expect(running.isActive, isTrue);
    expect(waiting.isActive, isTrue);
    expect(waiting.status, SahabatAgentRunStatus.needsApproval);
    expect(completed.isActive, isFalse);
    expect(completed.status, SahabatAgentRunStatus.completed);
  });

  test('run resync is triggered only when app resumes', () {
    expect(shouldResyncAgentRunOnLifecycle(AppLifecycleState.paused), isFalse);
    expect(shouldResyncAgentRunOnLifecycle(AppLifecycleState.inactive), isFalse);
    expect(shouldResyncAgentRunOnLifecycle(AppLifecycleState.resumed), isTrue);
  });
}
