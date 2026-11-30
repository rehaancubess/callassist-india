import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/services/sip_service.dart';

/// What CallCentral understood from "call Priya at 8 and say I'll be 20
/// minutes". The user approves this before anyone's phone rings, so it has to
/// be readable and it has to be honest about what it could not work out.
void main() {
  String message({
    String who = 'Priya',
    String phone = '+919845011234',
    String when = 'now',
    String missing = '[]',
  }) =>
      '{"type":"plan","title":"Tell Priya you\'re late","who":"$who",'
      '"phone":"$phone","contact":"c1","when":"$when",'
      '"goal":"Tell her you will be there in 20 minutes.",'
      '"details":[{"label":"I\'ll say","value":"There in 20 minutes"}],'
      '"missing":$missing}';

  group('reading a plan', () {
    test('a complete plan is understood', () {
      final plan = RequestPlan.tryParse(message())!;
      expect(plan.who, 'Priya');
      expect(plan.phone, '+919845011234');
      expect(plan.contactId, 'c1');
      expect(plan.goal, 'Tell her you will be there in 20 minutes.');
      expect(plan.details.single.label, "I'll say");
      expect(plan.needsNumber, isFalse);
    });

    test('no number found is surfaced, not hidden', () {
      final plan = RequestPlan.tryParse(
        message(phone: '', missing: '["phone"]'),
      )!;
      expect(plan.needsNumber, isTrue);
    });

    test('a number claimed missing but present still counts as missing', () {
      // Trust the flag: the server is the one that checked.
      final plan = RequestPlan.tryParse(message(missing: '["phone"]'))!;
      expect(plan.needsNumber, isTrue);
    });

    test('a caption or a task result is not mistaken for a plan', () {
      expect(RequestPlan.tryParse('{"type":"caption","text":"Hi"}'), isNull);
      expect(RequestPlan.tryParse('{"type":"task","id":"t1"}'), isNull);
    });

    test('junk is ignored rather than thrown', () {
      for (final body in ['', 'not json', '[]', '{}']) {
        expect(RequestPlan.tryParse(body), isNull, reason: body);
      }
    });
  });

  group('saying when the call goes out', () {
    test('an immediate call reads as now', () {
      final plan = RequestPlan.tryParse(message())!;
      expect(plan.isScheduled, isFalse);
      expect(plan.whenLabel, 'Now');
    });

    test('a time later today says today', () {
      final today = DateTime.now();
      final at = DateTime(today.year, today.month, today.day, 20, 0);
      final plan = RequestPlan.tryParse(
        message(when: at.toIso8601String().split('.').first),
      )!;
      expect(plan.isScheduled, isTrue);
      expect(plan.whenLabel, '8:00 PM today');
    });

    test('a time tomorrow says tomorrow', () {
      final at = DateTime.now().add(const Duration(days: 1));
      final when = DateTime(at.year, at.month, at.day, 10, 30);
      final plan = RequestPlan.tryParse(
        message(when: when.toIso8601String().split('.').first),
      )!;
      expect(plan.whenLabel, '10:30 AM tomorrow');
    });

    test('midnight reads as 12 rather than 0', () {
      final at = DateTime.now().add(const Duration(days: 1));
      final when = DateTime(at.year, at.month, at.day, 0, 5);
      final plan = RequestPlan.tryParse(
        message(when: when.toIso8601String().split('.').first),
      )!;
      expect(plan.whenLabel, '12:05 AM tomorrow');
    });

    test(
      'an unreadable time falls back to now rather than showing nonsense',
      () {
        final plan = RequestPlan.tryParse(message(when: 'sometime'))!;
        expect(plan.whenLabel, 'Now');
      },
    );
  });
}
