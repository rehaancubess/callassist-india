import 'dart:async';

/// Moves a mute from the phone to the PBX without ever leaving the user
/// audible.
///
/// Muting on the phone stops it sending audio, and typed speech rides on that
/// audio: with the phone muted, nothing at all reaches the other person's leg
/// and every typed reply is lost. Measured on 2026-09-20, a call muted
/// throughout sent no audio packets to the carrier while three replies were
/// spoken into it. So the PBX does the muting instead — it blanks the
/// microphone and keeps the audio flowing.
///
/// The phone cannot see whether the PBX really did, which is why this is a
/// handover and not a swap. A tap on Mute silences the phone at once. Only when
/// the PBX says it has taken over is the phone's own microphone opened again.
/// If it never says so, the user simply stays muted the old way: typed replies
/// may not be heard, but neither are they.
class MuteHandover {
  MuteHandover({
    required this.muteLocally,
    required this.askPbx,
    this.patience = const Duration(seconds: 2),
  });

  /// Opens or closes the phone's own microphone.
  final void Function(bool muted) muteLocally;

  /// Asks the PBX to mute or unmute the user there. The answer arrives later,
  /// through [confirmed], or not at all.
  final void Function(bool muted) askPbx;

  /// How long an unmute waits for the PBX before asking once more.
  final Duration patience;

  bool _wanted = false;
  bool _atPbx = false;
  Timer? _retry;

  /// Whether the other person is cut off from the microphone right now, by
  /// either means. Stays true while an unmute has not been confirmed: showing
  /// "unmuted" to someone the PBX is still silencing would be a lie.
  bool get muted => _wanted || _atPbx;

  /// True once the PBX has taken the mute over and the phone is sending again.
  bool get handedOver => _atPbx;

  /// The user tapped Mute or Unmute.
  void request(bool muted) {
    _wanted = muted;
    _retry?.cancel();
    if (muted) {
      if (!_atPbx) muteLocally(true);
      askPbx(true);
      return;
    }
    if (!_atPbx) {
      muteLocally(false);
      // Harmless if it never muted, and clears a mute whose confirmation was
      // lost on the way back.
      askPbx(false);
      return;
    }
    askPbx(false);
    _retry = Timer(patience, () {
      if (_atPbx && !_wanted) askPbx(false);
    });
  }

  /// The PBX reported what it is doing with this user's microphone.
  void confirmed(bool mutedAtPbx) {
    _atPbx = mutedAtPbx;
    if (mutedAtPbx) {
      if (_wanted) {
        // It has the mute now; let the audio flow so typed speech can ride it.
        muteLocally(false);
      } else {
        // They changed their mind while this was on its way.
        askPbx(false);
      }
      return;
    }
    _retry?.cancel();
    if (_wanted) {
      // They muted again before the unmute came back.
      muteLocally(true);
      askPbx(true);
    } else {
      muteLocally(false);
    }
  }

  /// The call ended; the next one starts unmuted, like any phone call.
  void reset() {
    _retry?.cancel();
    _wanted = false;
    _atPbx = false;
  }

  void dispose() => _retry?.cancel();
}
