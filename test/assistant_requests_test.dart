import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/assistant/new_request_screen.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the agreed changes to requests, retries, history and contacts promise.
void main() {
  const amma = Contact(id: 'c1', name: 'Amma', phone: '+91 98450 11234');

  AssistantTask task({
    String id = 't1',
    String target = 'he',
    String phone = '9845011234',
    AssistantTaskStatus status = AssistantTaskStatus.done,
    bool inbound = false,
    String? endReason,
    int attempt = 0,
    int retryMinutes = 0,
  }) => AssistantTask(
    id: id,
    title: 'Ask him',
    target: target,
    phone: phone,
    request: 'Ask him if Friday works',
    status: status,
    inbound: inbound,
    endReason: endReason,
    attempt: attempt,
    retryMinutes: retryMinutes,
  );

  group('who a request is with', () {
    test('a word from the request never names the call', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.upsertTask(task(phone: '+919000000001'));

      expect(state.nameForTask(state.tasks.single), '+919000000001');
      expect(state.nameForCall(state.calls.single), '+919000000001');
      expect(state.calls.single.contactName, '+919000000001');
    });

    test('a saved contact names it, however the number is written', () {
      final state = AppState()..addContact(amma);
      addTearDown(state.dispose);
      state.upsertTask(task(phone: '09845011234'));

      expect(state.nameForTask(state.tasks.single), 'Amma');
      expect(state.nameForCall(state.calls.single), 'Amma');
    });

    test('a list title is the first few words, as typed', () {
      expect(requestTitle('Ask if Friday works'), 'Ask if Friday works');
      expect(
        requestTitle('Ask them if the table for four is still free tonight'),
        'Ask them if the table for…',
      );
    });

    test('retry choices read the way they are offered', () {
      expect(AssistantTask.retryChoices.map(retryLabel), [
        "Don't retry",
        '5 min',
        '15 min',
        '30 min',
        '1 hour',
      ]);
    });
  });

  group('incoming and outgoing', () {
    test('a call the assistant answered is incoming', () {
      final state = AppState();
      addTearDown(state.dispose);
      state
        ..upsertTask(task(id: 'in1', inbound: true))
        ..upsertTask(task(id: 'out1'));

      final incoming = state
          .callsByDayFor(incoming: true)
          .values
          .expand((c) => c);
      final outgoing = state
          .callsByDayFor(incoming: false)
          .values
          .expand((c) => c);
      expect(incoming.map((c) => c.id), ['task-in1']);
      expect(outgoing.map((c) => c.id), ['task-out1']);
    });

    test('an older inbound record filed as outgoing is corrected', () {
      final state = AppState();
      addTearDown(state.dispose);
      final saved = <CallRecord>[];
      state
        ..recordCall(
          const CallRecord(
            id: 'task-in2',
            contactName: 'he',
            phone: '9845011234',
            timeLabel: 'Incoming',
            dayGroup: 'Earlier',
            duration: '',
            direction: CallDirection.outgoing,
            kind: CallKind.assistant,
          ),
        )
        ..onCallSaved = saved.add
        ..mergeTasks([task(id: 'in2', inbound: true)]);

      expect(state.calls.single.direction, CallDirection.incoming);
      expect(saved.single.id, 'task-in2');
    });

    test('a missed call on an accessible line still counts as incoming', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.recordCall(
        CallRecord.fromCall(
          contact: amma,
          startedAt: DateTime.now(),
          duration: '00:00',
          direction: CallDirection.missed,
        ),
      );
      expect(state.callsByDayFor(incoming: true), isNotEmpty);
      expect(state.callsByDayFor(incoming: false), isEmpty);
    });

    test('an outgoing call nobody picked up says so', () {
      final state = AppState();
      addTearDown(state.dispose);
      state
        ..upsertTask(
          task(
            id: 'a',
            status: AssistantTaskStatus.failed,
            endReason: 'noAnswer',
          ),
        )
        ..upsertTask(
          task(id: 'b', status: AssistantTaskStatus.failed, endReason: 'busy'),
        )
        ..upsertTask(
          task(
            id: 'c',
            status: AssistantTaskStatus.failed,
            endReason: 'failed',
          ),
        )
        // Answered, but could not get what was asked for: it still happened.
        ..upsertTask(task(id: 'd', status: AssistantTaskStatus.failed));

      String? label(String id) =>
          state.calls.firstWhere((c) => c.id == 'task-$id').endLabel;
      expect(label('a'), 'No answer');
      expect(label('b'), 'Busy');
      expect(label('c'), 'Failed');
      expect(label('d'), isNull);
    });
  });

  group('trying again', () {
    test('a retry puts the request back to waiting, not failed', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.upsertTask(
        task(status: AssistantTaskStatus.calling, retryMinutes: 15),
      );

      state.applyTaskUpdate(
        TaskUpdate.tryParse(
          '{"type":"task","id":"t1","done":false,'
          '"summary":"Nobody answered. Trying again at 3:45 PM.",'
          '"retryingAt":"3:45 PM today","attempt":1,"endReason":"noAnswer"}',
        )!,
      );

      final waiting = state.tasks.single;
      expect(waiting.status, AssistantTaskStatus.scheduled);
      expect(waiting.retrying, isTrue);
      expect(waiting.whenLabel, '3:45 PM today');
      expect(waiting.attempt, 1);
      // Not in the history yet: the call has not finished trying.
      expect(state.calls, isEmpty);
    });

    test('after the last try it is failed, with the reason', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.upsertTask(
        task(
          status: AssistantTaskStatus.scheduled,
          attempt: 3,
          retryMinutes: 5,
        ),
      );

      state.applyTaskUpdate(
        TaskUpdate.tryParse(
          '{"type":"task","id":"t1","done":false,'
          '"summary":"That number was busy.","endReason":"busy"}',
        )!,
      );

      expect(state.tasks.single.status, AssistantTaskStatus.failed);
      expect(state.calls.single.endLabel, 'Busy');
    });

    test('the retry choice survives the cloud round trip', () {
      final back = AssistantTask.fromJson(
        task(retryMinutes: 30, attempt: 2, endReason: 'noAnswer').toJson(),
      )!;
      expect(back.retryMinutes, 30);
      expect(back.attempt, 2);
      expect(back.endReason, 'noAnswer');
    });

    test('an inbound task written by the server is recognised', () {
      final inbound = AssistantTask.fromJson({
        'id': 'inabc',
        'kind': 'inbound',
        'status': 'done',
        'phone': '+919845011234',
      })!;
      final older = AssistantTask.fromJson({
        'id': 'indef',
        'whenLabel': 'Incoming',
        'status': 'done',
      })!;
      expect(inbound.inbound, isTrue);
      expect(older.inbound, isTrue);
      expect(AssistantTask.fromJson({'id': 'x'})!.inbound, isFalse);
    });
  });

  group('contacts from the phone', () {
    test('adds new people and updates changed ones, keeping what was set', () {
      final state = AppState()
        ..addContact(
          const Contact(
            id: 'device-1',
            name: 'Mum',
            phone: '09845011234',
            role: 'Family',
            speaksLanguage: 'kn',
            favourite: true,
          ),
        );
      addTearDown(state.dispose);
      final saved = <Contact>[];
      state.onContactSaved = saved.add;

      final result = state.mergeDeviceContacts(const [
        Contact(id: 'device-1', name: 'Amma', phone: '+91 98450 11234'),
        Contact(id: 'device-2', name: 'Priya', phone: '+91 90000 00002'),
      ]);

      expect(result.added, 1);
      expect(result.updated, 1);
      final amma = state.contactById('device-1')!;
      expect(amma.name, 'Amma');
      expect(amma.role, 'Family');
      expect(amma.speaksLanguage, 'kn');
      expect(amma.favourite, isTrue);
      expect(saved.map((c) => c.id), unorderedEquals(['device-1', 'device-2']));
    });

    test('never removes anyone, and a +91 spelling is not a new person', () {
      final state = AppState()
        ..addContact(
          const Contact(id: 'c1', name: 'Dentist', phone: '9845011234'),
        )
        ..addContact(const Contact(id: 'c2', name: 'Cab', phone: '9000000003'));
      addTearDown(state.dispose);

      final result = state.mergeDeviceContacts(const [
        Contact(id: 'device-9', name: 'Dentist', phone: '+919845011234'),
      ]);

      expect(result.added, 0);
      expect(result.updated, 0);
      expect(state.contacts.map((c) => c.id), unorderedEquals(['c1', 'c2']));
    });

    test('an unchanged address book writes nothing', () {
      final state = AppState()
        ..addContact(
          const Contact(id: 'device-1', name: 'Amma', phone: '9845011234'),
        );
      addTearDown(state.dispose);
      final saved = <Contact>[];
      state.onContactSaved = saved.add;

      state.mergeDeviceContacts(const [
        Contact(id: 'device-1', name: 'Amma', phone: '+91 98450 11234'),
      ]);

      expect(saved, isEmpty);
    });
  });
}
