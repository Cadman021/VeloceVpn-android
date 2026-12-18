import 'package:material_ui/material_ui.dart';

/// Veloce Carbon design tokens.
///
/// Dark-first palette from `veloce_vpn_design_system.md`: deep carbon
/// graphite surfaces with 1px hairline borders, coral-red for primary actions,
/// warm amber-sand for optimal routing / speed and emerald-mint reserved for an
/// active encrypted tunnel.
class AppColors {
  // Surfaces
  final Color bg, surface, surfaceContainerLow, surfaceContainer,
      surfaceContainerHigh, surfaceContainerHighest, surfaceContainerLowest,
      surfaceVariant;
  // Content
  final Color text, textSecondary, textMuted, outline, border;
  // Brand + semantics
  final Color primary, onPrimary, primaryContainer, onPrimaryContainer,
      secondary, onSecondary, secondaryContainer, onSecondaryContainer,
      tertiary, onTertiary, tertiaryContainer, onTertiaryContainer,
      error, onError, errorContainer, onErrorContainer;

  const AppColors({
    required this.bg,
    required this.surface,
    required this.surfaceContainerLow,
    required this.surfaceContainer,
    required this.surfaceContainerHigh,
    required this.surfaceContainerHighest,
    required this.surfaceContainerLowest,
    required this.surfaceVariant,
    required this.text,
    required this.textSecondary,
    required this.textMuted,
    required this.outline,
    required this.border,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondary,
    required this.onSecondary,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.tertiary,
    required this.onTertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.onErrorContainer,
  });

  /// Dark tokens (`class="dark"` in the design files).
  static const dark = AppColors(
    bg: Color(0xFF121315),
    surface: Color(0xFF121315),
    surfaceContainerLowest: Color(0xFF0D0E10),
    surfaceContainerLow: Color(0xFF1B1C1E),
    surfaceContainer: Color(0xFF1F2022),
    surfaceContainerHigh: Color(0xFF292A2C),
    surfaceContainerHighest: Color(0xFF343537),
    surfaceVariant: Color(0xFF303032),
    text: Color(0xFFE3E2E4),
    textSecondary: Color(0xFFABABAD),
    textMuted: Color(0xFF919093),
    outline: Color(0xFF919093),
    border: Color(0xFF303032),
    primary: Color(0xFFFFB2B7),
    onPrimary: Color(0xFF67001B),
    primaryContainer: Color(0xFFFF516A),
    onPrimaryContainer: Color(0xFF45000F),
    secondary: Color(0xFFFFB783),
    onSecondary: Color(0xFF4F2500),
    secondaryContainer: Color(0xFFD97722),
    onSecondaryContainer: Color(0xFF0D0300),
    tertiary: Color(0xFF64DCA0),
    onTertiary: Color(0xFF003822),
    tertiaryContainer: Color(0xFF1FA46D),
    onTertiaryContainer: Color(0xFF002414),
    error: Color(0xFFFFB4AB),
    onError: Color(0xFF690005),
    errorContainer: Color(0xFF93000A),
    onErrorContainer: Color(0xFFFFDAD6),
  );

  /// Light tokens. The light screens use `surface-container-lowest` (white)
  /// for cards and `surface` for the page, `primary` for coral accents.
  static const light = AppColors(
    bg: Color(0xFFFAF9FB),
    surface: Color(0xFFFAF9FB),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF5F3F6),
    surfaceContainer: Color(0xFFEFEDF0),
    surfaceContainerHigh: Color(0xFFE9E7EA),
    surfaceContainerHighest: Color(0xFFE3E2E4),
    surfaceVariant: Color(0xFFFFDADB),
    text: Color(0xFF1B1C1E),
    textSecondary: Color(0xFF5B4041),
    textMuted: Color(0xFF8F6F71),
    outline: Color(0xFF8F6F71),
    border: Color(0xFFE3BDBF),
    primary: Color(0xFFB90538),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFDC2C4F),
    onPrimaryContainer: Color(0xFFFFFBFF),
    secondary: Color(0xFF944A00),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFFD933D),
    onSecondaryContainer: Color(0xFF693300),
    tertiary: Color(0xFF006A43),
    onTertiary: Color(0xFFFFFFFF),
    tertiaryContainer: Color(0xFF008656),
    onTertiaryContainer: Color(0xFFF6FFF6),
    error: Color(0xFFBA1A1A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFFDAD6),
    onErrorContainer: Color(0xFF93000A),
  );

  bool get isDark => identical(this, dark) || bg == dark.bg;

  /// Text color for a filled `surfaceContainerHigh` icon tile (legacy `bgElevated2`).
  Color get chip => surfaceContainerHigh;

  // ── Legacy aliases kept so feature code can stay readable ──────────────
  Color get bgElevated => surfaceContainerLow;
  Color get accent => primary;
  Color get danger => error;
  Color get success => tertiary;
  Color get warning => secondary;

  /// Text that sits on a filled [primaryContainer] button/icon.
  Color get onAccent => isDark ? onPrimaryContainer : onPrimary;

  /// Card background: `surface-container-lowest` in light, `surface-container-low` in dark.
  Color get card => surfaceContainerLow;

  /// Nested inset (accordion bodies, inputs on cards).
  Color get cardInset => isDark ? surfaceContainerLowest : surfaceContainerLowest;
}

