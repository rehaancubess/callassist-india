import 'package:callcentral/app.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/onboarding/onboarding_flow.dart';
import 'package:callcentral/services/phone_auth.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Walks the real sign-up flows.
///
/// The layout suite only renders finished screens; this covers the steps in
/// between, where a screen is only ever seen mid-flow.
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

  Future<void> signIn(WidgetTester tester) async {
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
  }

  void sizePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
  }

  /// Onboarding on its own, with the account lookup answered by [account].
  Future<AppState> startOnboarding(
    WidgetTester tester,
    ReturningAccount? account,
  ) async {
    final state = AppState()..onLoadAccount = () async => account;
    final auth = PhoneAuth();
    addTearDown(state.dispose);
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      PhoneAuthScope(
        auth: auth,
        child: AppScope(
          state: state,
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            home: ListenableBuilder(
              listenable: state,
              builder: (context, _) => state.onboarded
                  ? const Scaffold(body: Text('HOME'))
                  : const OnboardingFlow(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with phone number'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9845011256');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('an existing account is welcomed back, not asked again', (
    tester,
  ) async {
    sizePhone(tester);
    final state = await startOnboarding(
      tester,
      const ReturningAccount(name: 'Rehaan', path: UserPath.access),
    );

    expect(find.text("What's your name?"), findsNothing);
    expect(find.text('Welcome back,\nRehaan'), findsOneWidget);
    expect(find.text('Accessible calling'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget);
    expect(state.displayName, 'Rehaan');
    expect(tester.takeException(), isNull);
  });

  testWidgets('not you signs out and asks for the number again', (
    tester,
  ) async {
    sizePhone(tester);
    final state = await startOnboarding(
      tester,
      const ReturningAccount(name: 'Rehaan', path: UserPath.assistant),
    );

    await tester.tap(find.text('Not you? Use a different number'));
    await tester.pumpAndSettle();

    expect(find.text("What's your number?"), findsOneWidget);
    expect(state.signedIn, isFalse);
    expect(state.onboarded, isFalse);
  });

  testWidgets('a new number goes on to set up as before', (tester) async {
    sizePhone(tester);
    await startOnboarding(tester, null);

    expect(find.text("What's your name?"), findsOneWidget);
    expect(find.textContaining('Welcome back'), findsNothing);
  });

  testWidgets('Access sign-up reaches the home screen cleanly', (tester) async {
    sizePhone(tester);
    await tester.pumpWidget(const CallCentralApp(connectToPbx: false));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await signIn(tester);

    // skills, languages, voice, declaration
    for (var i = 0; i < 4; i++) {
      expect(tester.takeException(), isNull);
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
    expect(tester.takeException(), isNull);
  });

  testWidgets('Assistant sign-up ends on the paywall', (tester) async {
    sizePhone(tester);
    await tester.pumpWidget(const CallCentralApp(connectToPbx: false));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await signIn(tester);

    await tester.tap(find.text('I want a calling assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    // Assistant accounts only pick languages, then go straight to the plan.
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose your plan'));
    await tester.pumpAndSettle();

    // Store credentials are deliberately absent in widget tests. The real
    // build delegates this route to the remotely configured RevenueCat
    // paywall; an unconfigured build shows the safe fallback instead.
    expect(find.text('Subscriptions are unavailable'), findsOneWidget);
    expect(
      find.text('Subscriptions are not configured in this build yet.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
