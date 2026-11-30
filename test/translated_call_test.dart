import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/call/live_call_screen.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';

/// A connected call that records what the screen says about its languages.
class TranslatedCall extends SipService {
  final named = <String>[];

  @override
  LiveCallStatus get callStatus => LiveCallStatus.connected;

  @override
  void setCallLanguages({required String their, required String reading}) {
    named.add('$their>$reading');
    super.setCallLanguages(their: their, reading: reading);
  }
}

void main() {
  group('a translated caption from the PBX', () {
    test('names the language it was said in', () {
      final c = Caption.tryParse(
        '{"type":"caption","kind":"final","text":"Where are you?","src":"hi"}',
      );
      expect(c!.text, 'Where are you?');
      expect(c.translatedFrom, 'hi');
    });

    test('a caption that was not translated names none', () {
      final c = Caption.tryParse(
        '{"type":"caption","kind":"final","text":"Where are you?"}',
      );
      expect(c!.translatedFrom, isNull);
    });
  });

  test('the phone tells the PBX who speaks what', () {
    expect(
      SipService.languagesMessage(
        from: '8043513854',
        their: 'hi',
        reading: 'en',
      ),
      {
        'type': 'language',
        'from': '8043513854',
        'their': 'hi',
        'reading': 'en',
      },
    );
  });

  group('a line the user read in translation', () {
    const line = TranscriptLine(
      speaker: 'Rahul',
      text: 'Where are you?',
      fromUser: false,
      originalLanguage: 'hi',
    );

    test('keeps the language and nothing of the words as spoken', () {
      expect(line.translationOnly, isTrue);
      expect(line.isTranslated, isFalse);
      expect(line.toJson().containsKey('original'), isFalse);
    });

    test('is still known as translated after being saved', () {
      final saved = TranscriptLine.fromJson(line.toJson());
      expect(saved!.translationOnly, isTrue);
      expect(saved.originalLanguage, 'hi');
    });

    test('an older line with its original is not mistaken for one', () {
      const older = TranscriptLine(
        speaker: 'Rahul',
        text: 'Where are you?',
        fromUser: false,
        original: 'Aap kahaan ho?',
        originalLanguage: 'hi',
      );
      expect(older.translationOnly, isFalse);
      expect(older.isTranslated, isTrue);
    });
  });

  group('on the call screen', () {
    Future<(TranslatedCall, AppState)> open(WidgetTester tester) async {
      final app = AppState()..choosePath(UserPath.access);
      final sip = TranslatedCall();
      addTearDown(app.dispose);
      addTearDown(sip.dispose);
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        SipScope(
          service: sip,
          child: AppScope(
            state: app,
            child: MaterialApp(
              theme: buildAppTheme(Brightness.light),
              home: LiveCallScreen(
                // Rahul, who speaks Hindi; the user reads English.
                contact: kDemoContacts.first,
                mode: CallMode.readAndType,
                autoDial: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return (sip, app);
    }

    testWidgets('a translated caption says so, and offers no original', (
      tester,
    ) async {
      final (sip, _) = await open(tester);
      sip.applyCaption(
        Caption(text: 'Where are you?', isFinal: true, translatedFrom: 'hi'),
      );
      await tester.pump();
      expect(find.text('Where are you?'), findsOneWidget);
      expect(find.text('Translated from Hindi'), findsOneWidget);
      expect(find.textContaining('tap to see'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a caption in the language it was said in is left plain', (
      tester,
    ) async {
      final (sip, _) = await open(tester);
      sip.applyCaption(Caption(text: 'Where are you?', isFinal: true));
      await tester.pump();
      expect(find.textContaining('Translated from'), findsNothing);
    });

    testWidgets('their language can be changed for this call', (tester) async {
      final (sip, app) = await open(tester);
      // From the contact until the user says otherwise.
      expect(find.text('Hindi'), findsOneWidget);

      // Fixed pumps, not pumpAndSettle: a live call never stops animating.
      await tester.tap(find.text('Hindi'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('What does Rahul speak?'), findsOneWidget);

      // Eighth in the list, so below the fold of the sheet.
      final kannada = find.textContaining('Kannada');
      await tester.ensureVisible(kannada);
      await tester.pump();
      await tester.tap(kannada);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(sip.named, ['kn>${app.readingLanguage}']);
      expect(sip.theirLanguage, 'kn');
      expect(find.text('Kannada'), findsOneWidget);
      // The contact is for every later call; this was about this one.
      expect(kDemoContacts.first.speaksLanguage, 'hi');
      expect(tester.takeException(), isNull);
    });
  });
}
