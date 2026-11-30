// Reuse the app's actual Cove painter for website assets.
// flutter test tools/export_cove.dart
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/widgets/cove.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final state in [CoveState.idle, CoveState.listening, CoveState.done]) {
    testWidgets('export ${state.name}', (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(home: Center(child: RepaintBoundary(key: key,
        child: SizedBox(width: 180, height: 170, child: Center(child: Cove(state: state, size: 140, animate: false)))))));
      await tester.pump();
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 4);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('review-site/public/cove-${state.name}.png').writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    });
  }
}
