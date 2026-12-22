import 'package:flutter/material.dart';

class AppTheme {
  // Luminous Finance Colors
  static const Color primary = Color(0xFF0D9488);
  static const Color primaryContainer = Color(0xFF008378);
  static const Color onPrimary = Color(0xFFFFFFFF);
  
  static const Color secondary = Color(0xFF0891B2);
  static const Color onSecondary = Color(0xFFFFFFFF);
  
  static const Color background = Color(0xFFFFFFFF); // Using pure white for canvas
  static const Color surface = Color(0xFFF9F9FF);
  static const Color surfaceVariant = Color(0xFFD9E3FB);
  static const Color onSurface = Color(0xFF111C2D);
  static const Color onSurfaceVariant = Color(0xFF3D4947);
  
  static const Color error = Color(0xFFBA1A1A);
  
  static const Color border = Color(0xFFF2F4F7);
  static const Color neutral = Color(0xFF667085);

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      colorScheme: const ColorScheme.light(
        primary: primary,
        primaryContainer: primaryContainer,
        onPrimary: onPrimary,
        secondary: secondary,
        onSecondary: onSecondary,
        background: background,
        surface: surface,
        surfaceVariant: surfaceVariant,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        error: error,
      ),
      fontFamily: 'Anek Bangla',
      fontFamilyFallback: const ['Anek Latin'],
      scaffoldBackgroundColor: background,
      textTheme: const TextTheme(
        displayLarge: TextStyle(fontFamily: 'Anek Bangla', fontFamilyFallback: ['Anek Latin'], fontSize: 32, fontWeight: FontWeight.w600, color: onSurface),
        headlineMedium: TextStyle(fontFamily: 'Anek Bangla', fontFamilyFallback: ['Anek Latin'], fontSize: 20, fontWeight: FontWeight.w600, color: onSurface),
        bodyLarge: TextStyle(fontFamily: 'Anek Bangla', fontFamilyFallback: ['Anek Latin'], fontSize: 16, fontWeight: FontWeight.w400, color: onSurface),
        bodyMedium: TextStyle(fontFamily: 'Anek Bangla', fontFamilyFallback: ['Anek Latin'], fontSize: 14, fontWeight: FontWeight.w400, color: neutral),
        labelMedium: TextStyle(fontFamily: 'Anek Bangla', fontFamilyFallback: ['Anek Latin'], fontSize: 12, fontWeight: FontWeight.w500, color: neutral),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: onSurface),
        titleTextStyle: TextStyle(
          fontFamily: 'Anek Bangla',
          fontFamilyFallback: ['Anek Latin'],
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: const BorderSide(color: primary),
          minimumSize: const Size.fromHeight(56),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      cardTheme: const CardThemeData(
        color: background,
        elevation: 0, // Using manual shadow in widgets for the subtle diffusion
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          side: BorderSide(color: border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: background,
        hintStyle: const TextStyle(color: neutral, fontSize: 14),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: primary, width: 2),
        ),
      ),
    );
  }
}
