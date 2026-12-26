import 'package:auraaq/app/router.dart';
import 'package:auraaq/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/library/reader_settings_test.dart' show io;
import '../helpers.dart';

/// Automated checks only: no overflow at 2x text, in light and dark, and every tap target is
/// big enough and labelled. This does not replace trying the app with TalkBack.
void main() {
  for (final part in SettingsPart.values) {
    testWidgets('Settings, ${part.name}: fits at 2x text, targets labelled and big enough', (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      final handle = t.ensureSemantics();
      await t.pumpWidget(env.app);
      await io(t);
      ProviderScope.containerOf(t.element(find.byType(NavigationBar)), listen: false).read(routerProvider).push('${Routes.settings}/${part.name}');
      await io(t);
      expect(find.byKey(const Key('settings-part')), findsOneWidget);
      expect(t.takeException(), isNull);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }

  for (final dark in [false, true]) {
    for (final tab in ['Home', 'Library', 'Planner', 'Vault', 'Settings']) {
      testWidgets(
        '$tab: ${dark ? 'dark' : 'light'}, text 2x, targets labelled and big enough',
        (t) async {
          t.view.physicalSize = const Size(411, 890);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = 2.0;
          t.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(() {
            t.view.reset();
            t.platformDispatcher.clearAllTestValues();
          });
          final env = await TestEnv.create();
          addTearDown(env.db.close);
          final handle = t.ensureSemantics();
          await t.pumpWidget(env.app);
          await io(t);
          if (tab == 'Planner') {
            await goPlanner(t);
            await io(t);
          } else if (tab != 'Home') {
            await t.tap(
              find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(tab),
              ),
            );
            await io(t);
          }
          expect(
            t.takeException(),
            isNull,
            reason: 'no overflow or error at 2x text',
          );
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 1));
        },
      );
    }
  }
}
