import 'package:flutter_test/flutter_test.dart';
import 'package:sip_ua/sip_ua.dart';
import 'package:callcentral/services/sip_service.dart';

class IncomingInvitation implements Call {
  Map<String, dynamic>? endedWith;
  @override
  String get direction => 'INCOMING';
  @override
  void hangup([Map<String, dynamic>? options]) {
    endedWith = options;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'outgoing-only account refuses unsolicited incoming SIP invitations',
    () {
      final sip = SipService()..incomingEnabled = false;
      final call = IncomingInvitation();
      sip.callStateChanged(call, CallState(CallStateEnum.CALL_INITIATION));
      expect(call.endedWith, {'status_code': 403});
      expect(sip.incoming, isNull);
      expect(sip.callStatus, LiveCallStatus.idle);
      sip.callStateChanged(call, CallState(CallStateEnum.ENDED));
      expect(sip.callStatus, LiveCallStatus.idle);
      sip.dispose();
    },
  );
}
