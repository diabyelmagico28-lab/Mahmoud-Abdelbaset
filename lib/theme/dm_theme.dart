import 'package:flutter/material.dart';

/// Unified luxury Material 3 design system for DeutschMeister Ultimate.
class DmTheme {
  DmTheme._();

  static const Color lightBg = Color(0xFFF6F8FA);
  static const Color darkBg = Color(0xFF090D12);
  static const Color lightCard = Colors.white;
  static const Color darkCard = Color(0xFF121821);
  static const Color lightBorder = Color(0xFFE6EBF0);
  static const Color emerald = Color(0xFF0E9F6E);
  static const Color emeraldDeep = Color(0xFF065F46);
  static const Color gold = Color(0xFFD4AF37);

  static bool isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

  static Color cardBg(BuildContext context) => isDark(context) ? darkCard : lightCard;

  static Color border(BuildContext context) =>
      isDark(context) ? Colors.white.withValues(alpha: 0.08) : lightBorder;

  static Color subtleSurface(BuildContext context) =>
      isDark(context) ? const Color(0xFF18202B) : const Color(0xFFEDF1F5);

  static Color mutedText(BuildContext context) =>
      isDark(context) ? const Color(0xFF94A3B8) : const Color(0xFF475569);

  /// Returns a WCAG AA-friendly foreground shade derived from [base] for the
  /// current theme brightness (darker on light surfaces, brighter on dark ones).
  static Color contrastText(BuildContext context, Color base) {
    final dark = isDark(context);
    final lum = base.computeLuminance();
    if (dark) {
      return lum < 0.25 ? Color.lerp(base, Colors.white, 0.48)! : base;
    }
    return lum > 0.14 ? Color.lerp(base, Colors.black, 0.36)! : base;
  }

  /// Emerald accent safe for text/icons on card backgrounds and behind white text.
  static Color emeraldText(BuildContext context) =>
      isDark(context) ? const Color(0xFF34D399) : emeraldDeep;

  static ThemeData build({required Color seedColor, required Brightness brightness}) {
    final dark = brightness == Brightness.dark;
    final scaffoldBg = dark ? darkBg : lightBg;
    final cardColor = dark ? darkCard : lightCard;
    final borderColor = dark ? Colors.white.withValues(alpha: 0.08) : lightBorder;
    final inputFill = dark ? const Color(0xFF151C26) : const Color(0xFFEDF1F5);

    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    ).copyWith(
      surface: cardColor,
      surfaceContainerLowest: scaffoldBg,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: dark ? Colors.white : const Color(0xFF0F172A),
          fontSize: 18.5,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(
          color: dark ? Colors.white : const Color(0xFF0F172A),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardColor,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: BorderSide(color: borderColor),
        backgroundColor: dark ? const Color(0xFF161E29) : Colors.white,
        selectedColor: scheme.primaryContainer,
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: dark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B),
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: scheme.onPrimaryContainer,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          side: BorderSide(color: borderColor, width: 1.2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 74,
        elevation: 0,
        backgroundColor: dark ? const Color(0xFF0D1219) : Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: dark ? 0.22 : 0.14),
        indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected
                ? scheme.primary
                : (dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 23,
            color: selected
                ? scheme.primary
                : (dark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
