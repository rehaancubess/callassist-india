import 'package:flutter_test/flutter_test.dart';

import 'package:callcentral/config/pbx_config.dart';

/// One route to the PBX, through the public IP.
///
/// The app used to be able to go straight to the box over the local network,
/// which behaved differently from the path a real user is on. Anyone actually
/// using CallCentral is on mobile data or someone else's WiFi, so that is the
/// only path worth having.
void main() {
  test('a checkout contains no live SIP credentials', () {
    expect(PbxConfig.isConfigured, isFalse);
    expect(PbxConfig.extension, isEmpty);
    expect(PbxConfig.password, isEmpty);
    expect(PbxConfig.authUser, PbxConfig.extension);
  });

  test('signalling is encrypted, with no cleartext route left', () {
    // SIP MESSAGE carries the sentences people type into a call, so this is
    // their words on the wire. The old ws:// route on 8090 also needed an App
    // Transport Security exception naming a bare IP, which Apple asks about.
    expect(PbxConfig.webSocketUrl, 'wss://sip.callassistindia.com/ws');
    expect(PbxConfig.webSocketUrl, startsWith('wss://'));
    expect(PbxConfig.webSocketUrl, isNot(contains(':8090')));
    expect(PbxConfig.webSocketUrl, isNot(contains(':8088')));
  });

  test('the WebSocket goes to a named host, not a bare IP address', () {
    expect(PbxConfig.webSocketHost, 'sip.callassistindia.com');
    expect(PbxConfig.webSocketUrl, isNot(matches(r'\d+\.\d+\.\d+\.\d+')));
    expect(PbxConfig.port, 443);
  });

  test('SIP URIs point at the same host as the WebSocket', () {
    expect(PbxConfig.sipUri, 'sip:${PbxConfig.extension}@${PbxConfig.host}');
    expect(PbxConfig.uriFor('600'), 'sip:600@${PbxConfig.host}');
  });

  test('nothing points at the local network any more', () {
    for (final value in [
      PbxConfig.webSocketUrl,
      PbxConfig.sipUri,
      PbxConfig.uriFor('600'),
    ]) {
      expect(value, isNot(contains('192.168.')), reason: value);
    }
  });
}
