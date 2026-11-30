import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/services/sign_recogniser.dart';

/// Reading a detection response. A recogniser can return several boxes for one
/// frame — two hands, or a genuine ambiguity — and can also return junk.
void main() {
  group('picking the sign out of a detection response', () {
    test('the most confident prediction wins', () {
      const body = '''
      {"predictions":[
        {"class":"EAT","confidence":0.41},
        {"class":"WAIT","confidence":0.93},
        {"class":"DRINK","confidence":0.55}
      ]}''';
      expect(SignRecogniser.bestOf(body), 'WAIT');
    });

    test('a frame with nothing confident enough reports no sign', () {
      const body = '{"predictions":[{"class":"EAT","confidence":0.11}]}';
      expect(SignRecogniser.bestOf(body), isNull);
    });

    test('an empty frame reports no sign', () {
      expect(SignRecogniser.bestOf('{"predictions":[]}'), isNull);
    });

    test('malformed responses report no sign rather than throwing', () {
      // The user is mid-call. Nothing here may take the screen down.
      expect(SignRecogniser.bestOf('not json'), isNull);
      expect(SignRecogniser.bestOf('[]'), isNull);
      expect(SignRecogniser.bestOf('{}'), isNull);
      expect(SignRecogniser.bestOf('{"predictions":"nope"}'), isNull);
      expect(
        SignRecogniser.bestOf('{"predictions":[{"confidence":0.9}]}'),
        isNull,
      );
      expect(
        SignRecogniser.bestOf(
          '{"predictions":[{"class":"","confidence":0.9}]}',
        ),
        isNull,
      );
    });

    test('a prediction with no confidence is not trusted', () {
      expect(
        SignRecogniser.bestOf('{"predictions":[{"class":"WAIT"}]}'),
        isNull,
      );
    });
  });
}
