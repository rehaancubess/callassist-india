import 'package:flutter/material.dart';

/// The app's typeface. Rounded and friendly rather than the system grotesque.
const kAppFontFamily = 'Nunito';

/// Nunito ships as a variable font, so weight is an axis rather than a set of
/// separate files. It has to be set here as well as in [TextStyle.fontWeight]
/// or every style renders at regular.
List<FontVariation> appFontWeight(FontWeight weight) => [
  FontVariation('wght', weight.value.toDouble()),
];

/// CallCentral's design language.
///
/// Warm, rounded and human — deliberately not enterprise telephony blue,
/// not clinical accessibility grey, not futuristic AI purple.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.canvas,
    required this.canvasAlt,
    required this.surface,
    required this.surfaceSoft,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.outline,
    required this.brand,
    required this.onBrand,
    required this.brandSoft,
    required this.talk,
    required this.talkSoft,
    required this.assist,
    required this.assistSoft,
    required this.urgent,
    required this.urgentSoft,
    required this.sun,
    required this.sunSoft,
    required this.shadow,
  });

  /// Page background.
  final Color canvas;

  /// A warmer band used behind hero sections.
  final Color canvasAlt;

  /// Card background.
  final Color surface;

  /// Recessed areas inside a card — input wells, muted rows.
  final Color surfaceSoft;

  final Color ink;
  final Color inkSoft;
  final Color inkFaint;
  final Color outline;

  /// Identity and primary actions.
  final Color brand;
  final Color onBrand;
  final Color brandSoft;

  /// Anything to do with a live call or a person speaking.
  final Color talk;
  final Color talkSoft;

  /// The paid assistant.
  final Color assist;
  final Color assistSoft;

  /// Emergency.
  final Color urgent;
  final Color urgentSoft;

  /// Highlights, streaks, gentle emphasis.
  final Color sun;
  final Color sunSoft;

  final Color shadow;

  /// Cove's colours.
  ///
  /// Sage, cream and a single warm orange. The mascot is the palette rather
  /// than a decoration painted on top of one: the body is [brand], the flap's
  /// accent is [assist], and the check it gives you when a job is done is
  /// [talk]. Function still decides colour — calling is green, the assistant is
  /// orange, emergency is red — so a colour always means the same thing.
  static const light = AppPalette(
    canvas: Color(0xFFF5F4EC),
    canvasAlt: Color(0xFFEBEDE1),
    surface: Color(0xFFFFFFFF),
    surfaceSoft: Color(0xFFF0F1E6),
    ink: Color(0xFF1C2A20),
    inkSoft: Color(0xFF55655A),
    inkFaint: Color(0xFF5C6C60),
    outline: Color(0xFFDFE4D7),
    brand: Color(0xFF2F5D3F),
    onBrand: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFE2EDE2),
    talk: Color(0xFF2F6A43),
    talkSoft: Color(0xFFE1EFE3),
    assist: Color(0xFF9A521F),
    assistSoft: Color(0xFFFBE9DA),
    urgent: Color(0xFFC0503A),
    urgentSoft: Color(0xFFF9E3DC),
    sun: Color(0xFF8B5B16),
    sunSoft: Color(0xFFFBF0DA),
    shadow: Color(0x141C2A20),
  );

  /// The same colours after dark, lifted enough to hold contrast.
  ///
  /// Not a tinted inversion: sage goes lighter and slightly cooler so it stays
  /// legible on a near-black page, and the accent warms rather than glows.
  static const dark = AppPalette(
    canvas: Color(0xFF0D1611),
    canvasAlt: Color(0xFF14211A),
    surface: Color(0xFF1B2A21),
    surfaceSoft: Color(0xFF24352B),
    ink: Color(0xFFE9F0E4),
    inkSoft: Color(0xFFA7B8A6),
    inkFaint: Color(0xFF93A492),
    outline: Color(0xFF2C3E32),
    brand: Color(0xFFA9CDA3),
    onBrand: Color(0xFF102418),
    brandSoft: Color(0xFF27392B),
    talk: Color(0xFF9BD09A),
    talkSoft: Color(0xFF22361F),
    assist: Color(0xFFF2AC7D),
    assistSoft: Color(0xFF3C2A1E),
    urgent: Color(0xFFE8846C),
    urgentSoft: Color(0xFF40241D),
    sun: Color(0xFFF0C67E),
    sunSoft: Color(0xFF3A2E1B),
    shadow: Color(0x73000000),
  );

  @override
  AppPalette copyWith({
    Color? canvas,
    Color? canvasAlt,
    Color? surface,
    Color? surfaceSoft,
    Color? ink,
    Color? inkSoft,
    Color? inkFaint,
    Color? outline,
    Color? brand,
    Color? onBrand,
    Color? brandSoft,
    Color? talk,
    Color? talkSoft,
    Color? assist,
    Color? assistSoft,
    Color? urgent,
    Color? urgentSoft,
    Color? sun,
    Color? sunSoft,
    Color? shadow,
  }) {
    return AppPalette(
      canvas: canvas ?? this.canvas,
      canvasAlt: canvasAlt ?? this.canvasAlt,
      surface: surface ?? this.surface,
      surfaceSoft: surfaceSoft ?? this.surfaceSoft,
      ink: ink ?? this.ink,
      inkSoft: inkSoft ?? this.inkSoft,
      inkFaint: inkFaint ?? this.inkFaint,
      outline: outline ?? this.outline,
      brand: brand ?? this.brand,
      onBrand: onBrand ?? this.onBrand,
      brandSoft: brandSoft ?? this.brandSoft,
      talk: talk ?? this.talk,
      talkSoft: talkSoft ?? this.talkSoft,
      assist: assist ?? this.assist,
      assistSoft: assistSoft ?? this.assistSoft,
      urgent: urgent ?? this.urgent,
      urgentSoft: urgentSoft ?? this.urgentSoft,
      sun: sun ?? this.sun,
      sunSoft: sunSoft ?? this.sunSoft,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      canvas: c(canvas, other.canvas),
      canvasAlt: c(canvasAlt, other.canvasAlt),
      surface: c(surface, other.surface),
      surfaceSoft: c(surfaceSoft, other.surfaceSoft),
      ink: c(ink, other.ink),
      inkSoft: c(inkSoft, other.inkSoft),
      inkFaint: c(inkFaint, other.inkFaint),
      outline: c(outline, other.outline),
      brand: c(brand, other.brand),
      onBrand: c(onBrand, other.onBrand),
      brandSoft: c(brandSoft, other.brandSoft),
      talk: c(talk, other.talk),
      talkSoft: c(talkSoft, other.talkSoft),
      assist: c(assist, other.assist),
      assistSoft: c(assistSoft, other.assistSoft),
      urgent: c(urgent, other.urgent),
      urgentSoft: c(urgentSoft, other.urgentSoft),
      sun: c(sun, other.sun),
      sunSoft: c(sunSoft, other.sunSoft),
      shadow: c(shadow, other.shadow),
    );
  }
}

