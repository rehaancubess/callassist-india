import 'package:flutter_test/flutter_test.dart';
import 'package:sip_ua/sip_ua.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/config/pbx_config.dart';

class TestConnection extends SipService {
  int starts = 0;
  @override
  Future<void> connect() async {
    starts++;
  }

  void registered() => registrationStateChanged(
    RegistrationState(state: RegistrationStateEnum.REGISTERED),
  );
  void refused() => registrationStateChanged(
    RegistrationState(state: RegistrationStateEnum.REGISTRATION_FAILED),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'starting the transport does not report ready before SIP registration',
    () async {
      final sip = TestConnection();
      addTearDown(sip.dispose);
      bool? result;
      final waiting = sip.waitUntilRegistered().then((ready) => result = ready);
      await Future<void>.delayed(Duration.zero);
      expect(sip.starts, 1);
      expect(result, isNull);
      sip.registered();
      await waiting;
      expect(result, isTrue);
    },
  );
  test('registration refusal returns failure rather than dialing', () async {
    final sip = TestConnection();
    addTearDown(sip.dispose);
    final waiting = sip.waitUntilRegistered();
    sip.refused();
    expect(await waiting, isFalse);
    expect(sip.lastError, isNotNull);
  });
  test('missing registration times out with an actionable error', () async {
    final sip = TestConnection();
    addTearDown(sip.dispose);
    expect(
      await sip.waitUntilRegistered(timeout: const Duration(milliseconds: 10)),
      isFalse,
    );
    expect(sip.lastError, contains('Connecting took too long'));
    // A late network callback must not complete an already-finished operation.
    sip.registered();
  });
  test('an already registered line does not reconnect', () async {
    final sip = TestConnection()..registered();
    addTearDown(sip.dispose);
    expect(await sip.waitUntilRegistered(), isTrue);
    expect(sip.starts, 0);
  });
  test('normal builds do not opt into the single-tester line', () {
    expect(PbxConfig.developmentAccess, isFalse);
  });
}
