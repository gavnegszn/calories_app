import 'package:flutter/material.dart';

class SahniPalette {
  final Color bg;
  final Color surface;
  final Color surfaceElevated;
  final Color border;
  final Color primary;
  final Color accentCyan;
  final Color accentAmber;
  final Color accentCoral;
  final Color textPrimary;
  final Color textSecondary;
  final bool isDark;

  const SahniPalette({
    required this.bg,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.primary,
    required this.accentCyan,
    required this.accentAmber,
    required this.accentCoral,
    required this.textPrimary,
    required this.textSecondary,
    required this.isDark,
  });

  static const dark = SahniPalette(
    bg: Color(0xFF0A0F14),
    surface: Color(0xFF121A22),
    surfaceElevated: Color(0xFF1A2530),
    border: Color(0xFF243442),
    primary: Color(0xFF10E5A0),
    accentCyan: Color(0xFF38BDF8),
    accentAmber: Color(0xFFFFB547),
    accentCoral: Color(0xFFFF6B6B),
    textPrimary: Color(0xFFF4F8FB),
    textSecondary: Color(0xFF94A7B8),
    isDark: true,
  );

  static const light = SahniPalette(
    bg: Color(0xFFF4F7FA),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEAF1F6),
    border: Color(0xFFD6E2EC),
    primary: Color(0xFF06B07B),
    accentCyan: Color(0xFF0284C7),
    accentAmber: Color(0xFFD97706),
    accentCoral: Color(0xFFE11D48),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF64748B),
    isDark: false,
  );

  static SahniPalette of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

class SahniTheme {
  static ThemeData build(bool isDark) {
    final p = isDark ? SahniPalette.dark : SahniPalette.light;
    final base = isDark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);

    return base.copyWith(
      scaffoldBackgroundColor: p.bg,
      colorScheme: ColorScheme(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: p.primary,
        onPrimary: isDark ? p.bg : Colors.white,
        secondary: p.accentCyan,
        onSecondary: Colors.white,
        tertiary: p.accentAmber,
        surface: p.surface,
        onSurface: p.textPrimary,
        error: p.accentCoral,
        onError: Colors.white,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: p.textPrimary),
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 21,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: p.border, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surfaceElevated,
        contentTextStyle: TextStyle(
          color: p.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
