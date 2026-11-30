import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/models/models.dart';

/// A live call has two sources — captions of the other person, and whatever the
/// user typed — and they have to read as one conversation. Concatenating them
/// put everything the user typed below everything the other person said, which
/// is unreadable as soon as a call goes back and forth more than once.
void main() {
  final start = DateTime(2026, 8, 23, 16, 30);

  TranscriptLine heard(String text, int seconds) => TranscriptLine(
    speaker: 'Priya',
    text: text,
    fromUser: false,
    at: start.add(Duration(seconds: seconds)),
  );

  TranscriptLine typed(String text, int seconds) => TranscriptLine(
    speaker: 'You',
    text: text,
    fromUser: true,
    at: start.add(Duration(seconds: seconds)),
  );

  List<String> textsOf(List<TranscriptLine> lines) =>
      lines.map((line) => line.text).toList();

  group('ordering a live conversation', () {
    test('the two sides interleave in the order they happened', () {
      final thread = interleaveByTime(
        [heard('Hello?', 1), heard('Where are you?', 5)],
        [typed('One moment.', 3), typed('Outside Gate 2.', 7)],
      );
      expect(textsOf(thread), [
        'Hello?',
        'One moment.',
        'Where are you?',
        'Outside Gate 2.',
      ]);
    });

    test('a sentence typed early stays early', () {
      // The bug: this used to end up last, below everything ever said.
      final thread = interleaveByTime(
        [heard('Hello?', 10), heard('Still there?', 20)],
        [typed('I am here.', 1)],
      );
      expect(textsOf(thread).first, 'I am here.');
    });

    test('the other person speaking first reads first', () {
      final thread = interleaveByTime([heard('Hello?', 1)], [typed('Hi.', 2)]);
      expect(textsOf(thread), ['Hello?', 'Hi.']);
    });

    test('lines at the same moment keep the order they arrived', () {
      final thread = interleaveByTime([heard('Hello?', 4)], [typed('Hi.', 4)]);
      expect(textsOf(thread), ['Hello?', 'Hi.']);
    });

    test('a call where only the user types still reads correctly', () {
      final thread = interleaveByTime([], [
        typed('Hello.', 1),
        typed('Bye.', 2),
      ]);
      expect(textsOf(thread), ['Hello.', 'Bye.']);
    });

    test('a call where only the other person speaks still reads correctly', () {
      final thread = interleaveByTime([heard('Hello?', 1)], []);
      expect(textsOf(thread), ['Hello?']);
    });

    test('an empty call is an empty thread', () {
      expect(interleaveByTime([], []), isEmpty);
    });

    test('untimed lines are kept, never dropped', () {
      const untimed = TranscriptLine(
        speaker: 'You',
        text: 'From a saved record.',
        fromUser: true,
      );
      final thread = interleaveByTime([heard('Hello?', 1)], [untimed]);
      expect(textsOf(thread), containsAll(['Hello?', 'From a saved record.']));
    });

    test('who said what survives the merge', () {
      final thread = interleaveByTime([heard('Hello?', 1)], [typed('Hi.', 2)]);
      expect(thread.first.fromUser, isFalse);
      expect(thread.last.fromUser, isTrue);
      expect(thread.last.speaker, 'You');
    });
  });
}
