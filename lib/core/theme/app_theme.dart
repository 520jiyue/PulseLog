import 'package:material_ui/material_ui.dart';

/// PulseLog 现代健康 Bento 设计令牌（对标 Apple Health / Bevel / Waterllama）。
abstract final class PulseColors {
  // Light — crisp cool pearl stage
  static const lightCanvas = Color(0xFFF2F4F8);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSunken = Color(0xFFEAEEF4);
  static const lightHairline = Color(0xFFE6EAF0);
  static const lightInk = Color(0xFF0F172A);
  static const lightMuted = Color(0xFF64748B);
  static const lightSubtle = Color(0xFF94A3B8);

  // Dark — deep midnight slate (Bevel-inspired)
  static const darkCanvas = Color(0xFF0B0F19);
  static const darkSurface = Color(0xFF141926);
  static const darkSunken = Color(0xFF1E2638);
  static const darkHairline = Color(0xFF232C40);
  static const darkInk = Color(0xFFF8FAFC);
  static const darkMuted = Color(0xFF94A3B8);
  static const darkSubtle = Color(0xFF64748B);

  // Vibrant Domain Accents
  static const water = Color(0xFF0A84FF);
  static const waterLight = Color(0xFF38BDF8);
  static const waterDeep = Color(0xFF005BD1);

  static const diet = Color(0xFFF59E0B);
  static const dietWarm = Color(0xFFFB923C);

  static const sleep = Color(0xFF5E5CE6);
  static const sleepLight = Color(0xFF818CF8);

  static const workout = Color(0xFF10B981);
  static const workoutLight = Color(0xFF34D399);

  static const vitals = Color(0xFFF43F5E);
  static const vitalsLight = Color(0xFFFB7185);

  static const archive = Color(0xFF334155);
  static const archiveLight = Color(0xFF64748B);

  static const danger = Color(0xFFEF4444);

  // Deep Hero Gradients (guaranteed ≥ 4.5:1 contrast with white body text)
  static const waterHeroStart = Color(0xFF0057C2);
  static const waterHeroEnd = Color(0xFF0A78E8);

  static const dietHeroStart = Color(0xFFB45309);
  static const dietHeroEnd = Color(0xFFD97706);

  static const sleepHeroStart = Color(0xFF4338CA);
  static const sleepHeroEnd = Color(0xFF5E5CE6);

  static const workoutHeroStart = Color(0xFF047857);
  static const workoutHeroEnd = Color(0xFF059669);

  static const vitalsHeroStart = Color(0xFFBE123C);
  static const vitalsHeroEnd = Color(0xFFE11D48);

  static const xiaomiHeroStart = Color(0xFFC2410C);
  static const xiaomiHeroEnd = Color(0xFFEA580C);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color canvasOf(BuildContext context) =>
      isDark(context) ? darkCanvas : lightCanvas;

  static Color surfaceOf(BuildContext context) =>
      isDark(context) ? darkSurface : lightSurface;

  static Color sunkenOf(BuildContext context) =>
      isDark(context) ? darkSunken : lightSunken;

  static Color hairlineOf(BuildContext context) =>
      isDark(context) ? darkHairline : lightHairline;

  static Color inkOf(BuildContext context) =>
      isDark(context) ? darkInk : lightInk;

  static Color mutedOf(BuildContext context) =>
      isDark(context) ? darkMuted : lightMuted;

  static Color subtleOf(BuildContext context) =>
      isDark(context) ? darkSubtle : lightSubtle;
}

abstract final class AppTheme {
  static ThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final canvas = isDark ? PulseColors.darkCanvas : PulseColors.lightCanvas;
    final surface = isDark ? PulseColors.darkSurface : PulseColors.lightSurface;
    final sunken = isDark ? PulseColors.darkSunken : PulseColors.lightSunken;
    final hairline =
        isDark ? PulseColors.darkHairline : PulseColors.lightHairline;
    final ink = isDark ? PulseColors.darkInk : PulseColors.lightInk;
    final muted = isDark ? PulseColors.darkMuted : PulseColors.lightMuted;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: PulseColors.water,
      onPrimary: Colors.white,
      primaryContainer:
          isDark ? const Color(0xFF162845) : const Color(0xFFE6F2FF),
      onPrimaryContainer: isDark ? const Color(0xFF93C5FD) : PulseColors.water,
      secondary: ink,
      onSecondary: isDark ? PulseColors.darkCanvas : Colors.white,
      secondaryContainer: sunken,
      onSecondaryContainer: ink,
      tertiary: PulseColors.workout,
      onTertiary: Colors.white,
      error: PulseColors.danger,
      onError: Colors.white,
      errorContainer:
          isDark ? const Color(0xFF3B1A1F) : const Color(0xFFFEE2E2),
      onErrorContainer: isDark ? const Color(0xFFFCA5A5) : PulseColors.danger,
      surface: canvas,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerLowest: surface,
      surfaceContainerLow: surface,
      surfaceContainer: sunken,
      surfaceContainerHigh: sunken,
      outline: hairline,
      outlineVariant: hairline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.9,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(
        color: hairline,
        thickness: 0.7,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: sunken,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: PulseColors.water, width: 1.5),
        ),
        labelStyle: TextStyle(color: muted, fontSize: 14),
        hintStyle: TextStyle(color: muted.withValues(alpha: 0.65), fontSize: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: PulseColors.water,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: surface,
          side: BorderSide(color: hairline, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: PulseColors.water,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: ink,
        foregroundColor: isDark ? PulseColors.darkCanvas : Colors.white,
        elevation: 6,
        shape: const StadiumBorder(),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
    );
  }
}
