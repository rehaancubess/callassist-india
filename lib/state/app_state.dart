import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/demo_data.dart';
import '../models/models.dart';
import '../services/sip_service.dart' show TaskUpdate;
import 'session_store.dart';

/// Single source of truth for the UI-only build.
///
/// No persistence and no network yet — every mutation is in memory so the whole
/// product can be walked through and critiqued before anything is wired up.
class AppState extends ChangeNotifier {
  AppState();

  String publicCallingNumber = '';
  String callingLineStatus = 'Your calling line will appear here after setup.';

  /// True only while the request for a line is actually in flight. Without it
  /// a refusal — payment not confirmed, no inventory — is indistinguishable
  /// from still waiting, and the screen says "setting up" forever.
  bool lineBusy = false;
  VoidCallback? onRetryLine;
  Future<bool> Function()? prepareOutgoingCall;

  void setCallingLine(String number, String status, {bool busy = false}) {
    publicCallingNumber = number;
    callingLineStatus = status;
    lineBusy = busy;
    notifyListeners();
  }

  // --- Persistence ---------------------------------------------------------

  SessionStore? _store;
  Timer? _saveTimer;
  Future<void>? _saving;
  bool _restoring = false;

  /// Loads a saved session, then keeps it up to date.
  ///
  /// Signing in survives a restart; only [signOut] ends it.
  Future<void> restore(SessionStore store) async {
    _restoring = true;
    _store = store;

    _signedIn = store.signedIn;
    _onboarded = store.onboarded;
    _phone = store.phone;
    _retention = store.retention;
    _displayName = store.name ?? _displayName;
    _path = store.path;
    _plan = store.plan;

    _skills
      ..clear()
      ..addAll(store.skills);
    _readingLanguage = store.readingLanguage;
    _theirLanguages
      ..clear()
      ..addAll(store.theirLanguages);
    _voice = store.voice;
    _defaultCallMode = store.callMode;

    // Only fall back to the sample tasks on a fresh install. Once someone has
    // used the assistant, an empty list is a real answer and must not be
    // silently repopulated with demo data.
    final saved = <AssistantTask>[
      for (final encoded in store.tasks)
        ?AssistantTask.fromJson(jsonDecode(encoded) as Map<String, dynamic>),
    ];
    if (store.tasks.isNotEmpty) _tasks = saved;

    final people = <Contact>[
      for (final encoded in store.contacts)
        ?Contact.fromJson(jsonDecode(encoded) as Map<String, dynamic>),
    ];
    if (store.contacts.isNotEmpty) _contacts = people;

    _calls = _expireTranscripts([
      for (final encoded in store.calls)
        ?CallRecord.fromJson(jsonDecode(encoded) as Map<String, dynamic>),
    ]);

    _captionScale = store.captionScale;
    _highContrast = store.highContrast;
    _reduceMotion = store.reduceMotion;
    _haptics = store.haptics;
    _themeMode = ThemeMode
        .values[store.themeIndex.clamp(0, ThemeMode.values.length - 1)];

    _recordFinishedAssistantCalls();
    _restoring = false;
    notifyListeners();
  }

