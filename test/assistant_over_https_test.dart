import 'package:callcentral/models/models.dart';
import 'package:callcentral/services/account_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Assistant requests travel over HTTPS, not the handset's SIP registration.
///
/// The old path sent them as SIP MESSAGE, which meant asking the server to
/// place a call required this phone to be registered — and silently capped the
/// body at 1024 bytes, so a request with a full contact list had to be
/// gzipped, base64'd and trimmed to fit.
class FakeAccount extends AccountService {
  FakeAccount(this.result);

  final Map<String, dynamic> result;
  Object? failure;
  String? path;
  Map<String, dynamic>? sent;

  @override
  Future<Map<String, dynamic>> request(
    String method,
    String route, [
    Map<String, dynamic>? data,
  ]) async {
    expect(method, 'POST');
    path = route;
    sent = data;
    if (failure != null) throw failure!;
    return result;
  }
}

void main() {
  group('reading a request into a plan', () {
    test('sends the request with contacts and parses the plan back', () async {
      final account = FakeAccount({
        'plan': {
          'title': 'Book a table',
          'who': 'Amma',
          'phone': '+919845011234',
          'goal': 'Ask if Friday works',
          'when': 'now',
          'details': [
            {'label': 'party', 'value': 'four'},
          ],
        },
      });

      final plan = await account.planRequest(
        'ask amma about friday',
        contacts: const [
          Contact(id: 'c1', name: 'Amma', phone: '+919845011234'),
        ],
      );

      expect(account.path, '/v1/assistant/plan');
      expect(account.sent!['request'], 'ask amma about friday');
      expect((account.sent!['contacts'] as List).single, {
        'id': 'c1',
        'name': 'Amma',
        'phone': '+919845011234',
      });
      expect(plan!.who, 'Amma');
      expect(plan.phone, '+919845011234');
      expect(plan.details.single.value, 'four');
      // No 'type' tag over HTTPS: the route already said what was asked for.
      expect(plan.title, 'Book a table');
    });

    test('an empty request never reaches the server', () async {
      final account = FakeAccount(const {});
      expect(await account.planRequest('   '), isNull);
      expect(account.path, isNull);
    });

    test(
      'a server that returns no plan yields null, not a broken plan',
      () async {
        final account = FakeAccount(const {'plan': null});
        expect(await account.planRequest('something'), isNull);
      },
    );

    test('the reason a request failed reaches the caller', () async {
      final account = FakeAccount(const {})
        ..failure = const AccountFailure('An active paid plan is required.');
      await expectLater(
        account.planRequest('call amma'),
        throwsA(isA<AccountFailure>()),
      );
    });
  });

  group('placing the call', () {
    test(
      'returns the id the server minted, not one this phone made up',
      () async {
        final account = FakeAccount(const {'id': 't1789390225751814'});

        final id = await account.placeCall(
          phone: '+919845011234',
          request: 'Ask if Friday works',
          target: 'Amma',
          caller: 'Rehaan',
        );

        expect(account.path, '/v1/assistant/call');
        expect(id, 't1789390225751814');
        // The line is derived from the signed-in account on the server. Sending
        // an extension from here would let a caller name someone else's line.
        expect(account.sent!.containsKey('from'), isFalse);
        expect(account.sent!.containsKey('extension'), isFalse);
        expect(account.sent!['when'], 'now');
      },
    );

    test('the retry choice travels with the request', () async {
      final account = FakeAccount(const {'id': 't3'});
      await account.placeCall(
        phone: '+919845011234',
        request: 'Ask if Friday works',
        retryMinutes: 15,
      );
      expect(account.sent!['retryMinutes'], 15);
      expect(account.sent!['request'], 'Ask if Friday works');
    });

    test('a scheduled call carries its time', () async {
      final account = FakeAccount(const {'id': 't2'});
      await account.placeCall(
        phone: '+919845011234',
        request: 'Remind them',
        when: '2026-09-15T20:00:00',
      );
      expect(account.sent!['when'], '2026-09-15T20:00:00');
    });

    test(
      'a refusal with no id is null rather than a half-placed call',
      () async {
        final account = FakeAccount(const {'id': ''});
        expect(
          await account.placeCall(phone: '+919845011234', request: 'Ask'),
          isNull,
        );
      },
    );
  });
}
