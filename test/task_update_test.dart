import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/services/sip_service.dart';

/// The result of an assistant call arrives as its own message, often minutes
/// after the request and while the user is elsewhere in the app. Parsing it has
/// to be forgiving of anything the server sends and still never crash.
void main() {
  String message({
    String id = 't1',
    bool done = true,
    String summary = 'Table booked for four at 8:15.',
    String facts = '[{"label":"When","value":"8:15 PM"}]',
    String next = '',
  }) =>
      '{"type":"task","id":"$id","done":$done,"summary":"$summary",'
      '"facts":$facts,"next":"$next","transcript":["assistant: Hello","them: Hi"]}';

  group('reading the result of an assistant call', () {
    test('a finished call is understood', () {
      final update = TaskUpdate.tryParse(message())!;
      expect(update.id, 't1');
      expect(update.done, isTrue);
      expect(update.summary, 'Table booked for four at 8:15.');
      expect(update.facts.single.label, 'When');
      expect(update.facts.single.value, '8:15 PM');
      expect(update.transcript, ['assistant: Hello', 'them: Hi']);
    });

    test('a call that did not achieve the request is not marked done', () {
      final update = TaskUpdate.tryParse(message(done: false))!;
      expect(update.done, isFalse);
    });

    test('anything still left for the user is carried', () {
      final update = TaskUpdate.tryParse(message(next: 'Bring your ID.'))!;
      expect(update.next, 'Bring your ID.');
    });

    test('a caption is not mistaken for a result', () {
      const caption = '{"type":"caption","kind":"final","text":"Hello"}';
      expect(TaskUpdate.tryParse(caption), isNull);
    });

    test('a result with no id is refused, since it belongs to no task', () {
      expect(TaskUpdate.tryParse('{"type":"task","summary":"done"}'), isNull);
    });

    test('malformed facts are dropped rather than breaking the result', () {
      final update = TaskUpdate.tryParse(
        message(facts: '[{"label":"When"},"nonsense",{"value":"8:15"}]'),
      )!;
      expect(update.facts, isEmpty);
      expect(update.summary, isNotEmpty);
    });

    test('junk is ignored rather than thrown', () {
      for (final body in ['', 'not json', '[]', '{}', '{"type":"task"}']) {
        expect(TaskUpdate.tryParse(body), isNull, reason: body);
      }
    });

    test('missing optional fields fall back to empty', () {
      final update = TaskUpdate.tryParse('{"type":"task","id":"t9"}')!;
      expect(update.summary, '');
      expect(update.facts, isEmpty);
      expect(update.transcript, isEmpty);
      expect(update.done, isFalse);
    });
  });
}
