import 'package:callcentral/services/sip_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parsing a caption out of a SIP MESSAGE', () {
    test('reads a final caption', () {
      final c = Caption.tryParse(
        '{"type":"caption","kind":"final","text":"I am at Gate 2."}',
      );
      expect(c, isNotNull);
      expect(c!.text, 'I am at Gate 2.');
      expect(c.isFinal, isTrue);
    });

    test('reads a partial caption', () {
      final c = Caption.tryParse(
        '{"type":"caption","kind":"partial","text":"I am"}',
      );
      expect(c!.isFinal, isFalse);
    });

    test('carries a speaker when the server names one', () {
      final c = Caption.tryParse(
        '{"type":"caption","kind":"final","text":"Hello","speaker":"Rahul"}',
      );
      expect(c!.speaker, 'Rahul');
    });

    test('handles Indic scripts intact', () {
      final c = Caption.tryParse(
        '{"type":"caption","kind":"final","text":"ನಾನು ಕಟ್ಟಡದ ಹೊರಗಿದ್ದೇನೆ"}',
      );
      expect(c!.text, 'ನಾನು ಕಟ್ಟಡದ ಹೊರಗಿದ್ದೇನೆ');
    });

    // A real text message from a person must never be eaten as transcript.
    test('ignores a plain text message', () {
      expect(Caption.tryParse('Hi, are you free?'), isNull);
    });

    test('ignores JSON that is not a caption', () {
      expect(Caption.tryParse('{"type":"presence","status":"online"}'), isNull);
    });

    test('ignores malformed JSON', () {
      expect(Caption.tryParse('{"type":"caption",'), isNull);
    });

    test('ignores an empty caption', () {
      expect(
        Caption.tryParse('{"type":"caption","kind":"final","text":"  "}'),
        isNull,
      );
      expect(Caption.tryParse(''), isNull);
    });
  });

  group('transcript assembly', () {
    test('partials replace each other, finals accumulate', () {
      final sip = SipService();
      addTearDown(sip.dispose);

      sip.applyCaption(Caption(text: 'I am', isFinal: false));
      sip.applyCaption(Caption(text: 'I am at', isFinal: false));
      expect(sip.captions, isEmpty);
      expect(sip.pendingCaption, 'I am at');

      sip.applyCaption(Caption(text: 'I am at Gate 2.', isFinal: true));
      expect(sip.captions.length, 1);
      expect(sip.pendingCaption, isEmpty, reason: 'partial clears on commit');

      sip.applyCaption(Caption(text: 'Coming', isFinal: false));
      sip.applyCaption(Caption(text: 'Coming now.', isFinal: true));
      expect(sip.captions.map((c) => c.text).toList(), [
        'I am at Gate 2.',
        'Coming now.',
      ]);
    });
  });

  group('whether captions are flowing', () {
    test('a status from the PBX is read, and nothing else is', () {
      expect(
        CaptionState.tryParse(
          '{"type":"caption_status","state":"reconnecting"}',
        ),
        CaptionState.reconnecting,
      );
      expect(
        CaptionState.tryParse(
          '{"type":"caption_status","state":"unavailable"}',
        ),
        CaptionState.unavailable,
      );
      expect(
        CaptionState.tryParse('{"type":"caption_status","state":"x"}'),
        isNull,
      );
      expect(
        CaptionState.tryParse('{"type":"caption","kind":"final","text":"Hi"}'),
        isNull,
      );
      expect(CaptionState.tryParse('not json'), isNull);
    });

    test('a status is not mistaken for a caption line', () {
      expect(
        Caption.tryParse('{"type":"caption_status","state":"live"}'),
        isNull,
      );
    });

    test('words arriving mean captions are back', () {
      final sip = SipService();
      addTearDown(sip.dispose);
      sip.applyCaptionState(CaptionState.unavailable);
      expect(sip.captionState, CaptionState.unavailable);

      sip.clearCaptions();
      expect(sip.captionState, CaptionState.live);
    });
  });
}
