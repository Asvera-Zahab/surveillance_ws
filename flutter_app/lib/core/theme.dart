import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFFEDF0F3);
  static const panel = Colors.white;
  static const ink = Color(0xFF1B2A3A);
  static const muted = Color(0xFF6B7A89);
  static const line = Color(0xFFD5DBE1);
  static const teal = Color(0xFF0E7C86);
  static const amber = Color(0xFFD98E04);
  static const red = Color(0xFFC0392B);
  static const green = Color(0xFF2E9E5B);
  static const orange = Color(0xFFE67E22);
  static const mapUnknown = Color(0xFFCDD2D8);

  /// Colour for an activity label (Walking, Staying, Running).
  static Color forActivity(String label) {
    switch (label.trim().toLowerCase()) {
      case 'running':
        return orange;
      case 'walking':
        return green;
      case 'staying':
        return red;
      default:
        return muted;
    }
  }
}

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Segoe UI',
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.teal,
      brightness: Brightness.light,
    ).copyWith(primary: AppColors.teal),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: AppColors.line),
      ),
    ),
  );
}

IconData activityIcon(String label) {
  switch (label.trim().toLowerCase()) {
    case 'running':
      return Icons.directions_run;
    case 'walking':
      return Icons.directions_walk;
    default:
      return Icons.accessibility_new;
  }
}
