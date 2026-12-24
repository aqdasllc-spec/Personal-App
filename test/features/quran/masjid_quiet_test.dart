import 'package:auraaq/app/router.dart';
import 'package:auraaq/features/quran/prayer/masjid_quiet.dart';
import 'package:auraaq/features/quran/prayer/masjid_quiet_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

void main() {
  Future<TestEnv> open(WidgetTester t, {bool on = true, double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 1400);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    env.masjids.on = on;
    await t.pumpWidget(env.app);
    await io(t);
    ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false).read(routerProvider).push(Routes.prayer);
    await io(t);
    return env;
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await io(t);
    await t.tap(find.byKey(Key(key)));
    await io(t);
  }

  testWidgets('switching on explains first, asks one thing at a time, then finds masjids', (t) async {
    final env = await open(t);
    await tap(t, 'masjid-open');
    await tap(t, 'masjid-switch');
    expect(find.textContaining('even when the app is closed'), findsOneWidget);
    expect(env.masjids.calls, isNot(contains('askFine')), reason: 'nothing is asked before the explanation');
    await t.tap(find.text('Not now'));
    await io(t);
    expect(env.masjids.now.enabled, isFalse);

    await tap(t, 'masjid-switch');
    await tap(t, 'masjid-agree');
    expect(env.masjids.calls.last, 'askFine');
    env.masjids.allow(fine: true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await io(t);
    await tap(t, 'masjid-background');
    expect(env.masjids.calls.last, 'askBackground');
    env.masjids.allow(background: true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await io(t);
    expect(find.text('Masjids (8)'), findsOneWidget);
    expect(find.text('Masjid 7'), findsNothing);
    await tap(t, 'masjid-all');
    expect(find.text('Masjid 7'), findsOneWidget);
    expect(find.text('Masjid (no name on the map)'), findsOneWidget);

    await tap(t, 'masjid-node-3');
    expect(env.masjids.now.masjids[2].off, isTrue);
    await t.tap(find.text('Silent'));
    await io(t);
    expect(env.masjids.now.silent, isTrue);
    expect(find.text('Until then the phone vibrates'), findsOneWidget);
    await done(t);
  });

  testWidgets('add the masjid you are at; no internet says so; fits at double text size', (t) async {
    final env = await open(t, scale: 2);
    env.masjids.now = const MasjidQuietState(enabled: true, fine: true, background: true);
    env.masjids.nextProblem = null;
    await tap(t, 'masjid-open');
    await tap(t, 'masjid-switch'); // off
    await tap(t, 'masjid-switch'); // on again: already allowed, so no question
    expect(find.byKey(const Key('masjid-agree')), findsNothing);
    env.masjids.nextProblem = 'net';
    await tap(t, 'masjid-find');
    expect(find.textContaining('The map could not be reached'), findsOneWidget);
    await tap(t, 'masjid-here');
    await t.enterText(find.byKey(const Key('masjid-name')), 'Corner masjid');
    await tap(t, 'masjid-add');
    expect(find.text('Corner masjid'), findsOneWidget);
    await t.ensureVisible(find.text('Remove'));
    await io(t);
    await t.tap(find.text('Remove'));
    await io(t);
    expect(find.text('Corner masjid'), findsNothing);
    expect(t.takeException(), isNull);
    await done(t);
  });

  testWidgets('not offered where the phone cannot do it', (t) async {
    await open(t, on: false);
    expect(find.byKey(const Key('dates-open')), findsOneWidget);
    expect(find.byKey(const Key('masjid-open')), findsNothing);
    expect(find.byType(MasjidQuietPage), findsNothing);
    await done(t);
  });
}
