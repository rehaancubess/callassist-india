import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

/// Everything about a session that should survive closing the app.
///
/// Call transcripts are kept here and nowhere else, so they are pruned against
/// the retention setting (scope 23) every time the session is restored.
class SessionStore {
  SessionStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<SessionStore> open() async =>
      SessionStore(await SharedPreferences.getInstance());

  static const _kRetention = 'privacy.retention';
  TranscriptRetention get retention => _enum(
    TranscriptRetention.values,
    _kRetention,
    TranscriptRetention.sevenDays,
  );
  Future<void> saveRetention(TranscriptRetention value) =>
      _prefs.setString(_kRetention, value.name);

  static const _kSignedIn = 'session.signedIn';
  static const _kOnboarded = 'session.onboarded';
  static const _kPhone = 'session.phone';
  static const _kName = 'session.name';
  static const _kTasks = 'assistant.tasks';
  static const _kLine = 'sip.extension';
  static const _kContacts = 'contacts';
  static const _kCalls = 'calls';
  static const _kPath = 'session.path';
  static const _kPlan = 'session.plan';
  static const _kSkills = 'profile.skills';
  static const _kReadingLanguage = 'profile.readingLanguage';
  static const _kTheirLanguages = 'profile.theirLanguages';
  static const _kVoice = 'profile.voice';
  static const _kCallMode = 'profile.callMode';
  static const _kCaptionScale = 'display.captionScale';
  static const _kHighContrast = 'display.highContrast';
  static const _kReduceMotion = 'display.reduceMotion';
  static const _kHaptics = 'display.haptics';
  static const _kThemeIndex = 'display.themeMode';

  bool get signedIn => _prefs.getBool(_kSignedIn) ?? false;
  bool get onboarded => _prefs.getBool(_kOnboarded) ?? false;
  String get phone => _prefs.getString(_kPhone) ?? '';
  String? get name => _prefs.getString(_kName);
  String get readingLanguage => _prefs.getString(_kReadingLanguage) ?? 'en';
  Set<String> get theirLanguages =>
      (_prefs.getStringList(_kTheirLanguages) ?? const ['hi', 'kn']).toSet();

  UserPath get path => _enum(UserPath.values, _kPath, UserPath.access);

  /// The saved plan, with the retired Assistant Plus tier read as Assistant.
  ///
  /// [_enum] falls back to its default for a name it does not recognise, which
  /// for a plan means a paying customer opening the app to "free" until
  /// RevenueCat answers. Mapping the old name keeps that moment honest.
  PlanTier get plan => _prefs.getString(_kPlan) == 'assistantPlus'
      ? PlanTier.assistant
      : _enum(PlanTier.values, _kPlan, PlanTier.access);
  SpeakingVoice get voice =>
      _enum(SpeakingVoice.values, _kVoice, SpeakingVoice.warmFemale);
  CallMode get callMode =>
      _enum(CallMode.values, _kCallMode, CallMode.readAndType);

  Set<CommunicationSkill> get skills {
    final saved = _prefs.getStringList(_kSkills);
    if (saved == null) {
      return {CommunicationSkill.usesCaptions, CommunicationSkill.types};
    }
    return saved
        .map(
          (name) => CommunicationSkill.values
              .where((v) => v.name == name)
              .firstOrNull,
        )
        .nonNulls
        .toSet();
  }

  double get captionScale => _prefs.getDouble(_kCaptionScale) ?? 1.0;
  bool get highContrast => _prefs.getBool(_kHighContrast) ?? false;
  bool get reduceMotion => _prefs.getBool(_kReduceMotion) ?? false;
  bool get haptics => _prefs.getBool(_kHaptics) ?? true;
  int get themeIndex => _prefs.getInt(_kThemeIndex) ?? 0;

  /// Reads an enum back by name, so reordering the enum cannot silently change
  /// what a stored value means.
  T _enum<T extends Enum>(List<T> values, String key, T fallback) {
    final saved = _prefs.getString(key);
    if (saved == null) return fallback;
    for (final value in values) {
      if (value.name == saved) return value;
    }
    return fallback;
  }

  Future<void> saveSession({
    required bool signedIn,
    required bool onboarded,
    required String phone,
    required String name,
    required UserPath path,
    required PlanTier plan,
  }) async {
    await _prefs.setBool(_kSignedIn, signedIn);
    await _prefs.setBool(_kOnboarded, onboarded);
    await _prefs.setString(_kPhone, phone);
    await _prefs.setString(_kName, name);
    await _prefs.setString(_kPath, path.name);
    await _prefs.setString(_kPlan, plan.name);
  }

  Future<void> saveProfile({
    required Set<CommunicationSkill> skills,
    required String readingLanguage,
    required Set<String> theirLanguages,
    required SpeakingVoice voice,
    required CallMode callMode,
  }) async {
    await _prefs.setStringList(
      _kSkills,
      skills.map((s) => s.name).toList(growable: false),
    );
    await _prefs.setString(_kReadingLanguage, readingLanguage);
    await _prefs.setStringList(_kTheirLanguages, theirLanguages.toList());
    await _prefs.setString(_kVoice, voice.name);
    await _prefs.setString(_kCallMode, callMode.name);
  }

  /// The SIP extension this user was given. Kept so the app can register
  /// before Firebase has answered, and so it still works offline.
  String? get line => _prefs.getString(_kLine);

  Future<void> saveLine(String extension) =>
      _prefs.setString(_kLine, extension);

  /// The user's own contacts, as JSON. Kept locally as well as in the cloud so
  /// the app can place a call with no network and nothing to wait for.
  List<String> get contacts => _prefs.getStringList(_kContacts) ?? const [];

  Future<void> saveContacts(List<String> encoded) =>
      _prefs.setStringList(_kContacts, encoded);

  /// Call history, as JSON, newest first.
  List<String> get calls => _prefs.getStringList(_kCalls) ?? const [];

  Future<void> saveCalls(List<String> encoded) =>
      _prefs.setStringList(_kCalls, encoded);

  /// Assistant jobs, as JSON. Kept because the PBX places a scheduled call
  /// whether or not the app is running, and its result has to land somewhere.
  List<String> get tasks => _prefs.getStringList(_kTasks) ?? const [];

  Future<void> saveTasks(List<String> encoded) =>
      _prefs.setStringList(_kTasks, encoded);

  Future<void> saveDisplay({
    required double captionScale,
    required bool highContrast,
    required bool reduceMotion,
    required bool haptics,
    required int themeIndex,
  }) async {
    await _prefs.setDouble(_kCaptionScale, captionScale);
    await _prefs.setBool(_kHighContrast, highContrast);
    await _prefs.setBool(_kReduceMotion, reduceMotion);
    await _prefs.setBool(_kHaptics, haptics);
    await _prefs.setInt(_kThemeIndex, themeIndex);
  }

  /// Wipes the account and profile. Display preferences are kept on purpose —
  /// someone who needs 160% captions still needs them at the sign-in screen.
  Future<void> clearSession() async {
    for (final key in [
      _kRetention,
      _kSignedIn,
      _kOnboarded,
      _kPhone,
      _kName,
      _kPath,
      _kPlan,
      _kSkills,
      _kReadingLanguage,
      _kTheirLanguages,
      _kVoice,
      _kCallMode,
      // Both belong to whoever just signed out. A line left behind registers
      // the next person as them; tasks left behind show the next person their
      // call history.
      _kLine,
      _kTasks,
      _kContacts,
      _kCalls,
    ]) {
      await _prefs.remove(key);
    }
  }
}
