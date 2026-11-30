import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_callkit_incoming/entities/call_event.dart';
import 'package:flutter_callkit_incoming/entities/call_kit_params.dart';
import 'package:flutter_callkit_incoming/entities/android_params.dart';
import 'package:flutter_callkit_incoming/entities/ios_params.dart';
import 'package:flutter_callkit_incoming/entities/notification_params.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'account_service.dart';
import 'firebase_gateway.dart';
import 'sip_service.dart';

@pragma('vm:entry-point')
Future<void> backgroundCallMessage(RemoteMessage message) async {
  if (!await FirebaseGateway.start()) return;
  await showPushCall(message.data);
}

Future<void> showPushCall(Map<String, dynamic> data) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null || data['uid'] != uid) return;
  final id = data['id'] as String?;
  if (id == null || !Uuid.isValidUUID(fromString: id)) return;
  if (data['event'] == 'ended') {
    await FlutterCallkitIncoming.endCall(id);
    return;
  }
  final expires = int.tryParse('${data['expiresAt']}') ?? 0;
  if (expires <= DateTime.now().millisecondsSinceEpoch ~/ 1000) return;
  await FlutterCallkitIncoming.showCallkitIncoming(
    callParams(
      id,
      data['caller'] as String? ?? 'Unknown caller',
      extra: {'uid': uid},
    ),
  );
}

CallKitParams callParams(
  String id,
  String caller, {
  Map<String, dynamic>? extra,
}) => CallKitParams(
  id: id,
  nameCaller: caller,
  handle: caller,
  appName: 'CallAssist India',
  type: 0,
  duration: 45000,
  extra: extra,
  ios: const IOSParams(
    handleType: 'number',
    supportsVideo: false,
    maximumCallGroups: 1,
    maximumCallsPerCallGroup: 1,
    supportsHolding: false,
    supportsGrouping: false,
    supportsUngrouping: false,
    includesCallsInRecents: false,
    audioSessionMode: 'voiceChat',
  ),
  android: const AndroidParams(
    isCustomNotification: true,
    incomingCallNotificationChannelName: 'Incoming calls',
    missedCallNotificationChannelName: 'Missed calls',
  ),
  callingNotification: const NotificationParams(
    showNotification: true,
    subtitle: 'Call in progress',
  ),
);

/// Coordinates push, native call controls and the actual SIP call by UUID.
/// Whether a CallKit "accept" means someone is picking up an incoming call.
///
/// Reporting our own outgoing call as connected also comes back as an accept;
/// treating that as an answer armed the 25-second answer timeout, which hung
/// up every outgoing call 25 seconds after the other person answered.
bool acceptIsAnAnswer({
  required String? direction,
  required bool incomingPending,
}) => incomingPending || direction != 'OUTGOING';

class NativeCalls {
  NativeCalls(this.sip, {required this.onAnswered});
  final SipService sip;
  final void Function(String caller) onAnswered;
  final _api = AccountService();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  String? _id;
  String? _accepted;
  String? _shownSipId;
  String? _uid;
  String? _deviceId;
  bool _answering = false;
  bool _connectedReported = false;
  Timer? _answerTimeout;

  Future<void> start() async {
    _subscriptions.add(
      FlutterCallkitIncoming.onEvent.listen((event) {
        if (event != null) unawaited(_event(event));
      }),
    );
    _subscriptions.add(
      FirebaseMessaging.onMessage.listen((m) => showPushCall(m.data)),
    );
    _subscriptions.add(
      FirebaseMessaging.instance.onTokenRefresh.listen((_) => registerDevice()),
    );
    sip.addListener(_changed);
    await recover();
  }

