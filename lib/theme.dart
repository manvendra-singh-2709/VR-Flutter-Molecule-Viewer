import 'package:flutter/material.dart';

/// Colours from molecule_viewer_apis/screens/css/*.css.
class AppColors {
  /// Page background on every screen except Home.
  static const Color background = Color(0xFF060913);
  static const Color homeBackground = Color(0xFF07090D);

  /// `.top-chrome` header bar.
  static const Color headerBackground = Color(0xFF080B12);

  /// Header, side panels and footer of the Create screen.
  static const Color builderBackground = Color(0xFF080C16);

  /// `.folder-panel`, `.structure-panel` and friends.
  static const Color panel = Color(0xFF0B1019);
  static const Color panelHeader = Color(0xFF0E131D);

  /// `.back-btn`, `.search-bar`.
  static const Color buttonBackground = Color(0xFF0F152B);

  /// `.summary-item`, table header row.
  static const Color cellBackground = Color(0xFF0F1521);
  static const Color border = Color(0xFF1E293B);
  static const Color rowBorder = Color(0xFF18212D);
  static const Color text = Color(0xFFF8FAFC);
  static const Color mutedText = Color(0xFF94A3B8);
  static const Color dimText = Color(0xFF475569);
  static const Color secondaryText = Color(0xFF64748B);
  static const Color lightText = Color(0xFFCBD5E1);
  static const Color builderText = Color(0xFFE5E7EB);
  static const Color accent = Color(0xFF00F0FF);
  static const Color homeAccent = Color(0xFF00E5FF);
  static const Color error = Color(0xFFEF4444);
}

TextStyle _fontStyle(
  String fontFamily,
  double fontSize,
  int fontWeight,
  Color color, {
  double? letterSpacing,
  double? lineHeight,
  List<Shadow>? shadows,
}) => TextStyle(
  fontFamily: fontFamily,
  fontSize: fontSize,
  fontWeight: FontWeight.values[(fontWeight ~/ 100 - 1).clamp(0, 8)],
  // Bundled fonts are variable; drive the weight axis explicitly.
  fontVariations: <FontVariation>[FontVariation('wght', fontWeight.toDouble())],
  color: color,
  letterSpacing: letterSpacing,
  height: lineHeight,
  shadows: shadows,
);

/// Outfit, the headline font of the web app.
TextStyle outfitText(
  double fontSize,
  int fontWeight,
  Color color, {
  double? letterSpacing,
  double? height,
  List<Shadow>? shadows,
}) => _fontStyle(
  'Outfit',
  fontSize,
  fontWeight,
  color,
  letterSpacing: letterSpacing,
  lineHeight: height,
  shadows: shadows,
);

/// Geist, the body font of the web app.
TextStyle geistText(
  double fontSize,
  Color color, {
  int weight = 400,
  double? letterSpacing,
  double? height,
}) => _fontStyle('Geist', fontSize, weight, color, letterSpacing: letterSpacing, lineHeight: height);

/// CSS `font-family: monospace`.
TextStyle monoText(double fontSize, Color color, {int weight = 400}) => TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: const <String>['Menlo', 'Courier New', 'Courier'],
  fontSize: fontSize,
  fontWeight: weight >= 600 ? FontWeight.w600 : FontWeight.w400,
  color: color,
);

/// CSS `text-shadow: 0 0 <blur> rgba(color, <alpha>), ...`.
List<Shadow> glowShadows(Color glowColor, List<(double, double)> blurRadiusAndAlphaPairs) => <Shadow>[
  for (final (double blurRadius, double alpha) in blurRadiusAndAlphaPairs)
    Shadow(
      color: glowColor.withValues(alpha: alpha),
      blurRadius: blurRadius,
    ),
];

/// Parses `#RGB` / `#RRGGBB` CSS colours (as sent by `/atom_visuals`).
Color colorFromHex(String hexColor) {
  String digits = hexColor.replaceFirst('#', '');
  if (digits.length == 3) {
    digits = digits.split('').map((String digit) => '$digit$digit').join();
  }
  return Color(int.parse('FF$digits', radix: 16));
}
