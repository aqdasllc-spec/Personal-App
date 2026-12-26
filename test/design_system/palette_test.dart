import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/app/appearance.dart';
import 'package:auraaq/design_system/tokens.dart';

import '../features/library/reader_settings_test.dart' show io;
import '../features/vault/vault_harness.dart' show endApp;
import '../helpers.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  test('every colour scheme can be read: text at least 4.5:1 on whatever it stands on, light and dark', () {
    for (final p in AppPalette.values) {
      for (final c in [p.light, p.dark]) {
        for (final (what, f, on) in [
          for (final bg in [c.bg, c.surface, c.surface2]) ...[('text', c.text, bg), ('muted', c.textMuted, bg), ('accent', c.accent, bg)],
          for (final bg in [c.bg, c.surface]) ...[('brass', c.brass, bg), ('danger', c.danger, bg), ('ok', c.ok, bg)],
          ('on accent', c.onAccent, c.accent),
          ('accent on soft', c.accent, c.accentSoft),
        ]) {
          expect(contrast(f, on), greaterThanOrEqualTo(4.5), reason: '${p.name}: $what');
        }
      }
      for (final bg in [p.deep.top, p.deep.bottom]) {
        for (final f in [p.deep.cream, p.deep.creamMuted, p.deep.gold, p.deep.goldLight]) {
          expect(contrast(f, bg), greaterThanOrEqualTo(4.5), reason: '${p.name}: deep card');
        }
      }
    }
  });

  test('the choice is read back; nonsense gives Night and the mode of the phone', () {
    expect(parseAppearance('midnight|dark'), (palette: AppPalette.midnight, mode: ThemeMode.dark));
    expect(parseAppearance('emerald|system').palette, AppPalette.emerald, reason: 'a chosen scheme stays');
    expect(parseAppearance('plum|light'), (palette: AppPalette.midnight, mode: ThemeMode.light), reason: 'a scheme that is gone becomes Night; light stays');
    expect(parseAppearance(null), (palette: AppPalette.midnight, mode: ThemeMode.dark), reason: 'night blue and gold until something else is chosen');
    expect(parseAppearance('red|x'), (palette: AppPalette.midnight, mode: ThemeMode.system));
  });

  testWidgets('Settings: choosing Emerald and Light changes the whole app at once and is remembered', (t) async {
    addTearDown(() => AppPalette.active = AppPalette.standard);
    t.view.physicalSize = const Size(390, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    await t.pumpWidget(env.app);
    await io(t);
    await io(t);
    await t.tap(find.text('Settings').last);
    await io(t);
    await openSettingsPart(t, 'appearance');
    final m = find.byKey(const Key('palette-emerald'));
    await t.scrollUntilVisible(m, 200, scrollable: find.byType(Scrollable).last);
    await t.ensureVisible(m);
    await t.pump();
    await t.tap(m);
    await io(t);
    expect(t.element(m).colors.accent, AppPalette.emerald.dark.accent);
    await t.scrollUntilVisible(find.text('Light'), 200, scrollable: find.byType(Scrollable).last);
    await t.ensureVisible(find.text('Light'));
    await t.pump();
    await t.tap(find.text('Light'));
    await io(t);
    await io(t);
    expect(t.element(find.byKey(const Key('theme-mode'))).colors.bg, AppPalette.emerald.light.bg);
    expect(await t.runAsync(() => env.store.state(appearanceKey)), 'emerald|light');
    await endApp(t);
  });
}
