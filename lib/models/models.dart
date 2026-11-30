/// Domain models for CallCentral.
///
/// These are deliberately free of Flutter imports so the same shapes can be
/// reused by the backend client later. Accent colours are carried as an index
/// resolved by the widget layer, which keeps avatars correct in dark mode.
library;

/// Which half of the product a person signed up for (scope 1).
///
/// An account is one or the other, never both, and the choice is made once at
/// sign-up. Access users therefore never see assistant navigation or upsells.
enum UserPath { access, assistant }

extension UserPathX on UserPath {
  bool get hasAccess => this == UserPath.access;
  bool get hasAssistant => this == UserPath.assistant;

  String get title => switch (this) {
    UserPath.access => 'I need accessible calling',
    UserPath.assistant => 'I want a calling assistant',
  };

  String get blurb => switch (this) {
    UserPath.access =>
      'For people who are deaf, hard of hearing, non-speaking, or find '
          'speaking on calls difficult.',
    UserPath.assistant => 'Let AI handle calls, bookings, deliveries and more.',
  };
}

/// How someone communicates (scope 2). People select any combination.
enum CommunicationSkill { hears, usesCaptions, speaks, types, signs }

extension CommunicationSkillX on CommunicationSkill {
  String get label => switch (this) {
    CommunicationSkill.hears => 'I can hear',
    CommunicationSkill.usesCaptions => 'I use captions',
    CommunicationSkill.speaks => 'I speak',
    CommunicationSkill.types => 'I type to communicate',
    CommunicationSkill.signs => 'I use Indian Sign Language',
  };

  String get blurb => switch (this) {
    CommunicationSkill.hears => 'Audio comes through normally',
    CommunicationSkill.usesCaptions => 'You read what the other person says',
    CommunicationSkill.speaks => 'You talk using your own voice',
    CommunicationSkill.types => 'CallAssist speaks what you type',
    CommunicationSkill.signs => 'Sign, and we turn it into speech',
  };
}

/// How a single call is conducted (scope 4).
enum CallMode { readAndType, readAndSpeak, readAndSign, automatic }

extension CallModeX on CallMode {
  String get title => switch (this) {
    CallMode.readAndType => 'Read + Type',
    CallMode.readAndSpeak => 'Read + Speak',
    CallMode.readAndSign => 'Read + Sign',
    CallMode.automatic => 'Automatic',
  };

  String get them => switch (this) {
    CallMode.readAndType => 'You read what they say',
    CallMode.readAndSpeak => 'You read what they say',
    CallMode.readAndSign => 'You read what they say',
    CallMode.automatic => 'Uses your saved preferences',
  };

  String get you => switch (this) {
    CallMode.readAndType => 'You type, we speak for you',
    CallMode.readAndSpeak => 'You speak in your own voice',
    CallMode.readAndSign => 'You sign, we speak for you',
    CallMode.automatic => 'Whatever you set up last',
  };
}

/// The synthetic voice that speaks on the user's behalf (scope 2).
enum SpeakingVoice { warmFemale, warmMale, neutral, custom }

extension SpeakingVoiceX on SpeakingVoice {
  String get label => switch (this) {
    SpeakingVoice.warmFemale => 'Friendly female',
    SpeakingVoice.warmMale => 'Friendly male',
    SpeakingVoice.neutral => 'Neutral',
    SpeakingVoice.custom => 'My own voice',
  };

  String get blurb => switch (this) {
    SpeakingVoice.warmFemale => 'Warm and clear',
    SpeakingVoice.warmMale => 'Warm and steady',
    SpeakingVoice.neutral => 'Even and calm',
    SpeakingVoice.custom => 'Built from your recordings',
  };
}

/// Whether two numbers reach the same phone.
///
/// +91 80435 13851, 08043513851 and 8043513851 are one person. Caller ID, the
/// address book and anything typed by hand each write it differently, so an
/// exact match leaves a call sitting in the list as bare digits next to the
/// contact it belongs to.
bool samePhone(String a, String b) {
  String tail(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  }

  final left = tail(a);
  return left.isNotEmpty && left == tail(b);
}