  /// Every mutation runs through here, so persistence needs no per-setter
  /// wiring. Debounced because the caption-size slider fires continuously
  /// while it is being dragged.
  @override
  void notifyListeners() {
    super.notifyListeners();
    if (_store == null || _restoring) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), () {
      _saving = (_saving ?? Future<void>.value()).then((_) => _persist());
    });
  }

  Future<void> _persist() async {
    final store = _store;
    if (store == null) return;
    await store.saveSession(
      signedIn: _signedIn,
      onboarded: _onboarded,
      phone: _phone,
      name: _displayName,
      path: _path,
      plan: _plan,
    );
    await store.saveProfile(
      skills: _skills,
      readingLanguage: _readingLanguage,
      theirLanguages: _theirLanguages,
      voice: _voice,
      callMode: _defaultCallMode,
    );
    await store.saveRetention(_retention);
    await store.saveTasks([
      for (final task in _tasks) jsonEncode(task.toJson()),
    ]);
    await store.saveContacts([
      for (final contact in _contacts) jsonEncode(contact.toJson()),
    ]);
    await store.saveCalls([
      for (final call in _calls) jsonEncode(call.toJson()),
    ]);
    await store.saveDisplay(
      captionScale: _captionScale,
      highContrast: _highContrast,
      reduceMotion: _reduceMotion,
      haptics: _haptics,
      themeIndex: _themeMode.index,
    );
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }

  // --- Account -------------------------------------------------------------

  bool _signedIn = false;
  bool get signedIn => _signedIn;

  String _phone = '';
  String get phone => _phone;

  /// Empty until they tell us. It used to be seeded with a demo name, which
  /// the assistant then introduced itself with — to a real person, on a real
  /// call, on behalf of someone who is not called that.
  String _displayName = '';
  String get displayName => _displayName;

  UserPath _path = UserPath.access;
  UserPath get path => _path;

  bool _onboarded = false;
  bool get onboarded => _onboarded;

  void signIn(String phone) {
    _phone = phone;
    _signedIn = true;
    notifyListeners();
  }

  void choosePath(UserPath path) {
    _path = path;
    notifyListeners();
  }

  void setDisplayName(String name) {
    _displayName = name.trim().isEmpty ? _displayName : name.trim();
    notifyListeners();
  }

  /// Fills in the name and number saved under this account, when this phone
  /// does not have them yet.
  ///
  /// Anything this device already knows wins: a value typed here a moment ago
  /// must not be overwritten by one another device wrote days back. That also
  /// makes the call idempotent, so the profile stream can fire as often as it
  /// likes.
  ///
  /// Finishing setup is not decided here. That used to happen whenever the
  /// stream happened to deliver, which was usually after the name screen had
  /// already appeared — so existing users were asked for their name again.
  /// Signing in now asks [findReturningAccount] directly, and waits for it.
  void mergeProfile({String? name, String? phone}) {
    var changed = false;
    final remoteName = name?.trim() ?? '';
    if (_displayName.isEmpty && remoteName.isNotEmpty) {
      _displayName = remoteName;
      changed = true;
    }
    final remotePhone = phone?.trim() ?? '';
    if (_phone.isEmpty && remotePhone.isNotEmpty) {
      _phone = remotePhone;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  /// Reads the account just signed in to. Unset in tests and previews, where
  /// there is no account to read.
  Future<ReturningAccount?> Function()? onLoadAccount;

  /// The finished account behind the number just verified, or null for a new
  /// one — or when it cannot be read in time, which carries on as new rather
  /// than leaving someone stuck on a spinner.
  Future<ReturningAccount?> findReturningAccount() async {
    final load = onLoadAccount;
    if (load == null) return null;
    try {
      return await load().timeout(const Duration(seconds: 10));
    } catch (_) {
      return null;
    }
  }

  /// Picks up an existing account on this phone: its name, its account type,
  /// and how the person communicates, then straight into the app.
  ///
  /// No paywall is queued. A returning subscriber's plan is still being
  /// checked with the store at this point, and showing them plans they already
  /// pay for is worse than letting the Assistant tab ask if they do not.
  void resumeAccount(ReturningAccount account) {
    _displayName = account.name;
    _path = account.path;
    final communication = account.communication;
    if (communication != null) _applyCommunication(communication);
    _onboarded = true;
    _paywallPending = false;
    notifyListeners();
  }

  /// How this person communicates on a call, as saved under their account, so
  /// a new phone does not start them from the defaults.
  Map<String, dynamic> get communicationProfile => {
    'skills': [for (final skill in _skills) skill.name]..sort(),
    'readingLanguage': _readingLanguage,
    'theirLanguages': [..._theirLanguages]..sort(),
    'voice': _voice.name,
    'callMode': _defaultCallMode.name,
  };

  /// Takes a saved [communicationProfile]. Anything missing or unrecognised
  /// keeps the value already here.
  void _applyCommunication(Map<String, dynamic> saved) {
    List<String> names(Object? raw) => [
      for (final item in (raw as List?) ?? const []) item.toString(),
    ];
    final skills = [
      for (final name in names(saved['skills']))
        ...CommunicationSkill.values.where((s) => s.name == name),
    ];
    if (skills.isNotEmpty) {
      _skills
        ..clear()
        ..addAll(skills);
    }
    final reading = (saved['readingLanguage'] as Object?)?.toString() ?? '';
    if (reading.isNotEmpty) _readingLanguage = reading;
    if (saved['theirLanguages'] is List) {
      _theirLanguages
        ..clear()
        ..addAll(names(saved['theirLanguages']));
    }
    final voice = SpeakingVoice.values
        .where((v) => v.name == saved['voice'])
        .firstOrNull;
    if (voice != null) _voice = voice;
    final mode = CallMode.values
        .where((m) => m.name == saved['callMode'])
        .firstOrNull;
    if (mode != null) _defaultCallMode = mode;
  }

  void completeOnboarding() {
    _onboarded = true;
    _paywallPending = _path.hasAssistant && !isSubscribed;
    notifyListeners();
  }

  /// Set when an assistant account finishes onboarding so the shell can show
  /// the plan choice once. Kept in state rather than pushed by the onboarding
  /// flow, so that navigation stays a function of state.
  bool _paywallPending = false;

  bool consumePaywallPending() {
    if (!_paywallPending) return false;
    _paywallPending = false;
    return true;
  }

  /// Ends the session and clears everything tied to the account.
  ///
  /// Display and accessibility preferences deliberately survive: someone who
  /// needs 160% captions or reduced motion still needs them on the sign-in
  /// screen, and resetting those would lock them out of their own phone.
  void signOut() {
    onSignedOut?.call();
    _signedIn = false;
    _onboarded = false;
    _paywallPending = false;
    publicCallingNumber = '';
    callingLineStatus = 'Your calling line will appear here after setup.';
    lineBusy = false;
    _phone = '';
    _displayName = '';

    _path = UserPath.access;
    _plan = PlanTier.access;

    _skills
      ..clear()
      ..addAll({CommunicationSkill.usesCaptions, CommunicationSkill.types});
    _readingLanguage = 'en';
    _theirLanguages
      ..clear()
      ..addAll({'hi', 'kn'});
    _voice = SpeakingVoice.warmFemale;
    _defaultCallMode = CallMode.readAndType;

    // A real sign-in would refetch these; here that means the shipped samples.
    _contacts = const [];
    _calls = const [];
    _tasks = const [];
    _phrases = List.of(kQuickPhrases);

    _announceAssistance = true;
    _autoAnswerWithCallCentral = true;
    _speakerByDefault = true;
    _retention = TranscriptRetention.sevenDays;
    _assistantDecidesMinor = true;

    _saveTimer?.cancel();
    unawaited(clearAccountStorage());

    notifyListeners();
  }

  // --- Communication profile (scope 2) -------------------------------------

  final Set<CommunicationSkill> _skills = {
    CommunicationSkill.usesCaptions,
    CommunicationSkill.types,
  };
  Set<CommunicationSkill> get skills => Set.unmodifiable(_skills);

  void toggleSkill(CommunicationSkill skill) {
    _skills.contains(skill) ? _skills.remove(skill) : _skills.add(skill);
    notifyListeners();
  }

  bool hasSkill(CommunicationSkill skill) => _skills.contains(skill);

  /// The language the user reads captions in.
  String _readingLanguage = 'en';
  String get readingLanguage => _readingLanguage;
  set readingLanguage(String code) {
    _readingLanguage = code;
    notifyListeners();
  }

  /// Languages the people they call tend to speak.
  final Set<String> _theirLanguages = {'hi', 'kn'};
  Set<String> get theirLanguages => Set.unmodifiable(_theirLanguages);

  void toggleTheirLanguage(String code) {
    _theirLanguages.contains(code)
        ? _theirLanguages.remove(code)
        : _theirLanguages.add(code);
    notifyListeners();
  }

  SpeakingVoice _voice = SpeakingVoice.warmFemale;
  SpeakingVoice get voice => _voice;
  set voice(SpeakingVoice value) {
    _voice = value;
    notifyListeners();
  }

  CallMode _defaultCallMode = CallMode.readAndType;
  CallMode get defaultCallMode => _defaultCallMode == CallMode.readAndSign
      ? CallMode.readAndType
      : _defaultCallMode;
  set defaultCallMode(CallMode mode) {
    _defaultCallMode = mode;
    notifyListeners();
  }

  /// Resolves [CallMode.automatic] into what will actually happen.
  CallMode resolveMode(CallMode mode) {
    if (mode == CallMode.readAndSign) return CallMode.readAndType;
    if (mode != CallMode.automatic) return mode;
    // Assistant accounts never set up a communication profile, so they talk
    // normally and keep captions for the translation.
    if (!_path.hasAccess) return CallMode.readAndSpeak;
    if (defaultCallMode != CallMode.automatic) return defaultCallMode;
    if (hasSkill(CommunicationSkill.speaks)) return CallMode.readAndSpeak;
    return CallMode.readAndType;
  }

  // --- Content -------------------------------------------------------------

  /// Starts empty. Sample people used to be seeded here, which meant the
  /// assistant matched requests against strangers who do not exist and dialled
  /// placeholder numbers. Real contacts come from the phone or by hand.
  List<Contact> _contacts = const [];
  List<Contact> get contacts => List.unmodifiable(_contacts);
  List<Contact> get favourites =>
      _contacts.where((c) => c.favourite).toList(growable: false);

  Contact? contactById(String id) {
    for (final c in _contacts) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The contact this number belongs to, however either was written down.
  Contact? contactForPhone(String phone) {
    for (final c in _contacts) {
      if (samePhone(c.phone, phone)) return c;
    }
    return null;
  }

  /// What to call whoever is on the other end of [phone].
  ///
  /// Their contact name when the number is saved, otherwise the number. Never
  /// a word lifted from a request: "call him back about Friday" once filed a
  /// call under "he". [fallback] is only for a record with no number at all.
  String nameForPhone(String phone, {String fallback = ''}) {
    final contact = contactForPhone(phone);
    if (contact != null && contact.name.trim().isNotEmpty) return contact.name;
    if (phone.trim().isNotEmpty) return phone.trim();
    return fallback;
  }

  /// What to call the other party in a call record.
  ///
  /// Resolved when the list is drawn rather than stored with the call, so a
  /// number saved to contacts today stops showing as digits in calls made
  /// yesterday — and a contact renamed is renamed everywhere.
  String nameForCall(CallRecord call) =>
      nameForPhone(call.phone, fallback: call.contactName);

  /// Who an assistant request is with, by the same rule as [nameForCall].
  String nameForTask(AssistantTask task) =>
      nameForPhone(task.phone, fallback: task.target);

  /// Called whenever a contact changes, so it can be mirrored to the cloud.
  void Function(Contact)? onContactSaved;

  void updateContact(Contact updated) {
    _contacts = [
      for (final c in _contacts)
        if (c.id == updated.id) updated else c,
    ];
    onContactSaved?.call(updated);
    notifyListeners();
  }

  /// Adds someone, or replaces them if that id is already here.
  void addContact(Contact contact) {
    final known = _contacts.any((c) => c.id == contact.id);
    _contacts =
        known
              ? [
                  for (final c in _contacts)
                    if (c.id == contact.id) contact else c,
                ]
              : [..._contacts, contact]
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    onContactSaved?.call(contact);
    notifyListeners();
  }

  void removeContact(String id) {
    _contacts = _contacts.where((c) => c.id != id).toList();
    onContactRemoved?.call(id);
    notifyListeners();
  }

  void Function(String)? onContactRemoved;

  /// Brings in the phone's address book: adds anyone new and updates anyone
  /// whose name or number changed there. Never removes — someone deleted from
  /// the phone may still be someone the user calls through CallCentral, and a
  /// contact added by hand has no copy on the phone at all.
  ///
  /// Matched by the address-book id first, then by number however it is
  /// written, so "+91 98450 11234" and "098450 11234" are one person. What the
  /// user set here — who they are, the language they speak, a favourite — is
  /// kept when the name or number is refreshed.
  ({int added, int updated}) mergeDeviceContacts(List<Contact> found) {
    if (found.isEmpty) return (added: 0, updated: 0);
    final next = [..._contacts];
    final changed = <Contact>[];
    var added = 0;
    var updated = 0;
    for (final person in found) {
      var at = next.indexWhere((c) => c.id == person.id);
      if (at < 0) at = next.indexWhere((c) => samePhone(c.phone, person.phone));
      if (at < 0) {
        next.add(person);
        changed.add(person);
        added++;
        continue;
      }
      final known = next[at];
      if (known.name == person.name && samePhone(known.phone, person.phone)) {
        continue;
      }
      final refreshed = known.copyWith(name: person.name, phone: person.phone);
      next[at] = refreshed;
      changed.add(refreshed);
      updated++;
    }
    if (changed.isEmpty) return (added: 0, updated: 0);
    _contacts = next
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final contact in changed) {
      onContactSaved?.call(contact);
    }
    notifyListeners();
    return (added: added, updated: updated);
  }

  // --- Refreshing ----------------------------------------------------------
  //
  // Pull-to-refresh on each screen reloads that screen's own data. The work
  // lives in the app shell, which owns the cloud and the line; these are unset
  // in tests and previews, where there is nothing to refresh from.

  /// Re-reads call history from the account.
  Future<void> Function()? onRefreshCalls;

  /// Re-reads assistant requests from the account.
  Future<void> Function()? onRefreshTasks;

  /// Asks the server for this account's number again.
  Future<void> Function()? onRefreshLine;

  /// Re-imports the phone's contacts. [ask] is true when the user pulled to
  /// refresh, so asking for permission is expected rather than a surprise.
  Future<({int added, int updated})?> Function({bool ask})? onSyncContacts;

  Future<void> refreshCalls() async => onRefreshCalls?.call();
  Future<void> refreshTasks() async => onRefreshTasks?.call();
  Future<void> refreshLine() async => onRefreshLine?.call();
  Future<({int added, int updated})?> syncContacts({bool ask = false}) async =>
      onSyncContacts?.call(ask: ask);

  /// Takes the cloud's contacts as the truth.
  ///
  /// Replaces rather than merges: a contact deleted on another device has to
  /// actually disappear here, and keeping local-only strays would resurrect
  /// every one that was ever removed.
  void mergeContacts(List<Contact> remote) {
    if (remote.isEmpty) return;
    _contacts = [...remote]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    notifyListeners();
  }

  /// Starts empty. A call history you did not make is not history.
  List<CallRecord> _calls = const [];
  List<CallRecord> get calls => List.unmodifiable(_calls);

  /// History grouped into the day headers a phone app would show.
  Map<String, List<CallRecord>> get callsByDay => _byDay(_calls);

  /// One side of the history: calls that came in, or calls that went out.
  ///
  /// There is no separate "missed" list. The assistant answers every call to
  /// its number, and a call that went out and was not picked up is still an
  /// outgoing call — it says "No answer" rather than moving somewhere else.
  /// A missed call on an accessible line still counts as incoming.
  Map<String, List<CallRecord>> callsByDayFor({required bool incoming}) =>
      _byDay([
        for (final call in _calls)
          if ((call.direction != CallDirection.outgoing) == incoming) call,
      ]);

  static Map<String, List<CallRecord>> _byDay(List<CallRecord> calls) {
    final grouped = <String, List<CallRecord>>{};
    for (final call in calls) {
      grouped.putIfAbsent(call.dayLabel, () => []).add(call);
    }
    return grouped;
  }

  /// Called whenever a call is recorded or removed, so the cloud copy follows.
  void Function(CallRecord)? onCallSaved;
  void Function(String)? onCallRemoved;

  void recordCall(CallRecord call) {
    _calls = [call, ..._calls.where((c) => c.id != call.id)];
    onCallSaved?.call(call);
    notifyListeners();
  }

  /// Puts finished assistant calls into the call history.
  ///
  /// A call the assistant made on your behalf is still a call that happened,
  /// so it belongs in Calls beside the ones dialled by hand — otherwise half
  /// the history lives in a separate list. A task carries no timestamp, so
  /// these are grouped under "Earlier" rather than given a time they might not
  /// have happened at, and they sort below anything with a real one.
  ///
  /// A record already made is corrected when it disagrees with its task on
  /// which way the call went or whether it connected. Earlier builds filed
  /// every assistant call as outgoing, including the ones it answered.
  void _recordFinishedAssistantCalls() {
    final known = {for (final c in _calls) c.id: c};
    final added = <CallRecord>[];
    final corrected = <String, CallRecord>{};
    for (final task in _tasks) {
      if (task.status != AssistantTaskStatus.done &&
          task.status != AssistantTaskStatus.failed) {
        continue;
      }
      final id = 'task-${task.id}';
      final direction = task.inbound
          ? CallDirection.incoming
          : CallDirection.outgoing;
      // Only a call that never connected has a reason; one that was answered
      // and could not get what was asked for still happened.
      final endReason = task.status == AssistantTaskStatus.failed
          ? task.endReason
          : null;
      final existing = known[id];
      if (existing != null) {
        // A request that failed and was then tried again is one entry here. It
        // used to keep the first attempt's outcome for good: "nobody answered"
        // stayed on a call that had since been answered.
        final result = task.result;
        final outcomeChanged =
            result != null &&
            (existing.summary?.outcome != result.outcome ||
                existing.summary?.next != result.next);
        if (existing.direction != direction ||
            existing.endReason != endReason ||
            outcomeChanged) {
          corrected[id] = CallRecord(
            id: existing.id,
            contactName: task.phone.isEmpty ? existing.contactName : task.phone,
            phone: existing.phone,
            role: existing.role,
            timeLabel: existing.timeLabel,
            dayGroup: existing.dayGroup,
            duration: existing.duration,
            direction: direction,
            kind: existing.kind,
            accent: existing.accent,
            summary: outcomeChanged ? result : existing.summary,
            // Left as it is: the transcript may have been deleted on purpose,
            // by the user or by their retention setting.
            transcript: existing.transcript,
            languageNote: existing.languageNote,
            startedAt: existing.startedAt,
            endReason: endReason,
          );
        }
        continue;
      }
      added.add(
        CallRecord(
          id: id,
          // The number, not the request's idea of who this is. The list shows
          // the contact name for it when there is one.
          contactName: task.phone,
          phone: task.phone,
          timeLabel: task.whenLabel,
          dayGroup: 'Earlier',
          duration: '',
          direction: direction,
          kind: CallKind.assistant,
          accent: task.accent,
          summary: task.result,
          transcript: task.transcript,
          endReason: endReason,
        ),
      );
    }
    if (added.isEmpty && corrected.isEmpty) return;
    _calls = [for (final c in _calls) corrected[c.id] ?? c, ...added];
    for (final call in [...corrected.values, ...added]) {
      onCallSaved?.call(call);
    }
  }

  /// Takes the cloud's history, keeping what only this phone has: transcripts,
  /// which never leave it, and calls that have not synced yet.
  void mergeCalls(List<CallRecord> remote) {
    if (remote.isEmpty) return;
    final local = {for (final c in _calls) c.id: c};
    final synced = {for (final c in remote) c.id};
    _calls =
        [
          for (final c in remote)
            c.withTranscript(local[c.id]?.transcript ?? const []),
          for (final c in _calls)
            if (!synced.contains(c.id)) c,
        ]..sort(
          (a, b) => (b.startedAt ?? DateTime(0)).compareTo(
            a.startedAt ?? DateTime(0),
          ),
        );
    notifyListeners();
  }

  List<CallRecord> _expireTranscripts(List<CallRecord> calls) {
    final days = switch (_retention) {
      TranscriptRetention.afterCall => 0,
      TranscriptRetention.oneDay => 1,
      TranscriptRetention.sevenDays => 7,
      TranscriptRetention.forever => null,
    };
    if (days == null) return calls;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    return [
      for (final c in calls)
        c.transcript.isNotEmpty &&
                (c.startedAt == null || c.startedAt!.isBefore(cutoff))
            ? c.withTranscript(const [])
            : c,
    ];
  }

  void deleteCall(String id) {
    _calls = _calls.where((c) => c.id != id).toList();
    onCallRemoved?.call(id);
    notifyListeners();
  }

  void deleteAllTranscripts() {
    _tasks = [for (final task in _tasks) task.copyWith(transcript: const [])];
    _calls = [for (final c in _calls) c.withTranscript(const [])];
    notifyListeners();
  }

  Future<void> clearAccountStorage() async {
    _saveTimer?.cancel();
    await _saving;
    await _store?.clearSession();
  }

  Map<String, dynamic> exportLocalData() => {
    'name': displayName,
    'phone': phone,
    'retention': retention.name,
    'contacts': [for (final c in contacts) c.toJson()],
    'tasks': [for (final t in tasks) t.toJson()],
    'savedPhrases': [for (final p in phrases) p.text],
    'calls': [
      for (final c in calls)
        {
          'id': c.id,
          'name': c.contactName,
          'phone': c.phone,
          'time': c.timeLabel,
          'duration': c.duration,
          'transcript': [
            for (final line in c.transcript)
              {'speaker': line.speaker, 'text': line.text},
          ],
        },
    ],
    'preferences': {
      'readingLanguage': readingLanguage,
      'captionScale': captionScale,
      'highContrast': highContrast,
      'reduceMotion': reduceMotion,
    },
  };

  List<QuickPhrase> _phrases = List.of(kQuickPhrases);
  List<QuickPhrase> get phrases => List.unmodifiable(_phrases);
  List<QuickPhrase> get pinnedPhrases =>
      _phrases.where((p) => p.pinned).toList(growable: false);

  void addPhrase(String text) {
    if (text.trim().isEmpty) return;
    _phrases = [
      ..._phrases,
      QuickPhrase(
        id: 'p${DateTime.now().microsecondsSinceEpoch}',
        text: text.trim(),
      ),
    ];
    notifyListeners();
  }

  void removePhrase(String id) {
    _phrases = _phrases.where((p) => p.id != id).toList();
    notifyListeners();
  }

  void togglePhrasePin(String id) {
    _phrases = [
      for (final p in _phrases)
        if (p.id == id)
          QuickPhrase(id: p.id, text: p.text, pinned: !p.pinned)
        else
          p,
    ];
    notifyListeners();
  }

  /// Starts empty. Sample jobs looked like calls the assistant had really
  /// made, complete with outcomes nobody asked for.
  List<AssistantTask> _tasks = const [];
  List<AssistantTask> get tasks => List.unmodifiable(_tasks);
  List<AssistantTask> get liveTasks => _tasks
      .where(
        (t) =>
            t.status == AssistantTaskStatus.calling ||
            t.status == AssistantTaskStatus.onHold ||
            t.status == AssistantTaskStatus.needsYou,
      )
      .toList(growable: false);

  AssistantTask? taskById(String id) {
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Records what came back from a call the assistant made.
  ///
  /// Arrives whenever the call ends, which may be long after the request and
  /// while the user is somewhere else in the app, so it finds the task by id
  /// rather than assuming anything about what is on screen.
  void applyTaskUpdate(TaskUpdate update) {
    final task = taskById(update.id);
    if (task == null) return;
    // Not answered, but another try is booked: back to waiting, not failed.
    if (update.retryingAt.isNotEmpty) {
      upsertTask(
        task.copyWith(
          status: AssistantTaskStatus.scheduled,
          whenLabel: update.retryingAt,
          attempt: update.attempt,
          endReason: update.endReason,
          result: CallSummary(outcome: update.summary),
        ),
      );
      return;
    }
    upsertTask(
      task.copyWith(
        status: update.done
            ? AssistantTaskStatus.done
            : AssistantTaskStatus.failed,
        endReason: update.endReason,
        result: CallSummary(
          outcome: update.summary,
          facts: update.facts,
          next: update.next,
        ),
        transcript: [
          for (final line in update.transcript)
            TranscriptLine(
              speaker: line.startsWith('assistant:') ? 'CallAssist' : 'Them',
              text: line.split(':').skip(1).join(':').trim(),
              fromUser: line.startsWith('assistant:'),
            ),
        ],
      ),
    );
  }

  /// Called whenever a task changes, so it can be mirrored to the cloud.
  void Function(AssistantTask)? onTaskSaved;

  /// Called when the user signs out, so the cloud session ends with the local
  /// one. Leaving an account signed in behind a signed-out app is a way for
  /// someone else's data to appear on this phone.
  void Function()? onSignedOut;

  /// Takes the cloud's copy of the task list as the truth.
  ///
  /// The cloud is ahead whenever a call finished while the app was closed, and
  /// that is exactly the case this exists for. Local-only tasks are kept: one
  /// created a second ago may not have reached Firestore yet.
  void mergeTasks(List<AssistantTask> remote) {
    if (remote.isEmpty) return;
    final byId = {for (final task in remote) task.id: task};
    final merged = <AssistantTask>[
      ...remote,
      for (final task in _tasks)
        if (!byId.containsKey(task.id)) task,
    ];
    _tasks = merged;
    _recordFinishedAssistantCalls();
    notifyListeners();
  }

  void upsertTask(AssistantTask task) {
    final exists = _tasks.any((t) => t.id == task.id);
    _tasks = exists
        ? [
            for (final t in _tasks)
              if (t.id == task.id) task else t,
          ]
        : [task, ..._tasks];
    onTaskSaved?.call(task);
    _recordFinishedAssistantCalls();
    notifyListeners();
  }

  void removeTask(String id) {
    _tasks = _tasks.where((t) => t.id != id).toList();
    notifyListeners();
  }

  // --- Subscription (scope 20) ---------------------------------------------

  PlanTier _plan = PlanTier.access;
  PlanTier get plan => _plan;
  bool get isSubscribed => _plan != PlanTier.access;

  void subscribe(PlanTier tier) {
    _plan = tier;
    notifyListeners();
  }

  /// Reconciles the cached plan with RevenueCat's signed entitlement state.
  void syncSubscription(PlanTier tier) {
    if (_plan == tier) return;
    _plan = tier;
    notifyListeners();
  }

  void cancelSubscription() {
    _plan = PlanTier.access;
    notifyListeners();
  }

  // --- Settings (scope 23) -------------------------------------------------

  double _captionScale = 1.0;
  double get captionScale => _captionScale;
  set captionScale(double value) {
    _captionScale = value;
    notifyListeners();
  }

  bool _highContrast = false;
  bool get highContrast => _highContrast;
  set highContrast(bool value) {
    _highContrast = value;
    notifyListeners();
  }

  bool _haptics = true;
  bool get haptics => _haptics;
  set haptics(bool value) {
    _haptics = value;
    notifyListeners();
  }

  bool _flashNotifications = true;
  bool get flashNotifications => _flashNotifications;
  set flashNotifications(bool value) {
    _flashNotifications = value;
    notifyListeners();
  }

  bool _reduceMotion = false;
  bool get reduceMotion => _reduceMotion;
  set reduceMotion(bool value) {
    _reduceMotion = value;
    notifyListeners();
  }

  /// Announces "This call is assisted by CallCentral" on connect (scope 10).
  /// Defaults on — the safer position for consent.
  bool _announceAssistance = true;
  bool get announceAssistance => _announceAssistance;
  set announceAssistance(bool value) {
    _announceAssistance = value;
    notifyListeners();
  }

  bool _autoAnswerWithCallCentral = true;
  bool get autoAnswerWithCallCentral => _autoAnswerWithCallCentral;
  set autoAnswerWithCallCentral(bool value) {
    _autoAnswerWithCallCentral = value;
    notifyListeners();
  }

  bool _speakerByDefault = true;
  bool get speakerByDefault => _speakerByDefault;
  set speakerByDefault(bool value) {
    _speakerByDefault = value;
    notifyListeners();
  }

  TranscriptRetention _retention = TranscriptRetention.sevenDays;
  TranscriptRetention get retention => _retention;
  set retention(TranscriptRetention value) {
    _retention = value;
    notifyListeners();
  }

  /// How much the assistant may decide without asking (scope 15).
  bool _assistantDecidesMinor = true;
  bool get assistantDecidesMinor => _assistantDecidesMinor;
  set assistantDecidesMinor(bool value) {
    _assistantDecidesMinor = value;
    notifyListeners();
  }

  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode value) {
    _themeMode = value;
    notifyListeners();
  }
}

/// Makes [AppState] available to the widget tree without a state package.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }

  /// Reads state without subscribing — for callbacks that only mutate.
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }
}

extension AppStateContext on BuildContext {
  AppState get app => AppScope.of(this);
}
