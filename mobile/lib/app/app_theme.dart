import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'midnight_motion.dart';

/// Figma: Nexora Dental Clinical Premium (390 × 844 mobile layouts).
abstract final class AppColors {
  static const navy = Color(0xFF102942);
  static const blue = Color(0xFF166CA6);
  static const sky = Color(0xFFE7F4FC);
  static const paper = Color(0xFFF0F5FA);
  static const ink = Color(0xFF17344F);
  static const muted = Color(0xFF50677F);
  static const line = Color(0xFFD5E2EF);
  static const mint = Color(0xFFD8F2EA);
  static const green = Color(0xFF10725F);
  static const heroDark = Color(0xFF0A223C);
  static const heroBlue = Color(0xFF125A87);
  static const heroLight = Color(0xFFCCECFA);

  // Backward-compatible aliases for DEMO and existing feature widgets.
  static const teal = blue;
  static const canvas = paper;
}

abstract final class AppTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.blue,
      primary: AppColors.navy,
      secondary: AppColors.blue,
      surface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Noto Sans',
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.navy,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 27,
          fontWeight: FontWeight.w800,
          color: AppColors.navy,
          height: 1.22,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppColors.navy,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.navy,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: AppColors.ink),
        bodyMedium: TextStyle(fontSize: 14, height: 1.5, color: AppColors.ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.blue, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line),
        ),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.line),
    );
  }
}

/// Patient-facing Midnight tokens. The legacy academic/fixture palette remains
/// available; the packaged Functional entry opts in without relaxing HTTPS.
abstract final class MidnightColors {
  static const canvas = Color(0xFF060B16);
  static const panel = Color(0xFF0B1426);
  static const surface = Color(0xFF14233C);
  static const action = Color(0xFF287BFF);
  static const ice = Color(0xFF67C7FF);
  static const text = Color(0xFFF5F8FF);
  static const muted = Color(0xFF94A3B8);
  static const line = Color(0xFF2D4566);
  static const outline = Color(0xFF607C9F);
  static const selected = Color(0xFF132A49);
  static const success = Color(0xFF75E3C0);
  static const successSurface = Color(0xFF11332D);
  static const error = Color(0xFFFF9AAB);
  static const errorSurface = Color(0xFF3B2236);

  static bool active(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;
  static Color canvasOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.canvas
      : active(context)
      ? canvas
      : AppColors.paper;
  static Color surfaceOf(BuildContext context) =>
      NavyBlushColors.active(context)
      ? NavyBlushColors.surface
      : active(context)
      ? surface
      : Colors.white;
  static Color panelOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.panel
      : active(context)
      ? panel
      : Colors.white;
  static Color textOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.ink
      : active(context)
      ? text
      : AppColors.navy;
  static Color mutedOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.muted
      : active(context)
      ? muted
      : AppColors.muted;
  static Color lineOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.line
      : active(context)
      ? line
      : AppColors.line;
  static Color accentOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.accent
      : active(context)
      ? ice
      : AppColors.blue;
  static Color selectedOf(BuildContext context) =>
      NavyBlushColors.active(context)
      ? NavyBlushColors.selected
      : active(context)
      ? selected
      : AppColors.sky;
  static Color solidOf(BuildContext context) => NavyBlushColors.active(context)
      ? NavyBlushColors.action
      : active(context)
      ? action
      : AppColors.navy;
  static Color onSolidOf(BuildContext context) =>
      NavyBlushColors.active(context)
      ? NavyBlushColors.ink
      : active(context)
      ? canvas
      : Colors.white;
}

/// Approved Figma FINAL palette. The marker applies to the email PWA only.
abstract final class NavyBlushColors {
  static const canvas = Color(0xFF171B2D);
  static const panel = Color(0xFF252C43);
  static const surface = Color(0xFF252C43);
  static const elevated = Color(0xFF333C56);
  static const hero = Color(0xFF20253B);
  static const action = Color(0xFFA95372);
  static const accent = Color(0xFFE7B6C5);
  static const ink = Color(0xFFFFF8F6);
  static const muted = Color(0xFFC5B8C4);
  static const line = Color(0xFF414B68);
  static const outline = Color(0xFF828CA8);
  static const selected = Color(0xFF472C43);

  static bool active(BuildContext context) =>
      Theme.of(context).extension<_NavyBlushMarker>() != null;
}

class _NavyBlushMarker extends ThemeExtension<_NavyBlushMarker> {
  const _NavyBlushMarker();

  @override
  _NavyBlushMarker copyWith() => this;

  @override
  _NavyBlushMarker lerp(covariant _NavyBlushMarker? other, double t) => this;
}

abstract final class MidnightTheme {
  static ThemeData get data => _create();
  static ThemeData get navyBlush => _create(navyBlush: true);

  static ThemeData _create({bool navyBlush = false}) {
    final c = navyBlush ? NavyBlushColors.canvas : MidnightColors.canvas;
    final s = navyBlush ? NavyBlushColors.surface : MidnightColors.surface;
    final p = navyBlush ? NavyBlushColors.panel : MidnightColors.panel;
    final t = navyBlush ? NavyBlushColors.ink : MidnightColors.text;
    final b = navyBlush ? NavyBlushColors.action : MidnightColors.action;
    final outline = navyBlush
        ? NavyBlushColors.outline
        : MidnightColors.outline;
    final line = navyBlush ? NavyBlushColors.line : MidnightColors.line;
    final blue = navyBlush ? NavyBlushColors.accent : MidnightColors.ice;
    final muted = navyBlush ? NavyBlushColors.muted : MidnightColors.muted;
    final selected = navyBlush
        ? NavyBlushColors.selected
        : MidnightColors.selected;
    final onPrimary = navyBlush ? NavyBlushColors.ink : c;
    const error = MidnightColors.error;
    final scheme = ColorScheme.fromSeed(
      seedColor: b,
      brightness: Brightness.dark,
      primary: b,
      onPrimary: onPrimary,
      secondary: blue,
      onSecondary: c,
      surface: s,
      onSurface: t,
      onSurfaceVariant: muted,
      outline: outline,
      outlineVariant: line,
      primaryContainer: selected,
      onPrimaryContainer: blue,
      secondaryContainer: selected,
      onSecondaryContainer: blue,
      error: error,
      onError: c,
      errorContainer: MidnightColors.errorSurface,
      onErrorContainer: error,
    );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return ThemeData(
      useMaterial3: true,
      extensions: [if (navyBlush) const _NavyBlushMarker()],
      fontFamily: 'Inter',
      fontFamilyFallback: const ['Noto Sans'],
      materialTapTargetSize: MaterialTapTargetSize.padded,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: MidnightPageTransitions(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: MidnightPageTransitions(),
          TargetPlatform.linux: MidnightPageTransitions(),
          TargetPlatform.fuchsia: MidnightPageTransitions(),
        },
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: c,
      canvasColor: c,
      appBarTheme: AppBarTheme(
        backgroundColor: c,
        foregroundColor: t,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w800,
          color: t,
          height: 1.2,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: t,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: t,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.4, color: t),
        bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: t),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: s,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: border(outline),
        enabledBorder: border(outline),
        focusedBorder: border(blue, 1.6),
        errorBorder: border(error),
        focusedErrorBorder: border(error, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: b,
          foregroundColor: onPrimary,
          minimumSize: const Size(0, 52),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: blue,
          side: const BorderSide(color: outline),
          minimumSize: const Size(0, 48),
          shape: shape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: blue,
          minimumSize: const Size(0, 48),
          shape: shape,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: s,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: line),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: p),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p,
        modalBackgroundColor: p,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: line),
    );
  }
}
