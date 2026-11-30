import 'package:callcentral/services/mute_handover.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Muting on the phone stops it sending audio, and typed speech rides on that
/// audio: a call muted throughout sent nothing to the carrier, and every typed
/// reply was lost. The PBX mutes instead — but the phone cannot see whether it
/// did, so the mute is handed over rather than swapped, and what matters most
/// is that the user is never audible while their screen says "muted".
void main() {
  late List<String> did;
  late MuteHandover mute;

  setUp(() {
    did = [];
    mute = MuteHandover(
      muteLocally: (on) => did.add(on ? 'mic closed' : 'mic open'),
      askPbx: (on) => did.add(on ? 'asked pbx to mute' : 'asked pbx to unmute'),
      patience: const Duration(milliseconds: 40),
    );
  });

  tearDown(() => mute.dispose());

  group('tapping mute', () {
    test('closes the microphone first, then asks the PBX', () {
      mute.request(true);
      expect(did, ['mic closed', 'asked pbx to mute']);
      expect(mute.muted, isTrue);
      expect(mute.handedOver, isFalse);
    });

    test('opens the microphone again only once the PBX has the mute', () {
      mute.request(true);
      did.clear();
      mute.confirmed(true);
      // Audio flows again, blanked by the PBX, for typed speech to ride on.
      expect(did, ['mic open']);
      expect(mute.muted, isTrue);
      expect(mute.handedOver, isTrue);
    });

    test('a PBX that never answers leaves them muted the old way', () {
      mute.request(true);
      expect(did, isNot(contains('mic open')));
      expect(mute.muted, isTrue);
    });
  });

  group('tapping unmute', () {
    test('after a handover, stays muted on screen until the PBX lets go', () {
      mute.request(true);
      mute.confirmed(true);
      did.clear();

      mute.request(false);
      expect(did, ['asked pbx to unmute']);
      // The PBX is still silencing them; saying otherwise would be a lie.
      expect(mute.muted, isTrue);

      mute.confirmed(false);
      expect(mute.muted, isFalse);
      expect(mute.handedOver, isFalse);
    });

    test('asks once more if the PBX says nothing', () async {
      mute.request(true);
      mute.confirmed(true);
      did.clear();

      mute.request(false);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(did, ['asked pbx to unmute', 'asked pbx to unmute']);
      expect(mute.muted, isTrue);
    });

    test('before any handover, just opens the microphone', () {
      mute.request(true);
      did.clear();
      mute.request(false);
      expect(did, ['mic open', 'asked pbx to unmute']);
      expect(mute.muted, isFalse);
    });
  });

  group('changing their mind while a message is on its way', () {
    test(
      'unmuted before the mute was confirmed: the PBX is told to let go',
      () {
        mute.request(true);
        mute.request(false);
        did.clear();
        mute.confirmed(true);
        expect(did, ['asked pbx to unmute']);
        // Until it does, they are still cut off, and the screen says so.
        expect(mute.muted, isTrue);
        mute.confirmed(false);
        expect(mute.muted, isFalse);
      },
    );

    test('muted again before the unmute was confirmed: never audible', () {
      mute.request(true);
      mute.confirmed(true);
      mute.request(false);
      mute.request(true);
      did.clear();
      mute.confirmed(false);
      expect(did, ['mic closed', 'asked pbx to mute']);
      expect(mute.muted, isTrue);
    });
  });

  test('the next call starts unmuted', () {
    mute.request(true);
    mute.confirmed(true);
    mute.reset();
    expect(mute.muted, isFalse);
    expect(mute.handedOver, isFalse);
  });

  group('what travels between the phone and the PBX', () {
    test('the request says which way', () {
      expect(SipService.muteMessage(from: '8043513854', on: true), {
        'type': 'mute',
        'from': '8043513854',
        'on': true,
      });
    });

    test('the answer is read, and nothing else is mistaken for one', () {
      expect(SipService.parsePbxMute('{"type":"mute","on":true}'), isTrue);
      expect(SipService.parsePbxMute('{"type":"mute","on":false}'), isFalse);
      expect(SipService.parsePbxMute('{"type":"mute"}'), isNull);
      expect(
        SipService.parsePbxMute(
          '{"type":"caption","kind":"final","text":"mute"}',
        ),
        isNull,
      );
      expect(SipService.parsePbxMute('mute'), isNull);
    });
  });
}
