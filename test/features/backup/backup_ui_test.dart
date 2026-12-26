import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/app/app.dart';
import 'package:auraaq/features/backup/auto_backup.dart';
import 'package:auraaq/features/backup/backup_controller.dart';
import 'package:auraaq/features/backup/backup_service.dart';
import 'package:auraaq/features/library/data/library_repository.dart';
import 'package:auraaq/features/planner/data/planner_repository.dart';
import 'package:auraaq/features/settings/backup_tiles.dart';

import '../../helpers.dart';

Future<void> settleB(WidgetTester t) async {
  for (var i = 0; i < 300; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    for (var k = 0; k < 3; k++) {
      await t.pump(const Duration(milliseconds: 40));
    }
    if (i > 3 && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await t.pumpAndSettle();
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

class Fakes {
  final shared = <File>[];
  bool dismiss = false;
  String? picked;
}

Future<(TestEnv, Fakes)> open(WidgetTester t, {Future<void> Function(TestEnv)? seed, String start = 'Settings'}) async {
  t.view.physicalSize = const Size(411, 890);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final env = await TestEnv.create();
  addTearDown(env.db.close);
  final f = Fakes();
  final tmp = Directory.systemTemp.createTempSync('bkout');
  if (seed != null) await t.runAsync(() => seed(env));
  await t.pumpWidget(ProviderScope(
    overrides: [
      ...env.overrides,
      backupTempDirProvider.overrideWithValue(() async => tmp),
      backupSharerProvider.overrideWithValue((file) async {
        f.shared.add(file);
        return !f.dismiss;
      }),
      backupPickerProvider.overrideWithValue(() async => f.picked),
    ],
    child: const AuraaqApp(),
  ));
  await settleB(t);
  await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(start)));
  await settleB(t);
  if (start == 'Settings') await openSettingsPart(t, 'backup');
  return (env, f);
}

Future<void> seedData(TestEnv env) async {
  final repo = PlannerRepository(env.store);
  await repo.saveTask(const TaskInput(title: 'Pay rent'));
  final lib = LibraryRepository(env.db, directory: env.libraryDir, inspector: FakePdfInspector());
  await lib.importPdf(await env.writePdf('Alpha.pdf', 12));
}

Future<void> scrollTo(WidgetTester t, Key k) async {
  await t.scrollUntilVisible(find.byKey(k), 300, scrollable: find.byType(Scrollable).first);
  await t.ensureVisible(find.byKey(k));
  await t.pump();
}

void main() {
  test('backup age wording', () {
    final now = DateTime(2026, 11, 6, 12);
    expect(backupAge(null, now), 'Never backed up');
    expect(backupAge(DateTime(2026, 11, 6, 8), now), startsWith('Last backup: today'));
    expect(backupAge(DateTime(2026, 11, 5, 23), now), startsWith('Last backup: yesterday'));
    expect(backupAge(DateTime(2026, 10, 30), now), startsWith('Last backup: 7 days ago'));
  });

  testWidgets('Settings: never backed up -> Back up now creates a file, shares it and records the time', (t) async {
    final (env, f) = await open(t, seed: seedData);
    await scrollTo(t, const Key('backup-status'));
    expect(find.text('Never backed up'), findsOneWidget);
    expect(find.textContaining('1 tasks · 0 events · 1 books'), findsOneWidget);
    await scrollTo(t, const Key('backup-now'));
    await t.tap(find.byKey(const Key('backup-now')));
    await settleB(t);
    expect(find.text('Protect with a password?'), findsOneWidget);
    await t.tap(find.byKey(const Key('backup-no-password')));
    await settleB(t);
    expect(f.shared.length, 1);
    expect(f.shared.single.existsSync(), isTrue);
    expect(f.shared.single.path, endsWith('.auraaq'));
    expect(await t.runAsync(() => env.store.state('last_backup_at')), isNotNull);
    await scrollTo(t, const Key('backup-status'));
    expect(find.textContaining('Last backup: today'), findsOneWidget);
    await end(t);
  });

  testWidgets('dismissing the share sheet does not count as a backup', (t) async {
    final (env, f) = await open(t, seed: seedData);
    f.dismiss = true;
    await scrollTo(t, const Key('backup-now'));
    await t.tap(find.byKey(const Key('backup-now')));
    await settleB(t);
    await t.tap(find.byKey(const Key('backup-no-password')));
    await settleB(t);
    expect(await t.runAsync(() => env.store.state('last_backup_at')), isNull);
    expect(find.text('Backup cancelled. Nothing was saved.'), findsOneWidget);
    await end(t);
  });

  testWidgets('Restore: pick a file, confirm, see what was added; a bad file shows a plain message', (t) async {
    // make a backup from a "source" device
    final src = await TestEnv.create();
    addTearDown(src.db.close);
    late File backup;
    await t.runAsync(() async {
      await seedData(src);
      final svc = backupServiceFor(src);
      backup = await svc.create(Directory.systemTemp.createTempSync('srcbk'));
    });
    final (env, f) = await open(t);
    await scrollTo(t, const Key('backup-restore'));

    final junk = File('${Directory.systemTemp.createTempSync('j').path}/x.auraaq')..writeAsStringSync('nope');
    f.picked = junk.path;
    await t.tap(find.byKey(const Key('backup-restore')));
    await settleB(t);
    expect(find.textContaining('not an Auraaq backup'), findsOneWidget);

    f.picked = backup.path;
    await scrollTo(t, const Key('backup-restore'));
    await t.tap(find.byKey(const Key('backup-restore')));
    await settleB(t);
    expect(find.text('Restore this backup?'), findsOneWidget);
    expect(find.textContaining('1 tasks · 0 events · 1 books'), findsOneWidget);
    await t.tap(find.byKey(const Key('restore-confirm')));
    await settleB(t);
    expect(find.text('Restore finished'), findsOneWidget);
    expect(find.textContaining('Added 1 tasks, 0 events, 1 books'), findsOneWidget);
    await t.tap(find.text('OK'));
    await settleB(t);
    expect((await t.runAsync(() => env.db.select(env.db.tasks).get()))!.single.title, 'Pay rent');
    expect((await t.runAsync(() => env.db.select(env.db.books).get()))!.length, 1);

    // restoring the same file again says there is nothing to add
    await scrollTo(t, const Key('backup-restore'));
    await t.tap(find.byKey(const Key('backup-restore')));
    await settleB(t);
    await t.tap(find.byKey(const Key('restore-confirm')));
    await settleB(t);
    expect(find.text('Nothing to add'), findsOneWidget);
    await t.tap(find.text('OK'));
    await settleB(t);
    await end(t);
  });

  testWidgets('Back up with a password: needs 8+ matching characters, produces an encrypted file; Cancel makes nothing', (t) async {
    final (env, f) = await open(t, seed: seedData);
    await scrollTo(t, const Key('backup-now'));
    await t.tap(find.byKey(const Key('backup-now')));
    await settleB(t);
    await t.tap(find.byKey(const Key('backup-cancel')));
    await settleB(t);
    expect(f.shared, isEmpty);

    await t.tap(find.byKey(const Key('backup-now')));
    await settleB(t);
    await t.enterText(find.byKey(const Key('backup-password')), 'short');
    await t.enterText(find.byKey(const Key('backup-password2')), 'short');
    await t.tap(find.byKey(const Key('backup-encrypt')));
    await t.pump();
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('backup-password')), 'long enough pw');
    await t.enterText(find.byKey(const Key('backup-password2')), 'different pw!!');
    await t.tap(find.byKey(const Key('backup-encrypt')));
    await t.pump();
    expect(find.textContaining('don\'t match'), findsOneWidget);
    await t.enterText(find.byKey(const Key('backup-password2')), 'long enough pw');
    await t.tap(find.byKey(const Key('backup-encrypt')));
    await settleB(t);
    expect(f.shared.length, 1);
    final bytes = await t.runAsync(() => f.shared.single.readAsBytes());
    expect(String.fromCharCodes(bytes!.take(8)), 'AURAAQEN');
    expect(find.textContaining('password protected'), findsWidgets);
    expect(await t.runAsync(() => env.store.state('last_backup_at')), isNotNull);
    await end(t);
  });

  testWidgets('Restore an encrypted backup: asks for the password, a wrong one is refused and asks again, the right one restores', (t) async {
    final src = await TestEnv.create();
    addTearDown(src.db.close);
    late File backup;
    await t.runAsync(() async {
      await seedData(src);
      final svc = BackupService(src.db, src.store, libraryDir: src.libraryDir, kdfIterations: 1000);
      backup = await svc.create(Directory.systemTemp.createTempSync('srcbk'), password: 'open sesame 1');
    });
    final (env, f) = await open(t);
    f.picked = backup.path;
    await scrollTo(t, const Key('backup-restore'));
    await t.tap(find.byKey(const Key('backup-restore')));
    await settleB(t);
    expect(find.text('Password needed'), findsOneWidget);
    await t.enterText(find.byKey(const Key('restore-password')), 'wrong one');
    await t.tap(find.byKey(const Key('restore-password-ok')));
    await settleB(t);
    expect(find.text('Wrong password, or the file is damaged.'), findsOneWidget, reason: 'asks again, with the reason');
    await t.enterText(find.byKey(const Key('restore-password')), 'open sesame 1');
    await t.tap(find.byKey(const Key('restore-password-ok')));
    await settleB(t);
    expect(find.text('Restore this backup?'), findsOneWidget);
    expect(find.textContaining('password protected'), findsOneWidget);
    await t.tap(find.byKey(const Key('restore-confirm')));
    await settleB(t);
    expect(find.text('Restore finished'), findsOneWidget);
    expect((await t.runAsync(() => env.db.select(env.db.tasks).get()))!.single.title, 'Pay rent');
    await t.tap(find.text('OK'));
    await settleB(t);
    await end(t);
  });

  testWidgets('Home nudges to back up once there is data, and stops after a backup', (t) async {
    final (env, _) = await open(t, seed: seedData, start: 'Home');
    expect(find.descendant(of: find.byKey(const Key('home-attention')), matching: find.textContaining('Time to make a backup')), findsOneWidget);
    await t.runAsync(() => env.store.setState('last_backup_at', '${DateTime.now().millisecondsSinceEpoch}'));
    await end(t);
    final (_, _) = await open(t, seed: (e) async {
      await seedData(e);
      await e.store.setState('last_backup_at', '${DateTime.now().millisecondsSinceEpoch}');
    }, start: 'Home');
    expect(find.textContaining('Time to make a backup'), findsNothing);
    await end(t);
  });

  testWidgets('a fresh install has no nudge (nothing to lose yet)', (t) async {
    await open(t, start: 'Home');
    expect(find.textContaining('Time to make a backup'), findsNothing);
    await end(t);
  });

  testWidgets('every week: chooses a folder, saves at once, again only after a week, says when it failed, and can be switched off', (t) async {
    final (env, _) = await open(t, seed: seedData);
    await scrollTo(t, const Key('backup-weekly'));
    await t.tap(find.byKey(const Key('backup-weekly')));
    await settleB(t);
    await t.tap(find.byKey(const Key('backup-no-password')));
    await settleB(t);
    for (var i = 0; i < 40 && find.textContaining('Documents/Auraaq ·').evaluate().isEmpty; i++) {
      await settleB(t);
    }
    expect(env.backupFolder.saved, hasLength(1));
    expect(find.textContaining('Documents/Auraaq · the newest 2'), findsOneWidget);
    final c = ProviderScope.containerOf(t.element(find.byType(BackupTiles))), auto = c.read(autoBackupProvider.notifier);
    final now = DateTime.now();
    await t.runAsync(() => auto.runIfDue(now: now.add(const Duration(days: 6))));
    expect(env.backupFolder.saved, hasLength(1), reason: 'not yet a week');
    await t.runAsync(() => auto.runIfDue(now: now.add(const Duration(days: 8))));
    expect(env.backupFolder.saved, hasLength(2));
    final good = c.read(autoBackupProvider).at;
    env.backupFolder.broken = true;
    await t.runAsync(auto.run);
    await settleB(t);
    expect(find.textContaining('The last try failed'), findsOneWidget);
    expect(c.read(autoBackupProvider).at, good, reason: 'a failed one is not a backup');
    env.backupFolder.chosen = null;
    await t.runAsync(auto.run);
    await settleB(t);
    expect(find.textContaining('Choose it again'), findsOneWidget);
    await scrollTo(t, const Key('backup-weekly'));
    await t.tap(find.byKey(const Key('backup-weekly')));
    await settleB(t);
    expect(c.read(autoBackupProvider).on, isFalse);
    await end(t);
  });

  testWidgets('every week: a password is kept in the safe store, and goes when it is switched off', (t) async {
    final (env, _) = await open(t);
    final auto = ProviderScope.containerOf(t.element(find.byType(BackupTiles))).read(autoBackupProvider.notifier);
    await t.runAsync(() => auto.turnOn('long password'));
    expect(env.backupFolder.saved, hasLength(1));
    expect(await env.vaultKeys.read(AutoBackupController.passwordKey), 'long password');
    expect(await t.runAsync(() => env.store.state(AutoBackupController.key)), isNot(contains('long password')));
    await t.runAsync(auto.turnOff);
    expect(await env.vaultKeys.read(AutoBackupController.passwordKey), isNull);
    env.backupFolder.offer = null;
    expect(await t.runAsync(() => auto.turnOn('')), isFalse, reason: 'went back without a folder');
    await settleB(t);
    await end(t);
  });
}