enum CallDirection { outgoing, incoming, missed }

enum CallKind { accessible, assistant, emergency }

/// An account that was already set up, found when someone signs in.
///
/// Read from the profile saved under the account. Accounts made before the
/// "onboarded" marker existed still count: a name and an account type are only
/// ever saved by someone who got through setup.
class ReturningAccount {
  const ReturningAccount({
    required this.name,
    required this.path,
    this.communication,
  });

  final String name;
  final UserPath path;

  /// How they communicate on a call, when it has been saved to the account.
  /// Null for accounts from before it was, which keep the defaults.
  final Map<String, dynamic>? communication;

  /// Null when [profile] is not a finished account — a new number, or someone
  /// who stopped partway through setup.
  static ReturningAccount? fromProfile(Map<String, dynamic>? profile) {
    if (profile == null) return null;
    final name = (profile['name'] as Object?)?.toString().trim() ?? '';
    final path = UserPath.values
        .where((p) => p.name == profile['path'])
        .firstOrNull;
    if (name.isEmpty || path == null || profile['onboarded'] == false) {
      return null;
    }
    final communication = profile['communication'];
    return ReturningAccount(
      name: name,
      path: path,
      communication: communication is Map
          ? Map<String, dynamic>.from(communication)
          : null,
    );
  }
}

/// A person the user calls, carrying its own language intelligence (scope 18).
/// A number from data we did not write.
///
/// `as num?` throws on a String rather than giving null, so one malformed field
/// in a synced document takes the whole list down with it. Anything that is not
/// a number is simply not a number.
int? _intOrNull(Object? value) => switch (value) {
  final num n => n.toInt(),
  final String s => int.tryParse(s),
  _ => null,
};

class Contact {
  const Contact({
    required this.id,
    required this.name,
    required this.phone,
    this.role,
    this.speaksLanguage = 'en',
    this.accent = 0,
    this.autoTranslate = true,
    this.favourite = false,
  });

  final String id;
  final String name;
  final String phone;

  /// "Delivery partner", "Amma", "Dentist" — shown under the name.
  final String? role;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'role': role,
    'speaksLanguage': speaksLanguage,
    'accent': accent,
    'autoTranslate': autoTranslate,
    'favourite': favourite,
  };

  static Contact? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as Object?)?.toString() ?? '';
    final name = (json['name'] as Object?)?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) return null;
    return Contact(
      id: id,
      name: name,
      phone: (json['phone'] as Object?)?.toString() ?? '',
      role: (json['role'] as Object?)?.toString(),
      speaksLanguage: (json['speaksLanguage'] as Object?)?.toString() ?? 'en',
      accent: _intOrNull(json['accent']) ?? 0,
      autoTranslate: json['autoTranslate'] != false,
      favourite: json['favourite'] == true,
    );
  }

  /// Language code this person speaks, used to pick the call language.
  final String speaksLanguage;

  final int accent;
  final bool autoTranslate;
  final bool favourite;

  String get initials => initialsOf(name);

  Contact copyWith({
    String? name,
    String? phone,
    String? role,
    String? speaksLanguage,
    bool? autoTranslate,
    bool? favourite,
  }) {
    return Contact(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      speaksLanguage: speaksLanguage ?? this.speaksLanguage,
      accent: accent,
      autoTranslate: autoTranslate ?? this.autoTranslate,
      favourite: favourite ?? this.favourite,
    );
  }
}

/// Two-letter monogram for avatars: "Rahul Kumar" -> "RK", "Amma" -> "AM".
String initialsOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  String take(String word, int n) =>
      (word.length <= n ? word : word.substring(0, n)).toUpperCase();
  if (parts.length == 1) return take(parts.first, 2);
  return '${take(parts.first, 1)}${take(parts.last, 1)}';
}