/// Corner radii. Everything in CallCentral is generously rounded.
abstract final class AppRadius {
  static const chip = 999.0;
  static const button = 999.0;
  static const field = 20.0;
  static const card = 26.0;
  static const hero = 32.0;
  static const sheet = 34.0;
}

abstract final class AppGap {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 22.0;
  static const xxl = 30.0;
}

abstract final class AppMotion {
  static const quick = Duration(milliseconds: 180);
  static const base = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 460);
  static const curve = Curves.easeOutCubic;
}

TextTheme _textTheme(AppPalette p) {
  TextStyle s(
    double size,
    FontWeight weight, {
    double height = 1.3,
    double spacing = 0,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: kAppFontFamily,
      fontSize: size,
      fontWeight: weight,
      fontVariations: appFontWeight(weight),
      height: height,
      letterSpacing: spacing,
      color: color ?? p.ink,
    );
  }

  return TextTheme(
    displayLarge: s(40, FontWeight.w800, height: 1.12, spacing: -1.0),
    displayMedium: s(34, FontWeight.w800, height: 1.15, spacing: -0.8),
    displaySmall: s(29, FontWeight.w700, height: 1.2, spacing: -0.5),
    headlineMedium: s(24, FontWeight.w700, height: 1.25, spacing: -0.3),
    headlineSmall: s(21, FontWeight.w700, height: 1.3, spacing: -0.2),
    titleLarge: s(18, FontWeight.w700, height: 1.35),
    titleMedium: s(16, FontWeight.w600, height: 1.4),
    titleSmall: s(14, FontWeight.w600, height: 1.4),
    bodyLarge: s(17, FontWeight.w500, height: 1.5),
    bodyMedium: s(15, FontWeight.w500, height: 1.5, color: p.inkSoft),
    bodySmall: s(13, FontWeight.w500, height: 1.45, color: p.inkSoft),
    labelLarge: s(16, FontWeight.w700, height: 1.2),
    labelMedium: s(13, FontWeight.w700, height: 1.2, spacing: 0.1),
    labelSmall: s(11.5, FontWeight.w700, height: 1.2, spacing: 0.4),
  );
}

