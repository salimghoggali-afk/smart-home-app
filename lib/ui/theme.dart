import 'package:material_ui/material_ui.dart';

/// Brand colors for the app.
class AppColors {
  static const seed = Color(0xFF0E9F8E); // teal, from the original app
  static const night = Color(0xFF0B1D26); // splash background
  static const nightDeep = Color(0xFF06121A);
  static const glow = Color(0xFF3FE0C5);
  static const warm = Color(0xFFFFC857); // lamp light accent
}

ThemeData buildTheme(Brightness brightness) {
  var scheme = ColorScheme.fromSeed(
    seedColor: AppColors.seed,
    brightness: brightness,
  );
  if (brightness == Brightness.light) {
    // v1.8: darker again (Salim asked twice), still a light theme.
    scheme = scheme.copyWith(
      surface: const Color(0xFFCFD9D7),
      surfaceContainerLowest: const Color(0xFFE6ECEB),
      surfaceContainerLow: const Color(0xFFDCE4E2),
      surfaceContainer: const Color(0xFFCCD7D5),
      surfaceContainerHigh: const Color(0xFFC2CECC),
      surfaceContainerHighest: const Color(0xFFB8C5C3),
      surfaceDim: const Color(0xFFB4C1BF),
      surfaceBright: const Color(0xFFE2E9E8),
    );
  }
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
  );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w600, color: scheme.onSurface),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      margin: EdgeInsets.zero,
    ),
  );
}
