import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sip_ua/sip_ua.dart';
// Not re-exported by sip_ua.dart, but this is the type `options['eventHandlers']`
// expects — it is how the package reports whether a MESSAGE was delivered.
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/event_manager.dart';
// ignore: implementation_imports
import 'package:sip_ua/src/event_manager/internal_events.dart';

import '../config/pbx_config.dart';
import '../data/film_script.dart';
import 'mute_handover.dart';
import '../models/models.dart' show Contact;

/// How the app is doing against the PBX.
enum PbxStatus { offline, connecting, registered, failed }

/// Whether live captions are flowing on the call in progress.
///
/// The PBX only says something when captions stop, and again when they come
/// back, so [live] is also what a call starts as.
enum CaptionState {
  live,

  /// The captions connection dropped or failed once; it is trying again.
  reconnecting,

  /// Several attempts in a row have failed. It keeps trying, but the user
  /// should not sit waiting for words.
  unavailable;

  /// Reads a caption status out of a SIP MESSAGE body, or null if it is not
  /// one.
  static CaptionState? tryParse(String body) {
    if (body.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['type'] != 'caption_status') return null;
    final name = decoded['state'];
    return CaptionState.values.where((s) => s.name == name).firstOrNull;
  }
}

/// Replies the PBX suggests after the other person speaks, read out of a SIP
/// MESSAGE body — or null if it is not a suggestion message. At most three,
/// trimmed, none empty.
List<String>? parseSuggestedReplies(String body) {
  if (body.isEmpty) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  if (decoded['type'] != 'suggestions') return null;
  final items = decoded['items'];
  if (items is! List) return null;
  return [
    for (final item in items)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ].take(3).toList();
}

/// One line of live transcript.
///
/// Captions arrive over SIP MESSAGE on the WebSocket the app already has open
/// — no second connection to configure, forward or reconnect.
class Caption {
  Caption({
    required this.text,
    required this.isFinal,
    this.speaker,
    this.translatedFrom,
    DateTime? at,
  }) : at = at ?? DateTime.now();

  final String text;

  /// The language this was said in, when [text] is a translation of it. The
  /// words as spoken never reach the phone, only what the user reads.
  final String? translatedFrom;

  /// When this line was heard, so the transcript can put it in the order the
  /// conversation actually happened rather than grouping by who spoke.
  final DateTime at;

  /// False while the sentence is still being built. A partial replaces the
  /// previous partial; a final one is kept.
  final bool isFinal;

  final String? speaker;

  /// Reads a caption out of a SIP MESSAGE body.
  ///
  /// Returns null for anything that is not one of ours — a real text message
  /// to the user must never be mistaken for transcript and swallowed.
  static Caption? tryParse(String body) {
    if (body.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['type'] != 'caption') return null;

    final text = (decoded['text'] as Object?)?.toString().trim() ?? '';
    if (text.isEmpty) return null;

    final from = (decoded['src'] as Object?)?.toString().trim() ?? '';
    return Caption(
      text: text,
      isFinal: decoded['kind'] == 'final',
      speaker: decoded['speaker'] as String?,
      translatedFrom: from.isEmpty ? null : from,
    );
  }
}

/// What CallCentral understood from a request, before anything is dialled.
///
/// Shown to the user to check. A misheard name paired with a confident number
/// is a stranger's phone ringing, so nothing is placed until they say yes.
class RequestPlan {
  RequestPlan({
    required this.title,
    required this.who,
    required this.phone,
    required this.goal,
    this.contactId = '',
    this.when = 'now',
    this.details = const [],
    this.missing = const [],
  });

  final String title;

  /// The person or place, as the user would name them.
  final String who;
  final String phone;
  final String contactId;

  /// "now", or an ISO 8601 local time.
  final String when;

  /// What the assistant will try to do once they answer.
  final String goal;
  final List<({String label, String value})> details;

  /// What could not be worked out — "phone" when no contact matched.
  final List<String> missing;

  bool get needsNumber => phone.trim().isEmpty || missing.contains('phone');
  bool get isScheduled => when != 'now' && when.isNotEmpty;

  /// "8:00 PM today" / "10:00 AM tomorrow" / "Now".
  String get whenLabel {
    if (!isScheduled) return 'Now';
    final at = DateTime.tryParse(when);
    if (at == null) return 'Now';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(at.year, at.month, at.day);
    final days = that.difference(today).inDays;
    final hour = at.hour == 0
        ? 12
        : at.hour > 12
        ? at.hour - 12
        : at.hour;
    final minute = at.minute.toString().padLeft(2, '0');
    final part = at.hour < 12 ? 'AM' : 'PM';
    final day = switch (days) {
      0 => 'today',
      1 => 'tomorrow',
      _ => 'on ${at.day}/${at.month}',
    };
    return '$hour:$minute $part $day';
  }

  static RequestPlan? tryParse(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    // A SIP MESSAGE carries every kind of update on one connection, so the
    // tag is what tells a plan apart from a caption. Over HTTPS the route
    // already said what was asked for, hence [fromMap] without it.
    if (decoded['type'] != 'plan') return null;
    return fromMap(decoded);
  }