/// One turn in a conversation (scope 6).
class TranscriptLine {
  const TranscriptLine({
    required this.speaker,
    required this.text,
    required this.fromUser,
    this.original,
    this.originalLanguage,
    this.timeLabel,
    this.spokenAloud = false,
    this.at,
  });

  final String speaker;

  /// What the user reads — already translated when [original] is present.
  final String text;

  final bool fromUser;

  /// The untranslated words, revealed when the user taps to see them.
  final String? original;
  final String? originalLanguage;
  final String? timeLabel;

  /// True when CallCentral voiced this line into the call on the user's behalf.
  final bool spokenAloud;

  /// When this was said or sent. Live calls set it so the two halves of the
  /// conversation can be interleaved; saved records have no need of it.
  final DateTime? at;

  bool get isTranslated => original != null && original != text;

  /// True when [text] is a translation and the words as spoken were not kept.
  ///
  /// Live calls work this way: the PBX sends only what the user reads, with
  /// the language it was said in. Older saved lines carry an [original] too.
  bool get translationOnly => original == null && originalLanguage != null;

  Map<String, dynamic> toJson() => {
    'speaker': speaker,
    'text': text,
    'fromUser': fromUser,
    'spokenAloud': spokenAloud,
    'original': ?original,
    'originalLanguage': ?originalLanguage,
    'at': ?at?.toUtc().toIso8601String(),
  };

  static TranscriptLine? fromJson(Map<String, dynamic> json) {
    final text = (json['text'] as Object?)?.toString() ?? '';
    if (text.isEmpty) return null;
    return TranscriptLine(
      speaker: (json['speaker'] as Object?)?.toString() ?? '',
      text: text,
      fromUser: json['fromUser'] == true,
      spokenAloud: json['spokenAloud'] == true,
      original: (json['original'] as Object?)?.toString(),
      originalLanguage: (json['originalLanguage'] as Object?)?.toString(),
      at: DateTime.tryParse(
        (json['at'] as Object?)?.toString() ?? '',
      )?.toLocal(),
    );
  }
}

/// Merges the two halves of a live conversation into one thread.
///
/// A call reads as a conversation only if each line sits under what it was
/// answering. Both [heard] and [typed] are already in order on their own, so a
/// single pass is enough — and unlike a sort, it keeps two lines that share a
/// timestamp in the order they arrived.
///
/// Lines with no time are left where they are, after everything timed.
List<TranscriptLine> interleaveByTime(
  List<TranscriptLine> heard,
  List<TranscriptLine> typed,
) {
  final thread = <TranscriptLine>[];
  var left = 0;
  var right = 0;
  while (left < heard.length && right < typed.length) {
    final theirs = heard[left].at;
    final ours = typed[right].at;
    final oursFirst = theirs != null && ours != null && ours.isBefore(theirs);
    thread.add(oursFirst ? typed[right++] : heard[left++]);
  }
  thread.addAll(heard.skip(left));
  thread.addAll(typed.skip(right));
  return thread;
}

/// The useful residue of a call (scope 12).
class CallSummary {
  const CallSummary({
    required this.outcome,
    this.facts = const [],
    this.next = '',
  });

  final String outcome;
  final List<({String label, String value})> facts;

  /// What the assistant thinks should happen now — "call them back after
  /// four", "confirm Friday". The worker has always written this; the app
  /// never read it, so every actionable item was silently thrown away.
  final String next;
}

class CallRecord {
  const CallRecord({
    required this.id,
    required this.contactName,
    required this.phone,
    required this.timeLabel,
    required this.dayGroup,
    required this.duration,
    required this.direction,
    required this.kind,
    this.role,
    this.accent = 0,
    this.summary,
    this.transcript = const [],
    this.languageNote,
    this.startedAt,
    this.endReason,
  });

  /// A call that just happened on this phone.
  factory CallRecord.fromCall({
    required Contact contact,
    required DateTime startedAt,
    required String duration,
    required CallDirection direction,
    List<TranscriptLine> transcript = const [],
  }) => CallRecord(
    id: 'call-${startedAt.microsecondsSinceEpoch}',
    contactName: contact.name,
    phone: contact.phone,
    role: contact.role,
    timeLabel: timeLabelFor(startedAt),
    dayGroup: dayGroupFor(startedAt),
    duration: duration,
    direction: direction,
    kind: CallKind.accessible,
    accent: contact.accent,
    transcript: transcript,
    startedAt: startedAt,
  );

