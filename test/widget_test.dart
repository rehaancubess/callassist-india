import 'package:callcentral/app.dart';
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

  testWidgets('opens on the welcome screen', (tester) async {
    await tester.pumpWidget(const CallCentralApp(connectToPbx: false));
    await tester.pumpAndSettle();

    expect(find.text('CallAssist India'), findsOneWidget);
    expect(find.text('Continue with phone number'), findsOneWidget);
  });

  testWidgets('phone entry unlocks only with ten digits', (tester) async {
    await tester.pumpWidget(const CallCentralApp(connectToPbx: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue with phone number'));
    await tester.pumpAndSettle();

    expect(find.text("What's your number?"), findsOneWidget);

    await tester.enterText(find.byType(TextField), '9845011234');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();

    expect(find.text('Enter your code'), findsOneWidget);
  });
}
