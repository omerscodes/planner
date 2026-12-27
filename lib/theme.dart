import 'package:flutter/material.dart';

const accentA = Color(0xFF7C5CFF);
const accentB = Color(0xFF35C2FF);

class PTokens {
  const PTokens({
    required this.bg,
    required this.card,
    required this.sheet,
    required this.border,
    required this.text,
    required this.subtext,
    required this.ring,
    required this.fill,
    required this.onFill,
  });

  final Color bg, card, sheet, border, text, subtext, ring, fill, onFill;

  static const dark = PTokens(
    bg: Color(0xFF0D0E11),
    card: Color(0xFF17191F),
    sheet: Color(0xFF1B1D24),
    border: Color(0x1FFFFFFF),
    text: Color(0xFFFFFFFF),
    subtext: Color(0xFF9A9FAB),
    ring: Color(0xFF6B7080),
    fill: Color(0xFFFFFFFF),
    onFill: Color(0xFF0D0E11),
  );

  static const light = PTokens(
    bg: Color(0xFFF3F4F8),
    card: Color(0xFFFFFFFF),
    sheet: Color(0xFFFFFFFF),
    border: Color(0x14000000),
    text: Color(0xFF14161B),
    subtext: Color(0xFF6B7080),
    ring: Color(0xFF707887),
    fill: Color(0xFF14161B),
    onFill: Color(0xFFFFFFFF),
  );

  static PTokens of(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark ? dark : light;
}

/// Relative-luminance contrast (WCAG AA for ordinary text).
double contrastRatio(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

Color contrastingForeground(Color color) =>
    contrastRatio(color, Colors.black) >= contrastRatio(color, Colors.white)
        ? Colors.black : Colors.white;

/// Keep the selected hue, adjusting only the tone required on light/dark surfaces.
Color accessibleAccent(Color accent, PTokens t) {
  final target = t == PTokens.light ? Colors.black : Colors.white;
  for (var step = 0; step <= 100; step++) {
    final candidate = Color.lerp(accent, target, step / 100)!;
    if (contrastRatio(candidate, t.bg) >= 4.5 &&
        contrastRatio(candidate, t.card) >= 4.5) return candidate;
  }
  return target;
}

ThemeData buildTheme(Brightness b, [Color accent = accentA]) {
  final t = b == Brightness.dark ? PTokens.dark : PTokens.light;
  final primary = accessibleAccent(accent, t);
  return ThemeData(
    brightness: b,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    useMaterial3: true,
    scaffoldBackgroundColor: t.bg,
    canvasColor: t.sheet,
    colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: b).copyWith(
      surface: t.bg,
      primary: primary,
      onPrimary: contrastingForeground(primary),
    ),
    textTheme: Typography.material2021().black.apply(
          bodyColor: t.text,
          displayColor: t.text,
        ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.sheet,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
  );
}
