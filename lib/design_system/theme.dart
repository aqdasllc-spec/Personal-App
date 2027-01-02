import 'package:flutter/material.dart';

import 'tokens.dart';

/// Display serif for titles, UI sans for everything else: Fraunces and Inter; in the calm look Lexend for both (all OFL,
/// bundled in assets/fonts).
// ScheherazadeNew (bundled for the Quran corner) covers Arabic and Urdu letters and signs such as ﷺ wherever they
// appear in ordinary text, on every device.
const _serifFallback = ['Georgia', 'Times New Roman', 'ScheherazadeNew', 'serif'];
const _sansFallback = ['Segoe UI', 'Roboto', 'Helvetica Neue', 'ScheherazadeNew', 'sans-serif'];

ThemeData buildTheme(Brightness b, [AppPalette? palette]) {
  final p = palette ?? AppPalette.active, calm = p == AppPalette.calm;
  final serif = calm ? 'Lexend' : 'Fraunces', sans = calm ? 'Lexend' : 'Inter';
  final c = b == Brightness.light ? p.light : p.dark;
  final scheme = ColorScheme(
    brightness: b,
    primary: c.accent,
    onPrimary: c.onAccent,
    secondary: c.brass,
    onSecondary: c.onAccent,
    // quiet buttons, chosen chips and the empty part of progress bars; brass here would shout
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.text,
    error: c.danger,
    onError: c.onAccent,
    surface: c.surface,
    onSurface: c.text,
    surfaceContainerHighest: c.surface2,
    outline: c.border,
    onSurfaceVariant: c.textMuted,
  );
  TextStyle ui(
    double size,
    double h, {
    FontWeight w = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: sans,
    fontFamilyFallback: _sansFallback,
    fontSize: size,
    height: h / size,
    fontWeight: w,
    color: color ?? c.text,
  );
  TextStyle display(double size, double h) => TextStyle(
    fontFamily: serif,
    fontFamilyFallback: _serifFallback,
    fontSize: size,
    height: h / size,
    fontWeight: calm ? FontWeight.w500 : FontWeight.w600,
    letterSpacing: -.2,
    color: c.text,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: b,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.bg,
    dividerColor: c.border,
    fontFamily: sans, // styles not listed below
    fontFamilyFallback: _sansFallback,
    extensions: [c],
    textTheme: TextTheme(
      displaySmall: display(32, 40),
      headlineSmall: display(24, 32),
      titleLarge: display(20, 28),
      titleMedium: ui(16, 24, w: FontWeight.w600),
      titleSmall: ui(14, 20, w: FontWeight.w600),
      bodyLarge: ui(16, 24),
      bodyMedium: ui(14, 20),
      labelLarge: ui(14, 20, w: FontWeight.w600),
      bodySmall: ui(12, 16, color: c.textMuted),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.surface2),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.card),
        side: BorderSide(color: c.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.bg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.input),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.input),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Radii.input),
        borderSide: BorderSide(color: c.accent, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    // off switches and unchosen chips must be seen too
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.transparent : c.textMuted),
      thumbColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? c.onAccent : c.textMuted),
    ),
    chipTheme: ChipThemeData(selectedColor: c.accentSoft, side: BorderSide(color: c.textMuted.withValues(alpha: .45)), shape: const StadiumBorder()),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: calm ? c.bg : c.surface,
      indicatorColor: calm ? Colors.transparent : c.accentSoft,
      elevation: calm ? 0 : null,
      iconTheme: WidgetStateProperty.resolveWith((st) => IconThemeData(color: st.contains(WidgetState.selected) ? c.accent : c.textMuted)),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (st) => TextStyle(
          fontFamily: sans,
          fontSize: 12,
          fontWeight: st.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w400,
          color: st.contains(WidgetState.selected) ? c.text : c.textMuted,
        ),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.surface,
      indicatorColor: c.accentSoft,
      selectedIconTheme: IconThemeData(color: c.accent),
      unselectedIconTheme: IconThemeData(color: c.textMuted),
    ),
    dividerTheme: DividerThemeData(color: c.border, space: 1, thickness: 1),
  );
}
