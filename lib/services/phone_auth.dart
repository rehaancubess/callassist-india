import 'dart:async';

import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';

import 'firebase_gateway.dart';

/// How far along signing in with a phone number is.
enum PhoneAuthStage {
  /// Nothing started, or signed out.
  idle,

  /// The number has gone off; the SMS is on its way.
  sending,

  /// Waiting for the six digits.
  awaitingCode,

  /// Checking the digits.
  verifying,
  signedIn,
  failed,
}

/// Signing in with a phone number and a code from an SMS.
///
/// A phone number is the right identity for this app: everyone being called has
/// one, and it needs no password to remember or type — which matters when
/// typing is already the hard part of your day.
///
/// Two things about Android are worth knowing here. It can verify some numbers
/// silently, with no SMS at all, in which case [stage] jumps straight to
/// signedIn — the UI must cope with the code screen never being needed. And the
/// code can be auto-filled from the message.
class PhoneAuth extends ChangeNotifier {
  PhoneAuth({FirebaseAuth? auth}) : _auth = auth;

  final FirebaseAuth? _auth;

  FirebaseAuth? get _instance {
    if (!FirebaseGateway.ready) return null;
    return _auth ?? FirebaseAuth.instance;
  }

  PhoneAuthStage _stage = PhoneAuthStage.idle;
  PhoneAuthStage get stage => _stage;

  String? _problem;

  /// Something to show the user. Plain language, never a Firebase error code.
  String? get problem => _problem;

  String _number = '';
  String get number => _number;

  String? _verificationId;
  int? _resendToken;

  /// True when sign-in can be attempted at all.
  bool get available => _instance != null;

  String? get uid => _instance?.currentUser?.uid;

  bool get signedIn => uid != null;

  void _moveTo(PhoneAuthStage stage, {String? problem}) {
    _stage = stage;
    _problem = problem;
    notifyListeners();
  }

  /// Sends a code to [phone], which must already be in +CC form.
  Future<bool> sendCode(String phone) async {
    _number = phone;

    final auth = _instance;
    if (auth == null) {
      _moveTo(
        PhoneAuthStage.failed,
        problem: 'Sign-in is not set up in this build.',
      );
      return false;
    }
    if (!_canVerify()) {
      _moveTo(
        PhoneAuthStage.failed,
        problem: 'Phone sign-in is not finished being set up for this app yet.',
      );
      return false;
    }
    _moveTo(PhoneAuthStage.sending);

    final settled = Completer<bool>();
    void finish(bool ok) {
      if (!settled.isCompleted) settled.complete(ok);
    }

    try {
      await auth.verifyPhoneNumber(
        phoneNumber: phone,
        forceResendingToken: _resendToken,
        timeout: const Duration(seconds: 60),
        // Android can sometimes confirm the number without an SMS at all.
        verificationCompleted: (credential) async {
          await _finishWith(credential);
          finish(true);
        },
        verificationFailed: (error) {
          // The user gets a sentence; the log gets the cause. Without this the
          // reason is translated away and every failure looks identical.
          debugPrint(
            '[auth] verification failed: ${error.code} — ${error.message}',
          );
          _moveTo(PhoneAuthStage.failed, problem: _plainly(error));
          finish(false);
        },
        codeSent: (verificationId, resendToken) {
          debugPrint('[auth] code sent to $phone');
          _verificationId = verificationId;
          _resendToken = resendToken;
          _moveTo(PhoneAuthStage.awaitingCode);
          finish(true);
        },
        codeAutoRetrievalTimeout: (verificationId) {
          // The window for reading the SMS automatically has closed; the code
          // can still be typed, so this is not a failure.
          _verificationId = verificationId;
        },
      );
    } catch (error) {
      debugPrint('[auth] verifyPhoneNumber threw: $error');
      _moveTo(PhoneAuthStage.failed, problem: _plainly(error));
      finish(false);
    }

    // Never hang on the sending screen. If none of the callbacks fire — which
    // can happen when the app is backgrounded through the reCAPTCHA page — the
    // user gets an answer rather than a spinner that never resolves.
    return settled.future.timeout(
      const Duration(seconds: 75),
      onTimeout: () {
        debugPrint('[auth] no callback within 75s of asking for a code');
        _moveTo(
          PhoneAuthStage.failed,
          problem: 'That took too long. Check your signal and try again.',
        );
        return false;
      },
    );
  }