  static RequestPlan fromMap(Map<String, dynamic> decoded) {
    final details = <({String label, String value})>[];
    final raw = decoded['details'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final label = (item['label'] as Object?)?.toString().trim() ?? '';
        final value = (item['value'] as Object?)?.toString().trim() ?? '';
        if (label.isNotEmpty && value.isNotEmpty) {
          details.add((label: label, value: value));
        }
      }
    }

    return RequestPlan(
      title: (decoded['title'] as Object?)?.toString().trim() ?? 'Make a call',
      who: (decoded['who'] as Object?)?.toString().trim() ?? '',
      phone: (decoded['phone'] as Object?)?.toString().trim() ?? '',
      contactId: (decoded['contact'] as Object?)?.toString().trim() ?? '',
      when: (decoded['when'] as Object?)?.toString().trim() ?? 'now',
      goal: (decoded['goal'] as Object?)?.toString().trim() ?? '',
      details: details,
      missing: [
        for (final item in (decoded['missing'] as List?) ?? const [])
          item.toString(),
      ],
    );
  }
}

/// What came back from a call the assistant made on the user's behalf.
class TaskUpdate {
  TaskUpdate({
    required this.id,
    required this.done,
    required this.summary,
    this.facts = const [],
    this.next = '',
    this.transcript = const [],
    this.retryingAt = '',
    this.attempt = 0,
    this.endReason,
  });

  final String id;

  /// Set when the call did not connect and will be tried again — "3:45 PM
  /// today" — so the request goes back to waiting rather than failing.
  final String retryingAt;

  /// Which retry is coming next, when [retryingAt] is set.
  final int attempt;

  /// Why the call never connected: `noAnswer`, `busy` or `failed`.
  final String? endReason;

  /// True only when what was asked for actually happened.
  final bool done;

  /// The answer, in a sentence or two. This is what the user reads.
  final String summary;
  final List<({String label, String value})> facts;

  /// Anything still left for the user to do.
  final String next;

  /// "assistant: ..." / "them: ..." lines, for anyone who wants the detail.
  final List<String> transcript;

  static TaskUpdate? tryParse(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['type'] != 'task') return null;
    final id = (decoded['id'] as Object?)?.toString().trim() ?? '';
    if (id.isEmpty) return null;

    final facts = <({String label, String value})>[];
    final raw = decoded['facts'];
    if (raw is List) {
      for (final fact in raw) {
        if (fact is! Map) continue;
        final label = (fact['label'] as Object?)?.toString().trim() ?? '';
        final value = (fact['value'] as Object?)?.toString().trim() ?? '';
        if (label.isNotEmpty && value.isNotEmpty) {
          facts.add((label: label, value: value));
        }
      }
    }

    return TaskUpdate(
      id: id,
      done: decoded['done'] == true,
      summary: (decoded['summary'] as Object?)?.toString().trim() ?? '',
      facts: facts,
      next: (decoded['next'] as Object?)?.toString().trim() ?? '',
      transcript: [
        for (final line in (decoded['transcript'] as List?) ?? const [])
          line.toString(),
      ],
      retryingAt: (decoded['retryingAt'] as Object?)?.toString().trim() ?? '',
      attempt: decoded['attempt'] is num
          ? (decoded['attempt'] as num).toInt()
          : 0,
      endReason: switch ((decoded['endReason'] as Object?)?.toString()) {
        null || '' => null,
        final reason => reason,
      },
    );
  }
}

/// Where a single call has got to. Deliberately smaller than the SIP state
/// machine — the UI only needs to know what to show.
enum LiveCallStatus { idle, dialling, ringing, connected, ended, failed }

/// The app's SIP endpoint.
///
/// CallCentral registers to Asterisk over a WebSocket and carries audio with
/// WebRTC. There is no media server and no SDK between the two — this class
/// *is* the client, and Asterisk sees it as an ordinary extension.
///
/// Audio only: every call is placed with `voiceOnly`, and no video track is
/// ever requested.
class SipService extends ChangeNotifier implements SipUaHelperListener {
  SipService({SIPUAHelper? helper}) : _helper = helper ?? SIPUAHelper();

  final SIPUAHelper _helper;

  /// Where the PBX is. One route only — through the public IP, which is the
  /// path every real user is on.
  String get webSocketUrl => _webSocketUrl;
  String _webSocketUrl = PbxConfig.webSocketUrl;
  String _host = PbxConfig.host;
  String _password = PbxConfig.password;
  String _uriFor(String target) => 'sip:$target@$_host';

  String _extension = PbxConfig.extension;

  /// The line this phone answers on.
  ///
  /// Allocated per user rather than compiled in: two installs sharing one
  /// extension means the second person to sign in quietly takes over the
  /// first's calls.
  String get extension => _extension;

  /// Whether there is a SIP login to register with at all.
  ///
  /// Credentials arrive one of two ways: from the account API at runtime via
  /// [useAccount], or compiled in by a `--dart-define` build. Callers deciding
  /// whether to connect must ask this rather than reading [PbxConfig], which
  /// only ever knows about the second — a plain `flutter run` leaves it empty
  /// on purpose, and gating registration on it strands every account-assigned
  /// line. Mirrors the precondition [connect] enforces.
  bool get hasCredentials => _extension.isNotEmpty && _password.isNotEmpty;

  bool incomingEnabled = true;
  final Set<Call> _rejectedIncoming = {};

