import 'package:flutter/material.dart';
import 'tokens.dart';

class LedgerTheme {
  static ThemeData light() => _build(LedgerTokens.lightPalette, Brightness.light);
  static ThemeData dark() => _build(LedgerTokens.darkPalette, Brightness.dark);

  static ThemeData _build(LedgerPalette p, Brightness brightness) {
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: LedgerTokens.fontFamily,
      fontFamilyFallback: LedgerTokens.fontFallback,
      scaffoldBackgroundColor: p.canvas,
      dividerColor: p.line,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: p.ink,
        onPrimary: p.onInk,
        secondary: p.inColor,
        onSecondary: p.onInk,
        error: p.alert,
        onError: p.onInk,
        surface: p.surface,
        onSurface: p.ink,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        // As drawn: the name of the screen sits small beside the arrow.
        titleSpacing: 2,
        titleTextStyle: LedgerTokens.strong(p.ink),
      ),
      textTheme: TextTheme(
        displaySmall: LedgerTokens.total(p.ink),
        titleLarge: LedgerTokens.title(p.ink),
        titleMedium: LedgerTokens.strong(p.ink),
        bodyLarge: LedgerTokens.body(p.ink),
        bodyMedium: LedgerTokens.body(p.ink),
        bodySmall: LedgerTokens.small(p.ink2),
        labelLarge: LedgerTokens.smallStrong(p.ink),
        labelMedium: LedgerTokens.label(p.ink3),
      ),
      dividerTheme: DividerThemeData(
        color: p.line,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        hintStyle: LedgerTokens.body(p.ink3),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
          borderSide: BorderSide(color: p.lineStrong, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
          borderSide: BorderSide(color: p.lineStrong, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(LedgerTokens.radiusControl),
          borderSide: BorderSide(color: p.ink, width: 1.5),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(LedgerTokens.radiusSheet),
          ),
        ),
      ),
      extensions: [p],
    );
  }
}
