import 'package:callcentral/data/demo_data.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/screens/assistant/new_request_screen.dart';
import 'package:callcentral/screens/call/call_setup_screen.dart';
import 'package:callcentral/screens/contacts/contact_detail_screen.dart';
import 'package:callcentral/screens/you/paywall_screen.dart';
import 'package:callcentral/services/sip_service.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A paid assistant account never dials: every way of starting a call has to
/// collect the instruction first. This went wrong once — "Call Amma" opened
/// the accessible call flow and rang her with nothing to say.
Widget harness(Widget child, AppState state) {
  return SipScope(
    service: SipService(),
    child: AppScope(
      state: state,
      child: MaterialApp(theme: buildAppTheme(Brightness.light), home: child),
    ),
  );
}

void main() {
  final contact = kDemoContacts.first;

  Future<void> tapCall(WidgetTester tester, AppState state) async {
    state.addContact(contact);
    await tester.pumpWidget(
      harness(ContactDetailScreen(contactId: contact.id), state),
    );
    await tester.tap(find.text('Call ${contact.name}'));
    await tester.pumpAndSettle();
  }

  testWidgets('a paid assistant account is asked what the call is about', (
    tester,
  ) async {
    final state = AppState()
      ..choosePath(UserPath.assistant)
      ..subscribe(PlanTier.assistant);
    addTearDown(state.dispose);

    await tapCall(tester, state);

    expect(find.byType(NewRequestScreen), findsOneWidget);
    expect(find.byType(CallSetupScreen), findsNothing);
    // The person is already chosen, so the screen asks for the instruction
    // rather than for a number.
    expect(find.text('Calling ${contact.name}'), findsOneWidget);
  });

  testWidgets('an access account still places the call itself', (tester) async {
    final state = AppState()..choosePath(UserPath.access);
    addTearDown(state.dispose);

    await tapCall(tester, state);

    expect(find.byType(CallSetupScreen), findsOneWidget);
    expect(find.byType(NewRequestScreen), findsNothing);
  });

  testWidgets('an unpaid assistant account is sent to the plans', (
    tester,
  ) async {
    final state = AppState()..choosePath(UserPath.assistant);
    addTearDown(state.dispose);

    await tapCall(tester, state);

    expect(find.byType(PaywallScreen), findsOneWidget);
    expect(find.byType(CallSetupScreen), findsNothing);
  });
}
