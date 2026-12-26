import 'package:flutter/material.dart';

/// Design tokens (docs/02_UI_UX_DESIGN.md §2). Values here are the single source of truth in code. The colours come in
/// four schemes ([AppPalette]), each light and dark.
@immutable
class AuraaqColors extends ThemeExtension<AuraaqColors> {
  const AuraaqColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.text,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.brass,
    required this.danger,
    required this.warn,
    required this.ok,
    required this.info,
  });

  final Color bg,
      surface,
      surface2,
      border,
      text,
      textMuted,
      accent,
      accentSoft,
      onAccent,
      brass,
      danger,
      warn,
      ok,
      info;

  @override
  AuraaqColors copyWith() => this;

  @override
  AuraaqColors lerp(ThemeExtension<AuraaqColors>? other, double t) =>
      t < .5 ? this : (other as AuraaqColors? ?? this);
}

/// The deep-coloured cards (prayer times, the Quran, the vault's header): the same in light and dark mode.
@immutable
class DeepColors {
  const DeepColors({required this.top, required this.bottom, required this.gold, required this.goldLight, required this.goldDeep, required this.cream, required this.creamMuted});
  final Color top, bottom, gold, goldLight, goldDeep, cream, creamMuted;
}

/// The colour schemes to choose from in Settings. Every text colour keeps at least 4.5:1 against what it stands on.
enum AppPalette {
  midnight(
    'Night',
    'Night blue and gold',
    light: AuraaqColors(
      bg: Color(0xFFF3F5FA), surface: Color(0xFFFFFFFF), surface2: Color(0xFFE6EBF5), border: Color(0xFFD5DCE9), text: Color(0xFF111B2E), //
      textMuted: Color(0xFF55617A), accent: Color(0xFF21406F), accentSoft: Color(0xFFDFE7F6), onAccent: Color(0xFFFFFFFF), brass: Color(0xFF8A5F12), //
      danger: Color(0xFFB3402F), warn: Color(0xFF94600F), ok: Color(0xFF2F7447), info: Color(0xFF346C9C),
    ),
    dark: AuraaqColors(
      bg: Color(0xFF0A1122), surface: Color(0xFF121D33), surface2: Color(0xFF1C2A45), border: Color(0xFF2C3B57), text: Color(0xFFF2F5FC), //
      textMuted: Color(0xFFA3AFC6), accent: Color(0xFFF5B83D), accentSoft: Color(0xFF2E2F4B), onAccent: Color(0xFF0A1122), brass: Color(0xFFFFD983), //
      danger: Color(0xFFF09A86), warn: Color(0xFFE8B25C), ok: Color(0xFF8FD3A8), info: Color(0xFF8DBBEA),
    ),
    deep: DeepColors(top: Color(0xFF1A2F4E), bottom: Color(0xFF0C1528), gold: Color(0xFFF5B83D), goldLight: Color(0xFFFFE0A0), goldDeep: Color(0xFF85600F), cream: Color(0xFFF6F8FF), creamMuted: Color(0xFFB9C5DB)),
  ),
  emerald(
    'Emerald',
    'Green and gold',
    light: AuraaqColors(
      bg: Color(0xFFF5F6F1), surface: Color(0xFFFFFFFF), surface2: Color(0xFFEAEEE6), border: Color(0xFFDBE1D6), text: Color(0xFF17201B), //
      textMuted: Color(0xFF5B675F), accent: Color(0xFF17614A), accentSoft: Color(0xFFDDEEE5), onAccent: Color(0xFFFFFFFF), brass: Color(0xFF8A6410), //
      danger: Color(0xFFB3402F), warn: Color(0xFF94600F), ok: Color(0xFF2F7447), info: Color(0xFF346C9C),
    ),
    dark: AuraaqColors(
      bg: Color(0xFF0F1412), surface: Color(0xFF171E1A), surface2: Color(0xFF212A25), border: Color(0xFF303B34), text: Color(0xFFECF3EE), //
      textMuted: Color(0xFFA0AFA6), accent: Color(0xFF7FD0AE), accentSoft: Color(0xFF1C3A2E), onAccent: Color(0xFF0A2219), brass: Color(0xFFE2B85A), //
      danger: Color(0xFFE58A78), warn: Color(0xFFE0B060), ok: Color(0xFF7CC593), info: Color(0xFF7FB3E0),
    ),
    deep: DeepColors(top: Color(0xFF0B3B2D), bottom: Color(0xFF062519), gold: Color(0xFFE0B54A), goldLight: Color(0xFFF6E7A6), goldDeep: Color(0xFF7F6110), cream: Color(0xFFF8F1DC), creamMuted: Color(0xFFC9D8CC)),
  ),
  plum(
    'Plum',
    'The colours of the logo',
    light: AuraaqColors(
      bg: Color(0xFFFAF6F0), surface: Color(0xFFFFFFFF), surface2: Color(0xFFF2EBE3), border: Color(0xFFE7DDD3), text: Color(0xFF231A21), //
      textMuted: Color(0xFF6B5E67), accent: Color(0xFF6A2459), accentSoft: Color(0xFFF3E4EE), onAccent: Color(0xFFFFFFFF), brass: Color(0xFF9A5B0C), //
      danger: Color(0xFFB3402F), warn: Color(0xFF94600F), ok: Color(0xFF2F7447), info: Color(0xFF346C9C),
    ),
    dark: AuraaqColors(
      bg: Color(0xFF141013), surface: Color(0xFF1E181C), surface2: Color(0xFF2A2227), border: Color(0xFF3A3036), text: Color(0xFFF5EEF1), //
      textMuted: Color(0xFFB3A5AD), accent: Color(0xFFE8A6D3), accentSoft: Color(0xFF452339), onAccent: Color(0xFF2C0E23), brass: Color(0xFFF2B552), //
      danger: Color(0xFFE58A78), warn: Color(0xFFE0B060), ok: Color(0xFF7CC593), info: Color(0xFF7FB3E0),
    ),
    deep: DeepColors(top: Color(0xFF3A1433), bottom: Color(0xFF220A1E), gold: Color(0xFFFFB547), goldLight: Color(0xFFFFE0AE), goldDeep: Color(0xFF8F560B), cream: Color(0xFFFFF4E3), creamMuted: Color(0xFFDCC7D3)),
  ),
  ink(
    'Ink',
    'Black, white and a touch of copper',
    light: AuraaqColors(
      bg: Color(0xFFF7F7F5), surface: Color(0xFFFFFFFF), surface2: Color(0xFFEDEDEA), border: Color(0xFFDEDEDA), text: Color(0xFF191919), //
      textMuted: Color(0xFF62625E), accent: Color(0xFF2B2B2B), accentSoft: Color(0xFFE9E9E5), onAccent: Color(0xFFFFFFFF), brass: Color(0xFF8A5A1E), //
      danger: Color(0xFFB3402F), warn: Color(0xFF94600F), ok: Color(0xFF2F7447), info: Color(0xFF346C9C),
    ),
    dark: AuraaqColors(
      bg: Color(0xFF0F0F0F), surface: Color(0xFF191919), surface2: Color(0xFF242424), border: Color(0xFF353535), text: Color(0xFFF3F3F1), //
      textMuted: Color(0xFFA9A9A5), accent: Color(0xFFF0EFEA), accentSoft: Color(0xFF333331), onAccent: Color(0xFF191919), brass: Color(0xFFD9B480), //
      danger: Color(0xFFE58A78), warn: Color(0xFFE0B060), ok: Color(0xFF7CC593), info: Color(0xFF7FB3E0),
    ),
    deep: DeepColors(top: Color(0xFF242424), bottom: Color(0xFF121212), gold: Color(0xFFE3B478), goldLight: Color(0xFFF8E3C6), goldDeep: Color(0xFF7D5727), cream: Color(0xFFFAF7F1), creamMuted: Color(0xFFC9C6BF)),
  );

