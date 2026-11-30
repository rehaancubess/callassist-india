// Renders the app icon sources from the Cove painter, so the icon is the same
// Cove the app draws. Skipped in normal test runs; to regenerate:
//
//     RENDER_APP_ICON=1 flutter test test/tools/app_icon_render_test.dart
//     python3 tools/make_app_icons.py
//
// The first writes assets/branding/app_icon_{source,foreground}.png and
// splash_cove_{light,dark}.png; the second cuts every iOS and Android icon and
// launch-screen size from them.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/widgets/cove.dart';

/// The dark call-screen green, chosen for the icon on 2026-09-18.
const iconBackground = Color(0xFF1E2A1F);

final _skip = !Platform.environment.containsKey('RENDER_APP_ICON');

Future<void> _render(
  WidgetTester tester,
  String path, {
  required Color background,
  required double coveSize,
  double canvas = 1024,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size.square(canvas);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: brightness),
      home: RepaintBoundary(
        key: key,
        child: Container(
          width: canvas,
          height: canvas,
          color: background,
          alignment: const Alignment(0, 0.02),
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Cove(
              size: coveSize,
              state: CoveState.idle,
              animate: false,
              decorated: false,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('full icon: Cove on night green', (tester) async {
    await _render(
      tester,
      'assets/branding/app_icon_source.png',
      background: iconBackground,
      coveSize: 760,
    );
  }, skip: _skip);

  // Android adaptive icons are 108dp of which launchers show the middle 72dp,
  // cut to a circle or squircle. Cove is drawn smaller on a clear background
  // so it keeps the same share of the visible icon as on iOS.
  testWidgets('android foreground: Cove alone', (tester) async {
    await _render(
      tester,
      'assets/branding/app_icon_foreground.png',
      background: Colors.transparent,
      coveSize: 520,
    );
  }, skip: _skip);

  // The launch screen: Cove alone on a clear background, laid over the app's
  // own canvas colour, in the light and dark colours Cove has in the app.
  for (final brightness in Brightness.values) {
    testWidgets('splash: Cove in ${brightness.name} colours', (tester) async {
      await _render(
        tester,
        'assets/branding/splash_cove_${brightness.name}.png',
        background: Colors.transparent,
        coveSize: 720,
        canvas: 720,
        brightness: brightness,
      );
    }, skip: _skip);
  }
}