  final String id;
  final String contactName;
  final String phone;
  final String? role;
  final String timeLabel;

  /// "Today", "Yesterday", "12 August" — used as a section header.
  final String dayGroup;
  final String duration;
  final CallDirection direction;
  final CallKind kind;
  final int accent;
  final CallSummary? summary;
  final List<TranscriptLine> transcript;

  /// "Hindi to Kannada" when translation was running.
  final String? languageNote;

  final DateTime? startedAt;

  /// Why an outgoing call never connected — `noAnswer`, `busy` or `failed` —
  /// and null for a call that did. Shown in place of a duration, because a
  /// call nobody picked up has no length worth reading.
  final String? endReason;

  /// "No answer", "Busy" or "Failed" for a call that never connected.
  String? get endLabel => switch (endReason) {
    null || '' => null,
    'noAnswer' => 'No answer',
    'busy' => 'Busy',
    _ => 'Failed',
  };

  /// Worked out when shown, so a call from last night stops saying "Today".
  String get dayLabel => startedAt == null ? dayGroup : dayGroupFor(startedAt!);

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static String dayGroupFor(DateTime at, [DateTime? now]) {
    final today = now ?? DateTime.now();
    final days =
        (DateTime(
                  today.year,
                  today.month,
                  today.day,
                ).difference(DateTime(at.year, at.month, at.day)).inHours /
                24)
            .round();
    if (days == 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return '${at.day} ${_months[at.month - 1]}';
  }

  static String timeLabelFor(DateTime at) {
    final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final minute = at.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${at.hour < 12 ? 'AM' : 'PM'}';
  }

  CallRecord withTranscript(List<TranscriptLine> lines) => CallRecord(
    id: id,
    contactName: contactName,
    phone: phone,
    role: role,
    timeLabel: timeLabel,
    dayGroup: dayGroup,
    duration: duration,
    direction: direction,
    kind: kind,
    accent: accent,
    summary: summary,
    transcript: lines,
    languageNote: languageNote,
    startedAt: startedAt,
    endReason: endReason,
  );

  /// The copy kept in the cloud. No transcript: those are retention-managed
  /// by the server, and the rules refuse them from a phone.
  Map<String, dynamic> toCloudJson() => {
    'id': id,
    'contactName': contactName,
    'phone': phone,
    'role': role,
    'duration': duration,
    'direction': direction.name,
    'kind': kind.name,
    'accent': accent,
    'languageNote': languageNote,
    'startedAt': startedAt?.toUtc().toIso8601String(),
    'endReason': endReason,
    'summary': summary == null
        ? null
        : {
            'outcome': summary!.outcome,
            'facts': [
              for (final f in summary!.facts)
                {'label': f.label, 'value': f.value},
            ],
          },
  };

  Map<String, dynamic> toJson() => {
    ...toCloudJson(),
    'transcript': [for (final line in transcript) line.toJson()],
  };

  static CallRecord? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as Object?)?.toString() ?? '';
    final startedAt = DateTime.tryParse(
      (json['startedAt'] as Object?)?.toString() ?? '',
    )?.toLocal();
    if (id.isEmpty || startedAt == null) return null;
    final summary = json['summary'];
    return CallRecord(
      id: id,
      contactName: (json['contactName'] as Object?)?.toString() ?? '',
      phone: (json['phone'] as Object?)?.toString() ?? '',
      role: (json['role'] as Object?)?.toString(),
      timeLabel: timeLabelFor(startedAt),
      dayGroup: dayGroupFor(startedAt),
      duration: (json['duration'] as Object?)?.toString() ?? '00:00',
      direction: CallDirection.values.firstWhere(
        (d) => d.name == json['direction'],
        orElse: () => CallDirection.outgoing,
      ),
      kind: CallKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => CallKind.accessible,
      ),
      accent: _intOrNull(json['accent']) ?? 0,
      languageNote: (json['languageNote'] as Object?)?.toString(),
      startedAt: startedAt,
      endReason: (json['endReason'] as Object?)?.toString(),
      summary: summary is Map
          ? CallSummary(
              outcome: (summary['outcome'] as Object?)?.toString() ?? '',
              facts: [
                for (final f in (summary['facts'] as List?) ?? const [])
                  if (f is Map)
                    (
                      label: (f['label'] as Object?)?.toString() ?? '',
                      value: (f['value'] as Object?)?.toString() ?? '',
                    ),
              ],
            )
          : null,
      transcript: [
        for (final line in (json['transcript'] as List?) ?? const [])
          if (line is Map<String, dynamic>) ?TranscriptLine.fromJson(line),
      ],
    );
  }
}

