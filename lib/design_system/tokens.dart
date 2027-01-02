import 'package:flutter/material.dart';

/// Design tokens (docs/02_UI_UX_DESIGN.md §2). Values here are the single source of truth in code. The colours come in
/// the schemes of [AppPalette], each light and dark.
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

  /// The simple and calm look: black, thin lines and one gold. Not among [choices]; it has its own switch.
  calm(
    'Calm',
    'Black and one gold',
    light: AuraaqColors(
      bg: Color(0xFFFAF8F3), surface: Color(0xFFFFFFFF), surface2: Color(0xFFF1EEE7), border: Color(0xFFE2DED4), text: Color(0xFF1C1B19), //
      textMuted: Color(0xFF65615A), accent: Color(0xFF7E5A18), accentSoft: Color(0xFFF4ECDC), onAccent: Color(0xFFFFFFFF), brass: Color(0xFF7E5A18), //
      danger: Color(0xFFA8432F), warn: Color(0xFF7E5A18), ok: Color(0xFF3C6B4A), info: Color(0xFF3F6484),
    ),
    dark: AuraaqColors(
      bg: Color(0xFF000000), surface: Color(0xFF0D0D0E), surface2: Color(0xFF19191B), border: Color(0xFF232326), text: Color(0xFFF4F4F2), //
      textMuted: Color(0xFF9B9BA0), accent: Color(0xFFE6B04A), accentSoft: Color(0xFF352A14), onAccent: Color(0xFF141005), brass: Color(0xFFE6B04A), //
      danger: Color(0xFFE79A8C), warn: Color(0xFFE6B04A), ok: Color(0xFFD5D5D3), info: Color(0xFFB9C0C8),
    ),
    deep: DeepColors(top: Color(0xFF131315), bottom: Color(0xFF000000), gold: Color(0xFFE6B04A), goldLight: Color(0xFFF1CF8C), goldDeep: Color(0xFF6E5320), cream: Color(0xFFF4F4F2), creamMuted: Color(0xFFB4B4B8)),
  );

  const AppPalette(this.label, this.description, {required this.light, required this.dark, required this.deep});
  final String label, description;
  final AuraaqColors light, dark;
  final DeepColors deep;

  /// Until the user chooses.
  static const standard = midnight;

  /// Those that Settings offers.
  static const choices = [midnight, emerald];

  /// In the night theme desk, shelves and cabinets are night blue too, not brown wood; in the calm look they are black.
  static T wood<T>({required T blue, required T brown, required T black}) => switch (active) {
    midnight => blue,
    emerald => brown,
    calm => black,
  };

  static bool get isCalm => active == calm;

  /// The scheme in use. Set by the appearance controller, which then redraws everything.
  static AppPalette active = standard;
}

/// The typefaces: one for everything in the calm look.
abstract final class Faces {
  static String get title => AppPalette.isCalm ? 'Geist' : 'Fraunces';
  static String get ui => AppPalette.isCalm ? 'Geist' : 'Inter';
  static String get prayer => AppPalette.isCalm ? 'Geist' : 'Outfit';
  static String get reading => AppPalette.isCalm ? 'Geist' : 'Newsreader';
  static FontWeight get titleWeight => AppPalette.isCalm ? FontWeight.w500 : FontWeight.w600;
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
