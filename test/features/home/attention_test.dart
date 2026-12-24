import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/planner/data/planner_repository.dart';
import 'package:auraaq/features/planner/domain/agenda.dart' show addDays;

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
  testWidgets('nothing to do: no amber line', (t) async {
    final env = await TestEnv.create();
    await openHomeTab(t, env);
    expect(find.byKey(const Key('home-attention')), findsNothing);
    await endApp(t);
  });

  testWidgets('one line sums up late tasks and vault papers without naming a paper; Done ticks it off; Unlock goes to the vault', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    final today = DateTime.now();
    await t.runAsync(() async {
      final repo = PlannerRepository(env.store);
      await repo.saveTask(TaskInput(title: 'Electricity bill', due: addDays(DateTime(today.year, today.month, today.day), -1)));
      await repo.saveTask(TaskInput(title: 'Call the clinic', due: addDays(DateTime(today.year, today.month, today.day), 1)));
    });
    await openHomeTab(t, env);
    final line = find.byKey(const Key('home-attention'));
    expect(find.descendant(of: line, matching: find.text('Electricity bill is overdue')), findsOneWidget);
    expect(find.descendant(of: line, matching: find.text('+4')), findsOneWidget, reason: 'an expired paper, one ending, the task of tomorrow, the vault backup');
    expect(find.textContaining('English test'), findsNothing);
    await tapKey(t, 'home-attention');
    expect(find.text('Due tomorrow'), findsOneWidget);
    expect(find.text('A paper expired 50 days ago'), findsOneWidget);
    expect(find.text('A paper ends in 13 days'), findsOneWidget);
    expect(find.textContaining('English test'), findsNothing);
    expect(find.byKey(const Key('attention-vault-backup')), findsOneWidget);
    final id = (await t.runAsync(() => env.db.select(env.db.tasks).get()))!.firstWhere((x) => x.title == 'Electricity bill').id;
    await tapKey(t, 'attention-done-$id');
    expect(find.text('Electricity bill'), findsNothing);
    await tapKey(t, 'attention-unlock');
    expect(find.text('The vault is locked'), findsOneWidget);
    await endApp(t);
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
