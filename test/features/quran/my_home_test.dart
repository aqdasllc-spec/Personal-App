import 'package:auraaq/app/router.dart';
import 'package:auraaq/features/quran/prayer/masjid_quiet.dart';
import 'package:auraaq/features/quran/prayer/my_home.dart';
import 'package:auraaq/features/quran/prayer/occasion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../helpers.dart';

void main() {
  testWidgets('My home: marked here, typed, removed; the phone and a journey know it', (t) async {
    t.view.physicalSize = const Size(411, 890);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    env.masjids
      ..on = true
      ..now = const MasjidQuietState(fine: true)
      ..place = (24.7136, 46.6753);
    env.safar.on = true;
    Future<void> io() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(String k) async {
      await t.ensureVisible(find.byKey(Key(k)));
      await t.pump();
      await t.tap(find.byKey(Key(k)));
      await io();
    }

    await t.pumpWidget(env.app);
    await io();
    GoRouter.of(t.element(find.byType(Scaffold).first)).go(Routes.settings);
    await io();
    await tap('settings-home');
    expect(find.text('Not marked yet'), findsWidgets);
    final r = ProviderScope.containerOf(t.element(find.byKey(const Key('home-state'))));
    await tap('home-here');
    expect(find.text('Your home is marked'), findsOneWidget);
    expect(r.read(homePlaceProvider), (24.7136, 46.6753));
    expect(env.masjids.calls, contains('home'));

    await tap('home-type');
    await t.enterText(find.byKey(const Key('home-field')), '24.8, x');
    await t.pump();
    expect(t.widget<FilledButton>(find.byKey(const Key('home-save'))).onPressed, isNull);
    await t.enterText(find.byKey(const Key('home-field')), '24.80000, 46.70000');
    await t.pump();
    await t.tap(find.byKey(const Key('home-save')));
    await io();
    expect(r.read(homePlaceProvider), (24.8, 46.7));

    await r.read(occasionProvider.notifier).safar(true);
    await io();
    expect(env.safar.home, '24.8,46.7');
    await r.read(occasionProvider.notifier).safar(false);

    // read again, as after a restart
    r.invalidate(homePlaceProvider);
    r.read(homePlaceProvider);
    await io();
    expect(r.read(homePlaceProvider), (24.8, 46.7));
    await tap('home-remove');
    expect(r.read(homePlaceProvider), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