/// Typography roles. Outfit for headings, Geist for UI copy, Geist Mono for
/// telemetry. Falling back to the platform font keeps Persian/CJK readable.
class AppText {
  static const display = 'Outfit';
  static const body = 'Geist';
  static const mono = 'Geist Mono';

  static TextStyle displayMd(Color c, {bool mobile = false}) => TextStyle(
        fontFamily: display,
        fontSize: mobile ? 28 : 36,
        fontWeight: FontWeight.w700,
        height: mobile ? 34 / 28 : 40 / 36,
        letterSpacing: mobile ? -0.25 : -0.5,
        color: c,
      );

  static TextStyle headlineLg(Color c) => TextStyle(
        fontFamily: display,
        fontSize: 24,
        fontWeight: FontWeight.w600,
        height: 30 / 24,
        letterSpacing: -0.25,
        color: c,
      );

  static TextStyle headlineMd(Color c) => TextStyle(
        fontFamily: display,
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 26 / 20,
        letterSpacing: -0.15,
        color: c,
      );

  static TextStyle titleMd(Color c) => TextStyle(
        fontFamily: display,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 22 / 16,
        color: c,
      );

  static TextStyle bodyMd(Color c) => TextStyle(
        fontFamily: body,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 20 / 14,
        color: c,
      );

  static TextStyle bodySm(Color c) => TextStyle(
        fontFamily: body,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 16 / 12,
        letterSpacing: 0.1,
        color: c,
      );

  static TextStyle labelLg(Color c) => TextStyle(
        fontFamily: body,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 18 / 14,
        letterSpacing: 0.1,
        color: c,
      );

  static TextStyle labelSm(Color c) => TextStyle(
        fontFamily: body,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 14 / 11,
        letterSpacing: 0.3,
        color: c,
      );

  static TextStyle monoMd(Color c) => TextStyle(
        fontFamily: mono,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 18 / 13,
        color: c,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle monoSm(Color c) => TextStyle(
        fontFamily: mono,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 14 / 11,
        letterSpacing: 0.2,
        color: c,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
}

/// Shape + spacing + motion tokens.
class AppRadii {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const full = 999.0;
}

/// Look up the design tokens from the ambient [ThemeData] brightness.
AppColors appColorsOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? AppColors.dark : AppColors.light;

ThemeData buildAppTheme(AppColors c, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.primary,
    onPrimary: c.onPrimary,
    primaryContainer: c.primaryContainer,
    onPrimaryContainer: c.onPrimaryContainer,
    secondary: c.secondary,
    onSecondary: c.onSecondary,
    secondaryContainer: c.secondaryContainer,
    onSecondaryContainer: c.onSecondaryContainer,
    tertiary: c.tertiary,
    onTertiary: c.onTertiary,
    tertiaryContainer: c.tertiaryContainer,
    onTertiaryContainer: c.onTertiaryContainer,
    error: c.error,
    onError: c.onError,
    errorContainer: c.errorContainer,
    onErrorContainer: c.onErrorContainer,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.textSecondary,
    outline: c.outline,
    outlineVariant: c.border,
    surfaceContainerLowest: c.surfaceContainerLowest,
    surfaceContainerLow: c.surfaceContainerLow,
    surfaceContainer: c.surfaceContainer,
    surfaceContainerHigh: c.surfaceContainerHigh,
    surfaceContainerHighest: c.surfaceContainerHighest,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bg,
    colorScheme: scheme,
    fontFamily: AppText.body,
  );
  return base.copyWith(
    textTheme: base.textTheme
        .apply(
          bodyColor: c.text,
          displayColor: c.text,
          fontFamily: AppText.body,
        ),
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      foregroundColor: c.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: BorderSide(color: c.border),
      ),
      titleTextStyle: AppText.headlineMd(c.text),
      contentTextStyle: AppText.bodyMd(c.textSecondary),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.surfaceContainerHigh,
      contentTextStyle: AppText.bodyMd(c.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        side: BorderSide(color: c.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.primaryContainer,
        foregroundColor: c.onAccent,
        textStyle: AppText.labelLg(c.onAccent),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.primary,
        textStyle: AppText.labelLg(c.primary),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.card,
      hintStyle: AppText.bodyMd(c.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: BorderSide(color: c.primary),
      ),
    ),
  );
}
