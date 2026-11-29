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
  static Color canvasOf(BuildContext context) =>
      active(context) ? canvas : AppColors.paper;
  static Color surfaceOf(BuildContext context) =>
      active(context) ? surface : Colors.white;
  static Color panelOf(BuildContext context) =>
      active(context) ? panel : Colors.white;
  static Color textOf(BuildContext context) =>
      active(context) ? text : AppColors.navy;
  static Color mutedOf(BuildContext context) =>
      active(context) ? muted : AppColors.muted;
  static Color lineOf(BuildContext context) =>
      active(context) ? line : AppColors.line;
  static Color accentOf(BuildContext context) =>
      active(context) ? ice : AppColors.blue;
  static Color selectedOf(BuildContext context) =>
      active(context) ? selected : AppColors.sky;
  static Color solidOf(BuildContext context) =>
      active(context) ? action : AppColors.navy;
  static Color onSolidOf(BuildContext context) =>
      active(context) ? canvas : Colors.white;
}

abstract final class MidnightTheme {
  static ThemeData get data {
    const c = MidnightColors.canvas;
    const s = MidnightColors.surface;
    const p = MidnightColors.panel;
    const t = MidnightColors.text;
    const b = MidnightColors.action;
    const outline = MidnightColors.outline;
    const line = MidnightColors.line;
    const blue = MidnightColors.ice;
    const error = MidnightColors.error;
    final scheme = ColorScheme.fromSeed(
      seedColor: b,
      brightness: Brightness.dark,
      primary: b,
      onPrimary: c,
      secondary: blue,
      onSecondary: c,
      surface: s,
      onSurface: t,
      onSurfaceVariant: MidnightColors.muted,
      outline: outline,
      outlineVariant: line,
      primaryContainer: MidnightColors.selected,
      onPrimaryContainer: blue,
      secondaryContainer: MidnightColors.selected,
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
      appBarTheme: const AppBarTheme(
        backgroundColor: c,
        foregroundColor: t,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      textTheme: const TextTheme(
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
          foregroundColor: c,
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
      dialogTheme: const DialogThemeData(backgroundColor: p),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: p,
        modalBackgroundColor: p,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: const DividerThemeData(color: line),
    );
  }
}
