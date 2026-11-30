import 'package:callcentral/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the app makes of a task document the worker wrote on its own.
///
/// Outbound tasks are created by the app, so their title and number were
/// always there. A call the assistant answered exists only from the worker's
/// side — and until now its next step and transcript were thrown away on the
/// way in, for outbound calls too.
void main() {
  final inbound = <String, dynamic>{
    'id': 'ind8280fe1cb08465e',
    'title': 'Incoming call from +917022946056',
    'phone': '+917022946056',
    'target': '+917022946056',
    'request': 'Answer this call and take a message.',
    'kind': 'inbound',
    'status': 'done',
    'result': {
      'outcome': 'Riana called about the report.',
      'facts': [
        {'label': 'caller', 'value': 'Riana'},
      ],
    },
    'next': 'Call Riana back after four.',
    'transcript': [
      "assistant: I'm Rehaan's AI assistant. Who's calling?",
      'them: My name is Riana',
      'them: it is about the report: the Q3 one',
    ],
  };

  test(
    'a call the assistant answered renders with its caller and next step',
    () {
      final task = AssistantTask.fromJson(inbound)!;
      expect(task.title, 'Incoming call from +917022946056');
      expect(task.phone, '+917022946056');
      expect(task.status, AssistantTaskStatus.done);
      expect(task.result?.outcome, 'Riana called about the report.');
      expect(task.result?.next, 'Call Riana back after four.');
    },
  );

  test('the cloud transcript is read the same way as the live one', () {
    final lines = AssistantTask.fromJson(inbound)!.transcript;
    expect(lines.map((l) => l.speaker), ['CallAssist', 'Them', 'Them']);
    expect(lines.map((l) => l.fromUser), [true, false, false]);
    // A colon inside the sentence must not split it.
    expect(lines.last.text, 'it is about the report: the Q3 one');
  });

  test('the next step survives being saved on the phone and read back', () {
    final task = AssistantTask.fromJson(inbound)!;
    final again = AssistantTask.fromJson(task.toJson())!;
    expect(again.result?.next, 'Call Riana back after four.');
  });

  test('a document with no next step or transcript still parses', () {
    final bare = Map<String, dynamic>.of(inbound)
      ..remove('next')
      ..remove('transcript');
    final task = AssistantTask.fromJson(bare)!;
    expect(task.result?.next, '');
    expect(task.transcript, isEmpty);
  });
}
