import 'package:flutter/material.dart';

class WatchTokens {
  const WatchTokens._();

  static const Color background = Color(0xFF000000);
  static const Color card = Color(0xFF111A2A);
  static const Color cardBorder = Color(0xFF24324B);

  static const double radiusL = 20;
  static const double radiusM = 16;

  static const double spaceXs = 6;
  static const double spaceS = 10;
  static const double spaceM = 14;

  static const Duration motionFast = Duration(milliseconds: 160);
}

class WatchTheme {
  const WatchTheme._();

  static const Color _seed = Color(0xFF0E7490);

  static ThemeData light() {
    return _build(brightness: Brightness.light);
  }

  static ThemeData dark() {
    return _build(brightness: Brightness.dark);
  }

  static ThemeData _build({required Brightness brightness}) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: brightness,
    );
    final base = ThemeData(
      colorScheme: baseScheme,
      useMaterial3: true,
      brightness: brightness,
    );

    final scaffold = brightness == Brightness.dark
      ? const Color(0xFF000000)
      : const Color(0xFFF5F7FB);

    return base.copyWith(
      scaffoldBackgroundColor: scaffold,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: baseScheme.onSurface,
        titleTextStyle: base.textTheme.headlineMedium?.copyWith(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          color: baseScheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: brightness == Brightness.dark
            ? const Color(0xFF182233)
            : baseScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(WatchTokens.radiusM),
          side: BorderSide(
            color: brightness == Brightness.dark
                ? const Color(0xFF24324B)
                : baseScheme.outlineVariant,
            width: 1,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: baseScheme.primary,
          foregroundColor: baseScheme.onPrimary,
          minimumSize: const Size.fromHeight(42),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textTheme: base.textTheme.copyWith(
        bodySmall: base.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.1,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.35),
      ),
    );
  }
}