  /// Registers as [value] from now on, reconnecting if already registered.
  Future<void> useExtension(String value) async {
    final line = value.trim();
    if (line.isEmpty || line == _extension) return;
    final wasRegistered = isRegistered;
    if (wasRegistered) await disconnect();
    _extension = line;
    notifyListeners();
    if (wasRegistered) await connect();
  }

  /// Credentials arrive over the authenticated account API and stay in memory.
  Future<void> useAccount(
    String extension,
    String password,
    String host,
    String url,
  ) async {
    if (_extension == extension &&
        _password == password &&
        _host == host &&
        _webSocketUrl == url) {
      return;
    }
    await disconnect();
    _extension = extension;
    _password = password;
    _host = host;
    _webSocketUrl = url;
    notifyListeners();
  }

  PbxStatus _status = PbxStatus.offline;
  PbxStatus get status => _status;

  String? _lastError;
  String? get lastError => _lastError;

  Call? _call;
  Call? get call => _call;

  LiveCallStatus _callStatus = LiveCallStatus.idle;
  LiveCallStatus get callStatus => _callStatus;

  /// Set when a call arrives that has not been answered yet.
  Call? _incoming;
  Call? get incoming => _incoming;

  /// Muting starts on the phone and is handed to the PBX, so typed speech can
  /// still reach the other person while the user is muted. See [MuteHandover].
  late final MuteHandover _mute = MuteHandover(
    muteLocally: (muted) {
      final active = _call;
      if (active == null) return;
      muted ? active.mute(true, false) : active.unmute(true, false);
    },
    askPbx: _askPbxToMute,
  );
  bool get muted => _mute.muted;

  bool _speaker = true;
  bool get speaker => _speaker;

  /// Set while a sequence of signs is with the server, waiting to come back as
  /// a sentence.
  Completer<String?>? _awaitingSigns;

  /// Set while a request is with the server being read into a plan.
  Completer<RequestPlan?>? _awaitingPlan;

  /// Called when an assistant call finishes. The result arrives whenever the
  /// call ends, which may be minutes after the request and on a different
  /// screen, so it is delivered by callback rather than awaited.
  void Function(TaskUpdate)? onTaskUpdate;

  Duration _elapsed = Duration.zero;
  Duration get elapsed => _elapsed;
  Timer? _ticker;

  MediaStream? _remoteStream;
  MediaStream? _localStream;

  /// Finished caption lines for the call in progress.
  final List<Caption> _captions = <Caption>[];
  List<Caption> get captions => List.unmodifiable(_captions);

  /// The sentence currently being spoken, if any. Shown greyed out under the
  /// finished lines so the reader can see speech arriving.
  String _pendingCaption = '';
  String get pendingCaption => _pendingCaption;

  /// Whether captions are flowing, as the PBX last reported.
  CaptionState _captionState = CaptionState.live;
  CaptionState get captionState => _captionState;

  /// Replies suggested for what the other person just said. Empty until
  /// they have said something; the call screen shows its presets meanwhile.
  List<String> _suggestedReplies = const [];
  List<String> get suggestedReplies => _suggestedReplies;

  void applySuggestedReplies(List<String> replies) {
    if (replies.isEmpty) return;
    _suggestedReplies = List.unmodifiable(replies);
    notifyListeners();
  }

  /// The language the other person on this call speaks, as the call screen
  /// last said. Null between calls; nothing is translated without it.
  String? _theirLanguage;
  String? get theirLanguage => _theirLanguage;
  String? _readingLanguage;

  /// Tells the PBX which languages the two people on this call use, so it
  /// captions in [reading] and speaks typed replies in [their].
  ///
  /// Called before dialling and whenever the user changes the other person's
  /// language mid-call. It is sent again once the call connects, because the
  /// first one reaches the PBX before the call's audio does.
  void setCallLanguages({required String their, required String reading}) {
    final changed = their != _theirLanguage || reading != _readingLanguage;
    _theirLanguage = their;
    _readingLanguage = reading;
    _sendCallLanguages();
    if (changed) notifyListeners();
  }

  /// The message [setCallLanguages] sends, before it is packed.
  @visibleForTesting
  static Map<String, dynamic> languagesMessage({
    required String from,
    required String their,
    required String reading,
  }) => {'type': 'language', 'from': from, 'their': their, 'reading': reading};

  void _sendCallLanguages() {
    final their = _theirLanguage;
    final reading = _readingLanguage;
    if (their == null || reading == null || !isRegistered) return;
    final body = packForDialplan(
      languagesMessage(from: _extension, their: their, reading: reading),
    );
    if (body == null) return;
    try {
      // To the address typed replies already use: the dialplan is known to
      // pass those on, and the PBX reads the type from the body.
      _helper.sendMessage(_uriFor('say'), body, const <String, dynamic>{
        'contentType': 'text/plain',
      });
      _note('languages: they speak $their, captions in $reading');
    } catch (error) {
      // Every typed reply names their language too, so a call that misses
      // this still speaks in the right one from the first reply.
      _note('languages not sent: $error');
    }
  }

  void applyCaptionState(CaptionState state) {
    if (state == _captionState) return;
    _captionState = state;
    _note('captions ${state.name}');
    notifyListeners();
  }

