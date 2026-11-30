import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/models/models.dart';

/// A call booked for eight o'clock is placed by the PBX whether or not the app
/// is running. If the app forgets the task, the result comes back for something
/// that no longer exists and the user never sees it.
void main() {
  AssistantTask task({
    AssistantTaskStatus status = AssistantTaskStatus.scheduled,
    CallSummary? result,
  }) => AssistantTask(
    id: 't1',
    title: "Tell Priya you're late",
    target: 'Priya',
    phone: '+919845011234',
    request: 'Tell her you will be there in 20 minutes.',
    status: status,
    details: const [(label: "I'll say", value: 'There in 20 minutes')],
    whenLabel: '8:00 PM today',
    accent: 2,
    autoDecideMinor: false,
    result: result,
  );

  AssistantTask? roundTrip(AssistantTask original) =>
      AssistantTask.fromJson(original.toJson());

  group('keeping assistant tasks across a restart', () {
    test('a scheduled call is still there afterwards', () {
      final back = roundTrip(task())!;
      expect(back.id, 't1');
      expect(back.phone, '+919845011234');
      expect(back.status, AssistantTaskStatus.scheduled);
      expect(back.whenLabel, '8:00 PM today');
    });

    test('what the assistant was told to do is kept', () {
      expect(roundTrip(task())!.request, contains('20 minutes'));
    });

    test('the plan shown to the user is kept', () {
      expect(roundTrip(task())!.details.single.value, 'There in 20 minutes');
    });

    test('a finished result survives, including its facts', () {
      final back = roundTrip(
        task(
          status: AssistantTaskStatus.done,
          result: const CallSummary(
            outcome: 'Table booked for four at 8:15.',
            facts: [(label: 'When', value: '8:15 PM')],
          ),
        ),
      )!;
      expect(back.status, AssistantTaskStatus.done);
      expect(back.result!.outcome, 'Table booked for four at 8:15.');
      expect(back.result!.facts.single.value, '8:15 PM');
    });

    test('a task with no result stays without one', () {
      expect(roundTrip(task())!.result, isNull);
    });

    test('the auto-decide choice is not quietly reset to on', () {
      // It defaults to true, so a false that fails to persist changes what the
      // assistant is allowed to agree to on a real call.
      expect(roundTrip(task())!.autoDecideMinor, isFalse);
    });

    test('a task with no id is dropped rather than restored broken', () {
      expect(AssistantTask.fromJson(const {'title': 'Call'}), isNull);
    });

    test('an unknown status falls back rather than throwing', () {
      final json = task().toJson()..['status'] = 'martian';
      expect(AssistantTask.fromJson(json)!.status, AssistantTaskStatus.draft);
    });

    test('missing fields are survivable', () {
      expect(AssistantTask.fromJson(const {'id': 't9'})!.id, 't9');
    });
  });
}
