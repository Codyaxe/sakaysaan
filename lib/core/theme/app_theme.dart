import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // Figma design tokens
  static const Color primary = Color(0xFF0052CC);
  static const Color textPrimary = Color(0xFF172B4D);
  static const Color textSecondary65 = Color(0xA6172B4D);
  static const Color dimmerText = Color(0xFF798394);
  static const Color background = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFF4F5F7);
  static const Color stroke = Color(0xFFC7D5D7);
  static const Color accent = Color(0xFF36B37E);
  static const Color accentSurface = Color(0xFFD2EFE3);

  // Dark mode tokens
  static const Color darkBackground = Color(0xFF0F172A);
  static const Color darkSurface = Color(0xFF1E293B);
  static const Color darkStroke = Color(0xFF334155);
  static const Color darkTextPrimary = Color(0xFFF1F5F9);
  static const Color darkDimmerText = Color(0xFF94A3B8);

  static const List<BoxShadow> floatingShadow = [
    BoxShadow(
      color: Color(0x40000000),
      blurRadius: 22.2,
      spreadRadius: -1,
    ),
  ];

  static const List<BoxShadow> searchShadow = [
    BoxShadow(
      color: Color(0x40000000),
      blurRadius: 11.1,
    ),
  ];
}

class AppTheme {
  AppTheme._();

  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      onPrimary: Colors.white,
      surface: AppColors.background,
      onSurface: AppColors.textPrimary,
      surfaceContainerLow: AppColors.surface,
      surfaceContainerHigh: AppColors.surface,
      outline: AppColors.stroke,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Grift',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: AppColors.surface,
      ),
      dividerColor: AppColors.stroke,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(25),
          borderSide: const BorderSide(color: AppColors.stroke),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(25),
          borderSide: const BorderSide(color: AppColors.stroke),
        ),
      ),
    );
  }

  static ThemeData get dark {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: const Color(0xFF4C9AFF),
      surface: AppColors.darkBackground,
      onSurface: AppColors.darkTextPrimary,
      surfaceContainerLow: AppColors.darkSurface,
      surfaceContainerHigh: AppColors.darkSurface,
      outline: AppColors.darkStroke,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Grift',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.darkBackground,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: AppColors.darkBackground,
        foregroundColor: AppColors.darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 1,
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: AppColors.darkSurface,
      ),
      dividerColor: AppColors.darkStroke,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.darkSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(25),
          borderSide: const BorderSide(color: AppColors.darkStroke),
        ),
      ),
    );
  }
}
