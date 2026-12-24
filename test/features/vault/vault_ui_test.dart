import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/app/app.dart';
import 'package:auraaq/features/backup/backup_controller.dart';
import 'package:auraaq/features/library/application/export_notes.dart';
import 'package:auraaq/features/planner/application/planner_controller.dart' show reminderSchedulerProvider;
import 'package:auraaq/features/vault/data/vault_crypto.dart';
import 'package:auraaq/features/vault/data/vault_ports.dart';
import 'package:auraaq/features/vault/domain/paper.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;
import '../planner/planner_ui_test.dart' show FakeScheduler;
import 'vault_harness.dart';

void main() {
  void vaultTest(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
    try {
      await body(t);
      expect(t.takeException(), isNull);
    } finally {
      await endApp(t); // also after a failure: an app left running blocks the next test
    }
  });

  vaultTest('first time: passphrase, recovery code that must be ticked, then an empty vault', (t) async {
    final env = await TestEnv.create();
    await startVault(t, env);
    await tapKey(t, 'vault-start');
    await t.enterText(find.byKey(const Key('vault-pass')), 'short');
    await tapKey(t, 'vault-next');
    expect(find.byKey(const Key('vault-setup-error')), findsOneWidget);
    await t.enterText(find.byKey(const Key('vault-pass')), vaultPass);
    await t.enterText(find.byKey(const Key('vault-pass-again')), 'green lamp over watet');
    await tapKey(t, 'vault-next');
    expect(find.textContaining('not the same'), findsOneWidget);
    await t.enterText(find.byKey(const Key('vault-pass-again')), vaultPass);
    await tapKey(t, 'vault-next');
    expect(find.byKey(const Key('vault-code')), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const Key('vault-finish'))).onPressed, isNull, reason: 'not before the code is written down');
    expect(await vaultServiceOf(env).exists(), isFalse);
    await tapKey(t, 'vault-written');
    await tapKey(t, 'vault-finish');
    expect(find.textContaining('0 papers, only on this phone'), findsOneWidget);
    expect(env.screenGuard.log, [true], reason: 'screenshots are blocked from the first vault screen on');
    await openTab(t, 'Home');
    expect(env.screenGuard.log, [true, false]);
  });

  vaultTest('wrong passphrase, then five tries and a wait; the recovery code must be typed and is never shown', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    await startVault(t, env);
    expect(find.text('Passport'), findsNothing);
    await unlock(t, 'nope nope');
    expect(find.byKey(const Key('vault-lock-error')), findsOneWidget);
    await tapKey(t, 'vault-forgot');
    expect(find.byKey(const Key('vault-code')), findsNothing);
    expect(find.byKey(const Key('vault-code-field')), findsOneWidget);
    await tapKey(t, 'vault-forgot');
    for (var i = 0; i < 4; i++) {
      await unlock(t, 'wrong $i');
    }
    expect(find.byKey(const Key('vault-wait')), findsOneWidget);
    expect(find.byKey(const Key('vault-pass-field')), findsNothing);
  });

  vaultTest('the recovery code opens it, then asks for a new passphrase and gives a new code', (t) async {
    final env = await TestEnv.create();
    env.vaultNow = () => vaultToday;
    final s = vaultServiceOf(env);
    final d = (await t.runAsync(() => s.prepare(vaultPass)))!;
    await t.runAsync(() => s.commit(d, fingerprint: false));
    await startVault(t, env);
    await tapKey(t, 'vault-forgot');
    await t.enterText(find.byKey(const Key('vault-code-field')), RecoveryCode.groups(d.recoveryCode).join(' ').toLowerCase());
    await tapKey(t, 'vault-open');
    expect(find.text('Choose a new passphrase'), findsOneWidget);
    expect(find.byKey(const Key('vault-search')), findsNothing);
    await t.enterText(find.byKey(const Key('vault-pass')), 'seven brown foxes walk');
    await t.enterText(find.byKey(const Key('vault-pass-again')), 'seven brown foxes walk');
    await tapKey(t, 'vault-next');
    await tapKey(t, 'vault-written');
    await tapKey(t, 'vault-finish');
    expect(find.byKey(const Key('vault-search')), findsOneWidget);
    s.lock();
    await t.runAsync(() async {
      await expectLater(s.openWithRecoveryCode(d.recoveryCode), throwsA(isA<WrongSecretException>()));
      await s.openWithPassphrase('seven brown foxes walk');
    });
  });

  vaultTest('fingerprint opens it; leaving locks it after a minute, wherever you were inside it', (t) async {
    final env = await vaultEnv(t, papers: samplePapers, fingerprint: true);
    var now = vaultToday;
    env.vaultNow = () => now;
    await startVault(t, env);
    await io(t);
    expect(find.byKey(const Key('id-p0')), findsOneWidget, reason: 'the fingerprint is asked for at once');
    env.authenticator.succeed = false;
    await tapKey(t, 'id-p0');
    expect(find.byKey(const Key('paper-status')), findsOneWidget);
    // away for half a minute: still open
    away(t);
    now = now.add(const Duration(seconds: 30));
    await t.pump(const Duration(seconds: 30));
    backAgain(t);
    await io(t);
    expect(find.byKey(const Key('paper-status')), findsOneWidget);
    // away longer, with the delete question open: nothing of the paper is left on the screen
    await tapKey(t, 'paper-menu');
    await t.tap(find.text('Delete'));
    await io(t);
    expect(find.byKey(const Key('paper-delete-yes')), findsOneWidget);
    away(t);
    now = now.add(const Duration(minutes: 2));
    backAgain(t);
    await io(t);
    expect(find.byKey(const Key('paper-delete-yes')), findsNothing);
    expect(find.byKey(const Key('paper-status')), findsNothing);
    expect(find.text('The vault is locked'), findsWidgets);
  });

  vaultTest('search by name, by words inside and by number; status filters; the drawer opens in place', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    await startVault(t, env);
    await unlock(t);
    expect(find.text('Expired 1'), findsOneWidget);
    expect(find.text('Renew soon 3'), findsOneWidget);
    await t.enterText(find.byKey(const Key('vault-search')), 'engineer');
    await io(t);
    expect(find.text('5 papers, best match first'), findsOneWidget);
    expect(t.getTopLeft(find.byKey(const Key('paper-p6'))).dy, lessThan(t.getTopLeft(find.byKey(const Key('paper-p7'))).dy), reason: 'names before words inside');
    expect(find.byKey(const Key('vault-add')), findsNothing, reason: 'nothing covers the results');
    await t.enterText(find.byKey(const Key('vault-search')), '736');
    await io(t);
    expect(find.byKey(const Key('paper-p0')), findsOneWidget);
    await t.enterText(find.byKey(const Key('vault-search')), 'zebra');
    await io(t);
    expect(find.textContaining('Nothing found'), findsOneWidget);
    await t.tap(find.byTooltip('Clear'));
    await io(t);
    await t.tap(find.text('Expired 1'));
    await io(t);
    expect(find.byKey(const Key('paper-p4')), findsOneWidget);
    expect(find.byKey(const Key('vault-hits')), findsOneWidget);
    await t.tap(find.text('Expired 1'));
    await io(t);
    await tapKey(t, 'drawer-education');
    expect(find.byKey(const Key('tray-paper-p4')), findsOneWidget);
    expect(await env.store.state('vault_drawer'), 'education', reason: 'the same drawer is open next time');
    await tapKey(t, 'dates-and-list');
    expect(find.text('Needs action'), findsOneWidget);
    expect(find.text('Expired 50 days ago'), findsOneWidget);
    expect(find.text('28 days left'), findsOneWidget);
    expect(find.text('No expiry'), findsWidgets);
  });

  vaultTest('add the new one: the date is read, must be confirmed by saving, and the old paper goes to the archive', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    final sched = FakeScheduler();
    await startVault(t, env, app: ProviderScope(overrides: [...env.overrides, reminderSchedulerProvider.overrideWithValue(sched)], child: const AuraaqApp()));
    expect(sched.vault, isNotEmpty);
    expect(sched.vault.map((r) => r.title).join(), isNot(contains('Passport')), reason: 'reminders do not say what is in the vault');
    await unlock(t);
    await tapKey(t, 'drawer-education');
    await tapKey(t, 'tray-paper-p5');
    await tapKey(t, 'paper-renew');
    env.paperSource.next = [picture()];
    env.paperReader.lines = const [PaperLine(0, 'Valid until 18 Jan 2028', [.1, .8, .6, .85])];
    await tapKey(t, 'add-scan');
    expect(find.text('18 January 2028'), findsOneWidget);
    expect(find.byKey(const Key('date-read')), findsOneWidget);
    await tapKey(t, 'paper-save');
    await until(t, () => find.byKey(const Key('paper-save')).evaluate().isEmpty);
    final s = vaultServiceOf(env);
    final (all, _) = (await t.runAsync(() async {
      await s.openWithPassphrase(vaultPass);
      return s.load();
    }))!;
    final mine = all.where((p) => p.name == 'Fire safety training').toList();
    expect(mine, hasLength(2));
    expect(mine.where((p) => p.archivedAt != null).single.id, 'p5');
    expect(mine.where((p) => p.active).single.expires, DateTime(2028, 1, 18));
    expect(find.text('Renew soon 2'), findsNothing, reason: 'still on the old paper; the header is behind it');
  });

  vaultTest('a paper that normally ends cannot be saved without a date or "It never ends"', (t) async {
    final env = await vaultEnv(t);
    await startVault(t, env);
    await unlock(t);
    env.paperSource.next = [pdfPages(2, 'My driving licence.pdf')];
    await tapKey(t, 'vault-add');
    await tapKey(t, 'add-file');
    expect(t.widget<TextField>(find.byKey(const Key('paper-name'))).controller!.text, 'My driving licence');
    await tapKey(t, 'paper-save');
    expect(find.textContaining('Choose the last valid day'), findsOneWidget);
    await tapKey(t, 'paper-never');
    await tapKey(t, 'paper-save');
    await toTop(t);
    expect(find.text('1 paper, only on this phone'), findsOneWidget);
    // something that is no picture and no PDF
    env.paperSource.next = [Incoming('x.jpg', Uint8List.fromList('broken'.codeUnits))];
    await t.tap(find.text('Add another'));
    await io(t);
    await tapKey(t, 'add-photo');
    expect(find.textContaining('could not be opened'), findsOneWidget);
  });

  group('sharing', () {
    vaultTest('a job copy hides the number and is stamped; the history keeps the purpose, not the person', (t) async {
      final env = await vaultEnv(t, papers: samplePapers);
      await startVault(t, env, app: ProviderScope(overrides: [...env.overrides, ...env.shareOverrides], child: const AuraaqApp()));
      await unlock(t);
      await tapKey(t, 'id-share-p0');
      expect(find.byKey(const Key('share-send')), findsNothing, reason: 'the purpose comes first');
      await tapKey(t, 'purpose-visa');
      expect(t.widget<SwitchListTile>(find.byKey(const Key('share-hide'))).value, isFalse);
      await tapKey(t, 'purpose-job');
      expect(t.widget<SwitchListTile>(find.byKey(const Key('share-hide'))).value, isTrue);
      env.pageDrawer.drawn.clear();
      await tapKey(t, 'share-send');
      await until(t, () => env.sharedFiles.isNotEmpty);
      final page = env.pageDrawer.drawn.last;
      expect(page.words, 'Only for job application, 23 December 2026');
      expect(page.covers.single.t, .7);
      expect(env.sharedFiles.single.$1, 'Passport.pdf');
      final s = vaultServiceOf(env);
      final (all, _) = (await t.runAsync(() async {
        await s.openWithPassphrase(vaultPass);
        return s.load();
      }))!;
      expect(all.firstWhere((p) => p.id == 'p0').shares.single.purpose, 'for a job');
    });

    vaultTest('when the number cannot be found nothing is sent until it is covered by hand', (t) async {
      final env = await vaultEnv(t, papers: samplePapers);
      await startVault(t, env, app: ProviderScope(overrides: [...env.overrides, ...env.shareOverrides], child: const AuraaqApp()));
      await unlock(t);
      await tapKey(t, 'id-share-p2');
      await tapKey(t, 'purpose-job');
      await tapKey(t, 'share-send');
      expect(find.byKey(const Key('share-error')), findsOneWidget);
      expect(env.sharedFiles, isEmpty);
      await tapKey(t, 'cover-by-hand');
      final area = find.byKey(const Key('cover-area'));
      await t.ensureVisible(area);
      await t.pump();
      final r = t.getRect(area);
      await t.dragFrom(r.topLeft + Offset(r.width * .2, r.height * .5), Offset(r.width * .4, r.height * .1));
      await io(t);
      expect(find.byKey(const Key('cover-undo')), findsOneWidget);
      env.pageDrawer.drawn.clear();
      await tapKey(t, 'share-send');
      await until(t, () => env.sharedFiles.isNotEmpty);
      expect(env.sharedFiles, hasLength(1));
      expect(env.pageDrawer.drawn.last.covers.single.r, closeTo(.6, .06));
    });

    vaultTest('a pack chooses its papers, shows what is missing, and goes as one PDF', (t) async {
      final env = await vaultEnv(t, papers: samplePapers);
      await startVault(t, env, app: ProviderScope(overrides: [...env.overrides, ...env.shareOverrides], child: const AuraaqApp()));
      await unlock(t);
      expect(find.text('All 5 papers ready'), findsOneWidget);
      await tapKey(t, 'pack-visa');
      expect(find.text('Still needed'), findsOneWidget);
      expect(find.byKey(const Key('need-bank')), findsOneWidget);
      await tapKey(t, 'several-next');
      expect(find.textContaining('2 papers, as one PDF'), findsOneWidget);
      expect(find.byKey(const Key('share-send')), findsOneWidget, reason: 'the purpose is known from the pack');
      await tapKey(t, 'share-send');
      await until(t, () => env.sharedFiles.isNotEmpty);
      expect(env.sharedFiles.single.$1, '2 papers.pdf');
    });
  });

  vaultTest('delete goes to the bin with undo; after 30 days it is gone', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    await startVault(t, env);
    await unlock(t);
    await tapKey(t, 'id-p3');
    await tapKey(t, 'paper-menu');
    await t.tap(find.text('Delete'));
    await io(t);
    await tapKey(t, 'paper-delete-yes');
    await toTop(t);
    expect(find.text('12 papers, only on this phone'), findsOneWidget);
    await tapKey(t, 'vault-settings');
    await tapKey(t, 'vault-bin');
    expect(find.byKey(const Key('kept-p3')), findsOneWidget);
    expect(find.text('30 days left'), findsOneWidget);
    final files = env.vaultDir.listSync().whereType<File>().length;
    env.vaultNow = () => vaultToday.add(const Duration(days: 31));
    await t.pageBack();
    await io(t);
    await t.pageBack();
    await io(t);
    await tapKey(t, 'vault-lock-now');
    await unlock(t);
    expect(env.vaultDir.listSync().whereType<File>().length, files - 1);
  });

  vaultTest('backup and restore on another phone: opens with the same passphrase, reminders work again', (t) async {
    final env = await vaultEnv(t, papers: samplePapers);
    late String saved;
    await startVault(
      t,
      env,
      app: ProviderScope(
        overrides: [
          ...env.overrides,
          shareFileProvider.overrideWithValue((f, _) async {
            saved = (await f.copy('${env.libraryDir.path}/b.auraaqvault')).path;
            return true;
          }),
        ],
        child: const AuraaqApp(),
      ),
    );
    await unlock(t);
    await tapKey(t, 'vault-settings');
    expect(find.text('You have no vault backup yet'), findsOneWidget);
    await tapKey(t, 'vault-backup');
    await until(t, () => find.text('Last backup today').evaluate().isNotEmpty);
    expect(find.text('Last backup today'), findsOneWidget);
    expect(String.fromCharCodes(File(saved).readAsBytesSync()), isNot(contains('Passport')));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 6));

    final other = await TestEnv.create();
    other.vaultNow = () => vaultToday;
    await startVault(t, other, app: ProviderScope(overrides: [...other.overrides, backupPickerProvider.overrideWithValue(() async => saved)], child: const AuraaqApp()));
    await tapKey(t, 'vault-restore');
    await until(t, () => find.text('The vault is locked').evaluate().isNotEmpty);
    expect(find.text('The vault is locked'), findsOneWidget);
    await unlock(t);
    expect(find.text('13 papers, only on this phone'), findsOneWidget);
    expect((await other.db.select(other.db.vaultPapers).get()).firstWhere((r) => r.id == 'p0').expiresDay, 20270514);
    await tapKey(t, 'id-p0');
    expect(find.text('This page could not be shown.'), findsNothing);
  });

  for (final dark in [false, true]) {
    vaultTest('every vault screen fits at double text size (${dark ? 'dark' : 'light'}), with labelled targets', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      t.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final handle = t.ensureSemantics();
      final env = await vaultEnv(t, papers: samplePapers);
      await startVault(t, env);
      Future<void> check(String where) async {
        expect(t.takeException(), isNull, reason: where);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: where);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline), reason: where);
      }

      await check('lock');
      await unlock(t);
      await check('vault');
      await tapKey(t, 'drawer-education');
      await check('open drawer');
      await tapKey(t, 'dates-and-list');
      await check('section');
      await tapKey(t, 'paper-p4');
      await check('paper');
      await tapKey(t, 'paper-renew');
      await check('add');
      env.paperSource.next = [picture()];
      await tapKey(t, 'add-scan');
      await check('details');
      await t.pageBack();
      await io(t);
      await tapKey(t, 'paper-share');
      await tapKey(t, 'purpose-person');
      await check('share');
      await t.pageBack();
      await io(t);
      await t.pageBack();
      await io(t);
      await t.pageBack();
      await io(t);
      await tapKey(t, 'pack-visa');
      await check('several');
      await t.pageBack();
      await io(t);
      await toTop(t);
      await tapKey(t, 'vault-settings');
      await check('settings');
      handle.dispose();
    });
  }
}
