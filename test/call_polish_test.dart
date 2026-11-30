import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/call/live_call_screen.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';
import 'package:callcentral/widgets/app_widgets.dart';

class SpeechProbe extends SipService {
  final reply = Completer<bool>();
  int sends = 0;
  @override
  LiveCallStatus get callStatus => LiveCallStatus.connected;
  @override
  Future<bool> speak(String text, {String? voice}) {
    sends++;
    return reply.future;
  }
}

void main() {
  test('reading text and primary controls have readable contrast', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance();
      final y = b.computeLuminance();
      return ((x > y ? x : y) + .05) / ((x < y ? x : y) + .05);
    }

    for (final p in [AppPalette.light, AppPalette.dark]) {
      for (final pair in [
        [p.ink, p.canvas],
        [p.inkSoft, p.surfaceSoft],
        [p.inkFaint, p.surfaceSoft],
        [p.brand, p.brandSoft],
        [p.onBrand, p.brand],
        [p.talk, p.talkSoft],
        [p.assist, p.assistSoft],
      ]) {
        expect(contrast(pair[0], pair[1]), greaterThanOrEqualTo(4.5));
      }
    }
  });
  test('reader preference preserves system text enlargement', () {
    const scaler = ReadingTextScaler(TextScaler.linear(2), 1.4);
    expect(scaler.scale(20), 56);
  });
  for (final success in [true, false]) {
    testWidgets('typed reply pending then success=$success', (tester) async {
      final app = AppState()..choosePath(UserPath.access);
      final sip = SpeechProbe();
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
                contact: kDemoContacts.first,
                mode: CallMode.readAndType,
                autoDial: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byIcon(Icons.sign_language_rounded), findsNothing);
      await tester.enterText(find.byType(TextField), 'Hello there');
      final send = find.widgetWithIcon(RoundControl, Icons.send_rounded);
      await tester.tap(send);
      await tester.pump();
      expect(find.text('Sending your reply…'), findsOneWidget);
      await tester.tap(send);
      expect(sip.sends, 1);
      sip.reply.complete(success);
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, success ? '' : 'Hello there');
      expect(
        find.text(
          success
              ? 'Reply sent for playback.'
              : 'Reply not sent. Your text is saved below. Try again.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  Widget screenWith(SipService sip, AppState app) => SipScope(
    service: sip,
    child: AppScope(
      state: app,
      child: MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: LiveCallScreen(
          contact: kDemoContacts.first,
          mode: CallMode.readAndType,
          autoDial: false,
        ),
      ),
    ),
  );

  testWidgets('the keyboard opening does not take the reply box away', (
    tester,
  ) async {
    // Going compact used to remove the chips above the box, which rebuilt the
    // box: it lost focus, the keyboard shut, the chips came back — so nothing
    // could be typed at all.
    final app = AppState()..choosePath(UserPath.access);
    final sip = SpeechProbe();
    addTearDown(app.dispose);
    addTearDown(sip.dispose);
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(screenWith(sip, app));
    await tester.pump();
    final before = tester.state(find.byType(EditableText));

    tester.view.viewInsets = const FakeViewPadding(bottom: 1050);
    await tester.pump();
    await tester.pump();

    expect(tester.state(find.byType(EditableText)), same(before));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), 'On my way');
    expect(field.controller!.text, 'On my way');
    expect(find.text(kSuggestedReplies.first), findsNothing);
  });

  testWidgets('suggested replies replace the presets once they arrive', (
    tester,
  ) async {
    final app = AppState()..choosePath(UserPath.access);
    final sip = SpeechProbe();
    addTearDown(app.dispose);
    addTearDown(sip.dispose);
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(screenWith(sip, app));
    await tester.pump();
    expect(find.text(kSuggestedReplies.first), findsOneWidget);

    sip.applySuggestedReplies(['Please wait at the gate', 'Coming down now']);
    await tester.pump();
    expect(find.text('Please wait at the gate'), findsOneWidget);
    expect(find.text(kSuggestedReplies.first), findsNothing);

    sip.clearCaptions();
    await tester.pump();
    expect(find.text(kSuggestedReplies.first), findsOneWidget);
  });

  test('suggestions are read from the PBX message', () {
    expect(
      parseSuggestedReplies(
        '{"type":"suggestions","items":[" One moment ","","Yes","No","Extra"]}',
      ),
      ['One moment', 'Yes', 'No'],
    );
    expect(parseSuggestedReplies('{"type":"caption","text":"hi"}'), isNull);
    expect(parseSuggestedReplies('not json'), isNull);
  });

  testWidgets('a connected call opens the keyboard on the reply box', (
    tester,
  ) async {
    final app = AppState()..choosePath(UserPath.access);
    final sip = SpeechProbe();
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
              contact: kDemoContacts.first,
              mode: CallMode.readAndType,
              autoDial: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.focusNode!.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  for (final typing in [false, true]) {
    testWidgets('keyboard open=$typing hides the extras, End stays', (
      tester,
    ) async {
      final app = AppState()..choosePath(UserPath.access);
      final sip = SpeechProbe();
      addTearDown(app.dispose);
      addTearDown(sip.dispose);
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3;
      // A phone keyboard takes roughly the bottom 40% of the screen.
      if (typing) tester.view.viewInsets = const FakeViewPadding(bottom: 1050);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        SipScope(
          service: sip,
          child: AppScope(
            state: app,
            child: MaterialApp(
              theme: buildAppTheme(Brightness.light),
              home: LiveCallScreen(
                contact: kDemoContacts.first,
                mode: CallMode.readAndType,
                autoDial: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final extras = typing ? findsNothing : findsOneWidget;
      expect(find.text(kSuggestedReplies.first), extras);
      expect(find.text('Speaker'), extras);
      // Hanging up is always one tap away: in the controls row, or the header.
      expect(
        find.widgetWithIcon(RoundControl, Icons.call_end_rounded),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