  /// Adds a caption to the transcript. A partial replaces the previous
  /// partial; a final one is kept.
  void applyCaption(Caption caption) {
    if (caption.isFinal) {
      _captions.add(caption);
      _pendingCaption = '';
      _note('caption: ${caption.text}');
    } else {
      _pendingCaption = caption.text;
    }
    notifyListeners();
  }

  void clearCaptions() {
    _captions.clear();
    _pendingCaption = '';
    _suggestedReplies = const [];
    _captionState = CaptionState.live;
    notifyListeners();
  }

  /// Human-readable trail of what the stack did, newest last. Invaluable while
  /// the SIP path is still being brought up.
  final List<String> _log = <String>[];
  List<String> get log => List.unmodifiable(_log);

  void _note(String message) {
    _log.add(message);
    if (_log.length > 200) _log.removeAt(0);
    if (kDebugMode) debugPrint('[sip] $message');
  }

  bool get isRegistered => _status == PbxStatus.registered;

  bool get hasActiveCall =>
      _callStatus == LiveCallStatus.dialling ||
      _callStatus == LiveCallStatus.ringing ||
      _callStatus == LiveCallStatus.connected;

  // --- Lifecycle -------------------------------------------------------------

  /// Registers with the PBX. Safe to call more than once.
  Future<void> connect() async {
    if (_extension.isEmpty || _password.isEmpty) {
      _status = PbxStatus.failed;
      _lastError =
          'Calling needs an assigned SIP endpoint and PBX credentials.';
      _note(_lastError!);
      notifyListeners();
      return;
    }
    if (_status == PbxStatus.connecting || _status == PbxStatus.registered) {
      return;
    }

    _status = PbxStatus.connecting;
    _lastError = null;
    notifyListeners();

    _helper.addSipUaHelperListener(this);

    final settings = UaSettings()
      ..webSocketUrl = _webSocketUrl
      ..uri = 'sip:$_extension@$_host'
      ..authorizationUser = _extension
      ..password = _password
      ..displayName = _extension
      ..userAgent = 'CallCentral'
      ..transportType = TransportType.WS
      ..register = true
      // Asterisk is configured for rfc4733, so keep DTMF in the RTP stream
      // rather than sending SIP INFO.
      ..dtmfMode = DtmfMode.RFC2833
      // WebRTC always runs ICE. Off the LAN the phone sits behind carrier
      // NAT and has to learn its own public address, so STUN is required —
      // without it the app only offers unreachable private candidates.
      ..iceServers = <Map<String, String>>[
        <String, String>{'urls': 'stun:stun.l.google.com:19302'},
        <String, String>{'urls': 'stun:stun1.l.google.com:19302'},
      ];

    settings.webSocketSettings.extraHeaders = <String, dynamic>{};
    settings.webSocketSettings.allowBadCertificate = false;

    _note('connecting to $_webSocketUrl as $_extension');
    await _helper.start(settings);
  }

  Future<void> disconnect() async {
    _ticker?.cancel();
    _helper.removeSipUaHelperListener(this);
    _helper.stop();
    _status = PbxStatus.offline;
    _note('disconnected');
    notifyListeners();
  }

  Future<void> clearAccount() async {
    await disconnect();
    _extension = '';
    _password = '';
    _host = PbxConfig.host;
    _webSocketUrl = PbxConfig.webSocketUrl;
  }