  Future<void> registerDevice() async {
    if (!FirebaseGateway.ready) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'account.apiUrl',
      AccountService.baseUrl.replaceAll(RegExp(r'/+$'), ''),
    );
    _deviceId = prefs.getString('push.installation') ?? const Uuid().v4();
    await prefs.setString('push.installation', _deviceId!);
    _uid = uid;
    final token = defaultTargetPlatform == TargetPlatform.iOS
        ? await FlutterCallkitIncoming.getDevicePushTokenVoIP()
        : await FirebaseMessaging.instance.getToken();
    if (token == null || token.isEmpty) return;
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(_deviceId)
        .set({
          'token': token,
          'environment': const String.fromEnvironment(
            'IOS_PUSH_ENV',
            defaultValue: kReleaseMode ? 'production' : 'sandbox',
          ),
          'kind': defaultTargetPlatform == TargetPlatform.iOS ? 'voip' : 'fcm',
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  Future<void> requestPermissions() async {
    await FirebaseMessaging.instance.requestPermission();
    if (defaultTargetPlatform == TargetPlatform.android) {
      await FlutterCallkitIncoming.requestFullIntentPermission();
    }
    await registerDevice();
  }

  Future<void> recover() async {
    final calls = await FlutterCallkitIncoming.activeCalls();
    for (final params in calls) {
      if (params.extra?['uid'] != FirebaseAuth.instance.currentUser?.uid) {
        await FlutterCallkitIncoming.endCall(params.id);
        continue;
      }
      _id = params.id.toLowerCase();
      if (params.isAccepted) await _accept(params);
    }
  }

  Future<void> _event(CallEvent event) async {
    try {
      switch (event) {
        case CallEventActionDidUpdateDevicePushTokenVoip():
          await registerDevice();
        case CallEventActionCallIncoming(:final callKitParams):
          if (callKitParams.extra?['uid'] !=
              FirebaseAuth.instance.currentUser?.uid) {
            await FlutterCallkitIncoming.endCall(callKitParams.id);
            return;
          }
          _id = callKitParams.id.toLowerCase();
          await sip.connect();
        case CallEventActionCallAccept(:final callKitParams):
          await _accept(callKitParams);
        case CallEventActionCallDecline(:final callKitParams):
          await _end(callKitParams.id);
        case CallEventActionCallEnded(:final callKitParams):
          await _end(callKitParams.id);
        case CallEventActionCallTimeout(:final id):
          await _end(id);
        case CallEventActionCallToggleMute(:final isMuted):
          sip.setMuted(isMuted);
        default:
          break;
      }
    } catch (_) {
      // Do not leave a native "connected" call after transport/API failure.
      if (_id != null &&
          (event is CallEventActionCallAccept ||
              event is CallEventActionCallIncoming)) {
        await FlutterCallkitIncoming.endCall(_id!);
      }
    }
  }

  Future<void> _accept(CallKitParams params) async {
    if (params.extra?['uid'] != FirebaseAuth.instance.currentUser?.uid) return;
    final id = params.id.toLowerCase();
    if (_accepted == id ||
        (sip.callStatus == LiveCallStatus.connected && _id == id)) {
      return;
    }
    // Reporting an outgoing call as connected makes the CallKit plugin answer
    // it, which arrives here as an accept. It is not an incoming call being
    // picked up: arming the answer timeout for it hung every outgoing call up
    // 25 seconds after the other person answered.
    if (!acceptIsAnAnswer(
      direction: sip.call?.direction,
      incomingPending: sip.incoming != null,
    )) {
      return;
    }
    _id = _accepted = id;
    _answerTimeout?.cancel();
    _answerTimeout = Timer(const Duration(seconds: 25), () {
      if (_accepted != null) unawaited(_end(params.id));
    });
    await sip.connect();
    _changed();
  }

  Future<void> _end(String id) async {
    id = id.toLowerCase();
    if (_id == null) {
      try {
        await _api.request('POST', '/v1/calls/action', {
          'id': id,
          'action': 'end',
        });
      } catch (_) {}
      return;
    }
    if (id != _id) return;
    _accepted = null;
    _answerTimeout?.cancel();
    _id = null;
    sip.hangUp();
    await FlutterCallkitIncoming.endCall(id);
    // Decline can happen before the INVITE arrives; terminate the waiting PBX
    // leg too. Failures leave the server's 45-second expiry as a final bound.
    try {
      await _api.request('POST', '/v1/calls/action', {
        'id': id,
        'action': 'end',
      });
    } catch (_) {}
  }

  void _changed() {
    final pending = sip.incoming;
    if (pending != null && pending.id != _shownSipId) {
      _shownSipId = pending.id;
      final header = pending.session.request?.getHeader('X-CallAssist-ID');
      final id = header is String && Uuid.isValidUUID(fromString: header)
          ? header
          : const Uuid().v4();
      _id ??= id;
      unawaited(
        FlutterCallkitIncoming.showCallkitIncoming(
          callParams(
            id,
            pending.remote_identity ?? 'Unknown caller',
            extra: {'uid': FirebaseAuth.instance.currentUser?.uid},
          ),
        ),
      );
    }
    if (pending == null &&
        sip.call?.direction == 'OUTGOING' &&
        sip.callStatus == LiveCallStatus.dialling &&
        _id == null) {
      _id = const Uuid().v4();
      unawaited(
        FlutterCallkitIncoming.startCall(
          callParams(
            _id!,
            sip.call?.remote_identity ?? 'Phone call',
            extra: {'uid': FirebaseAuth.instance.currentUser?.uid},
          ),
        ),
      );
    }
    if (_accepted != null && pending != null && !_answering) {
      final header = pending.session.request?.getHeader('X-CallAssist-ID');
      if (header != null && header.toString().toLowerCase() != _accepted) {
        return;
      }
      _answering = true;
      final caller = pending.remote_identity ?? 'Unknown caller';
      unawaited(
        sip
            .answerIncoming()
            .then((_) {
              if (sip.incoming != null) return;
              _accepted = null;
              _answerTimeout?.cancel();
              onAnswered(caller);
            })
            .whenComplete(() => _answering = false),
      );
    }
    if (sip.callStatus == LiveCallStatus.connected) {
      // A connected call is past answering, whichever way it came in. The
      // timeout only exists to drop an accepted incoming call that never
      // arrived; left running, it ends a live conversation at 25 seconds.
      _accepted = null;
      _answerTimeout?.cancel();
    }
    if (sip.callStatus == LiveCallStatus.connected &&
        _id != null &&
        !_connectedReported) {
      _connectedReported = true;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        unawaited(
          const MethodChannel(
            'callassist/audio',
          ).invokeMethod('connected', _id),
        );
      }
      unawaited(FlutterCallkitIncoming.setCallConnected(_id!));
    }
    if (sip.callStatus == LiveCallStatus.ended ||
        sip.callStatus == LiveCallStatus.failed) {
      final id = _id;
      _id = _accepted = _shownSipId = null;
      _connectedReported = false;
      _answerTimeout?.cancel();
      if (id != null) unawaited(FlutterCallkitIncoming.endCall(id));
    }
  }

  Future<void> signOut() async {
    final uid = _uid;
    _uid = null;
    _id = _accepted = _shownSipId = null;
    _answerTimeout?.cancel();
    if (uid != null && _deviceId != null) {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('devices')
            .doc(_deviceId)
            .delete();
      } catch (_) {}
    }
    await FlutterCallkitIncoming.endAllCalls();
    sip.hangUp();
    await sip.disconnect();
  }

  void dispose() {
    sip.removeListener(_changed);
    _answerTimeout?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _api.dispose();
  }
}
