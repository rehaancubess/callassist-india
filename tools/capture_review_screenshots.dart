// Run: flutter test tools/capture_review_screenshots.dart --update-goldens
// Review captures of real widgets, not proof of live backend/device behavior.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/screens/call/live_call_screen.dart';
import 'package:callcentral/screens/assistant/new_request_screen.dart';
import 'package:callcentral/screens/home/home_tab.dart';
import 'package:callcentral/screens/you/settings_screens.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final sdk =
        Platform.environment['FLUTTER_ROOT'] ??
        '/Users/rehaanr/Documents/development/flutter';
    final fonts = '$sdk/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('$fonts/Roboto-Regular.ttf').readAsBytesSync(),
          ),
        ),
      );
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('$fonts/MaterialIcons-Regular.otf').readAsBytesSync(),
          ),
        ),
      );
    await icons.load();
  });
  for (final page in <String, Widget>{
    'home': const HomeTab(),
    'privacy': const PrivacySettingsScreen(),
    'assistant-request': const NewRequestScreen(
      seed: 'Tell Priya I will arrive at six.',
    ),
    'call-composer': LiveCallScreen(
      contact: kDemoContacts.first,
      mode: CallMode.readAndType,
      autoDial: false,
    ),
  }.entries) {
    testWidgets('review capture ${page.key}', (tester) async {
      tester.view.physicalSize = const Size(1290, 2796);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final state = AppState()
        ..choosePath(UserPath.assistant)
        ..setDisplayName('Priya');
      final sip = SipService();
      addTearDown(state.dispose);
      addTearDown(sip.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        SipScope(
          service: sip,
          child: AppScope(
            state: state,
            child: MaterialApp(
              theme: buildAppTheme(Brightness.light).copyWith(
                textTheme: buildAppTheme(
                  Brightness.light,
                ).textTheme.apply(fontFamily: 'Roboto'),
              ),
              home: RepaintBoundary(key: key, child: page.value),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('docs/release/screenshots/${page.key}.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    });
  }
}
