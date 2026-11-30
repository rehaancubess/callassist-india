import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/services/gloss.dart';

/// A sign recogniser reports every frame on its own, so its output flickers
/// badly. These tests pin down what the user should end up with — the words
/// they actually signed, each once, in order.
void main() {
  /// Feeds [label] for [frames] frames, as holding a sign does.
  void hold(GlossBuilder g, String? label, int frames) {
    for (var i = 0; i < frames; i++) {
      g.add(label);
    }
  }

  group('reading signs off a flickering recogniser', () {
    test('a held sign becomes exactly one word', () {
      final g = GlossBuilder();
      hold(g, 'WAIT', 20);
      expect(g.words, ['WAIT']);
    });

    test('signs in sequence come out in order', () {
      final g = GlossBuilder();
      hold(g, 'I', 8);
      hold(g, 'WAIT', 8);
      hold(g, 'GATE', 8);
      expect(g.words, ['I', 'WAIT', 'GATE']);
    });

    test('a stray misread between signs is discarded', () {
      final g = GlossBuilder();
      hold(g, 'I', 8);
      g.add('EAT'); // one bad frame as the hand moves
      hold(g, 'WAIT', 8);
      expect(g.words, ['I', 'WAIT']);
    });

    test('a flicker that never settles is never accepted', () {
      final g = GlossBuilder();
      for (var i = 0; i < 12; i++) {
        g.add(i.isEven ? 'EAT' : 'DRINK');
      }
      expect(g.words, isEmpty);
    });

    test('nothing recognised adds nothing', () {
      final g = GlossBuilder();
      hold(g, null, 30);
      expect(g.words, isEmpty);
    });

    test('the same sign twice needs the hands to drop between', () {
      final g = GlossBuilder();
      hold(g, 'VERY', 8);
      hold(g, null, 6);
      hold(g, 'VERY', 8);
      expect(g.words, ['VERY', 'VERY']);
    });

    test('a held sign is not repeated by a momentary dropout', () {
      final g = GlossBuilder();
      hold(g, 'WAIT', 8);
      g.add(null); // one frame where the hand was not found
      hold(g, 'WAIT', 8);
      expect(g.words, ['WAIT']);
    });

    test('the completing frame is the one that reports the word', () {
      final g = GlossBuilder(window: 4, agree: 3);
      expect(g.add('HELP'), isNull);
      expect(g.add('HELP'), isNull);
      expect(g.add('HELP'), 'HELP');
      expect(g.add('HELP'), isNull);
    });

    test('clearing starts a fresh sentence', () {
      final g = GlossBuilder();
      hold(g, 'WAIT', 8);
      g.clear();
      expect(g.words, isEmpty);
      hold(g, 'WAIT', 8);
      expect(g.words, ['WAIT']);
    });

    test('a brief sign is ignored rather than guessed at', () {
      // Fewer frames than the window needs: not enough to be sure.
      final g = GlossBuilder(window: 6, agree: 4);
      hold(g, 'GATE', 3);
      expect(g.words, isEmpty);
    });
  });
}
