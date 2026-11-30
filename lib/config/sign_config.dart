/// Where sign recognition happens.
///
/// The recogniser is a hosted object-detection model that names the sign in a
/// single frame. The model is named here rather than bundled because it will be
/// retrained often — ISL vocabulary is the part of this feature that grows.
///
/// There is deliberately no default API key. The reference model this is
/// modelled on, `isl-actions`, belongs to the Ishaara project and its key is
/// published in their repository; billing someone else's account is not a
/// dependency to ship on. Fork the model into your own Roboflow workspace and
/// pass your own key:
///
///     flutter run --dart-define=ROBOFLOW_KEY=rf_your_own_key
///
/// Without a key the app falls back to a scripted demo, so sign mode still
/// demonstrates the flow rather than showing an error.
library;

class SignConfig {
  const SignConfig._();

  static const String model = String.fromEnvironment(
    'ROBOFLOW_MODEL',
    defaultValue: 'isl-actions',
  );

  static const int version = int.fromEnvironment(
    'ROBOFLOW_VERSION',
    defaultValue: 3,
  );

  static const String apiKey = String.fromEnvironment('ROBOFLOW_KEY');

  /// Below this the guess is treated as no sign at all. Set low on purpose:
  /// [GlossBuilder] needs several frames to agree before it accepts a word, so
  /// it can afford weak individual frames and is the better place to be strict.
  static const double minimumConfidence = 0.35;

  /// How often frames are sent. Fast enough to catch a sign held for half a
  /// second, slow enough to stay usable on mobile data.
  static const Duration frameInterval = Duration(milliseconds: 220);

  static bool get configured => apiKey.isNotEmpty;

  static Uri get endpoint =>
      Uri.parse('https://detect.roboflow.com/$model/$version?api_key=$apiKey');

  /// The endpoint without the key, for showing in diagnostics.
  static String get describe => 'detect.roboflow.com/$model/$version';
}