ThemeData buildAppTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
  final text = _textTheme(p);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: kAppFontFamily,
    scaffoldBackgroundColor: p.canvas,
    canvasColor: p.canvas,
    extensions: [p],
    textTheme: text,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: p.brand,
      onPrimary: p.onBrand,
      primaryContainer: p.brandSoft,
      onPrimaryContainer: p.ink,
      secondary: p.assist,
      onSecondary: Colors.white,
      secondaryContainer: p.assistSoft,
      onSecondaryContainer: p.ink,
      tertiary: p.talk,
      onTertiary: Colors.white,
      tertiaryContainer: p.talkSoft,
      onTertiaryContainer: p.ink,
      error: p.urgent,
      onError: Colors.white,
      errorContainer: p.urgentSoft,
      onErrorContainer: p.ink,
      surface: p.surface,
      onSurface: p.ink,
      onSurfaceVariant: p.inkSoft,
      outline: p.outline,
      outlineVariant: p.outline,
      shadow: p.shadow,
      scrim: Colors.black54,
      inverseSurface: p.ink,
      onInverseSurface: p.canvas,
      inversePrimary: p.brandSoft,
    ),
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: text.headlineSmall,
      iconTheme: IconThemeData(color: p.ink, size: 26),
    ),
    dividerTheme: DividerThemeData(color: p.outline, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: p.ink, size: 24),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.brand,
        foregroundColor: p.onBrand,
        minimumSize: const Size.fromHeight(58),
        padding: const EdgeInsets.symmetric(horizontal: 26),
        textStyle: text.labelLarge,
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        minimumSize: const Size.fromHeight(56),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        textStyle: text.labelLarge,
        side: BorderSide(color: p.outline, width: 1.5),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.brand,
        textStyle: text.labelLarge,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surfaceSoft,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      hintStyle: text.bodyLarge?.copyWith(color: p.inkFaint),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: p.outline, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
        borderSide: BorderSide(color: p.brand, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.ink,
      contentTextStyle: text.titleSmall?.copyWith(color: p.canvas),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.field),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      showDragHandle: true,
      dragHandleColor: p.outline,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.hero),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.brandSoft,
      elevation: 0,
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => text.labelMedium?.copyWith(
          color: states.contains(WidgetState.selected) ? p.brand : p.inkSoft,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 25,
          color: states.contains(WidgetState.selected) ? p.brand : p.inkSoft,
        ),
      ),
    ),
  );
}

extension AppThemeContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;

  TextTheme get type => Theme.of(this).textTheme;

  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

/// Preserve the phone's accessibility scaling, including nonlinear scaling,
/// while applying the reader's additional in-app preference.
class ReadingTextScaler extends TextScaler {
  const ReadingTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;
  @override
  double get textScaleFactor => scale(14) / 14;
}