/// A saved sentence the user can speak with one tap (scope 7).
class QuickPhrase {
  const QuickPhrase({
    required this.id,
    required this.text,
    this.pinned = false,
  });

  final String id;
  final String text;
  final bool pinned;
}

enum AssistantTaskStatus {
  draft,
  scheduled,
  calling,
  onHold,
  needsYou,
  done,
  failed,
}

extension AssistantTaskStatusX on AssistantTaskStatus {
  String get label => switch (this) {
    AssistantTaskStatus.draft => 'Draft',
    AssistantTaskStatus.scheduled => 'Scheduled',
    AssistantTaskStatus.calling => 'Calling now',
    AssistantTaskStatus.onHold => 'On hold',
    AssistantTaskStatus.needsYou => 'Needs you',
    AssistantTaskStatus.done => 'Done',
    AssistantTaskStatus.failed => 'Could not finish',
  };
}

/// A moment where the assistant pauses and asks the user to choose (scope 15).
class AssistantChoice {
  const AssistantChoice({
    required this.question,
    required this.options,
    this.chosen,
  });

  final String question;
  final List<String> options;
  final String? chosen;
}

/// Something the user asked the assistant to do by phone (scope 14-16).
class AssistantTask {
  const AssistantTask({
    required this.id,
    required this.title,
    required this.target,
    required this.phone,
    required this.request,
    required this.status,
    this.details = const [],
    this.whenLabel = 'Now',
    this.accent = 0,
    this.transcript = const [],
    this.choice,
    this.result,
    this.holdMinutes,
    this.autoDecideMinor = true,
    this.inbound = false,
    this.retryMinutes = 0,
    this.attempt = 0,
    this.endReason,
  });

  final String id;

  /// "Book a table at Truffles"
  final String title;

  /// "Truffles, Indiranagar"
  final String target;
  final String phone;

  /// What the user typed or said.
  final String request;
  final AssistantTaskStatus status;

  /// The plan the assistant read back before dialling.
  final List<({String label, String value})> details;
  final String whenLabel;
  final int accent;
  final List<TranscriptLine> transcript;
  final AssistantChoice? choice;
  final CallSummary? result;

  /// Minutes spent waiting through hold music, for "Hold for me".
  final int? holdMinutes;
  final bool autoDecideMinor;

  /// Somebody rang the user's assistant number and it picked up, rather than
  /// a call the user asked for.
  final bool inbound;

  /// How long to wait before ringing again when nobody picks up, is busy, or
  /// the call cannot connect. Zero means do not try again.
  final int retryMinutes;

  /// Which retry this is: 0 for the first try, up to [maxRetries].
  final int attempt;

  /// Why the last attempt never connected: `noAnswer`, `busy` or `failed`.
  final String? endReason;

  /// Retries after the first try, before the request is marked failed.
  static const maxRetries = 3;

  /// The gaps a user can choose between tries, in minutes. 0 is "don't".
  static const retryChoices = [0, 5, 15, 30, 60];

