/// The languages CallCentral can listen in, read out and translate between.
///
/// Adding a language is one entry in [kLanguages] — nothing else in the app
/// hardcodes a language list.
library;

enum LanguageSupport {
  /// Live captions, speech and translation are all solid.
  full,

  /// Usable, but quality varies. The UI says so rather than hiding it.
  preview,
}

class AppLanguage {
  const AppLanguage({
    required this.code,
    required this.name,
    required this.nativeName,
    required this.sample,
    this.support = LanguageSupport.full,
  });

  /// BCP-47 / ISO-639-1 code.
  final String code;

  /// English name, for people setting up in English.
  final String name;

  /// The name written in its own script — always shown alongside [name].
  final String nativeName;

  /// A short greeting used to preview captions during onboarding.
  final String sample;

  final LanguageSupport support;

  bool get isPreview => support == LanguageSupport.preview;
}

/// Ordered roughly by how many people in India would pick them first.
const List<AppLanguage> kLanguages = [
  AppLanguage(
    code: 'en',
    name: 'English',
    nativeName: 'English',
    sample: 'Hello, I am outside the building.',
  ),
  AppLanguage(
    code: 'hi',
    name: 'Hindi',
    nativeName: 'हिन्दी',
    sample: 'नमस्ते, मैं इमारत के बाहर हूँ।',
  ),
  AppLanguage(
    code: 'bn',
    name: 'Bengali',
    nativeName: 'বাংলা',
    sample: 'নমস্কার, আমি ভবনের বাইরে আছি।',
  ),
  AppLanguage(
    code: 'mr',
    name: 'Marathi',
    nativeName: 'मराठी',
    sample: 'नमस्कार, मी इमारतीच्या बाहेर आहे.',
  ),
  AppLanguage(
    code: 'te',
    name: 'Telugu',
    nativeName: 'తెలుగు',
    sample: 'నమస్కారం, నేను భవనం బయట ఉన్నాను.',
  ),
  AppLanguage(
    code: 'ta',
    name: 'Tamil',
    nativeName: 'தமிழ்',
    sample: 'வணக்கம், நான் கட்டிடத்திற்கு வெளியே இருக்கிறேன்.',
  ),
  AppLanguage(
    code: 'gu',
    name: 'Gujarati',
    nativeName: 'ગુજરાતી',
    sample: 'નમસ્તે, હું ઇમારતની બહાર છું.',
  ),
  AppLanguage(
    code: 'kn',
    name: 'Kannada',
    nativeName: 'ಕನ್ನಡ',
    sample: 'ನಮಸ್ಕಾರ, ನಾನು ಕಟ್ಟಡದ ಹೊರಗಿದ್ದೇನೆ.',
  ),
  AppLanguage(
    code: 'ml',
    name: 'Malayalam',
    nativeName: 'മലയാളം',
    sample: 'നമസ്കാരം, ഞാൻ കെട്ടിടത്തിന് പുറത്താണ്.',
  ),
  AppLanguage(
    code: 'pa',
    name: 'Punjabi',
    nativeName: 'ਪੰਜਾਬੀ',
    sample: 'ਸਤ ਸ੍ਰੀ ਅਕਾਲ, ਮੈਂ ਇਮਾਰਤ ਦੇ ਬਾਹਰ ਹਾਂ।',
  ),
  AppLanguage(
    code: 'ur',
    name: 'Urdu',
    nativeName: 'اردو',
    sample: 'السلام علیکم، میں عمارت کے باہر ہوں۔',
  ),
  AppLanguage(
    code: 'or',
    name: 'Odia',
    nativeName: 'ଓଡ଼ିଆ',
    sample: 'ନମସ୍କାର, ମୁଁ ଅଟ୍ଟାଳିକା ବାହାରେ ଅଛି।',
    support: LanguageSupport.preview,
  ),
  AppLanguage(
    code: 'as',
    name: 'Assamese',
    nativeName: 'অসমীয়া',
    sample: 'নমস্কাৰ, মই অট্টালিকাৰ বাহিৰত আছোঁ।',
    support: LanguageSupport.preview,
  ),
  AppLanguage(
    code: 'ne',
    name: 'Nepali',
    nativeName: 'नेपाली',
    sample: 'नमस्ते, म भवनको बाहिर छु।',
    support: LanguageSupport.preview,
  ),
  AppLanguage(
    code: 'sd',
    name: 'Sindhi',
    nativeName: 'سنڌي',
    sample: 'السلام عليڪم، مان عمارت کان ٻاهر آهيان.',
    support: LanguageSupport.preview,
  ),
  AppLanguage(
    code: 'sa',
    name: 'Sanskrit',
    nativeName: 'संस्कृतम्',
    sample: 'नमस्ते, अहं भवनात् बहिः अस्मि।',
    support: LanguageSupport.preview,
  ),
];

final Map<String, AppLanguage> _byCode = {
  for (final language in kLanguages) language.code: language,
};

AppLanguage languageOf(String code) => _byCode[code] ?? kLanguages.first;

String languageName(String code) => languageOf(code).name;

String languageNative(String code) => languageOf(code).nativeName;

/// Languages that are ready for a first-class experience, listed first.
List<AppLanguage> get stableLanguages =>
    kLanguages.where((l) => !l.isPreview).toList();
