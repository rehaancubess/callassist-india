import 'package:callcentral/models/models.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/state/session_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Calls tab used to be permanently empty: nothing ever recorded a call.
Future<AppState> reopen() async {
  final state = AppState();
  await state.restore(await SessionStore.open());
  return state;
}

Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 400));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  const priya = Contact(
    id: 'c1',
    name: 'Priya',
    phone: '+919845011234',
    role: 'Dentist',
    accent: 2,
  );

  List<TranscriptLine> conversation() => [
    TranscriptLine(
      speaker: 'Priya',
      text: 'Hello?',
      fromUser: false,
      at: DateTime.now(),
    ),
    TranscriptLine(
      speaker: 'You',
      text: 'I will be late.',
      fromUser: true,
      spokenAloud: true,
      at: DateTime.now(),
    ),
  ];

  CallRecord call({
    DateTime? at,
    List<TranscriptLine> transcript = const [],
    CallDirection direction = CallDirection.outgoing,
  }) => CallRecord.fromCall(
    contact: priya,
    startedAt: at ?? DateTime.now(),
    duration: '01:05',
    direction: direction,
    transcript: transcript,
  );

  group('who a call was with', () {
    // A number reaches the same phone however it was written down, and a call
    // recorded before the contact existed should still show their name once
    // it does.
    test('the same number in three spellings is one person', () {
      expect(samePhone('+919845011234', '09845011234'), isTrue);
      expect(samePhone('98450 11234', '+91 98450 11234'), isTrue);
      expect(samePhone('9845011234', '9845011235'), isFalse);
      expect(samePhone('', '9845011234'), isFalse);
    });

    test('a number saved to contacts later stops showing as digits', () {
      final state = AppState();
      addTearDown(state.dispose);
      // Recorded from caller ID, before anyone saved them.
      state.recordCall(
        CallRecord.fromCall(
          contact: const Contact(
            id: '+919845011234',
            name: '+919845011234',
            phone: '+919845011234',
          ),
          startedAt: DateTime.now(),
          duration: '00:42',
          direction: CallDirection.incoming,
        ),
      );
      expect(state.nameForCall(state.calls.first), '+919845011234');

      state.addContact(priya);
      expect(state.nameForCall(state.calls.first), 'Priya');
    });

    test('an unknown number shows the number, not a stored word', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.addContact(priya);
      state.recordCall(
        CallRecord.fromCall(
          contact: const Contact(id: 'x', name: 'Airtel', phone: '121'),
          startedAt: DateTime.now(),
          duration: '00:10',
          direction: CallDirection.incoming,
        ),
      );
      expect(state.nameForCall(state.calls.first), '121');
    });
  });

  group('a call record', () {
    test('keeps who, when, how long and what was said', () {
      final original = call(
        transcript: conversation(),
        direction: CallDirection.incoming,
      );
      final back = CallRecord.fromJson(original.toJson())!;

      expect(back.id, original.id);
      expect(back.contactName, 'Priya');
      expect(back.phone, '+919845011234');
      expect(back.direction, CallDirection.incoming);
      expect(back.duration, '01:05');
      expect(
        back.startedAt!.millisecondsSinceEpoch,
        original.startedAt!.millisecondsSinceEpoch,
      );
      expect(back.transcript.map((l) => l.text), ['Hello?', 'I will be late.']);
      expect(back.transcript.last.spokenAloud, isTrue);
    });

    test('the cloud copy never carries the transcript', () {
      final cloud = call(transcript: conversation()).toCloudJson();
      expect(cloud.containsKey('transcript'), isFalse);
    });

    test('a record with no start time is ignored rather than guessed', () {
      expect(CallRecord.fromJson({'id': 'x', 'contactName': 'Priya'}), isNull);
    });

    test('is grouped under the day a phone app would show', () {
      final now = DateTime(2026, 9, 11, 22);
      expect(CallRecord.dayGroupFor(DateTime(2026, 9, 11, 9), now), 'Today');
      expect(
        CallRecord.dayGroupFor(DateTime(2026, 9, 10, 23), now),
        'Yesterday',
      );
      expect(CallRecord.dayGroupFor(DateTime(2026, 8, 12), now), '12 August');
    });

    test('shows a twelve-hour time', () {
      expect(CallRecord.timeLabelFor(DateTime(2026, 9, 11, 0, 5)), '12:05 AM');
      expect(CallRecord.timeLabelFor(DateTime(2026, 9, 11, 13, 30)), '1:30 PM');
    });
  });

  group('call history', () {
    test('a call shows up newest first and survives a restart', () async {
      final first = await reopen();
      final older = call(
        at: DateTime.now().subtract(const Duration(minutes: 2)),
      );
      final newer = call(transcript: conversation());
      first
        ..recordCall(older)
        ..recordCall(newer);
      await settle();
      first.dispose();

      final second = await reopen();
      addTearDown(second.dispose);

      expect(second.calls.map((c) => c.id), [newer.id, older.id]);
      expect(second.calls.first.transcript, hasLength(2));
    });

    test('recording a call mirrors it to the cloud', () async {
      final state = await reopen();
      addTearDown(state.dispose);
      final saved = <CallRecord>[];
      state.onCallSaved = saved.add;

      state.recordCall(call());

      expect(saved, hasLength(1));
    });

    test('an expired transcript is dropped but the call stays', () async {
      final first = await reopen();
      first
        ..retention = TranscriptRetention.oneDay
        ..recordCall(
          call(
            at: DateTime.now().subtract(const Duration(days: 2)),
            transcript: conversation(),
          ),
        );
      await settle();
      first.dispose();

      final second = await reopen();
      addTearDown(second.dispose);

      expect(second.calls, hasLength(1));
      expect(second.calls.single.transcript, isEmpty);
    });

    test('deleting a call removes the cloud copy too', () async {
      final state = await reopen();
      addTearDown(state.dispose);
      final removed = <String>[];
      state.onCallRemoved = removed.add;
      final made = call();

      state
        ..recordCall(made)
        ..deleteCall(made.id);

      expect(state.calls, isEmpty);
      expect(removed, [made.id]);
    });

    test(
      'cloud history keeps this phone\'s transcripts and unsynced calls',
      () async {
        final state = await reopen();
        addTearDown(state.dispose);
        final synced = call(
          at: DateTime.now().subtract(const Duration(minutes: 1)),
          transcript: conversation(),
        );
        final unsynced = call();
        state
          ..recordCall(synced)
          ..recordCall(unsynced);

        state.mergeCalls([CallRecord.fromJson(synced.toCloudJson())!]);

        expect(state.calls.map((c) => c.id), [unsynced.id, synced.id]);
        expect(state.calls.last.transcript, hasLength(2));
      },
    );

    test('signing out forgets the history on this phone', () async {
      final first = await reopen();
      first
        ..recordCall(call(transcript: conversation()))
        ..signOut();
      await settle();
      first.dispose();

      final second = await reopen();
      addTearDown(second.dispose);

      expect(second.calls, isEmpty);
    });
  });
}
