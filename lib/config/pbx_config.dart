/// Where the app finds the PBX, and who it registers as.
///
/// The defaults below point at the CallCentral test extension so a plain
/// `flutter run` — or the Xcode/IDE run button — works with no extra flags.
/// Every value can still be overridden with `--dart-define`.
///
/// The extension and password are deliberately empty here. A working SIP login
/// on a live trunk is a toll-fraud invitation: whoever finds it can place
/// international calls and the bill arrives at the trunk's owner. They are
/// passed at build time instead:
///
///     ./tools/run_dev.sh --release
///
/// which is gitignored and holds the real values. Without them the app runs and
/// shows its screens; it simply cannot register, and says so.
///
/// There is deliberately one route in, through the public IP. An earlier build
/// could also go straight to the box on the local network, which was faster to
/// get working but meant the app behaved differently depending on which WiFi
/// the phone was on — and the path that matters is the one a real user is on,
/// which is never the same network as the PBX. The public route works from
/// mobile data, from another WiFi, and from the office too, so it is the only
/// one worth testing.
///
/// Signalling goes over TLS, through Cloudflare:
///
///   wss://sip.callassistindia.com/ws -> our Asterisk's WebSocket
///   PBX_HOST:5070/udp           -> our Asterisk (plain SIP, MicroSIP)
///
/// A line allocated by the account API carries its own `webSocketUrl`, and that
/// is what a real user connects on; [webSocketUrl] here is only the fallback
/// before one has been issued. It is `wss:` too, so no build of this app ever
/// puts SIP signalling — which carries the sentences people type — on the wire
/// in the clear. The old cleartext route on port 8090 is deliberately gone: it
/// needed an App Transport Security exception naming a bare IP address, which
/// is both a real exposure and something Apple asks about at review.
library;

import 'package:flutter/foundation.dart' show kReleaseMode;

abstract final class PbxConfig {
  /// Explicit, single-tester accessibility line. Never enabled in store builds.
  static const bool developmentAccess =
      !kReleaseMode && bool.fromEnvironment('CALLASSIST_DEV_ACCESS');
  static const String host = String.fromEnvironment(
    'PBX_HOST',
    defaultValue: 'PBX_HOST',
  );

  static const int port = int.fromEnvironment('PBX_PORT', defaultValue: 443);

  /// Where the WebSocket lives, when the account API has not named one.
  static const String webSocketHost = String.fromEnvironment(
    'PBX_WS_HOST',
    defaultValue: 'sip.callassistindia.com',
  );

  /// The extension this build registers as.
  static const String extension = String.fromEnvironment('PBX_EXTENSION');

  static const String password = String.fromEnvironment('PBX_PASSWORD');

  /// Extension that answers with a recorded echo — the quickest proof that
  /// signalling *and* two-way audio work.
  static const String echoTestExtension = '600';

  static bool get isConfigured => extension.isNotEmpty && password.isNotEmpty;

  /// Asterisk authenticates against the endpoint name, which here is also the
  /// DID, so the auth user and the extension are the same string.
  static String get authUser => extension;

  static String get webSocketUrl => 'wss://$webSocketHost/ws';

  static String get sipUri => 'sip:$extension@$host';

  static String uriFor(String target) => 'sip:$target@$host';
}
