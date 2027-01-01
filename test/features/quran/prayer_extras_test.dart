import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:auraaq/app/app.dart';
import 'package:auraaq/app/router.dart';
import 'package:auraaq/design_system/theme.dart';
import 'package:auraaq/features/quran/prayer/battery.dart';
import 'package:auraaq/features/quran/prayer/prayer_page.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';
import 'package:go_router/go_router.dart';

import '../../helpers.dart';
import 'package:auraaq/features/quran/prayer/day_check_page.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/islamic.dart' show askIdOf;
import 'package:auraaq/features/quran/prayer/qibla_page.dart';

void main() {
  const lahore = PrayerSettings(lat: 31.5204, lng: 74.3587, place: 'Lahore');

  test('Qibla from Lahore: about 260° (west, a little south), as an independent great-circle calculation gives', () {
    expect(qiblaBearing(31.5204, 74.3587), closeTo(260.37, .2));
    expect(compassPoint(260.37), 'W');
    expect(compassPoint(359), 'N');
  });

  test('compass heading from the sensors: flat, top to the north = 0°, to the east = 90°; tilt does not change it', () {
    expect(headingFrom([0, 0, 9.8], [0, 20, -40]), closeTo(0, .01));
    expect(headingFrom([0, 0, 9.8], [-20, 0, -40]), closeTo(90, .01));
    expect(headingFrom([0, 0, 9.8], [20, 0, -40]), closeTo(270, .01));
    // tilted forward 30°, still pointing north
    expect(headingFrom([0, 4.9, 8.49], [0, 20 * 0.866 + 40 * .5, -40 * .866 + 20 * .5]), closeTo(0, .5));
    expect(headingFrom([0, 0, 0], [0, 20, -40]), isNull);
  });

  test('the compass can be listened to again after it was closed', () async {
    final g = StreamController<AccelerometerEvent>.broadcast(), m = StreamController<MagnetometerEvent>.broadcast();
    final s = sensorHeadings(gravity: g.stream, magnet: m.stream), at = DateTime(2026);
    for (var i = 0; i < 2; i++) {
      final got = <Heading>[];
      final sub = s.listen(got.add);
      g.add(AccelerometerEvent(0, 0, 9.8, at));
      await pumpEventQueue();
      m.add(MagnetometerEvent(-20, 0, -40, at));
      await pumpEventQueue();
      expect(got.single.degrees, closeTo(90, .01), reason: 'visit ${i + 1}');
      await sub.cancel();
      expect(m.hasListener, isFalse);
    }
  });

  testWidgets('no compass: it says so, and the sun shows the way by day', (t) async {
    t.view.physicalSize = const Size(411, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    await t.runAsync(() => env.store.setState('prayer_settings', lahore.encode()));
    final noon = prayerDay(lahore, DateTime(2026, 11, 10)).times[Prayer.dhuhr]!;
    await t.pumpWidget(ProviderScope(overrides: (env..compass = null).overrides, child: MaterialApp(theme: buildTheme(Brightness.light), home: QiblaPage(now: () => noon))));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    expect(find.text('This phone has no working compass.'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('qibla-sun')), 200);
    await t.tap(find.byKey(const Key('qibla-sun')));
    await t.pump();
    expect(find.text('Point the top of the phone at the sun'), findsOneWidget);
    expect(find.textContaining('Kaaba mark shows the way'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the sun corrects a compass that is off; at night it says when it can be used again', (t) async {
    t.view.physicalSize = const Size(411, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    await t.runAsync(() => env.store.setState('prayer_settings', lahore.encode()));
    final day = prayerDay(lahore, DateTime(2026, 11, 10));
    var now = day.times[Prayer.asr]!;
    final sun = sunPosition(lahore.lat!, lahore.lng!, now).azimuth;
    final headings = StreamController<Heading>.broadcast();
    Future<void> show() async {
      await t.pumpWidget(ProviderScope(key: UniqueKey(), overrides: (env..compass = headings.stream).overrides, child: MaterialApp(theme: buildTheme(Brightness.light), home: QiblaPage(now: () => now))));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pump();
    }

    Future<void> point(double deg) async {
      for (var i = 0; i < 60; i++) {
        headings.add((degrees: (deg + 360) % 360, field: 45, accuracy: 3));
      }
      await t.pump();
      await t.pump();
    }

    String text(String k) => t.widget<Text>(find.byKey(Key(k))).data!;
    await show();
    await point(sun);
    expect(text('qibla-tip'), contains('straight ahead now'));
    // this compass shows 30 degrees too little: held at the sun, it says sun - 30
    await t.tap(find.byKey(const Key('qibla-sun')));
    await point(sun - 30);
    expect(text('qibla-hint'), 'Point the top of the phone at the sun');
    await t.tap(find.byKey(const Key('qibla-sun-set')));
    await t.pump();
    expect(text('qibla-tip'), 'Set by the sun: the compass was 30° off.');
    await point(260.4 - 30);
    expect(text('qibla-hint'), 'You are facing the Qibla');
    await t.tap(find.byKey(const Key('qibla-sun'))); // undo
    await t.pump();
    expect(text('qibla-hint'), 'Turn right 30°');

    now = day.times[Prayer.isha]!;
    await show();
    await point(100);
    expect(text('qibla-tip'), startsWith('The sun is down. You can check with it after '));
    expect(find.byKey(const Key('qibla-sun')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await headings.close();
  });

  test('more times: Tahajjud is the last third of the night (Maghrib to next Fajr), Ishraq 20 min after sunrise, zawal before Dhuhr', () {
    final d = DateTime(2026, 11, 10);
    final x = extraTimes(lahore, d);
    final day = prayerDay(lahore, d), next = prayerDay(lahore, DateTime(2026, 11, 11));
    final night = next.times[Prayer.fajr]!.difference(day.times[Prayer.maghrib]!);
    expect(x.lastThird, day.times[Prayer.maghrib]!.add(night * 2 ~/ 3));
    expect(x.midnight, day.times[Prayer.maghrib]!.add(night ~/ 2));
    expect(x.nextFajr, next.times[Prayer.fajr]);
    expect(x.ishraq, day.times[Prayer.sunrise]!.add(const Duration(minutes: 20)));
    expect((x.zawalTo, x.zawalTo.difference(x.zawalFrom)), (day.times[Prayer.dhuhr], const Duration(minutes: 10)));
    expect((x.sehriEnds, x.iftar), (day.times[Prayer.fajr], day.times[Prayer.maghrib]));
    expect(x.ramadan, isFalse, reason: '10 Nov 2026 is in Jumada al-Ula');
    // 1 Ramadan 1448 is around 10 Feb 2027 (Umm al-Qura)
    expect(extraTimes(lahore, DateTime(2027, 2, 20)).ramadan, isTrue);
  });

  test('home-screen widget: it is sent the days, the marks and the colours, and its ticks go into the log', () async {
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    final sent = <Map<String, dynamic>>[];
    final c = ProviderContainer(
      overrides: [
        ...env.overrides,
        prayerWidgetUpdaterProvider.overrideWithValue((d) async => sent.add(jsonDecode(d) as Map<String, dynamic>)),
      ],
    );
    addTearDown(c.dispose);
    c.read(prayerSettingsProvider.notifier).set(lahore);
    await pumpEventQueue(times: 200);
    final now = DateTime.now(), today = PrayerLog.dayKey(now);
    final day = (sent.last['days'] as Map)[today] as Map;
    expect((sent.last['days'] as Map).length, prayerScheduleDays + 1);
    expect(day['t'], [for (final p in Prayer.values) prayerDay(lahore, now).times[p]!.millisecondsSinceEpoch]);
    expect(day['ask'], [for (final p in Prayer.values.where((p) => p.isPrayer)) askIdOf(now, p)]);
    expect((sent.last['c'] as Map)['gold'], 0xFFF5B83D, reason: 'the gold of the card in the app');
    expect(sent.last['log'], isEmpty);

    env.answers.add(('prayed', 'check:fajr:$today'));
    expect(await c.read(applyPrayerAnswersProvider)(), 1);
    await pumpEventQueue(times: 200);
    expect(c.read(prayerLogProvider).on(now, Prayer.fajr), isTrue);
    expect((sent.last['log'] as Map)[today], {'fajr': true});
    env.answers.add(('clear', 'check:fajr:$today'));
    await c.read(applyPrayerAnswersProvider)();
    expect(c.read(prayerLogProvider).on(now, Prayer.fajr), isNull);
    await pumpEventQueue(times: 200); // the saving is done before the database closes
    expect((sent.last['log'] as Map), isEmpty);
  });

  group('qaza bank by date', () {
    final d = DateTime(2026, 11, 10), e = DateTime(2026, 11, 11);
    test('missed prayers stand under their day until made up; a corrected mark takes them out', () {
      var l = const PrayerLog().mark(d, Prayer.asr, false).mark(e, Prayer.fajr, false).mark(e, Prayer.isha, false);
      expect(l.bank.map((x) => x.$1), [e, d]);
      expect(l.bank.first.$2, [Prayer.fajr, Prayer.isha]);
      l = PrayerLog.decode(l.makeUpOn(e, Prayer.fajr).encode());
      expect((l.bank.first.$2.single, l.isMadeUp(e, Prayer.fajr), l.on(e, Prayer.fajr), l.owedTotal), (Prayer.isha, true, false, 2));
      expect(l.mark(d, Prayer.asr, true).bank.length, 1);
      expect(l.mark(e, Prayer.fajr, false).owedTotal, 3, reason: 'undo');
    });

    test('an old log that only counted keeps its total: the undated and then the oldest are the ones made up', () {
      final l = PrayerLog.decode('{"2026-11-10":{"asr":0},"2026-11-11":{"asr":0},"_past":{"asr":2},"_made":{"asr":3}}');
      expect((l.owed(Prayer.asr), l.pastOwed[Prayer.asr], l.bank.single.$1), (1, 0, e));
      expect(PrayerLog.decode(l.encode()).owed(Prayer.asr), 1);
    });

    test('closing days: nothing the first time, then what was not answered, at most two weeks, not twice', () {
      final first = const PrayerLog().closeDays(d, count: true);
      expect((first.owedTotal, first.closedTo), (0, '2026-11-10'));
      final next = first.mark(d, Prayer.fajr, true).closeDays(e, count: true);
      expect((next.owedTotal, next.unanswered(d, Prayer.asr)), (4, true));
      expect(PrayerLog.decode(next.encode()).closeDays(e, count: true).owedTotal, 4);
      expect(next.closeDays(d, count: true).closedTo, '2026-11-11', reason: 'the hours before Fajr do not reopen a day');
      expect(first.closeDays(DateTime(2027, 1, 10), count: true).owedTotal, 14 * 5);
      expect(first.closeDays(DateTime(2027, 1, 10), count: false).owedTotal, 0, reason: 'switched off');
    });

    testWidgets('filling in a day: not prayed goes to the bank with its date; made up takes it out, undo puts it back', (t) async {
      t.view.physicalSize = const Size(411, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      Future<void> go([int n = 4]) async {
        for (var i = 0; i < n; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
          await t.pump(const Duration(milliseconds: 200));
        }
      }

      await t.pumpWidget(ProviderScope(overrides: env.overrides, child: MaterialApp(theme: buildTheme(Brightness.light), home: DayCheckPage(day: d, now: () => DateTime(2026, 11, 11, 12)))));
      await go();
      final c = ProviderScope.containerOf(t.element(find.byType(DayCheckPage)));
      expect(find.text('Yesterday'), findsOneWidget);
      await t.tap(find.descendant(of: find.byKey(const Key('day-asr')), matching: find.text('Missed')));
      await go(2);
      await t.tap(find.byKey(const Key('day-all')));
      await go(2);
      expect((c.read(prayerLogProvider).on(d, Prayer.asr), c.read(prayerLogProvider).on(d, Prayer.isha), c.read(prayerLogProvider).owedTotal), (false, true, 1));
      await t.tap(find.byKey(const Key('mulk-done')));
      await go(2);
      expect(c.read(prayerLogProvider).recitedMulk(d), isTrue);
      await t.tap(find.byKey(const Key('day-qaza')));
      await go();
      expect(find.byKey(const Key('qaza-day-2026-11-10')), findsOneWidget);
      await t.tap(find.byKey(const Key('qaza-made-2026-11-10-asr')));
      await go();
      expect(find.text('Nothing to make up'), findsWidgets);
      await t.tap(find.text('Undo'));
      await go();
      expect(find.byKey(const Key('qaza-day-2026-11-10')), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('prayer log and qaza', () {
    final d = DateTime(2026, 11, 10);
    test('mark prayed / missed / nothing; missed ones are qaza until made up', () {
      var l = const PrayerLog().mark(d, Prayer.fajr, false).mark(d, Prayer.dhuhr, true);
      expect((l.on(d, Prayer.fajr), l.on(d, Prayer.dhuhr), l.on(d, Prayer.asr)), (false, true, null));
      expect(l.owed(Prayer.fajr), 1);
      l = l.makeUp(Prayer.fajr);
      expect(l.owed(Prayer.fajr), 0);
      l = l.makeUp(Prayer.fajr);
      expect(l.owed(Prayer.fajr), 0, reason: 'never below zero');
      l = l.addPast(Prayer.isha, 354).mark(d, Prayer.dhuhr, null);
      expect((l.owed(Prayer.isha), l.owedTotal, l.on(d, Prayer.dhuhr)), (354, 354, null));
      expect(l.days.containsKey('2026-11-10'), isTrue);
      expect(l.mark(d, Prayer.fajr, null).days, isEmpty, reason: 'an empty day is dropped');
    });

    test('days in a row with all five prayed (today counts once complete)', () {
      var l = const PrayerLog();
      for (var i = 1; i <= 3; i++) {
        for (final p in Prayer.values.where((p) => p.isPrayer)) {
          l = l.mark(DateTime(2026, 11, 10 - i), p, true);
        }
      }
      expect(l.streak(d), 3);
      for (final p in [Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib]) {
        l = l.mark(d, p, true);
      }
      expect(l.streak(d), 3, reason: 'today not complete yet');
      expect(l.mark(d, Prayer.isha, true).streak(d), 4);
      expect(l.mark(DateTime(2026, 11, 8), Prayer.asr, false).streak(d), 1);
    });

    test('saved and read back; rubbish reads as empty', () {
      final l = const PrayerLog().mark(d, Prayer.fajr, true).mark(d, Prayer.isha, false).addPast(Prayer.asr, 7).makeUp(Prayer.asr, 2);
      final back = PrayerLog.decode(l.encode());
      expect((back.on(d, Prayer.fajr), back.on(d, Prayer.isha), back.owed(Prayer.asr), back.owed(Prayer.isha)), (true, false, 5, 1));
      expect(PrayerLog.decode('nonsense').days, isEmpty);
      expect(PrayerLog.decode(null).owedTotal, 0);
    });
  });

  group('on screen', () {
    Future<void> wait(WidgetTester t, [int rounds = 6]) async {
      for (var i = 0; i < rounds; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('log: tap Fajr once = prayed, twice = missed (qaza 1); Isha not yet; qaza sheet makes it up and adds past days', (t) async {
      t.view.physicalSize = const Size(411, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      await t.runAsync(() => env.store.setState('prayer_settings', lahore.encode()));
      final now = DateTime(2026, 11, 10, 8); // after Fajr, before Isha (Lahore times, in the test's time zone)
      await t.pumpWidget(ProviderScope(
        overrides: env.overrides,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: PrayerPage(now: () => now)),
      ));
      await wait(t);
      final at = prayerDay(lahore, now).times;
      final asrBegun = !at[Prayer.asr]!.isAfter(now);
      await t.tap(find.byKey(const Key('log-fajr')));
      await wait(t, 2);
      final c = ProviderScope.containerOf(t.element(find.byType(PrayerPage)));
      expect(c.read(prayerLogProvider).on(now, Prayer.fajr), isTrue);
      await t.tap(find.byKey(const Key('log-fajr')));
      await wait(t, 2);
      expect(c.read(prayerLogProvider).on(now, Prayer.fajr), isFalse);
      expect(find.text('Qaza 1'), findsOneWidget);
      await t.tap(find.byKey(const Key('log-isha')));
      await wait(t, 2);
      expect(c.read(prayerLogProvider).on(now, Prayer.isha), isNull, reason: 'its time has not come');
      expect(asrBegun || c.read(prayerLogProvider).on(now, Prayer.asr) == null, isTrue);
      expect(await t.runAsync(() => env.store.state('prayer_log')), contains('2026-11-10'));

      await t.tap(find.byKey(const Key('qaza-open')));
      await wait(t, 4);
      expect(t.widget<Text>(find.byKey(const Key('qaza-total'))).data, '1 to make up');
      await t.tap(find.byKey(const Key('qaza-made-2026-11-10-fajr')));
      await wait(t, 2);
      expect(t.widget<Text>(find.byKey(const Key('qaza-total'))).data, 'Nothing to make up');
      await t.tap(find.byKey(const Key('qaza-past')));
      await wait(t, 3);
      await t.enterText(find.byKey(const Key('qaza-past-n')), '2');
      await t.tap(find.text('Years'));
      await wait(t, 2);
      expect(find.text('Adds 708 of each prayer.'), findsOneWidget);
      await t.tap(find.byKey(const Key('qaza-past-add')));
      await wait(t, 3);
      expect(t.widget<Text>(find.byKey(const Key('qaza-asr'))).data, 'Asr 708');
      expect(c.read(prayerLogProvider).owedTotal, 708 * 5);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('mosque times: +10 for Isha moves its time; the Qibla page shows the bearing and turns you to it', (t) async {
      t.view.physicalSize = const Size(411, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      await t.runAsync(() => env.store.setState('prayer_settings', lahore.encode()));
      final headings = StreamController<Heading>.broadcast();
      await t.pumpWidget(ProviderScope(
        overrides: (env..compass = headings.stream).overrides,
        child: const AuraaqApp(),
      ));
      await wait(t, 12);
      unawaited(GoRouter.of(t.element(find.byType(Scaffold).first)).push(Routes.prayer));
      await wait(t, 8);
      final before = t.widget<Text>(find.byKey(const Key('prayer-time-isha'))).data;
      await t.ensureVisible(find.byKey(const Key('place-open')));
      await t.pump();
      await t.tap(find.byKey(const Key('place-open')));
      await wait(t, 6);
      await t.tap(find.byKey(const Key('mosque-times')));
      await wait(t, 3);
      for (var i = 0; i < 10; i++) {
        await t.tap(find.byKey(const Key('offset-plus-isha')));
        await t.pump();
      }
      expect(t.widget<Text>(find.byKey(const Key('offset-isha'))).data, '+10');
      await t.tap(find.byKey(const Key('offset-save')));
      await wait(t, 4);
      expect(find.text('Isha +10 min'), findsOneWidget);
      await t.pageBack();
      await wait(t, 6);
      expect(t.widget<Text>(find.byKey(const Key('prayer-time-isha'))).data, isNot(before));
      // back to the top, where the small compass is (how far it was scrolled depends on the day's ayah)
      await t.drag(find.byKey(const Key('prayer-page')), const Offset(0, 3000));
      await wait(t, 3);

      await t.tap(find.byKey(const Key('qibla-open')));
      await wait(t, 6);
      expect(t.widget<Text>(find.byKey(const Key('qibla-bearing'))).data, '260° from north, W · ${'${kaabaDistance(31.5204, 74.3587)}'.replaceFirst('3', '3,')} km');
      headings.add((degrees: 260.4, field: 45, accuracy: 3));
      await wait(t, 2);
      expect(t.widget<Text>(find.byKey(const Key('qibla-hint'))).data, 'You are facing the Qibla');
      for (var i = 0; i < 40; i++) {
        headings.add((degrees: 200, field: 45, accuracy: 3));
      }
      await wait(t, 3);
      expect(t.widget<Text>(find.byKey(const Key('qibla-hint'))).data, startsWith('Turn right'));

      // leaving and coming back starts the compass again
      await t.pageBack();
      await wait(t, 6);
      expect(headings.hasListener, isTrue, reason: 'the small compass on the prayer page goes on');
      await t.tap(find.byKey(const Key('qibla-open')));
      await wait(t, 6);
      headings.add((degrees: 260.4, field: 20, accuracy: 0));
      await wait(t, 2);
      expect(t.widget<Text>(find.byKey(const Key('qibla-hint'))).data, 'You are facing the Qibla');
      expect(t.widget<Text>(find.byKey(const Key('qibla-tip'))).data, contains('figure 8'));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      expect(headings.hasListener, isFalse, reason: 'nothing is left running');
    });
  });
}
