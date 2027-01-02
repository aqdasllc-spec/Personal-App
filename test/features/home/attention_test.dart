import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/vault/data/vault_service.dart' show LockedPaper;
import 'package:auraaq/features/vault/domain/vault_reminders.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;
import '../vault/vault_harness.dart';

const _lahore = '{"lat":31.5204,"lng":74.3587,"place":"Lahore"}';

Future<void> openHomeTab(WidgetTester t, TestEnv env, {Size size = const Size(411, 890)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  addTearDown(env.db.close);
  await t.pumpWidget(env.app);
  await io(t);
  await io(t);
}

void main() {
  final red = find.byKey(const Key('vault-icon-ended'));

  /// How far the icon leans now.
  double lean(WidgetTester t) => t.widget<Transform>(find.ancestor(of: red, matching: find.byType(Transform)).first).transform.entry(1, 0).abs();

  Future<bool> sways(WidgetTester t) async {
    for (var i = 0; i < 90; i++) {
      await t.pump(const Duration(milliseconds: 100));
      if (lean(t) > .02) return true;
    }
    return false;
  }

  testWidgets('no ended paper: the Vault in the bar is as always', (t) async {
    final env = await TestEnv.create();
    await openHomeTab(t, env);
    expect(red, findsNothing);
    await endApp(t);
  });

  testWidgets('an ended paper: nothing on Home; the Vault turns red and sways until the vault was opened', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    await openHomeTab(t, env);
    expect(find.textContaining('expired'), findsNothing);
    expect(find.textContaining('backup'), findsNothing);
    expect(red, findsOneWidget);
    expect(await sways(t), isTrue);
    await t.runAsync(() => env.store.setState('vault_seen_ended', ''));
    await t.tap(red);
    await io(t);
    expect(find.text('The vault is locked'), findsOneWidget);
    expect(await t.runAsync(() => env.store.state('vault_seen_ended')), '', reason: 'the lock screen shows nothing yet');
    await unlock(t);
    await io(t);
    expect(find.byKey(const Key('vault-renew')), findsOneWidget);
    expect(await t.runAsync(() => env.store.state('vault_seen_ended')), isNotEmpty);
    await t.pump(const Duration(seconds: 2));
    expect(red, findsOneWidget, reason: 'red until it is renewed');
    expect(await sways(t), isFalse);
    await endApp(t);
  });

  test('a paper reminds the phone twice and never again: when it is time to renew, and on its last day', () {
    final now = DateTime(2027, 1, 2, 12);
    final list = vaultReminders([LockedPaper(id: 'a', expires: DateTime(2028, 1, 1), leadDays: const [183, 91, 30])], now);
    expect([for (final r in list) r.at], [DateTime(2027, 7, 2, 9), DateTime(2028, 1, 1, 9)]);
    expect(list.last.title, 'A paper in your vault ends today');
    expect(vaultReminders([LockedPaper(id: 'a', expires: DateTime(2026, 12, 1), leadDays: const [90, 30, 7])], now), isEmpty);
  });

  testWidgets('prayers are ticked on Home once their time has come; a second tap takes it back', (t) async {
    final env = await TestEnv.create();
    await t.runAsync(() => env.store.setState('prayer_settings', _lahore));
    await openHomeTab(t, env);
    expect(find.byKey(const Key('prayer-strip-next')), findsOneWidget);
    expect(find.byKey(const Key('home-pray-isha')), findsOneWidget);
    final begun = t.widgetList<InkWell>(find.byWidgetPredicate((w) => w is InkWell && '${w.key}'.contains('home-pray-') && w.onTap != null)).toList();
    if (begun.isNotEmpty) {
      final k = begun.first.key!;
      await t.ensureVisible(find.byKey(k));
      await t.pump();
      await t.tap(find.byKey(k));
      await io(t);
      expect(await t.runAsync(() => env.store.state('prayer_log')), contains(':1'));
      await t.tap(find.byKey(k));
      await io(t);
      expect(await t.runAsync(() => env.store.state('prayer_log')), isNot(contains(':1')));
    }
    await endApp(t);
  });
}