  /// True while a call that did not connect is waiting to be tried again.
  bool get retrying => status == AssistantTaskStatus.scheduled && attempt > 0;

  /// Enough of a task to survive the app closing.
  ///
  /// A call booked for eight o'clock is placed by the PBX whether or not the
  /// app is running, so the app has to still know about it when it comes back —
  /// otherwise the result arrives for a task that no longer exists.
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'next': result?.next ?? '',
    'target': target,
    'phone': phone,
    'request': request,
    'status': status.name,
    'whenLabel': whenLabel,
    'accent': accent,
    'autoDecideMinor': autoDecideMinor,
    'holdMinutes': holdMinutes,
    'retryMinutes': retryMinutes,
    'attempt': attempt,
    if (inbound) 'kind': 'inbound',
    'endReason': ?endReason,
    'details': [
      for (final d in details) {'label': d.label, 'value': d.value},
    ],
    'result': result == null
        ? null
        : {
            'outcome': result!.outcome,
            'facts': [
              for (final f in result!.facts)
                {'label': f.label, 'value': f.value},
            ],
          },
  };

  static AssistantTask? fromJson(Map<String, dynamic> json) {
    final id = (json['id'] as Object?)?.toString() ?? '';
    if (id.isEmpty) return null;

    List<({String label, String value})> pairs(Object? raw) => [
      for (final item in (raw as List?) ?? const [])
        if (item is Map &&
            (item['label'] as Object?)?.toString().isNotEmpty == true)
          (
            label: item['label'].toString(),
            value: (item['value'] as Object?)?.toString() ?? '',
          ),
    ];

    final result = json['result'];
    return AssistantTask(
      id: id,
      title: (json['title'] as Object?)?.toString() ?? 'Call',
      target: (json['target'] as Object?)?.toString() ?? '',
      phone: (json['phone'] as Object?)?.toString() ?? '',
      request: (json['request'] as Object?)?.toString() ?? '',
      status: AssistantTaskStatus.values.firstWhere(
        (s) => s.name == json['status'],
        orElse: () => AssistantTaskStatus.draft,
      ),
      details: pairs(json['details']),
      whenLabel: (json['whenLabel'] as Object?)?.toString() ?? 'Now',
      accent: _intOrNull(json['accent']) ?? 0,
      autoDecideMinor: json['autoDecideMinor'] != false,
      holdMinutes: _intOrNull(json['holdMinutes']),
      // Older inbound documents predate "kind", but always said "Incoming".
      inbound: json['kind'] == 'inbound' || json['whenLabel'] == 'Incoming',
      retryMinutes: _intOrNull(json['retryMinutes']) ?? 0,
      attempt: _intOrNull(json['attempt']) ?? 0,
      endReason: switch ((json['endReason'] as Object?)?.toString()) {
        null || '' => null,
        final reason => reason,
      },
      result: result is Map<String, dynamic>
          ? CallSummary(
              outcome: (result['outcome'] as Object?)?.toString() ?? '',
              facts: pairs(result['facts']),
              next: (json['next'] as Object?)?.toString() ?? '',
            )
          : null,
      // The worker stores each line as "assistant: …" or "them: …", the same
      // shape the live SIP update uses. For a call the assistant answered on
      // its own, this is the only copy — the phone was never on the line.
      // Retention is honoured before it gets here: the worker writes an empty
      // list when the user chose "after the call".
      transcript: [
        for (final item in (json['transcript'] as List?) ?? const [])
          if (item is String && item.contains(':'))
            TranscriptLine(
              speaker: item.startsWith('assistant:') ? 'CallAssist' : 'Them',
              text: item.split(':').skip(1).join(':').trim(),
              fromUser: item.startsWith('assistant:'),
            ),
      ],
    );
  }

  AssistantTask copyWith({
    /// The server mints the id when it accepts the job, so the card on the
    /// phone can be re-keyed to match what the PBX is actually running.
    String? id,
    AssistantTaskStatus? status,
    List<TranscriptLine>? transcript,
    AssistantChoice? choice,
    CallSummary? result,
    int? holdMinutes,
    bool? autoDecideMinor,
    String? whenLabel,
    int? attempt,
    String? endReason,
  }) {
    return AssistantTask(
      id: id ?? this.id,
      title: title,
      target: target,
      phone: phone,
      request: request,
      status: status ?? this.status,
      details: details,
      whenLabel: whenLabel ?? this.whenLabel,
      accent: accent,
      transcript: transcript ?? this.transcript,
      choice: choice ?? this.choice,
      result: result ?? this.result,
      holdMinutes: holdMinutes ?? this.holdMinutes,
      autoDecideMinor: autoDecideMinor ?? this.autoDecideMinor,
      inbound: inbound,
      retryMinutes: retryMinutes,
      attempt: attempt ?? this.attempt,
      endReason: endReason ?? this.endReason,
    );
  }
}

