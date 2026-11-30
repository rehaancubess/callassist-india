import 'dart:ui' show Tristate;

import 'package:callcentral/data/countries.dart';
import 'package:callcentral/screens/onboarding/onboarding_flow.dart';
import 'package:callcentral/services/phone_auth.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sign-in was fixed to +91. The listing tells visitors to India to set the
/// app up before they travel, with the number they already have — and they
/// could not get past the first screen.
void main() {
  group('the countries', () {
    test('every country the parser knows has a name', () {
      // The names are the only part typed by hand. A code the parser knows
      // but this list does not name would be a country nobody can pick.
      expect(kCountries.map((c) => c.iso).toSet(), IsoCode.values.toSet());
      expect(kCountries.length, IsoCode.values.length);
    });

    test('India comes first, and only once', () {
      expect(kCountries.first.iso, IsoCode.IN);
      expect(kCountries.where((c) => c.iso == IsoCode.IN), hasLength(1));
    });

    test('the rest are in name order, accents and all', () {
      final names = kCountries.skip(1).map((c) => c.name).toList();
      expect(names.first, 'Afghanistan');
      // Åland sorts under A, not after Zimbabwe.
      expect(
        names.indexOf('Åland Islands'),
        lessThan(names.indexOf('Albania')),
      );
      expect(names.last, 'Zimbabwe');
    });

    test('dial codes come from the metadata', () {
      Country find(IsoCode iso) => kCountries.firstWhere((c) => c.iso == iso);
      expect(find(IsoCode.IN).dialCode, '91');
      expect(find(IsoCode.GB).dialCode, '44');
      expect(find(IsoCode.US).dialCode, '1');
      expect(find(IsoCode.AE).dialCode, '971');
    });

    test('flags are built from the country code', () {
      expect(kIndia.flag, '🇮🇳');
    });
  });

  group('searching', () {
    test('by part of a name, ignoring case and accents', () {
      expect(searchCountries('united k').map((c) => c.iso), [IsoCode.GB]);
      expect(searchCountries('cote').map((c) => c.iso), [IsoCode.CI]);
    });

    test('by dial code, with or without the plus', () {
      expect(searchCountries('+971').map((c) => c.iso), contains(IsoCode.AE));
      expect(searchCountries('44').map((c) => c.iso), contains(IsoCode.GB));
    });

    test('by two-letter code', () {
      expect(searchCountries('de').map((c) => c.iso), contains(IsoCode.DE));
    });

    test('nothing typed shows everything', () {
      expect(searchCountries('  '), kCountries);
    });
  });

  group('the number a code is sent to', () {
    Country country(IsoCode iso) => kCountries.firstWhere((c) => c.iso == iso);

    test('an Indian mobile, as before', () {
      expect(
        signInNumber(kIndia, '9845011234')?.international,
        '+919845011234',
      );
    });

    test('the App Review account still signs in', () {
      // Firebase's fictional number. libphonenumber says an Indian mobile
      // starts with 6–9, so a pattern check would lock the reviewer out.
      expect(
        signInNumber(kIndia, '5555506258')?.international,
        '+915555506258',
      );
    });

    test('the trunk prefix people dial at home is dropped', () {
      expect(
        signInNumber(kIndia, '09845011234')?.international,
        '+919845011234',
      );
      expect(
        signInNumber(country(IsoCode.GB), '07911 123456')?.international,
        '+447911123456',
      );
    });

    test('other countries work without one', () {
      expect(
        signInNumber(country(IsoCode.GB), '7911123456')?.international,
        '+447911123456',
      );
      expect(
        signInNumber(country(IsoCode.US), '2025550123')?.international,
        '+12025550123',
      );
    });

    test('a number that is too short or too long is not sent', () {
      expect(signInNumber(kIndia, '984501123'), isNull);
      expect(signInNumber(kIndia, '98450112345'), isNull);
      expect(signInNumber(kIndia, ''), isNull);
    });
  });

  group('on the sign-in screen', () {
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      final binding = TestWidgetsFlutterBinding.instance;
      // Cove breathes forever unless motion is reduced.
      binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    Future<AppState> openPhoneStep(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      final state = AppState();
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
              home: const OnboardingFlow(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue with phone number'));
      await tester.pumpAndSettle();
      return state;
    }

    Finder countryChip() => find.bySemanticsLabel(RegExp('^Country code'));

    testWidgets('India is the default, exactly as before', (tester) async {
      final semantics = tester.ensureSemantics();
      final state = await openPhoneStep(tester);
      expect(find.text('+91'), findsOneWidget);
      expect(countryChip(), findsOneWidget);

      await tester.enterText(find.byType(TextField), '5555506258');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(state.phone, '+91 5555506258');
      semantics.dispose();
    });

    testWidgets('a visitor picks their own country and signs in with it', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final state = await openPhoneStep(tester);

      await tester.tap(countryChip());
      await tester.pumpAndSettle();
      expect(find.text('Where is your number from?'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Search country or code'),
        'united k',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('United Kingdom'));
      await tester.pumpAndSettle();

      expect(find.text('+44'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '07911123456');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      expect(state.phone, '+44 7911123456');
      semantics.dispose();
    });

    testWidgets('a screen reader can open the list and choose a country', (
      tester,
    ) async {
      // The rows hide their own semantics so a flag is not read aloud as
      // emoji — which also hides the card's tap. Each row must carry its own.
      final semantics = tester.ensureSemantics();
      await openPhoneStep(tester);

      final chip = tester.getSemantics(countryChip());
      expect(chip.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

      await tester.tap(countryChip());
      await tester.pumpAndSettle();
      final row = tester.getSemantics(find.bySemanticsLabel('India, plus 91'));
      final data = row.getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.flagsCollection.isSelected, Tristate.isTrue);
      semantics.dispose();
    });

    testWidgets('Send stays off until the number fits the country', (
      tester,
    ) async {
      await openPhoneStep(tester);
      await tester.enterText(find.byType(TextField), '98450');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send code'));
      await tester.pumpAndSettle();
      // Still on the number step.
      expect(find.text("What's your number?"), findsOneWidget);
    });
  });
}
