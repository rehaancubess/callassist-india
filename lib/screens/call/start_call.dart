import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../assistant/new_request_screen.dart';
import '../you/paywall_screen.dart';
import 'call_setup_screen.dart';

/// Where "call this person" goes, for any account.
///
/// An Assistant account never dials: the assistant makes its calls, and it
/// cannot make one without being told what it is for. So every entry point —
/// a contact card, the Calls tab, a number in the history — collects the
/// request first, with the person already filled in. Access accounts place the
/// call themselves and read the captions.
///
/// One function rather than a branch at each button, because a single missed
/// branch is a paid account silently dropped into a call it has to conduct.
Future<void> startCall(BuildContext context, {Contact? contact}) {
  final app = AppScope.read(context);
  final navigator = Navigator.of(context);

  if (!app.path.hasAssistant) {
    return navigator.push(
      MaterialPageRoute(builder: (_) => CallSetupScreen(contact: contact)),
    );
  }
  if (!app.isSubscribed) {
    return navigator.push(
      MaterialPageRoute(builder: (_) => const PaywallScreen()),
    );
  }
  return navigator.push(
    MaterialPageRoute(builder: (_) => NewRequestScreen(contact: contact)),
  );
}