/// How long transcripts are kept (scope 23).
enum TranscriptRetention { afterCall, oneDay, sevenDays, forever }

extension TranscriptRetentionX on TranscriptRetention {
  String get label => switch (this) {
    TranscriptRetention.afterCall => 'Right after the call',
    TranscriptRetention.oneDay => 'After 24 hours',
    TranscriptRetention.sevenDays => 'After 7 days',
    TranscriptRetention.forever => 'Keep until I delete them',
  };
}

/// Formats an amount the Indian way: 4990 becomes 4,990 and 149900 becomes
/// 1,49,900 — last three digits, then groups of two.
String rupees(int amount) {
  final digits = amount.abs().toString();
  if (digits.length <= 3) return '₹$digits';
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '₹${groups.join(',')},$last3';
}

/// Subscription tiers (scope 20).
enum PlanTier { access, assistant }

/// Yearly billing gives two months free, which is the usual store convention.
enum BillingPeriod { monthly, yearly }

extension BillingPeriodX on BillingPeriod {
  String get label => switch (this) {
    BillingPeriod.monthly => 'Monthly',
    BillingPeriod.yearly => 'Yearly',
  };

  String get suffix => switch (this) {
    BillingPeriod.monthly => '/month',
    BillingPeriod.yearly => '/year',
  };
}

extension PlanTierX on PlanTier {
  /// Human-readable plan name. Deliberately NOT called `name` — that collides
  /// with the built-in `Enum.name`, and the collision silently serialised the
  /// display label instead of the enum value.
  String get label => switch (this) {
    PlanTier.access => 'CallAssist Access',
    PlanTier.assistant => 'Assistant',
  };

  String get pitch => switch (this) {
    PlanTier.access => 'Accessible calling, free for the people who need it',
    PlanTier.assistant => 'For everyday calls you would rather not make',
  };

  /// Rupees per month. Placeholder figures — real prices come from the store.
  int get monthlyRupees => switch (this) {
    PlanTier.access => 0,
    PlanTier.assistant => 650,
  };

  /// Ten months for twelve.
  int get yearlyRupees => monthlyRupees * 10;

  int rupeesFor(BillingPeriod period) => switch (period) {
    BillingPeriod.monthly => monthlyRupees,
    BillingPeriod.yearly => yearlyRupees,
  };

  String priceLabel(BillingPeriod period) =>
      this == PlanTier.access ? 'Free' : rupees(rupeesFor(period));

  /// What a yearly plan works out to per month.
  String get yearlyPerMonth => rupees((yearlyRupees / 12).round());

  String get price => this == PlanTier.access ? 'Free' : rupees(monthlyRupees);

  /// Assistant minutes included each month.
  String get minutes => switch (this) {
    PlanTier.access => 'Unlimited accessible calling',
    PlanTier.assistant => '120 assistant minutes',
  };
}

/// Percentage saved by paying yearly, for the billing toggle.
int get yearlySavingPercent {
  const tier = PlanTier.assistant;
  final yearlyIfMonthly = tier.monthlyRupees * 12;
  return (100 * (yearlyIfMonthly - tier.yearlyRupees) / yearlyIfMonthly)
      .round();
}
