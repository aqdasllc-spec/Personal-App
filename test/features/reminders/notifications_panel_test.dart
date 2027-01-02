import 'package:auraaq/app/app.dart';
import 'package:auraaq/features/reminders/reminder_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import 'fake_scheduler.dart';

void main() {
  testWidgets('Settings shows the status of notifications, and its test buttons reach the phone', (t) async {
    t.view.physicalSize = const Size(411, 890);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final env = await TestEnv.create(), sch = FakeScheduler();
    addTearDown(env.db.close);
    await t.pumpWidget(ProviderScope(overrides: [...env.overrides, reminderSchedulerProvider.overrideWithValue(sch)], child: const AuraaqApp()));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings')));
    await t.pumpAndSettle();
    await openSettingsPart(t, 'notifications');
    await t.pumpAndSettle();
    expect(find.text('Allowed'), findsWidgets);
    for (final k in ['notif-test-now', 'notif-test-later']) {
      await t.ensureVisible(find.byKey(Key(k)));
      await t.pump();
      await t.tap(find.byKey(Key(k)), warnIfMissed: false);
      await t.pumpAndSettle();
    }
    expect((sch.testNow, sch.testLater), (1, 1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
