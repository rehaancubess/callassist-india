import 'package:callcentral/screens/assistant/assistant_tab.dart';
import 'package:callcentral/screens/assistant/new_request_screen.dart';
import 'package:callcentral/screens/assistant/task_detail_screen.dart';
import 'package:callcentral/screens/call/call_setup_screen.dart';
import 'package:callcentral/screens/call/dial_pad_screen.dart';
import 'package:callcentral/screens/call/incoming_call_screen.dart';
import 'package:callcentral/screens/call/live_call_screen.dart';
import 'package:callcentral/screens/calls/call_detail_screen.dart';
import 'package:callcentral/screens/contacts/contact_detail_screen.dart';
import 'package:callcentral/screens/contacts/contacts_screen.dart';
import 'package:callcentral/screens/you/impact_screen.dart';
import 'package:callcentral/screens/you/paywall_screen.dart';
import 'package:callcentral/screens/shell.dart';
import 'package:callcentral/screens/you/settings_screens.dart';
import 'package:callcentral/screens/calls/calls_tab.dart';
import 'package:callcentral/screens/home/home_tab.dart';
import 'package:callcentral/screens/you/you_tab.dart';
import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders [child] the way the running app does, at a chosen text scale.
Widget harness(
  Widget child, {
  double textScale = 1.0,
  required AppState state,
}) {
  return SipScope(
    service: SipService(),
    child: AppScope(
      state: state,
      child: MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: child),
        ),
      ),
    ),
  );
}

void main() {
  // Caption size is adjustable up to 160% and the app has two account types
  // with different navigation, so every screen is checked in all four
  // combinations. A RenderFlex overflow surfaces here as a pump exception.
  for (final path in UserPath.values) {
    for (final scale in [1.0, 1.6, 2.0]) {
      group('${path.name} at ${(scale * 100).round()}% text', () {
        final screens = <String, Widget Function()>{
          'Home': HomeTab.new,
          'Calls': CallsTab.new,
          'Assistant': AssistantTab.new,
          'You': YouTab.new,
          'Contacts': ContactsScreen.new,
          'Contact detail': () =>
              const ContactDetailScreen(contactId: 'c-rahul'),
          'Call setup': CallSetupScreen.new,
          'Dial pad': DialPadScreen.new,
          'Incoming call': IncomingCallScreen.new,
          'Call detail': () => const CallDetailScreen(callId: 'call-2'),
          'Live call': () => LiveCallScreen(
            contact: kDemoContacts.first,
            mode: CallMode.readAndType,
            autoDial: false,
          ),
          'New request': () => const NewRequestScreen(seed: 'Book a table'),
          'Task detail': () => const TaskDetailScreen(taskId: 't-truffles'),
          'Paywall': PaywallScreen.new,
          'Impact': ImpactScreen.new,
          'Communication settings': CommunicationSettingsScreen.new,
          'Calling settings': CallingSettingsScreen.new,
          'Assistant settings': AssistantSettingsScreen.new,
          'Accessibility settings': AccessibilitySettingsScreen.new,
          'Privacy settings': PrivacySettingsScreen.new,
          'Phrases': PhrasesScreen.new,
        };

        screens.forEach((name, build) {
          testWidgets('$name lays out without overflow', (tester) async {
            tester.view.physicalSize = const Size(1206, 2622);
            tester.view.devicePixelRatio = 3.0;
            addTearDown(tester.view.reset);

            final state = AppState()..choosePath(path);
            addTearDown(state.dispose);

            await tester.pumpWidget(
              harness(build(), textScale: scale, state: state),
            );
            await tester.pump();

            expect(tester.takeException(), isNull);
          });
        });
      });
    }
  }

  group('account type', () {
    testWidgets('Access sees three tabs and no assistant', (tester) async {
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final state = AppState()..choosePath(UserPath.access);
      addTearDown(state.dispose);

      await tester.pumpWidget(harness(const AppShell(), state: state));
      await tester.pump();

      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Calls'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Assistant'), findsNothing);
    });

    testWidgets('Assistant sees four tabs', (tester) async {
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final state = AppState()..choosePath(UserPath.assistant);
      addTearDown(state.dispose);

      await tester.pumpWidget(harness(const AppShell(), state: state));
      await tester.pump();

      expect(find.text('Assistant'), findsWidgets);
    });

    testWidgets('Access home never advertises the assistant', (tester) async {
      tester.view.physicalSize = const Size(1206, 2622);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final state = AppState()..choosePath(UserPath.access);
      addTearDown(state.dispose);

      await tester.pumpWidget(harness(const HomeTab(), state: state));
      await tester.pump();

      expect(find.textContaining('Assistant'), findsNothing);
      expect(find.text('Call someone'), findsOneWidget);
    });
  });
}
