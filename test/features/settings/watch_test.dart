import 'package:auraaq/design_system/theme.dart';
import 'package:auraaq/features/quran/prayer/night.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';
import 'package:auraaq/features/settings/privacy_page.dart';
import 'package:auraaq/features/settings/watch_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

void main() {
  Future<TestEnv> open(WidgetTester t, List<String> apps, {double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(411, 1400 * scale);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    env.watch.there = apps;
    await t.pumpWidget(ProviderScope(overrides: env.overrides, child: MaterialApp(theme: buildTheme(Brightness.dark), home: const WatchPage())));
    await io(t);
    return env;
  }

  testWidgets('finds the watch by its app, opens that app, and sends a test', (t) async {
    final env = await open(t, ['com.huawei.health']);
    expect(find.text('Open Huawei Health'), findsOneWidget);
    expect(find.text('Tap Devices, then your watch.'), findsOneWidget);
    await t.tap(find.byKey(const Key('watch-open')));
    await io(t);
    expect(env.watch.opened, ['com.huawei.health']);
    await t.tap(find.byKey(const Key('watch-test')));
    await io(t);
    expect(find.byKey(const Key('watch-said')), findsOneWidget);
    await t.tap(find.byKey(const Key('watch-adhan')));
    await io(t);
    expect(ProviderScope.containerOf(t.element(find.byType(WatchPage))).read(prayerSettingsProvider).watch, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('two watches can be chosen between; an unknown one gets the general way; large letters fit', (t) async {
    await open(t, ['com.garmin.android.apps.connectmobile', 'com.samsung.android.app.watchmanager'], scale: 2);
    expect(find.text('Open Galaxy Wearable'), findsOneWidget);
    await t.tap(find.byKey(const Key('watch-com.garmin.android.apps.connectmobile')));
    await io(t);
    expect(find.text('Open Garmin Connect'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await open(t, const []);
    expect(find.byKey(const Key('watch-none')), findsOneWidget);
    expect(find.byKey(const Key('watch-open')), findsNothing);
  });

  testWidgets('the privacy page shows the public policy, to its end', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 6000);
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(child: MaterialApp(theme: buildTheme(Brightness.dark), home: const PrivacyPage())));
    await io(t);
    for (final x in ['In short', 'What leaves your phone', 'Changes and questions']) {
      expect(find.text(x), findsOneWidget);
    }
    expect(find.textContaining('MET Norway'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('the silent messages for a watch: only when wanted, a week of them, with ids of their own', () {
    const s = PrayerSettings(lat: 24.7, lng: 46.7, alerts: {Prayer.fajr, Prayer.asr});
    final now = DateTime(2026, 12, 27, 1), ringing = prayerAlarms(s, now, days: 21);
    expect(watchNotes(s, ringing, now), isEmpty);
    final notes = watchNotes(s.copyWith(watch: true), ringing, now);
    expect(notes.length, 14);
    expect(notes.every((r) => r.tone == 'watch'), isTrue);
    expect(notes.first.at, ringing.first.at);
    expect(notes.map((r) => r.id).toSet().intersection(ringing.map((r) => r.id).toSet()), isEmpty);
    expect(PrayerSettings.decode(s.copyWith(watch: true).encode())!.watch, isTrue);
  });

  test("a prayer's time is over: Fajr's at sunrise, the others' at the next, Isha's not that day", () {
    final d = prayerDay(const PrayerSettings(lat: 24.7, lng: 46.7), DateTime(2026, 12, 27));
    expect(isOver(d, Prayer.fajr, d.times[Prayer.sunrise]!.subtract(const Duration(minutes: 1))), isFalse);
    expect(isOver(d, Prayer.fajr, d.times[Prayer.sunrise]!), isTrue);
    expect(isOver(d, Prayer.dhuhr, d.times[Prayer.asr]!), isTrue);
    expect(isOver(d, Prayer.asr, d.times[Prayer.asr]!), isFalse);
    expect(isOver(d, Prayer.isha, DateTime(2026, 12, 27, 23, 59)), isFalse);
  });
}
