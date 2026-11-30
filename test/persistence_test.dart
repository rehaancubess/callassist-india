import 'package:callcentral/models/models.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/state/session_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simulates closing and reopening the app: a fresh [AppState] restored from
/// the same on-disk store.
Future<AppState> reopen() async {
  final state = AppState();
  await state.restore(await SessionStore.open());
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('a fresh install starts signed out', () async {
    final state = await reopen();
    addTearDown(state.dispose);

    expect(state.signedIn, isFalse);
    expect(state.onboarded, isFalse);
  });

  test('signing in survives a restart', () async {
    final first = await reopen();
    first
      ..signIn('+91 98450 11234')
      ..choosePath(UserPath.assistant)
      ..setDisplayName('Rehaan')
      ..readingLanguage = 'kn';
    first.completeOnboarding();
    // Let the debounced write land.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    first.dispose();

    final second = await reopen();
    addTearDown(second.dispose);

    expect(second.signedIn, isTrue);
    expect(second.onboarded, isTrue);
    expect(second.phone, '+91 98450 11234');
    expect(second.displayName, 'Rehaan');
    expect(second.path, UserPath.assistant);
    expect(second.readingLanguage, 'kn');
  });

  test('a subscription survives a restart', () async {
    final first = await reopen();
    first
      ..signIn('+91 98450 11234')
      ..choosePath(UserPath.assistant)
      ..subscribe(PlanTier.assistant);
    first.completeOnboarding();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    first.dispose();

    final second = await reopen();
    addTearDown(second.dispose);

    expect(second.plan, PlanTier.assistant);
    expect(second.isSubscribed, isTrue);
  });

  test('the communication profile survives a restart', () async {
    final first = await reopen();
    first
      ..signIn('+91 98450 11234')
      ..toggleSkill(CommunicationSkill.signs)
      ..voice = SpeakingVoice.neutral
      ..defaultCallMode = CallMode.readAndSign
      ..toggleTheirLanguage('ta');
    first.completeOnboarding();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    first.dispose();

    final second = await reopen();
    addTearDown(second.dispose);

    expect(second.hasSkill(CommunicationSkill.signs), isTrue);
    expect(second.voice, SpeakingVoice.neutral);
    expect(
      second.defaultCallMode,
      CallMode.readAndType,
    ); // Retired sign mode migrates to typed replies.
    expect(second.theirLanguages, contains('ta'));
  });

  test('only signing out ends the session', () async {
    final first = await reopen();
    first.signIn('+91 98450 11234');
    first.completeOnboarding();
    await Future<void>.delayed(const Duration(milliseconds: 400));

    first.signOut();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    first.dispose();

    final second = await reopen();
    addTearDown(second.dispose);

    expect(second.signedIn, isFalse);
    expect(second.onboarded, isFalse);
    expect(second.phone, isEmpty);
  });

  test('signing out keeps display and accessibility settings', () async {
    final first = await reopen();
    first
      ..signIn('+91 98450 11234')
      ..captionScale = 1.6
      ..highContrast = true
      ..reduceMotion = true
      ..themeMode = ThemeMode.dark;
    first.completeOnboarding();
    await Future<void>.delayed(const Duration(milliseconds: 400));

    first.signOut();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    first.dispose();

    final second = await reopen();
    addTearDown(second.dispose);

    // Signed out, but someone who needs 160% captions still needs them on the
    // sign-in screen they have just been returned to.
    expect(second.signedIn, isFalse);
    expect(second.captionScale, 1.6);
    expect(second.highContrast, isTrue);
    expect(second.reduceMotion, isTrue);
    expect(second.themeMode, ThemeMode.dark);
  });
}
