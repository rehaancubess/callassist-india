import 'package:callcentral/app.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    // Cove breathes forever, so a screen showing it never settles. Asking for
    // reduced motion is what a person with motion sensitivity does too.
    TestWidgetsFlutterBinding.ensureInitialized();
    final binding = TestWidgetsFlutterBinding.instance;
    binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  // The app waits on a saved session before choosing a screen.
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('signing out', () {
    testWidgets('returns to the welcome screen from inside the app', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const CallCentralApp(connectToPbx: false));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      // Sign in.
      await tester.tap(find.text('Continue with phone number'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '9845011234');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '123456');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verify'));
      await tester.pumpAndSettle();
      // The assistant introduces itself with this, so onboarding asks for it.
      await tester.enterText(find.byType(TextField), 'Rehaan');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Access is the default path: skills, languages, voice, declaration.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('That describes me'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start using CallAssist'));
      await tester.pumpAndSettle();

      expect(find.text('Call someone'), findsOneWidget);

      // Out again.
      await tester.tap(find.text('You'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Sign out'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out').first);
      await tester.pumpAndSettle();

      expect(find.text('Sign out?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();

      expect(find.text('Continue with phone number'), findsOneWidget);
      expect(find.text('Call someone'), findsNothing);
    });

    test('clears the account but keeps display preferences', () {
      final state = AppState()
        ..signIn('+91 98450 11234')
        ..choosePath(UserPath.assistant)
        ..subscribe(PlanTier.assistant)
        ..completeOnboarding()
        ..captionScale = 1.6
        ..highContrast = true
        ..reduceMotion = true
        ..readingLanguage = 'kn'
        ..addPhrase('Please come to Gate 2');
      addTearDown(state.dispose);

      final phraseCount = state.phrases.length;
      state.deleteAllTranscripts();

      state.signOut();

      // Account is gone.
      expect(state.signedIn, isFalse);
      expect(state.onboarded, isFalse);
      expect(state.phone, isEmpty);
      expect(state.path, UserPath.access);
      expect(state.plan, PlanTier.access);
      expect(state.isSubscribed, isFalse);
      expect(state.readingLanguage, 'en');
      expect(state.phrases.length, lessThan(phraseCount));
      // The previous person's calls, contacts and jobs go with them. Leaving
      // them behind would show the next person to sign in on this phone a
      // history that is not theirs.
      expect(state.calls, isEmpty);
      expect(state.contacts, isEmpty);
      expect(state.tasks, isEmpty);

      // Accessibility settings survive — they are needed to sign back in.
      expect(state.captionScale, 1.6);
      expect(state.highContrast, isTrue);
      expect(state.reduceMotion, isTrue);
    });

    test('does not leave the paywall queued for the next account', () {
      final state = AppState()
        ..choosePath(UserPath.assistant)
        ..completeOnboarding();
      addTearDown(state.dispose);

      state.signOut();
      expect(state.consumePaywallPending(), isFalse);
    });
  });

  group('the profile saved under the account', () {
    test('fills in a name and number a new phone does not have', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.mergeProfile(name: 'Asha', phone: '+91 98450 11234');

      expect(state.displayName, 'Asha');
      expect(state.phone, '+91 98450 11234');
      // Recognising a finished account is sign-in's job, not the stream's.
      expect(state.onboarded, isFalse);
    });

    test('never overwrites what was typed on this phone', () {
      final state = AppState()
        ..setDisplayName('Asha')
        ..signIn('+91 98450 11234');
      addTearDown(state.dispose);

      state.mergeProfile(name: 'Stale', phone: '+91 90000 00000');

      expect(state.displayName, 'Asha');
      expect(state.phone, '+91 98450 11234');
    });

    test('is quiet when it has nothing to add', () {
      final state = AppState()
        ..setDisplayName('Asha')
        ..signIn('+91 98450 11234')
        ..completeOnboarding();
      addTearDown(state.dispose);
      var notified = 0;
      state.addListener(() => notified++);

      state.mergeProfile(name: 'Asha', phone: '+91 98450 11234');

      expect(notified, 0);
    });
  });

  group('signing in to an existing account', () {
    test('a finished account is recognised', () {
      final account = ReturningAccount.fromProfile({
        'name': 'Rehaan',
        'path': 'assistant',
        'onboarded': true,
      })!;
      expect(account.name, 'Rehaan');
      expect(account.path, UserPath.assistant);
      expect(account.communication, isNull);
    });

    test('an account from before the setup marker still counts', () {
      // Accounts made before "onboarded" was saved have a name and a path.
      expect(
        ReturningAccount.fromProfile({'name': 'Rehaan', 'path': 'access'}),
        isNotNull,
      );
    });

    test('a new number, or setup left halfway, is not an account yet', () {
      expect(ReturningAccount.fromProfile(null), isNull);
      expect(ReturningAccount.fromProfile({}), isNull);
      // A name is saved the moment it is typed; the path only at the end.
      expect(ReturningAccount.fromProfile({'name': 'Rehaan'}), isNull);
      expect(ReturningAccount.fromProfile({'path': 'access'}), isNull);
      expect(
        ReturningAccount.fromProfile({'name': '  ', 'path': 'access'}),
        isNull,
      );
    });

    test('continuing restores the account and skips setup', () {
      final state = AppState()..signIn('+91 98450 11234');
      addTearDown(state.dispose);

      state.resumeAccount(
        const ReturningAccount(
          name: 'Rehaan',
          path: UserPath.assistant,
          communication: {
            'skills': ['hears', 'speaks'],
            'readingLanguage': 'kn',
            'theirLanguages': ['hi', 'ta'],
            'voice': 'warmMale',
            'callMode': 'readAndSpeak',
          },
        ),
      );

      expect(state.onboarded, isTrue);
      expect(state.displayName, 'Rehaan');
      expect(state.path, UserPath.assistant);
      expect(state.skills, {
        CommunicationSkill.hears,
        CommunicationSkill.speaks,
      });
      expect(state.readingLanguage, 'kn');
      expect(state.theirLanguages, {'hi', 'ta'});
      expect(state.voice, SpeakingVoice.warmMale);
      expect(state.defaultCallMode, CallMode.readAndSpeak);
      // A returning subscriber is not shown the plans again.
      expect(state.consumePaywallPending(), isFalse);
    });

    test('an account with no saved settings keeps the defaults', () {
      final state = AppState();
      addTearDown(state.dispose);
      final before = state.communicationProfile;

      state.resumeAccount(
        const ReturningAccount(name: 'Rehaan', path: UserPath.access),
      );

      expect(state.communicationProfile, before);
      expect(state.onboarded, isTrue);
    });

    test('settings saved on one phone come back on another', () {
      final first = AppState()
        ..toggleSkill(CommunicationSkill.signs)
        ..readingLanguage = 'hi'
        ..voice = SpeakingVoice.neutral;
      addTearDown(first.dispose);

      final second = AppState();
      addTearDown(second.dispose);
      second.resumeAccount(
        ReturningAccount.fromProfile({
          'name': 'Asha',
          'path': 'access',
          'communication': first.communicationProfile,
        })!,
      );

      expect(second.communicationProfile, first.communicationProfile);
    });

    test('junk in the saved settings is ignored, not fatal', () {
      final state = AppState();
      addTearDown(state.dispose);
      state.resumeAccount(
        const ReturningAccount(
          name: 'Asha',
          path: UserPath.access,
          communication: {
            'skills': ['flying'],
            'voice': 'robot',
            'callMode': 7,
            'theirLanguages': 'not a list',
          },
        ),
      );
      expect(state.skills, isNotEmpty);
      expect(state.voice, SpeakingVoice.warmFemale);
    });
  });
}
