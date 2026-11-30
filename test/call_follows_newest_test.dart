import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/call/live_call_screen.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';

class ConnectedCall extends SipService {
  @override
  LiveCallStatus get callStatus => LiveCallStatus.connected;
}

/// Someone reading a call cannot be asked to scroll for every sentence. The
/// thread only ever moved when the user sent a reply, so on a long call what
/// the other person had just said arrived below the bottom of the screen.
void main() {
  Future<ConnectedCall> open(WidgetTester tester) async {
    final app = AppState()..choosePath(UserPath.access);
    final sip = ConnectedCall();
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
    return sip;
  }

  // Fixed pumps, not pumpAndSettle: a live call never stops animating. Three
  // of them, because a scroll animation only starts counting time at its first
  // frame: build, then the frame that starts the clock, then the one that ends
  // it.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> say(WidgetTester tester, ConnectedCall sip, String text) async {
    sip.applyCaption(Caption(text: text, isFinal: true));
    await settle(tester);
  }

  bool onScreen(WidgetTester tester, String text) {
    final found = find.text(text);
    if (found.evaluate().isEmpty) return false;
    final box = tester.getRect(found);
    final view = tester.getRect(find.byType(SingleChildScrollView).first);
    return box.top >= view.top - 1 && box.bottom <= view.bottom + 1;
  }

  testWidgets('what they just said is on screen when it arrives', (
    tester,
  ) async {
    final sip = await open(tester);
    for (var i = 1; i <= 14; i++) {
      await say(tester, sip, 'Line number $i of a long conversation.');
    }
    expect(onScreen(tester, 'Line number 14 of a long conversation.'), isTrue);
    expect(onScreen(tester, 'Line number 1 of a long conversation.'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling up to re-read is not undone by the next caption', (
    tester,
  ) async {
    final sip = await open(tester);
    for (var i = 1; i <= 14; i++) {
      await say(tester, sip, 'Line number $i of a long conversation.');
    }
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 500),
    );
    await settle(tester);
    expect(onScreen(tester, 'Line number 14 of a long conversation.'), isFalse);

    await say(tester, sip, 'Something new while they were reading.');
    expect(onScreen(tester, 'Something new while they were reading.'), isFalse);
  });

  testWidgets('coming back to the bottom follows the call again', (
    tester,
  ) async {
    final sip = await open(tester);
    for (var i = 1; i <= 14; i++) {
      await say(tester, sip, 'Line number $i of a long conversation.');
    }
    final thread = find.byType(SingleChildScrollView).first;
    await tester.drag(thread, const Offset(0, 500));
    await settle(tester);
    await tester.drag(thread, const Offset(0, -900));
    await settle(tester);

    await say(tester, sip, 'And this one is followed again.');
    expect(onScreen(tester, 'And this one is followed again.'), isTrue);
  });

  testWidgets('words still being spoken are kept in view too', (tester) async {
    final sip = await open(tester);
    for (var i = 1; i <= 14; i++) {
      await say(tester, sip, 'Line number $i of a long conversation.');
    }
    sip.applyCaption(Caption(text: 'I am still saying th', isFinal: false));
    await settle(tester);
    expect(onScreen(tester, 'I am still saying th'), isTrue);
  });
}