  const AppPalette(this.label, this.description, {required this.light, required this.dark, required this.deep});
  final String label, description;
  final AuraaqColors light, dark;
  final DeepColors deep;

  /// Until the user chooses.
  static const standard = midnight;

  /// In the night theme desk, shelves and cabinets are night blue too, not brown wood.
  static bool get blueWood => active == midnight;

  /// The scheme in use. Set by the appearance controller, which then redraws everything.
  static AppPalette active = standard;
}

/// Spacing scale (dp).
abstract final class Space {
  static const double s2 = 2,
      s4 = 4,
      s8 = 8,
      s12 = 12,
      s16 = 16,
      s24 = 24,
      s32 = 32,
      s48 = 48,
      s64 = 64;
}

abstract final class Radii {
  static const double input = 6, card = 10, sheet = 16, pill = 999;
}

abstract final class Motion {
  static const fast = Duration(milliseconds: 120);
  static const medium = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 320);
  static const curve = Cubic(.2, .8, .2, 1);
}

extension AuraaqTheme on BuildContext {
  AuraaqColors get colors => Theme.of(this).extension<AuraaqColors>()!;
}

/// Window-size classes (docs/02 §4).
enum WindowClass {
  compact,
  medium,
  expanded;

  static WindowClass of(double width) =>
      width < 600 ? compact : (width <= 1024 ? medium : expanded);
}
