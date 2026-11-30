// Design preview, not a release artefact: renders tabs to PNGs so a redesign
// can be looked at without a device.
//
//   flutter test tools/capture_design_preview.dart
//
// Output goes to PREVIEW_OUT (default: build/design-preview).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/assistant/assistant_tab.dart';
import 'package:callcentral/screens/assistant/new_request_screen.dart';
import 'package:callcentral/screens/assistant/task_detail_screen.dart';
import 'package:callcentral/screens/calls/calls_tab.dart';
import 'package:callcentral/screens/home/home_tab.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';

Future<void> _load(String family, String path) async {
  final loader = FontLoader(family)
    ..addFont(
      Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
    );
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['PREVIEW_OUT'] ?? 'build/design-preview';

  setUpAll(() async {
    final sdk =
        Platform.environment['FLUTTER_ROOT'] ??
        '/Users/rehaanr/Documents/development/flutter';
    await _load(kAppFontFamily, 'assets/fonts/Nunito.ttf');
    await _load(
      'MaterialIcons',
      '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  });

  for (final brightness in [Brightness.dark, Brightness.light]) {
    final mode = brightness == Brightness.dark ? 'dark' : 'light';
    for (final page in <String, Widget>{
      'home': const HomeTab(),
      'assistant': const AssistantTab(),
      'calls': const CallsTab(),
      'result': const TaskDetailScreen(taskId: 't-truffles'),
      'request': const NewRequestScreen(
        seed: 'Ask Amma if she is free for dinner on Friday',
      ),
    }.entries) {
      testWidgets('$mode ${page.key}', (tester) async {
        tester.view.physicalSize = const Size(1179, 2556);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        final state = AppState()
          ..choosePath(UserPath.assistant)
          ..setDisplayName('Rehaan')
          ..subscribe(PlanTier.assistant);
        for (final task in kDemoTasks.take(3)) {
          state.upsertTask(task);
        }
        for (final contact in kDemoContacts.take(4)) {
          state.addContact(contact);
        }
        for (final call in kDemoCalls.take(5)) {
          state.recordCall(call);
        }
        state.setCallingLine('918043513853', 'Your dedicated assistant number');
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
                debugShowCheckedModeBanner: false,
                theme: buildAppTheme(brightness),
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
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('$out/$mode-${page.key}.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      });
    }
  }
}