  /// Registration is asynchronous: starting the WebSocket is not a SIP login.
  Future<bool> waitUntilRegistered({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (kFilmMode) return true;
    if (isRegistered) return true;
    final ready = Completer<bool>();
    void changed() {
      if (ready.isCompleted) return;
      if (isRegistered) {
        ready.complete(true);
      } else if (_status == PbxStatus.failed) {
        ready.complete(false);
      }
    }

    addListener(changed);
    try {
      unawaited(
        connect().catchError((Object _) {
          _lastError =
              'Could not connect your call. Check your internet connection and retry.';
          if (!ready.isCompleted) ready.complete(false);
        }),
      );
      return await ready.future.timeout(
        timeout,
        onTimeout: () {
          _lastError =
              'Connecting took too long. Please check your connection and try again.';
          return false;
        },
      );
    } finally {
      removeListener(changed);
    }
  }

  // --- Calling ---------------------------------------------------------------

  /// Asks for the microphone. Returns false if the user says no, in which case
  /// there is no point dialling.
  Future<bool> ensureMicrophone() async {
    final result = await Permission.microphone.request();
    if (!result.isGranted) {
      _lastError = 'CallAssist India needs the microphone to make calls.';
      _note('microphone permission denied');
      notifyListeners();
    }
    return result.isGranted;
  }

  /// Dials [target] — an extension like `600`, or a full number.
  Future<bool> placeCall(String target) async {
    if (kFilmMode) return _placeFilmCall(target);
    if (!isRegistered) {
      _lastError = 'Not registered with the PBX yet.';
      notifyListeners();
      return false;
    }
    if (!await ensureMicrophone()) return false;

    final destination = _uriFor(_digitsOf(target));
    _note('calling $destination');

    _callStatus = LiveCallStatus.dialling;
    _elapsed = Duration.zero;
    _lastError = null;
    _captions.clear();
    _pendingCaption = '';
    _suggestedReplies = const [];
    _captionState = CaptionState.live;
    notifyListeners();

    final started = await _helper.call(destination, voiceOnly: true);
    if (!started) {
      _callStatus = LiveCallStatus.failed;
      _lastError = 'Could not start the call.';
      _note('call() refused — transport not connected');
      notifyListeners();
    }
    return started;
  }

  /// Answers the call in [incoming].
  Future<void> answerIncoming() async {
    final pending = _incoming;
    if (pending == null) return;
    if (!await ensureMicrophone()) return;

    _note('answering');
    _captionState = CaptionState.live;
    _suggestedReplies = const [];
    pending.answer(<String, dynamic>{
      'mediaConstraints': <String, dynamic>{'audio': true, 'video': false},
    });
    _incoming = null;
    notifyListeners();
  }

  void hangUp() {
    if (kFilmMode) {
      _endFilmCall();
      return;
    }
    _note('hangup');
    _call?.hangup();
    _incoming?.hangup(<String, dynamic>{'status_code': 486}); // Busy Here
    _incoming = null;
    notifyListeners();
  }

  void setMuted(bool value) {
    if (_call == null) return;
    _mute.request(value);
    notifyListeners();
  }

  /// The message asking the PBX to mute or unmute this user, before packing.
  @visibleForTesting
  static Map<String, dynamic> muteMessage({
    required String from,
    required bool on,
  }) => {'type': 'mute', 'from': from, 'on': on};

  /// What the PBX says it is doing with the user's microphone, read out of a
  /// SIP MESSAGE body; null if the message is about something else.
  static bool? parsePbxMute(String body) {
    if (body.isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['type'] != 'mute' || decoded['on'] is! bool) return null;
    return decoded['on'] as bool;
  }

  /// The PBX confirmed a mute or unmute.
  void applyPbxMute(bool mutedAtPbx) {
    _mute.confirmed(mutedAtPbx);
    _note(mutedAtPbx ? 'muted on the PBX' : 'unmuted on the PBX');
    notifyListeners();
  }

  void _askPbxToMute(bool on) {
    if (!isRegistered) return;
    final body = packForDialplan(muteMessage(from: _extension, on: on));
    if (body == null) return;
    try {
      // To the address typed replies use; the PBX reads the type from the body.
      _helper.sendMessage(_uriFor('say'), body, const <String, dynamic>{
        'contentType': 'text/plain',
      });
    } catch (error) {
      // Unanswered, the phone keeps its own mute on. Nobody is left audible.
      _note('mute not sent to the PBX: $error');
    }
  }

  Future<void> setSpeaker(bool value) async {
    _speaker = value;
    notifyListeners();
    if (_remoteStream != null) {
      await Helper.setSpeakerphoneOn(value);
    }
  }

  /// Asks the server to work out who to call, when, and what to say.
  ///
  /// [contacts] goes with it so a name in the request can be matched against
  /// the user's own people — "Amma", "the dentist", "Priya from work" are not
  /// string-matching problems.
  ///
  /// Nothing is dialled by this. The plan comes back to be confirmed.
  Future<RequestPlan?> planRequest(
    String request, {
    List<Contact> contacts = const [],
  }) async {
    if (request.trim().isEmpty) return null;
    _lastError = null;
    if (!isRegistered) {
      _lastError =
          'Not connected to CallAssist yet, so the request was not sent.';
      notifyListeners();
      return null;
    }

    _awaitingPlan?.complete(null);
    final settled = _awaitingPlan = Completer<RequestPlan?>();
    try {
      final body = packForDialplan(
        {
          'type': 'plan',
          'from': _extension,
          'request': request.trim(),
          'contacts': [
            for (final contact in contacts)
              {
                'id': contact.id,
                'name': contact.name,
                'phone': contact.phone,
                'role': ?contact.role,
              },
          ],
        },
        optional: const ['contacts'],
      );
      if (body == null) {
        _lastError = 'That request is too long. Try saying it in fewer words.';
        _note('request too long to send even without contacts');
        _awaitingPlan = null;
        notifyListeners();
        return null;
      }
      _helper.sendMessage(_uriFor('plan'), body, const <String, dynamic>{
        'contentType': 'text/plain',
      });
    } catch (error) {
      _lastError = 'Could not send that request to CallAssist.';
      _note('could not send the request: $error');
      _awaitingPlan = null;
      notifyListeners();
      return null;
    }

    return settled.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        _lastError = 'CallAssist did not answer in time. Try again.';
        _awaitingPlan = null;
        notifyListeners();
        return null;
      },
    );
  }

  /// Asks CallCentral to ring [phone] and do what [request] describes.
  ///
  /// Returns once the PBX has accepted the job, not once the call is over —
  /// the call may take minutes, and the result comes back later through
  /// [onTaskUpdate].
  Future<bool> startTask({
    required String id,
    required String phone,
    required String request,
    String? target,
    String? caller,
    String when = 'now',
    bool autoDecideMinor = true,
  }) async {
    if (phone.trim().isEmpty || request.trim().isEmpty) return false;
    if (!isRegistered) {
      _lastError = 'Not connected, so we could not place that call.';
      notifyListeners();
      return false;
    }
    try {
      final body = packForDialplan({
        'type': 'task',
        'from': _extension,
        'id': id,
        'phone': phone.trim(),
        'request': request.trim(),
        'target': ?target,
        'caller': ?caller,
        'when': when,
        'autoDecideMinor': autoDecideMinor,
      });
      if (body == null) {
        _lastError = 'That request is too long to send. Shorten it and retry.';
        _note('task too long to send');
        notifyListeners();
        return false;
      }
      _helper.sendMessage(_uriFor('task'), body, const <String, dynamic>{
        'contentType': 'text/plain',
      });
    } catch (error) {
      _lastError = 'Could not start that call.';
      _note('task failed: $error');
      notifyListeners();
      return false;
    }
    _note('asked the assistant to call $phone');
    return true;
  }

  /// Asks the server what a sequence of signs means.
  ///
  /// The sentence comes back as its own SIP MESSAGE rather than as a reply,
  /// because SIP has no reply body to carry it — so this waits for the next one
  /// the server sends. Returns null if nothing arrives, and the caller falls
  /// back to the signed words themselves, which are still a usable sentence to
  /// edit and send.
  ///
  /// Nothing here is ever spoken. The user reads it first.
  Future<String?> interpretSigns(List<String> gloss, {String? language}) async {
    final words = [
      for (final word in gloss)
        if (word.trim().isNotEmpty) word.trim(),
    ];
    if (words.isEmpty) return null;
    if (!isRegistered) {
      _lastError = 'Not connected, so we could not read your signs.';
      notifyListeners();
      return null;
    }

    _awaitingSigns?.complete(null);
    final settled = _awaitingSigns = Completer<String?>();
    try {
      final body = packForDialplan({
        'type': 'sign',
        'from': _extension,
        'gloss': words,
        'language': ?language,
      });
      if (body == null) {
        _note('too many signs to send at once');
        _awaitingSigns = null;
        return null;
      }
      _helper.sendMessage(_uriFor('sign'), body, const <String, dynamic>{
        'contentType': 'text/plain',
      });
    } catch (error) {
      _note('could not send the signs: $error');
      _awaitingSigns = null;
      return null;
    }

    return settled.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        _awaitingSigns = null;
        return null;
      },
    );
  }

  /// The most a SIP MESSAGE body can be.
  ///
  /// Asterisk caps incoming message bodies at 1024 bytes
  /// (res_pjsip_messaging.c, MAX_BODY_SIZE) and **discards anything larger
  /// while still answering 202 Accepted**. So an oversized request looks like a
  /// complete success from here and simply never happens. Nothing on the wire
  /// will ever tell us; the only defence is not sending one.
  static const int maxBodyBytes = 1000;

  /// Packs [payload] into a form the Asterisk dialplan cannot damage.
  ///
  /// Compressed, then base64url. Two separate problems, one encoding:
  ///
  /// * Asterisk splits dialplan function arguments on commas, and JSON is made
  ///   of commas, so a plain body arrives at `CURL()` truncated at the first
  ///   one. Base64 has no comma in its alphabet.
  /// * The 1024-byte cap above. JSON of repeated keys and a contact list
  ///   compresses by better than half — a real request that measured 1384
  ///   bytes encoded comes to 648 — which is the difference between working
  ///   and vanishing.
  @visibleForTesting
  static String encodeForDialplan(Map<String, dynamic> payload) =>
      base64Url.encode(gzip.encode(utf8.encode(jsonEncode(payload))));

  /// Encodes [payload], dropping [optional] keys until it fits.
  ///
  /// Returns null when even the bare payload is too big, so the caller can say
  /// so rather than send something that will be thrown away in silence.
  static String? packForDialplan(
    Map<String, dynamic> payload, {
    List<String> optional = const [],
  }) {
    var body = encodeForDialplan(payload);
    if (body.length <= maxBodyBytes) return body;

    // Shed the least important parts first. Contacts are the bulk of a plan
    // request and the request still works without them — the user is asked for
    // a number instead, which is far better than nothing happening at all.
    final trimmed = Map<String, dynamic>.of(payload);
    for (final key in optional) {
      trimmed.remove(key);
      body = encodeForDialplan(trimmed);
      if (body.length <= maxBodyBytes) return body;
    }
    return null;
  }

  /// Speaks [text] into the live call, in the user's chosen voice.
  ///
  /// This is the other half of accessible calling: someone who cannot speak
  /// types, and the person on the phone hears it. The sentence travels as a
  /// SIP MESSAGE over the connection the app already has, and the server
  /// synthesises it into the call — the app never handles audio for this.
  ///
  /// Returns false if there is no live call to speak into.
  Future<bool> speak(String text, {String? voice}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    if (_callStatus != LiveCallStatus.connected) {
      _lastError = 'You can only speak once the call is connected.';
      notifyListeners();
      return false;
    }
    if (kFilmMode) {
      _note('film: said "$trimmed"');
      return true;
    }
    // sendMessage reports the outcome asynchronously — it does not throw when
    // the PBX rejects the message. Waiting for the actual result is what keeps
    // the transcript honest: a line is only marked spoken if it truly was.
    final settled = Completer<bool>();
    final events = EventManager()
      ..on(EventSucceeded(), (EventSucceeded _) {
        if (!settled.isCompleted) settled.complete(true);
      })
      ..on(EventCallFailed(), (EventCallFailed event) {
        if (settled.isCompleted) return;
        final code = event.cause?.status_code;
        _lastError =
            'The PBX would not deliver that'
            '${code == null ? '' : ' ($code)'}.';
        _note(
          'speak rejected: ${code ?? 'no status'} '
          '${event.cause?.reason_phrase ?? ''}',
        );
        settled.complete(false);
      });

    final body = packForDialplan({
      'type': 'say',
      'from': _extension,
      'text': trimmed,
      'voice': ?voice,
      // The PBX speaks the reply in this language. Named on every reply, so
      // one that outruns setCallLanguages is still translated.
      'to': ?_theirLanguage,
    });
    if (body == null) {
      _lastError = 'That is too long to say at once. Send it in two parts.';
      _note('sentence too long to send');
      notifyListeners();
      return false;
    }

    try {
      _helper.sendMessage(
        _uriFor('say'),
        body,
        // text/plain deliberately: Asterisk's messaging module rejects content
        // types it does not recognise, and the body is decoded at the other
        // end regardless of the label.
        <String, dynamic>{'contentType': 'text/plain', 'eventHandlers': events},
      );
    } catch (error) {
      _lastError = 'Could not send that to the call.';
      _note('speak failed: $error');
      notifyListeners();
      return false;
    }

    final ok = await settled.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () => false,
    );
    _note(ok ? 'spoke: $trimmed' : 'not spoken: $trimmed');
    notifyListeners();
    return ok;
  }

  void sendDtmf(String tone) {
    _call?.sendDTMF(tone);
    _note('dtmf $tone');
  }

  /// Strips spaces, dashes and a leading +91 so a number typed the way a person
  /// writes it still reaches the dialplan.
  String _digitsOf(String raw) {
    var digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (digits.startsWith('+91')) digits = digits.substring(3);
    return digits.replaceAll('+', '');
  }

  // --- Filming ---------------------------------------------------------------

  /// Timers belonging to the scripted call, so ending it stops the script.
  final List<Timer> _filmTimers = <Timer>[];

  /// Plays [kFilmCall] into this service as if the PBX were sending it.
  ///
  /// Only ever reached with `--dart-define=FILM=true`; see film_script.dart.
  Future<bool> _placeFilmCall(String target) async {
    _endFilmCall();
    _callStatus = LiveCallStatus.dialling;
    _elapsed = Duration.zero;
    _lastError = null;
    _captions.clear();
    _pendingCaption = '';
    _suggestedReplies = const [];
    _captionState = CaptionState.live;
    notifyListeners();

    _filmLater(kFilmRingsFor, () {
      _callStatus = LiveCallStatus.ringing;
      notifyListeners();
    });
    _filmLater(kFilmAnswersAfter, () {
      _callStatus = LiveCallStatus.connected;
      _startTicker();
      notifyListeners();
    });

    var at = kFilmAnswersAfter;
    for (final beat in filmCallFor(target)) {
      at += beat.after;
      // The words arrive as a partial first, so the reader sees the app
      // listening before the sentence lands.
      _filmLater(at, () => applyCaption(filmCaption(beat, isFinal: false)));
      _filmLater(at + const Duration(milliseconds: 1600), () {
        applyCaption(filmCaption(beat, isFinal: true));
        applySuggestedReplies(beat.suggests);
      });
      at += const Duration(milliseconds: 1600);
    }
    return true;
  }

  void _filmLater(Duration after, VoidCallback body) {
    _filmTimers.add(Timer(after, body));
  }

  void _endFilmCall() {
    for (final timer in _filmTimers) {
      timer.cancel();
    }
    _filmTimers.clear();
    _ticker?.cancel();
    _ticker = null;
    _callStatus = LiveCallStatus.ended;
    _pendingCaption = '';
    notifyListeners();
  }

  void _startTicker() {
    _ticker?.cancel();
    _elapsed = Duration.zero;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _elapsed += const Duration(seconds: 1);
      notifyListeners();
    });
  }

  Future<void> _teardownMedia() async {
    _ticker?.cancel();
    _ticker = null;
    await _localStream?.dispose();
    _localStream = null;
    _remoteStream = null;
  }

  // --- SipUaHelperListener ---------------------------------------------------

  @override
  void registrationStateChanged(RegistrationState state) {
    switch (state.state) {
      case RegistrationStateEnum.REGISTERED:
        _status = PbxStatus.registered;
        _lastError = null;
        _note('registered as $_extension');
      case RegistrationStateEnum.UNREGISTERED:
        _status = PbxStatus.offline;
        _note('unregistered');
      case RegistrationStateEnum.REGISTRATION_FAILED:
        _status = PbxStatus.failed;
        _lastError = state.cause?.cause ?? 'Registration refused by the PBX.';
        _note('registration failed: $_lastError');
      case RegistrationStateEnum.NONE:
      case null:
        break;
    }
    notifyListeners();
  }

  @override
  void transportStateChanged(TransportState state) {
    _note('transport ${state.state.name}');
    if (state.state == TransportStateEnum.DISCONNECTED) {
      _status = PbxStatus.offline;
      notifyListeners();
    }
  }

  @override
  void callStateChanged(Call call, CallState state) {
    if (_rejectedIncoming.contains(call)) {
      if (state.state == CallStateEnum.ENDED ||
          state.state == CallStateEnum.FAILED) {
        _rejectedIncoming.remove(call);
      }
      return;
    }
    switch (state.state) {
      case CallStateEnum.CALL_INITIATION:
        if (call.direction == 'INCOMING' && !incomingEnabled) {
          _rejectedIncoming.add(call);
          call.hangup(<String, dynamic>{'status_code': 403});
          return;
        }
        _call = call;
        if (call.direction == 'INCOMING') {
          _incoming = call;
          _note('incoming call from ${call.remote_identity}');
        }
        _callStatus = LiveCallStatus.dialling;

      case CallStateEnum.PROGRESS:
        _call = call;
        _callStatus = LiveCallStatus.ringing;
        _note('ringing');

      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
        _call = call;
        _incoming = null;
        if (_callStatus != LiveCallStatus.connected) {
          _callStatus = LiveCallStatus.connected;
          _startTicker();
          _note('connected');
          // Again, now there is a call on the PBX for it to apply to.
          _sendCallLanguages();
        }

      case CallStateEnum.STREAM:
        // Attaching the remote stream is what actually starts audio playback.
        if (state.originator == 'remote') {
          _remoteStream = state.stream;
          unawaited(Helper.setSpeakerphoneOn(_speaker));
          _note('remote audio attached');
        } else {
          _localStream = state.stream;
        }

      case CallStateEnum.ENDED:
        _callStatus = LiveCallStatus.ended;
        _incoming = null;
        _theirLanguage = null;
        _mute.reset();
        _note('call ended (${state.cause?.cause ?? 'normal'})');
        unawaited(_teardownMedia());

      case CallStateEnum.FAILED:
        _callStatus = LiveCallStatus.failed;
        _incoming = null;
        _theirLanguage = null;
        _mute.reset();
        _lastError = state.cause?.cause ?? 'Call failed.';
        _note('call failed: $_lastError');
        unawaited(_teardownMedia());

      case CallStateEnum.MUTED:
      case CallStateEnum.UNMUTED:
        // These report the phone's own microphone, which is opened again once
        // the PBX has taken a mute over. Whether the user is muted is [_mute]'s
        // to say; reading it from here showed "unmuted" to someone who was not.
        break;

      case CallStateEnum.NONE:
      case CallStateEnum.HOLD:
      case CallStateEnum.UNHOLD:
      case CallStateEnum.REFER:
      case CallStateEnum.CONNECTING:
        break;
    }
    notifyListeners();
  }

  @override
  void onNewMessage(SIPMessageRequest msg) {
    // The body lives on the incoming request, not on Message.
    final request = msg.request;
    final body = request is IncomingMessage ? request.body : null;
    if (body == null || body.isEmpty) return;

    final captionState = CaptionState.tryParse(body);
    if (captionState != null) {
      applyCaptionState(captionState);
      return;
    }
    final suggested = parseSuggestedReplies(body);
    if (suggested != null) {
      applySuggestedReplies(suggested);
      return;
    }
    final pbxMute = parsePbxMute(body);
    if (pbxMute != null) {
      applyPbxMute(pbxMute);
      return;
    }
    final caption = Caption.tryParse(body);
    if (caption != null) {
      applyCaption(caption);
      // Words arriving is proof captions are back, even if the status
      // message saying so was lost on the way.
      if (_captionState != CaptionState.live) {
        applyCaptionState(CaptionState.live);
      }
      return;
    }
    final sentence = _signSentenceIn(body);
    if (sentence != null) {
      _deliverSignSentence(sentence);
      return;
    }
    final update = TaskUpdate.tryParse(body);
    if (update != null) {
      _note('assistant finished ${update.id}: ${update.summary}');
      onTaskUpdate?.call(update);
      return;
    }
    final plan = RequestPlan.tryParse(body);
    if (plan != null) _deliverPlan(plan);
  }

  void _deliverPlan(RequestPlan plan) {
    _note('read the request as: ${plan.title}');
    final waiting = _awaitingPlan;
    _awaitingPlan = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete(plan);
  }

  /// The sentence the server read out of a sequence of signs, if this is one.
  static String? _signSentenceIn(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['type'] != 'sign') return null;
    final text = (decoded['text'] as Object?)?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  void _deliverSignSentence(String sentence) {
    _note('signs read as: $sentence');
    final waiting = _awaitingSigns;
    _awaitingSigns = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete(sentence);
  }

  @override
  void onNewNotify(Notify ntf) {}

  @override
  void onNewReinvite(ReInvite event) {}

  @override
  void dispose() {
    _ticker?.cancel();
    _mute.dispose();
    _helper.removeSipUaHelperListener(this);
    super.dispose();
  }
}

/// Makes the [SipService] reachable from anywhere in the widget tree.
class SipScope extends InheritedNotifier<SipService> {
  const SipScope({super.key, required SipService service, required super.child})
    : super(notifier: service);

  static SipService of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<SipScope>();
    assert(scope != null, 'SipScope is missing above this widget');
    return scope!.notifier!;
  }

  /// Reads without subscribing — for callbacks that only call methods.
  static SipService read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<SipScope>();
    assert(scope != null, 'SipScope is missing above this widget');
    return scope!.notifier!;
  }
}

extension SipServiceContext on BuildContext {
  SipService get sip => SipScope.of(this);
}
