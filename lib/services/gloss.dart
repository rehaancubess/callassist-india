/// Turns a stream of per-frame sign guesses into the words someone signed.
///
/// A recogniser looks at every frame independently, so its output flickers:
/// the same sign is reported twenty times while the hand is held, with a few
/// wrong guesses scattered through as the hand moves between signs. Reading
/// that stream literally produces "WAIT WAIT WAIT GATE WAIT GATE GATE".
///
/// Two rules clean it up. A sign is only accepted once most of a short window
/// agrees on it, which discards the noise of a hand in motion. And a sign is
/// only accepted once, until the hands drop — otherwise holding a sign emits it
/// over and over. Lowering the hands is what lets someone sign the same word
/// twice on purpose, which is how you say "very very".
library;

class GlossBuilder {
  GlossBuilder({this.window = 6, this.agree = 4, this.gapToRepeat = 4})
    : assert(agree <= window, 'more agreement than frames is unreachable');

  /// How many recent frames get a vote.
  final int window;

  /// How many of them must say the same thing before it counts as a sign.
  final int agree;

  /// Frames with nothing recognised before the same sign may be made again.
  final int gapToRepeat;

  final _recent = <String?>[];
  final _words = <String>[];
  String? _accepted;
  int _blanks = 0;

  /// The words signed so far, in order.
  List<String> get words => List.unmodifiable(_words);

  bool get isEmpty => _words.isEmpty;

  /// Feeds one frame's guess — the sign recognised, or null for none.
  ///
  /// Returns the word this frame completed, or null if it only added evidence.
  String? add(String? label) {
    _recent.add(label);
    if (_recent.length > window) _recent.removeAt(0);

    if (label == null) {
      _blanks++;
      // Hands down: whatever was signed is finished, so signing it again is a
      // second word rather than the same one still being held.
      if (_blanks >= gapToRepeat) _accepted = null;
      return null;
    }
    _blanks = 0;

    final settled = _agreedUpon();
    if (settled == null || settled == _accepted) return null;

    _accepted = settled;
    _words.add(settled);
    return settled;
  }

  /// The sign most of the window agrees on, if any.
  String? _agreedUpon() {
    final votes = <String, int>{};
    for (final seen in _recent) {
      if (seen != null) votes[seen] = (votes[seen] ?? 0) + 1;
    }
    String? leader;
    var most = 0;
    votes.forEach((sign, count) {
      // Strictly greater, so a tie keeps whichever was seen first — the same
      // frames must always produce the same word.
      if (count > most) {
        most = count;
        leader = sign;
      }
    });
    return most >= agree ? leader : null;
  }

  void clear() {
    _recent.clear();
    _words.clear();
    _accepted = null;
    _blanks = 0;
  }
}
