import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/tokens.dart';
import 'calm.dart' show redrawAll;
import 'providers.dart';

/// The colour scheme and light / dark / as the phone. Kept on this device.
typedef Appearance = ({AppPalette palette, ThemeMode mode});

/// A new name since the night theme (1.7.8): everyone sees it once, and what they choose from then on stays.
const appearanceKey = 'appearance_night';

Appearance parseAppearance(String? raw) {
  final p = (raw ?? '').split('|');
  return (
    palette: AppPalette.choices.where((x) => x.name == p.first).firstOrNull ?? AppPalette.standard,
    mode: ThemeMode.values.where((x) => p.length > 1 && x.name == p[1]).firstOrNull ?? (raw == null ? ThemeMode.dark : ThemeMode.system),
  );
}

class AppearanceController extends Notifier<Appearance> {
  AppearanceController([this.initial]);

  /// Read before the first frame, so the app never opens in one colour and jumps to another.
  final Appearance? initial;

  @override
  Appearance build() {
    final a = initial ?? parseAppearance(null);
    AppPalette.active = a.palette;
    return a;
  }

  void set({AppPalette? palette, ThemeMode? mode}) {
    final a = (palette: palette ?? state.palette, mode: mode ?? state.mode);
    final redraw = a.palette != state.palette;
    if (!AppPalette.isCalm) AppPalette.active = a.palette;
    state = a;
    ref.read(syncedStoreProvider).setState(appearanceKey, '${a.palette.name}|${a.mode.name}');
    if (redraw) redrawAll();
  }
}

final appearanceProvider = NotifierProvider<AppearanceController, Appearance>(AppearanceController.new);
