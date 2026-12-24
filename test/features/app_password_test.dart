import 'package:auraaq/app/providers.dart';
import 'package:auraaq/features/security/app_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';
import 'library/reader_settings_test.dart' show io;

void main() {
  group('the password itself', () {
    late DateTime now;
    late Map<String, Object?> saved;
    late AppLockController n;
    late ProviderContainer c;
    setUp(() {
      now = DateTime(2026, 12, 24, 9);
      saved = {};
      n = AppLockController(
        authenticator: FakeAuthenticator(),
        now: () => now,
        persistEnabled: (v) async => saved['on'] = v,
        persistPassword: (v) async => saved['check'] = v,
        check: fastPasswordCheck,
      );
      c = ProviderContainer(overrides: [appLockProvider.overrideWith(() => n)]);
      addTearDown(c.dispose);
      c.read(appLockProvider);
    });

    test('is kept only as a salted check, and turns the lock on', () async {
      await n.setPassword('garden 7');
      expect(saved['on'], isTrue);
      expect('${saved['check']}', isNot(contains('garden')));
      expect(await fastPasswordCheck.make('garden 7'), isNot(saved['check']), reason: 'a new salt each time');
      expect(c.read(appLockProvider).enabled, isTrue);
      expect(await n.isPassword('garden 7'), isTrue);
      expect(await n.isPassword('Garden 7'), isFalse);
    });

    test('five wrong tries cost a wait, and the right one does not work until it is over', () async {
      await n.setPassword('garden 7');
      for (var i = 0; i < 5; i++) {
        expect(await n.unlockWithPassword('no$i'), isFalse);
      }
      expect(n.wait, const Duration(seconds: 30));
      expect(await n.unlockWithPassword('garden 7'), isFalse);
      now = now.add(const Duration(seconds: 31));
      expect(await n.unlockWithPassword('wrong'), isFalse);
      expect(n.wait, const Duration(seconds: 60), reason: 'longer each time');
      now = now.add(const Duration(seconds: 61));
      expect(await n.unlockWithPassword('garden 7'), isTrue);
      expect(n.wait, Duration.zero);
    });

    test('turning it off needs it', () async {
      await n.setPassword('garden 7');
      expect(await n.removePassword('x'), isFalse);
      expect(c.read(appLockProvider).enabled, isTrue);
      expect(await n.removePassword('garden 7'), isTrue);
      expect(saved, {'on': false, 'check': null});
      expect(c.read(appLockProvider).hasPassword, isFalse);
    });
  });

  testWidgets('the app opens with the password, not with a wrong one', (t) async {
    final env = await TestEnv.create(lockPassword: 'garden 7');
    addTearDown(env.db.close);
    await t.pumpWidget(env.app);
    await io(t);
    expect(find.byKey(const Key('lock-password')), findsOneWidget);
    await t.enterText(find.byKey(const Key('lock-password')), 'nope');
    await t.tap(find.byKey(const Key('lock-open')));
    await io(t);
    expect(find.text('That is not the password.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('lock-password')), 'garden 7');
    await t.tap(find.byKey(const Key('lock-open')));
    await io(t);
    expect(find.byKey(const Key('lock-password')), findsNothing);
    expect(find.text('Planner'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('forgotten: the phone checks who it is, then a new one is chosen', (t) async {
    final env = await TestEnv.create(lockPassword: 'garden 7');
    addTearDown(env.db.close);
    env.authenticator.succeed = false;
    await t.pumpWidget(env.app);
    await io(t);
    await t.tap(find.byKey(const Key('lock-forgot')));
    await io(t);
    expect(find.byKey(const Key('app-password-new')), findsNothing, reason: 'someone else');
    env.authenticator.succeed = true;
    await t.tap(find.byKey(const Key('lock-forgot')));
    await io(t);
    await t.enterText(find.byKey(const Key('app-password-new')), 'river 12');
    await t.enterText(find.byKey(const Key('app-password-again')), 'river 13');
    await t.tap(find.byKey(const Key('app-password-save')));
    await io(t);
    expect(find.text('The two are not the same.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('app-password-again')), 'river 12');
    await t.tap(find.byKey(const Key('app-password-save')));
    await io(t);
    expect(t.takeException(), isNull);
    expect(find.byKey(const Key('app-password-new')), findsNothing);
    expect(find.byKey(const Key('lock-password')), findsNothing);
    expect(find.text('Planner'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('first run: after the tour it offers a password; no account anywhere', (t) async {
    final env = await TestEnv.create(showWelcome: true);
    env.auth.cloudAvailable = false;
    addTearDown(env.db.close);
    await t.pumpWidget(env.app);
    await io(t);
    await t.tap(find.byKey(const Key('welcome-skip')));
    await io(t);
    expect(find.byKey(const Key('app-password-new')), findsOneWidget);
    await t.tap(find.byKey(const Key('app-password-later')));
    await io(t);
    await t.tap(find.text('Settings').last);
    await io(t);
    expect(find.byKey(const Key('settings-account')), findsNothing);
    await openSettingsPart(t, 'security');
    expect(find.byKey(const Key('app-password-set')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
