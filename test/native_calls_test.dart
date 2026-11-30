import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/services/native_calls.dart';

void main() {
  group('a CallKit accept', () {
    test('picks up a ringing incoming call', () {
      expect(
        acceptIsAnAnswer(direction: 'INCOMING', incomingPending: true),
        isTrue,
      );
      // Accepted from the lock screen before the INVITE has even arrived.
      expect(acceptIsAnAnswer(direction: null, incomingPending: false), isTrue);
    });

    test('on our own outgoing call is not an answer', () {
      // It comes from reporting the call connected; arming the answer timeout
      // for it cut every outgoing call off 25 seconds in.
      expect(
        acceptIsAnAnswer(direction: 'OUTGOING', incomingPending: false),
        isFalse,
      );
    });

    test('still counts when a call rings in during an outgoing one', () {
      expect(
        acceptIsAnAnswer(direction: 'OUTGOING', incomingPending: true),
        isTrue,
      );
    });
  });
}