  /// Whether attempting verification is safe.
  ///
  /// Firebase proves a request comes from a genuine install one of two ways: a
  /// silent APNs push, or a reCAPTCHA page. When the push route is unavailable
  /// it takes the second, reaches for the OAuth client id, and — if the config
  /// has none — force-unwraps nil and kills the process from inside the SDK.
  /// That is a Swift `fatalError`: no Dart error handling catches it, the app
  /// simply dies in front of whoever is holding the phone.
  ///
  /// So we do not attempt it. A sentence the user can act on beats a crash,
  /// even when the crash would only have happened some of the time. Enabling
  /// any provider that mints an OAuth client — Google is the usual one — puts
  /// `CLIENT_ID` in the config and this stops applying.
  bool _canVerify() {
    if (!Platform.isIOS) return true;
    // An OAuth client means the reCAPTCHA fallback exists, so nothing can
    // force-unwrap its way out of a failure.
    if ((Firebase.app().options.iosClientId ?? '').isNotEmpty) return true;
    // Without one, the silent APNs push is the only route, and if it does not
    // arrive the SDK force-unwraps nil and kills the process. In theory a
    // correctly configured device is fine; in practice this project has
    // crashed on every attempt without a client id — on the simulator, on a
    // debug device build, and on a release device build with the entitlement
    // verified correct. A refusal the user can read beats a crash they cannot.
    _warnIfUnverifiable();
    return false;
  }

  /// Says so, loudly, when this build cannot verify a phone number.
  ///
  /// Firebase proves a sign-in comes from a genuine install one of two ways: a
  /// silent APNs push, or a reCAPTCHA page. With no APNs key uploaded it tries
  /// the second, reaches for the OAuth client id, and — if the config has none
  /// — force-unwraps nil and kills the process from inside the SDK. That is a
  /// Swift `fatalError`, so no amount of Dart error handling catches it.
  ///
  /// This cannot prevent the crash. It can make sure that when it happens, the
  /// log says why instead of pointing at a line of Firebase's source.
  void _warnIfUnverifiable() {
    if (!FirebaseGateway.ready) return;
    final options = Firebase.app().options;
    if ((options.iosClientId ?? '').isNotEmpty) return;
    debugPrint(
      '[auth] no OAuth client id in the Firebase config, so the reCAPTCHA '
      'fallback does not exist and the silent APNs push is the only route — '
      'which the simulator cannot receive. Test on a real device, or enable a '
      'provider that mints an OAuth client (Google is the usual one, and it '
      'needs a project support email set before Save will apply) and '
      're-download GoogleService-Info.plist.',
    );
  }

  /// Checks the six digits the user typed.
  Future<bool> confirmCode(String code) async {
    final id = _verificationId;
    if (_instance == null || id == null) {
      _moveTo(
        PhoneAuthStage.failed,
        problem: 'Ask for a new code and try again.',
      );
      return false;
    }
    _moveTo(PhoneAuthStage.verifying);
    try {
      await _finishWith(
        PhoneAuthProvider.credential(verificationId: id, smsCode: code.trim()),
      );
      return signedIn;
    } catch (error) {
      _moveTo(PhoneAuthStage.failed, problem: _plainly(error));
      return false;
    }
  }

  Future<void> _finishWith(PhoneAuthCredential credential) async {
    await _instance!.signInWithCredential(credential);
    _moveTo(PhoneAuthStage.signedIn);
  }

  Future<void> signOut() async {
    await _instance?.signOut();
    _verificationId = null;
    _resendToken = null;
    _moveTo(PhoneAuthStage.idle);
  }

  /// Firebase's error codes, said the way a person would say them.
  ///
  /// The user is signing in, possibly on a bad connection, possibly for the
  /// first time. "firebase_auth/invalid-verification-code" tells them nothing
  /// about what to do next.
  @visibleForTesting
  static String plainly(Object error) => _plainly(error);

  static String _plainly(Object error) {
    final code = error is FirebaseAuthException ? error.code : '';
    return switch (code) {
      'invalid-phone-number' => 'That does not look like a phone number.',
      'invalid-verification-code' => 'That code was not right. Try again.',
      'session-expired' => 'That code has expired. Ask for a new one.',
      'too-many-requests' =>
        'Too many tries. Wait a few minutes before asking again.',
      'quota-exceeded' => 'We cannot send a code right now. Try again later.',
      'network-request-failed' =>
        'No connection. Check your internet and try again.',
      'missing-client-identifier' =>
        'This build cannot verify numbers yet. Ask for a test build.',
      _ => 'We could not sign you in. Try again in a moment.',
    };
  }
}

/// Makes the sign-in state available to the onboarding screens.
class PhoneAuthScope extends InheritedNotifier<PhoneAuth> {
  const PhoneAuthScope({
    super.key,
    required PhoneAuth auth,
    required super.child,
  }) : super(notifier: auth);

  static PhoneAuth of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PhoneAuthScope>();
    assert(scope != null, 'PhoneAuthScope is missing above this widget');
    return scope!.notifier!;
  }

  /// Reads without subscribing — for callbacks that only call methods.
  static PhoneAuth read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<PhoneAuthScope>();
    assert(scope != null, 'PhoneAuthScope is missing above this widget');
    return scope!.notifier!;
  }
}

extension PhoneAuthContext on BuildContext {
  PhoneAuth get auth => PhoneAuthScope.of(this);
}
