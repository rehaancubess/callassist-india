import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Starting Firebase, without making it a prerequisite for the app running.
///
/// CallCentral works offline and on a plain `flutter run` with no cloud config
/// at all — that is how the calling side was built and tested. So Firebase is
/// treated as something that may or may not be there: if the platform config
/// files are present it starts, and if they are not the app carries on with
/// local storage rather than showing a stranger an error about a service they
/// have never heard of.
///
/// Config comes from the native files — `GoogleService-Info.plist` on iOS and
/// `google-services.json` on Android — rather than a generated Dart file, so
/// dropping them in is the whole setup.
class FirebaseGateway {
  FirebaseGateway._();

  static bool _tried = false;
  static bool _ready = false;

  /// True once Firebase has started. False means local-only, not broken.
  static bool get ready => _ready;

  static Future<bool> start() async {
    if (_tried) return _ready;
    _tried = true;
    try {
      await Firebase.initializeApp();
      _ready = true;
      debugPrint('[firebase] connected');
    } catch (error) {
      // Overwhelmingly this is "no config file yet", which is a normal state
      // for a checkout, not a fault worth surfacing to the user.
      _ready = false;
      debugPrint('[firebase] not configured, staying local: $error');
    }
    return _ready;
  }
}
