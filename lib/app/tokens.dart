import 'package:flutter/material.dart';

/// Exact design tokens from `handover/data/tokens.json`.
class LedgerTokens {
  static const String fontFamily = 'Anek Bangla';
  static const List<String> fontFallback = ['Anek Latin'];

  static const double sidePadding = 20;
  static const List<double> space = [4, 8, 12, 16, 20, 28];

  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space28 = 28;

  static const double radiusControl = 6;
  static const double radiusPanel = 10;
  static const double radiusSheet = 16;
  static const double radiusAddButton = 8;

  static const LedgerPalette lightPalette = LedgerPalette(
    canvas: Color(0xFFF4F6F5),
    surface: Color(0xFFFFFFFF),
    sunken: Color(0xFFE9EDEB),
    ink: Color(0xFF0A0A0A),
    ink2: Color(0xFF474D4B),
    ink3: Color(0xFF69716E),
    line: Color(0xFFDCE1DF),
    lineStrong: Color(0xFFB7BFBC),
    inColor: Color(0xFF0A6B4E),
    inSoft: Color(0xFFDDECE6),
    alert: Color(0xFFB2301B),
    alertSoft: Color(0xFFF6E3DE),
    onInk: Color(0xFFFFFFFF),
    barMuted: Color(0xFFC3CBC8),
  );

  static const LedgerPalette darkPalette = LedgerPalette(
    canvas: Color(0xFF0E1110),
    surface: Color(0xFF171B19),
    sunken: Color(0xFF1F2523),
    ink: Color(0xFFF2F5F3),
    ink2: Color(0xFFB5BDB9),
    ink3: Color(0xFF8D9692),
    line: Color(0xFF29302D),
    lineStrong: Color(0xFF48524D),
    inColor: Color(0xFF5CC79E),
    inSoft: Color(0xFF16302A),
    alert: Color(0xFFF08A72),
    alertSoft: Color(0xFF3A1D17),
    onInk: Color(0xFF0A0A0A),
    barMuted: Color(0xFF3B4541),
  );

  /// The 7 approved text styles from `tokens.json`. No others.
  static TextStyle total(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 36,
        height: 42 / 36,
        fontWeight: FontWeight.w500,
        letterSpacing: 36 * -0.02,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle title(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 20,
        height: 26 / 20,
        fontWeight: FontWeight.w500,
        letterSpacing: 20 * -0.01,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle strong(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle body(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        color: color,
      );

  static TextStyle small(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle smallStrong(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle label(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle messageHighlight(Color color) => TextStyle(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFallback,
        fontSize: 15,
        height: 20 / 15,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: color,
      );
}

class LedgerPalette extends ThemeExtension<LedgerPalette> {
  final Color canvas;
  final Color surface;
  final Color sunken;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color line;
  final Color lineStrong;
  final Color inColor;
  final Color inSoft;
  final Color alert;
  final Color alertSoft;
  final Color onInk;
  final Color barMuted;

  const LedgerPalette({
    required this.canvas,
    required this.surface,
    required this.sunken,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.line,
    required this.lineStrong,
    required this.inColor,
    required this.inSoft,
    required this.alert,
    required this.alertSoft,
    required this.onInk,
    required this.barMuted,
  });

  static LedgerPalette of(BuildContext context) {
    final ext = Theme.of(context).extension<LedgerPalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? LedgerTokens.darkPalette
        : LedgerTokens.lightPalette;
  }

  Map<String, Color> toTokenMap() => {
        'canvas': canvas,
        'surface': surface,
        'sunken': sunken,
        'ink': ink,
        'ink2': ink2,
        'ink3': ink3,
        'line': line,
        'lineStrong': lineStrong,
        'in': inColor,
        'inSoft': inSoft,
        'alert': alert,
        'alertSoft': alertSoft,
        'onInk': onInk,
        'barMuted': barMuted,
      };

  @override
  LedgerPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? sunken,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? line,
    Color? lineStrong,
    Color? inColor,
    Color? inSoft,
    Color? alert,
    Color? alertSoft,
    Color? onInk,
    Color? barMuted,
  }) {
    return LedgerPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      sunken: sunken ?? this.sunken,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      line: line ?? this.line,
      lineStrong: lineStrong ?? this.lineStrong,
      inColor: inColor ?? this.inColor,
      inSoft: inSoft ?? this.inSoft,
      alert: alert ?? this.alert,
      alertSoft: alertSoft ?? this.alertSoft,
      onInk: onInk ?? this.onInk,
      barMuted: barMuted ?? this.barMuted,
    );
  }

  @override
  LedgerPalette lerp(ThemeExtension<LedgerPalette>? other, double t) {
    if (other is! LedgerPalette) return this;
    return LedgerPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      sunken: Color.lerp(sunken, other.sunken, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      line: Color.lerp(line, other.line, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      inColor: Color.lerp(inColor, other.inColor, t)!,
      inSoft: Color.lerp(inSoft, other.inSoft, t)!,
      alert: Color.lerp(alert, other.alert, t)!,
      alertSoft: Color.lerp(alertSoft, other.alertSoft, t)!,
      onInk: Color.lerp(onInk, other.onInk, t)!,
      barMuted: Color.lerp(barMuted, other.barMuted, t)!,
    );
  }
}
