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
    final page = find.byKey(const Key('masjid-page'));
    if (find.byKey(Key(key)).evaluate().isEmpty && page.evaluate().isNotEmpty) {
      await t.scrollUntilVisible(find.byKey(Key(key)), 200, scrollable: find.descendant(of: page, matching: find.byType(Scrollable)).first);
    }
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
    expect(find.textContaining('The map did not answer'), findsWidgets, reason: 'beside the button that was tapped');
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

  testWidgets('nearest masjid: found without the quiet phone, sorted by distance, with the way there', (t) async {
    final env = await open(t);
    env.masjids.place = (31.5200, 74.3600);
    env.masjids.found = const [Masjid(id: 'a', name: 'Far', lat: 31.5400, lng: 74.3600), Masjid(id: 'b', name: 'Near', lat: 31.5240, lng: 74.3600)];
    await tap(t, 'masjid-open');
    await tap(t, 'nearest-find');
    await tap(t, 'masjid-agree');
    expect(env.masjids.calls.last, 'askFine');
    env.masjids.allow(fine: true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await io(t);
    expect(env.masjids.now.enabled, isFalse);
    expect(t.widget<Text>(find.byKey(const Key('nearest-name'))).data, 'Near');
    expect(t.widget<Text>(find.byKey(const Key('nearest-far'))).data, '440 m in a straight line · about 8 min on foot');
    await tap(t, 'nearest-go');
    expect(env.opened.last.queryParameters['destination'], '31.524,74.36');
    await done(t);
  });

  testWidgets('visits: when I came and left, what the phone did; can be cleared; large text fits', (t) async {
    final env = await open(t, scale: 2);
    final now = DateTime.now(), noon = DateTime(now.year, now.month, now.day, 12);
    env.masjids.visits = [
      MasjidVisit(name: 'Bilal Masjid', arrived: noon, how: 'vibrate'),
      for (var i = 1; i < 6; i++) MasjidVisit(name: i == 2 ? '' : 'Masjid no. $i', arrived: noon.subtract(Duration(days: i)), left: noon.subtract(Duration(days: i)).add(const Duration(minutes: 22)), how: 'already'),
    ];
    env.masjids.now = const MasjidQuietState(fine: true, background: true);
    await tap(t, 'masjid-open');
    await io(t);
    expect(find.textContaining('there now'), findsOneWidget);
    expect(find.textContaining('Yesterday, 12:00 PM – 12:22 PM · 22 min'), findsOneWidget);
    expect(find.text('Masjid no. 5'), findsNothing);
    await tap(t, 'visits-all');
    expect(find.text('Masjid no. 5', skipOffstage: false), findsOneWidget);
    expect(t.takeException(), isNull);
    await tap(t, 'visits-clear');
    await tap(t, 'visits-clear-yes');
    expect(find.text('Bilal Masjid', skipOffstage: false), findsOneWidget, reason: 'still there: kept');
    expect(find.text('Masjid no. 1', skipOffstage: false), findsNothing);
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
