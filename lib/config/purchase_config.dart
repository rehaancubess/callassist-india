import 'package:flutter/foundation.dart';

/// Build-time RevenueCat configuration.
///
/// Platform-specific public SDK keys are the fallbacks for normal builds.
/// A `--dart-define` can still override it for development or testing.
class PurchaseConfig {
  PurchaseConfig._();

  static const appleApiKey = String.fromEnvironment(
    'REVENUECAT_IOS_API_KEY',
    defaultValue: 'appl_XPXFarjSmrZLntkdgeCIGXumXqP',
  );
  static const googleApiKey = String.fromEnvironment(
    'REVENUECAT_ANDROID_API_KEY',
    defaultValue: 'goog_fRWfHueujoFekkGqxBMIQsgrQCu',
  );

  static String get apiKey => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => appleApiKey,
    TargetPlatform.android => googleApiKey,
    _ => '',
  };

  /// Whether the compiled-in key is a RevenueCat Test Store key.
  ///
  /// Test Store is how purchases are exercised during development: it serves
  /// its own products, so no App Store Connect entry, sandbox Apple Account
  /// or StoreKit configuration file is involved. The key is passed at build
  /// time, which is exactly why it is easy to leave behind:
  ///
  ///     flutter run --dart-define=REVENUECAT_IOS_API_KEY=test_...
  static bool get usingTestStore => apiKey.startsWith('test_');

  /// True when this build would take real money with a test key.
  ///
  /// A Test Store key in a release build does not fail loudly on its own — it
  /// keeps working, against products nobody can be charged for, so every
  /// subscription silently stops being real. Worth one check at startup.
  static bool get testStoreWouldShip => kReleaseMode && usingTestStore;
}
