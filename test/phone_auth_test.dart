import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/services/phone_auth.dart';

/// Sign-in is the first thing anyone sees, often on a bad connection and
/// sometimes on someone else's recommendation. "firebase_auth/session-expired"
/// tells them nothing about what to do next, so every failure is translated
/// into a sentence that says what happened and what to try.
void main() {
  String forCode(String code) =>
      PhoneAuth.plainly(FirebaseAuthException(code: code));

  group('explaining a failed sign-in', () {
    test('a wrong code says so and invites another try', () {
      expect(
        forCode('invalid-verification-code'),
        'That code was not right. Try again.',
      );
    });

    test('an expired code tells them to ask for a new one', () {
      expect(forCode('session-expired'), contains('Ask for a new one'));
    });

    test('a bad number is named as a bad number', () {
      expect(forCode('invalid-phone-number'), contains('phone number'));
    });

    test('rate limiting explains the wait rather than just refusing', () {
      expect(forCode('too-many-requests'), contains('Wait a few minutes'));
    });

    test('no connection points at the connection', () {
      expect(forCode('network-request-failed'), contains('No connection'));
    });

    test('an unknown failure still says something useful', () {
      final message = forCode('some-code-that-does-not-exist');
      expect(message, isNotEmpty);
      expect(message, contains('Try again'));
    });

    test('nothing leaks a Firebase error code to the user', () {
      const codes = [
        'invalid-phone-number',
        'invalid-verification-code',
        'session-expired',
        'too-many-requests',
        'quota-exceeded',
        'network-request-failed',
        'missing-client-identifier',
        'unheard-of',
      ];
      for (final code in codes) {
        final message = forCode(code);
        expect(message, isNot(contains('firebase')), reason: code);
        expect(message, isNot(contains('auth/')), reason: code);
        expect(message, isNot(contains(code)), reason: code);
      }
    });

    test('a plain error is handled, not just Firebase ones', () {
      expect(PhoneAuth.plainly(Exception('socket closed')), isNotEmpty);
    });
  });
}
