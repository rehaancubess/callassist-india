import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/models/models.dart';
import 'package:callcentral/services/sip_service.dart' show LiveCallStatus;
import 'package:callcentral/widgets/cove.dart';

/// Cove carries call state visually. That is not decoration: someone who cannot
/// hear a ringtone, a hold tone or a voice answering has no other signal that
/// any of those things happened.
void main() {
  Widget wrap(Widget child, {Brightness brightness = Brightness.light}) =>
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(body: Center(child: child)),
      );

  group('drawing Cove', () {
    testWidgets('renders at every size it is used at', (tester) async {
      for (final size in [24.0, 48.0, 96.0, 160.0]) {
        await tester.pumpWidget(wrap(Cove(size: size, animate: false)));
        expect(tester.takeException(), isNull, reason: '$size px');
        expect(find.byType(Cove), findsOneWidget);
      }
    });

    testWidgets('renders every state without throwing', (tester) async {
      for (final state in CoveState.values) {
        await tester.pumpWidget(wrap(Cove(state: state, animate: false)));
        expect(tester.takeException(), isNull, reason: state.name);
      }
    });

    testWidgets('renders in the dark', (tester) async {
      await tester.pumpWidget(
        wrap(const Cove(animate: false), brightness: Brightness.dark),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('animating does not leave a timer running after disposal', (
      tester,
    ) async {
      // A repeating controller that outlives its widget keeps the whole app
      // awake and drains the battery of a phone in someone's pocket.
      await tester.pumpWidget(wrap(const Cove()));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(wrap(const SizedBox()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('can be turned still, for reduced motion', (tester) async {
      await tester.pumpWidget(wrap(const Cove(animate: false)));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  });

  _callStates();

  group('which face a job gets', () {
    test('a live call shows it is calling', () {
      expect(coveForTask(AssistantTaskStatus.calling), CoveState.calling);
    });

    test('hold has its own face, because hold has no end you can see', () {
      expect(coveForTask(AssistantTaskStatus.onHold), CoveState.onHold);
    });

    test('anything wanting the user reads as needing them', () {
      // Including failure: a sad face communicates nothing actionable, and
      // "needs you" is the state people actually look at.
      expect(coveForTask(AssistantTaskStatus.needsYou), CoveState.needsYou);
      expect(coveForTask(AssistantTaskStatus.failed), CoveState.needsYou);
    });

    test('a finished job looks pleased', () {
      expect(coveForTask(AssistantTaskStatus.done), CoveState.done);
    });

    test('every status has a face, so none can render blank', () {
      for (final status in AssistantTaskStatus.values) {
        expect(coveForTask(status), isNotNull, reason: status.name);
      }
    });
  });
}

/// Cove during a live call. The states here are things a Deaf or non-speaking
/// user cannot perceive any other way — there is no ringtone they hear and no
/// sound of a voice answering.
void _callStates() {
  group('which face a call gets', () {
    test('ringing looks like calling', () {
      expect(coveForCall(LiveCallStatus.dialling), CoveState.calling);
      expect(coveForCall(LiveCallStatus.ringing), CoveState.calling);
    });

    test('a connected call listens', () {
      expect(coveForCall(LiveCallStatus.connected), CoveState.listening);
    });

    test('it speaks while the user\'s typed words go out', () {
      expect(
        coveForCall(LiveCallStatus.connected, saying: true),
        CoveState.speaking,
      );
    });

    test('speaking wins over listening when both are true', () {
      // Our own voice on the line is the more useful thing to show: it is the
      // only confirmation the user gets that their sentence was sent.
      expect(
        coveForCall(LiveCallStatus.connected, hearing: true, saying: true),
        CoveState.speaking,
      );
    });

    test('a finished call looks pleased, a failed one asks for you', () {
      expect(coveForCall(LiveCallStatus.ended), CoveState.done);
      expect(coveForCall(LiveCallStatus.failed), CoveState.needsYou);
    });

    test('every call status has a face', () {
      for (final status in LiveCallStatus.values) {
        expect(coveForCall(status), isNotNull, reason: status.name);
      }
    });
  });
}
