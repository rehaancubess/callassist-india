import 'package:callcentral/models/models.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// An assistant's calls appear in the Calls tab, but nothing stores them as
/// calls: the list is made from its requests. So what the tab shows is only as
/// fresh as the requests this phone has heard about — and pulling down there
/// asked the server for calls alone, which could never bring in a call that
/// finished while the phone was not listening.
void main() {
  AssistantTask request({
    AssistantTaskStatus status = AssistantTaskStatus.done,
    String? endReason,
    CallSummary? result,
    List<TranscriptLine> transcript = const [],
  }) => AssistantTask(
    id: 't1',
    title: 'Ask about football',
    target: 'him',
    phone: '+917022946056',
    request: 'Ask him if he is coming for football tomorrow morning',
    status: status,
    endReason: endReason,
    result: result,
    transcript: transcript,
  );

  const answered = CallSummary(
    outcome: 'He is coming, and can pick you up around 7:30.',
    next: 'Be ready by 7:30.',
  );

  test('a finished request fetched from the server joins the call list', () {
    final state = AppState();
    addTearDown(state.dispose);
    expect(state.calls, isEmpty);

    // What pulling down on the Calls tab now does as well.
    state.mergeTasks([request(result: answered)]);

    final call = state.calls.single;
    expect(call.kind, CallKind.assistant);
    expect(call.direction, CallDirection.outgoing);
    expect(call.summary?.outcome, answered.outcome);
  });

  test('a request tried again shows how the last try went', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.mergeTasks([
      request(status: AssistantTaskStatus.failed, endReason: 'no_answer'),
    ]);
    expect(state.calls.single.endReason, 'no_answer');
    expect(state.calls.single.summary, isNull);

    state.mergeTasks([request(result: answered)]);

    final call = state.calls.single;
    expect(call.endReason, isNull);
    expect(call.summary?.outcome, answered.outcome);
    expect(call.summary?.next, answered.next);
  });

  test('a new outcome does not bring back a transcript that was deleted', () {
    final state = AppState();
    addTearDown(state.dispose);
    const said = [
      TranscriptLine(speaker: 'Them', text: 'Yes, 7:30.', fromUser: false),
    ];
    state.mergeTasks([
      request(
        result: const CallSummary(outcome: 'No answer was received.'),
        transcript: said,
      ),
    ]);
    state.deleteAllTranscripts();
    expect(state.calls.single.transcript, isEmpty);

    state.mergeTasks([request(result: answered, transcript: said)]);

    expect(state.calls.single.summary?.outcome, answered.outcome);
    expect(state.calls.single.transcript, isEmpty);
  });

  test('hearing about the same finished request twice adds nothing', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.mergeTasks([request(result: answered)]);
    state.mergeTasks([request(result: answered)]);
    expect(state.calls, hasLength(1));
  });
}
