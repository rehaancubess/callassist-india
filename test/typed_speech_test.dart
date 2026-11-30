import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/services/sip_service.dart';

/// The body of a "say this" MESSAGE passes through the Asterisk dialplan, which
/// splits function arguments on commas. A JSON body arrives truncated at its
/// first comma — silently, with the call still up and the app none the wiser.
/// These tests pin the encoding that avoids it.
/// Text that does not compress away, so size limits are actually exercised.
String _noise(int seed, int length) {
  const alphabet =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  var value = seed * 2654435761 % 4294967296;
  final out = StringBuffer();
  for (var i = 0; i < length; i++) {
    value = (value * 1103515245 + 12345) % 2147483648;
    out.write(alphabet[value % alphabet.length]);
  }
  return out.toString();
}

void main() {
  Map<String, dynamic> decode(String body) =>
      jsonDecode(utf8.decode(gzip.decode(base64Url.decode(body))))
          as Map<String, dynamic>;

  group('encoding a typed sentence for the dialplan', () {
    test('the sentence survives the round trip', () {
      final body = SipService.encodeForDialplan({
        'type': 'say',
        'from': '8043513852',
        'text': 'I am waiting outside Gate 2, near the pharmacy.',
        'voice': 'warmFemale',
      });
      expect(
        decode(body)['text'],
        'I am waiting outside Gate 2, near the pharmacy.',
      );
      expect(decode(body)['from'], '8043513852');
      expect(decode(body)['voice'], 'warmFemale');
    });

    test('nothing the dialplan splits on reaches the wire', () {
      final body = SipService.encodeForDialplan({
        'type': 'say',
        'text': 'One, two, three, four, five.',
      });
      expect(body, isNot(contains(',')));
    });

    test(
      'the URL-safe alphabet is used, so a query string carries it intact',
      () {
        // '+' would arrive as a space and '/' can be read as a path separator.
        final body = SipService.encodeForDialplan({
          'type': 'say',
          'text': List<String>.filled(40, 'subtly').join(' '),
        });
        expect(body, isNot(contains('+')));
        expect(body, isNot(contains('/')));
      },
    );

    test('Indic scripts come through unharmed', () {
      const sentence = 'मैं गेट २ के बाहर हूँ, फार्मेसी के पास।';
      final body = SipService.encodeForDialplan({
        'type': 'say',
        'text': sentence,
      });
      expect(decode(body)['text'], sentence);
    });

    test('no chosen voice means no voice key, not a null one', () {
      // Mirrors how speak() builds the payload when the user has not picked a
      // voice; the server falls back to its own default.
      const String? unset = null;
      final body = SipService.encodeForDialplan({
        'type': 'say',
        'text': 'Hello.',
        'voice': ?unset,
      });
      expect(decode(body).containsKey('voice'), isFalse);
    });

    test('a long request is compressed under the size Asterisk accepts', () {
      // Asterisk discards a SIP MESSAGE body over 1024 bytes and still answers
      // 202 Accepted, so an oversized request vanishes with no error anywhere.
      final body = SipService.encodeForDialplan({
        'type': 'plan',
        'from': '8043513852',
        'request': 'Ask about the hackathon meeting ' * 12,
        'contacts': [
          for (var i = 0; i < 8; i++)
            {
              'id': 'c\$i',
              'name': 'Person \$i',
              'phone': '+91 80435 1385\$i',
              'role': 'Someone',
            },
        ],
      });
      expect(body.length, lessThan(SipService.maxBodyBytes));
      expect(decode(body)['request'], contains('hackathon'));
    });

    test('contacts are dropped before the request itself is lost', () {
      // A plan without contacts still works — the user is asked for a number.
      // A plan that never arrives does nothing at all.
      //
      // Names are varied deliberately: a list of "Person 1..400" compresses to
      // almost nothing and would never trigger the trimming this is testing.
      final huge = [
        for (var i = 0; i < 400; i++)
          {
            'id': _noise(i, 12),
            'name': _noise(i + 7000, 18),
            'phone': '+91 \${90000 + i} \${10000 + i * 7 % 89999}',
          },
      ];
      final body = SipService.packForDialplan(
        {
          'type': 'plan',
          'from': '8043513852',
          'request': 'Call the clinic',
          'contacts': huge,
        },
        optional: const ['contacts'],
      );
      expect(body, isNotNull);
      expect(body!.length, lessThan(SipService.maxBodyBytes));
      expect(decode(body).containsKey('contacts'), isFalse);
      expect(decode(body)['request'], 'Call the clinic');
    });

    test('something that cannot fit at all is refused, not sent', () {
      // Silently sending it would be worse: Asterisk accepts and discards it,
      // so the user would be told it worked.
      final body = SipService.packForDialplan({
        'type': 'say',
        'from': '8043513852',
        'text': [for (var i = 0; i < 700; i++) _noise(i, 9)].join(' '),
      });
      expect(body, isNull);
    });
  });
}
