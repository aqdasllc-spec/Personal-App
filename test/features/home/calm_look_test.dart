import 'dart:async';
import 'dart:io';
import 'dart:ui' show PictureRecorder;

import 'package:auraaq/app/calm.dart';
import 'package:auraaq/design_system/tokens.dart';
import 'package:auraaq/features/home/calm_home.dart';
import 'package:auraaq/features/home/sky/sky_scene.dart';
import 'package:auraaq/features/home/sky/sky_sound.dart';
import 'package:auraaq/features/home/sky/sky_view.dart';
import 'package:auraaq/features/quran/application/quran_downloads.dart' show fileFetcherProvider;
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';
import 'package:auraaq/app/app.dart';
import 'package:auraaq/features/home/sky/sky_birds.dart';
import 'package:auraaq/features/quran/prayer/qibla_beam.dart';
import 'package:auraaq/features/quran/prayer/qibla_page.dart' show Heading;
import 'package:auraaq/features/quran/prayer/water_prayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart' hide settle;

/// The sky, its birds and the water never rest: some frames instead of waiting for the last.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 14; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

const _riyadh = PrayerSettings(lat: 24.7136, lng: 46.6753, place: 'Riyadh', method: PrayerMethod.ummAlQura, hanafi: false);

void main() {
  final fetched = <String>[];
  var online = true;

  /// The app at [size], as on a phone with this [text] size.
  Future<(TestEnv, ProviderContainer)> start(WidgetTester t, {bool calm = true, double text = 1, Size size = const Size(390, 820), DateTime? now, Stream<Heading>? compass}) async {
    fetched.clear();
    online = true;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(() {
      t.view.reset();
      t.platformDispatcher.clearAllTestValues();
      AppPalette.active = AppPalette.midnight;
    });
    final env = (await t.runAsync(TestEnv.create))!;
    if (now != null) env.skyNow = () => now;
    env.compass = compass;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ...env.overrides,
          fileFetcherProvider.overrideWithValue((url, into) async {
            if (!online) throw const SocketException('offline');
            fetched.add('$url');
            into.writeAsStringSync('mp3');
          }),
        ],
        child: const AuraaqApp(),
      ),
    );
    await settle(t);
    final o = ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false);
    o.read(prayerSettingsProvider.notifier).set(_riyadh);
    if (calm) o.read(calmProvider.notifier).set(true);
    await settle(t);
    return (env, o);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }

  /// Lets files be read and written, then goes on [by].
  Future<void> wait(WidgetTester t, Duration by) async {
    for (var i = 0; i < 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(by ~/ 4);
    }
  }

  testWidgets('one tap on Home changes the look, another brings the old one back as it was', (t) async {
    final (env, _) = await start(t, calm: false);
    final before = AppPalette.active, face = Theme.of(t.element(find.byKey(const Key('home-greeting')))).textTheme.bodyMedium!.fontFamily;
    expect(find.byType(CalmHome), findsNothing);
    await t.tap(find.byKey(const Key('home-calm')));
    await settle(t);
    expect(find.byType(CalmHome), findsOneWidget);
    expect(AppPalette.active, AppPalette.calm);
    expect(Theme.of(t.element(find.byKey(const Key('home-greeting')))).textTheme.bodyMedium!.fontFamily, 'Lexend');
    expect(await t.runAsync(() => env.store.state(calmKey)), '1');
    await t.tap(find.byKey(const Key('home-calm')));
    await settle(t);
    expect(find.byType(CalmHome), findsNothing);
    expect(AppPalette.active, before);
    expect(Theme.of(t.element(find.byKey(const Key('home-greeting')))).textTheme.bodyMedium!.fontFamily, face);
    expect(await t.runAsync(() => env.store.state(calmKey)), '0');
    await close(t);
  });

  testWidgets('the switch is in Settings too, and the calm Settings are a few lines', (t) async {
    await start(t, calm: false);
    await t.tap(find.text('Settings'));
    await settle(t);
    await t.tap(find.byKey(const Key('calm-switch')));
    await settle(t);
    for (final k in ['prayer', 'place', 'appearance', 'safety', 'more']) {
      expect(find.byKey(Key('settings-$k')), findsOneWidget, reason: k);
    }
    expect(find.byKey(const Key('settings-watch')), findsNothing);
    await t.tap(find.byKey(const Key('settings-more')));
    await settle(t);
    expect(find.byKey(const Key('settings-watch')), findsOneWidget);
    expect(find.byKey(const Key('settings-home')), findsOneWidget);
    await t.pageBack();
    await settle(t);
    await t.tap(find.byKey(const Key('calm-switch')));
    await settle(t);
    await t.scrollUntilVisible(find.byKey(const Key('settings-watch')), 200, scrollable: find.byType(Scrollable).last);
    await close(t);
  });

  testWidgets('pulling the sky opens it with its sounds, Back closes it and the sound goes on softly', (t) async {
    final (env, o) = await start(t);
    expect(find.text('Pull down'), findsOneWidget);
    await t.drag(find.byKey(const Key('sky')), const Offset(0, 260));
    await wait(t, const Duration(seconds: 2));
    expect(o.read(skyOpenProvider), isTrue);
    expect(find.byKey(const Key('sky-close')), findsOneWidget);
    expect(env.awake.last, isTrue, reason: 'the screen stays on');
    await wait(t, const Duration(seconds: 4));
    expect(env.skyLog, containsAllInOrder(['loop day.ogg', 'recite 4 from 91_1.mp3']));
    expect(fetched, everyElement(startsWith('https://everyayah.com/data/Husary_128kbps_Mujawwad/091')));
    final loud = env.skyPlayers[1].level;
    await t.binding.handlePopRoute();
    await wait(t, const Duration(seconds: 3));
    expect(o.read(skyOpenProvider), isFalse);
    expect(find.byKey(const Key('sky-close')), findsNothing);
    expect(env.awake.last, isFalse);
    expect(o.read(skySoundProvider).on, isTrue);
    expect(env.skyPlayers[1].level, closeTo(loud * SkySoundController.low, .01));
    expect(find.text('Pull down'), findsNothing, reason: 'known by now');
    await t.tap(find.byKey(const Key('sky-listen')));
    await wait(t, const Duration(seconds: 2));
    expect(o.read(skySoundProvider).on, isFalse);
    expect(env.skyLog.last, 'stop');
    await close(t);
  });

  testWidgets('a short pull springs back, and pushing up scrolls Home', (t) async {
    final (env, o) = await start(t, size: const Size(390, 560));
    await t.timedDrag(find.byKey(const Key('sky')), const Offset(0, 24), const Duration(seconds: 2));
    await wait(t, const Duration(seconds: 2));
    expect(o.read(skyOpenProvider), isFalse);
    expect(env.skyLog, isEmpty);
    await t.timedDrag(find.byKey(const Key('sky')), const Offset(0, -120), const Duration(seconds: 1));
    await t.pump();
    expect(t.widget<SingleChildScrollView>(find.byKey(const Key('home-scroll'))).controller!.offset, greaterThan(60));
    await close(t);
  });

  testWidgets('another reciter, a stop time, and silence when it has passed', (t) async {
    final (env, o) = await start(t);
    await t.tap(find.byKey(const Key('sky')));
    await wait(t, const Duration(seconds: 2));
    await t.tap(find.byKey(const Key('sky-voice')));
    await wait(t, const Duration(seconds: 2));
    expect(o.read(skySoundProvider).voice, SkyVoice.minshawi);
    expect(fetched.last, contains('Minshawy_Mujawwad'));
    await t.tap(find.byKey(const Key('sky-full')));
    await t.pump(const Duration(seconds: 1));
    for (final m in [60, 0, 15]) {
      await t.tap(find.byKey(const Key('sky-minutes')));
      await t.pump(const Duration(milliseconds: 300));
      expect(o.read(skySoundProvider).minutes, m);
    }
    await t.pump(const Duration(minutes: 14));
    expect(o.read(skySoundProvider).on, isTrue);
    await t.pump(const Duration(seconds: 50));
    for (var i = 0; i < 300; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(o.read(skySoundProvider).on, isFalse);
    expect(env.skyPlayers.first.level, 0);
    expect(await t.runAsync(() => env.store.state(SkySoundController.voiceKey)), 'minshawi');
    await close(t);
  });

  testWidgets('without internet there are only the birds, and it says why', (t) async {
    final (env, o) = await start(t);
    online = false;
    await t.tap(find.byKey(const Key('sky')));
    await wait(t, const Duration(seconds: 5));
    await wait(t, const Duration(milliseconds: 400));
    expect(find.byKey(const Key('sky-offline')), findsOneWidget);
    expect(env.skyLog.where((l) => l.startsWith('recite')), isEmpty);
    expect(o.read(skySoundProvider).on, isTrue);
    await close(t);
  });

  testWidgets('leaving the app ends the sound and closes the sky', (t) async {
    final (_, o) = await start(t);
    await t.tap(find.byKey(const Key('sky')));
    await wait(t, const Duration(seconds: 2));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect(o.read(skySoundProvider).on, isFalse);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump(const Duration(seconds: 1));
    expect(o.read(skyOpenProvider), isFalse);
    await close(t);
  });

  group('the water', () {
    DateTime at(int h, int m, [int s = 0]) => DateTime(2027, 1, 2, h, m, s);
    // the phone's own zone need not be Riyadh's: the moments are taken from the day itself
    final day = prayerDay(_riyadh, at(12, 0)).times, iqamah = day[Prayer.dhuhr]!.add(const Duration(minutes: 15));

    test('full until the iqamah, then sinking, then the next one rises', () {
      const none = PrayerLog();
      final d = day[Prayer.dhuhr]!;
      var t = prayerTide(_riyadh, none, d.add(const Duration(minutes: 5)));
      expect((t.prayer, t.tide, t.to), (Prayer.dhuhr, Tide.waits, iqamah));
      expect(t.wait, closeTo(10 / 15, .01));
      t = prayerTide(_riyadh, none, iqamah);
      expect((t.prayer, t.tide, t.to), (Prayer.dhuhr, Tide.sinks, day[Prayer.asr]));
      expect(t.level, 1);
      expect(prayerTide(_riyadh, none, day[Prayer.asr]!.subtract(const Duration(minutes: 5))).level, lessThan(.05));
      final prayed = none.mark(d, Prayer.dhuhr, true);
      t = prayerTide(_riyadh, prayed, iqamah);
      expect((t.prayer, t.tide, t.to), (Prayer.asr, Tide.rises, day[Prayer.asr]));
      // after Fajr the sunrise is not a prayer to wait for
      t = prayerTide(_riyadh, none.mark(d, Prayer.fajr, true), day[Prayer.fajr]!.add(const Duration(minutes: 30)));
      expect(t.prayer, Prayer.dhuhr);
    });

    test('after midnight Isha is still of the evening before', () {
      final late = day[Prayer.fajr]!.subtract(const Duration(hours: 1)), eve = DateTime(late.year, late.month, late.day - (late.day == day[Prayer.fajr]!.day ? 1 : 0));
      expect(prayerTide(_riyadh, const PrayerLog(), late).prayer, Prayer.isha);
      final t = prayerTide(_riyadh, const PrayerLog().mark(eve, Prayer.isha, true), late);
      expect((t.prayer, t.tide, t.to), (Prayer.fajr, Tide.rises, day[Prayer.fajr]));
    });

    test('the reminders of one prayer change alone', () {
      var s = _riyadh;
      expect(callsOf(s, Prayer.asr), Calls.off);
      s = withCalls(s, Prayer.asr, Calls.both);
      expect([for (final p in [Prayer.asr, Prayer.isha]) callsOf(s, p)], [Calls.both, Calls.off]);
      s = withCalls(s, Prayer.isha, Calls.iqamah);
      expect([for (final p in [Prayer.asr, Prayer.isha]) callsOf(s, p)], [Calls.both, Calls.iqamah]);
      s = withCalls(withCalls(s, Prayer.asr, Calls.adhan), Prayer.isha, Calls.off);
      expect(s.iqamahOn, isFalse);
      expect(s.alerts, {Prayer.asr});
    });

    testWidgets('the circle is only the status; held, the name or the time opens the line, which leaves by itself', (t) async {
      final now = iqamah.add(const Duration(minutes: 40));
      final (_, o) = await start(t, now: now);
      bool? prayed() => o.read(prayerLogProvider).on(now, Prayer.dhuhr);
      final circle = find.byKey(const Key('home-pray-dhuhr')), name = find.byKey(const Key('home-time-dhuhr')), box = find.byKey(const Key('water-box'));
      expect(t.getSize(circle).height, greaterThanOrEqualTo(48));
      expect(t.getSize(name).height, greaterThanOrEqualTo(48));
      expect(find.byKey(const Key('water-hint')), findsOneWidget);
      await t.tap(circle);
      await t.pump(const Duration(milliseconds: 500));
      expect(prayed(), isTrue);
      expect(box, findsNothing);
      expect(find.byKey(const Key('water-hint')), findsNothing);
      await t.tap(circle);
      await t.pump(const Duration(milliseconds: 500));
      expect(prayed(), isNull);
      expect(box, findsNothing);
      await t.longPress(name);
      await t.pump();
      await t.pump(const Duration(seconds: 5));
      expect(box, findsOneWidget);
      expect(prayed(), isNull);
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(milliseconds: 400));
      expect(box, findsNothing);
      // the time below the name opens it too; the circle still works while it is open; held again it closes
      await t.longPressAt(t.getRect(name).bottomCenter - const Offset(0, 14));
      await t.pump(const Duration(milliseconds: 500));
      expect(box, findsOneWidget);
      await t.tap(circle);
      await t.pump(const Duration(milliseconds: 500));
      expect(prayed(), isTrue);
      expect(box, findsOneWidget);
      await t.longPress(name);
      await t.pump(const Duration(milliseconds: 500));
      expect(box, findsNothing);
      expect(prayed(), isTrue);
      await close(t);
    });

    testWidgets('the line marks nothing; iqamah, reminder, dhikr and more', (t) async {
      final now = iqamah.add(const Duration(minutes: 40));
      final (_, o) = await start(t, now: now);
      await t.longPress(find.byKey(const Key('home-time-dhuhr')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(o.read(prayerLogProvider).on(now, Prayer.dhuhr), isNull);
      await t.tap(find.byKey(const Key('water-later')));
      await t.tap(find.byKey(const Key('water-later')));
      await t.pump();
      expect(o.read(prayerSettingsProvider).iqamahAfter(Prayer.dhuhr), 17);
      await t.tap(find.byKey(const Key('water-calls')));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 100));
      expect(callsOf(o.read(prayerSettingsProvider), Prayer.dhuhr), Calls.adhan);
      await t.tap(find.byKey(const Key('water-more')));
      await settle(t);
      expect(find.text('Not prayed yet'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('water-dhikr')));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const Key('water-dhikr')));
      await t.pump();
      await t.pump(const Duration(seconds: 9));
      expect(o.read(dhikrCountProvider).values, [1]);
      expect(find.byKey(const Key('water-box')), findsOneWidget, reason: '12 seconds while reading');
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('water-box')), findsNothing);
      await close(t);
    });

    testWidgets('a prayer still to come cannot be marked', (t) async {
      final now = iqamah.add(const Duration(minutes: 5));
      final (_, o) = await start(t, now: now);
      await t.tap(find.byKey(const Key('home-pray-isha')));
      await t.pump(const Duration(milliseconds: 500));
      expect(o.read(prayerLogProvider).on(now, Prayer.isha), isNull);
      expect(find.textContaining('Isha is at'), findsOneWidget);
      await close(t);
    });

    testWidgets('a tap on the time shows the iqamah countdown for three seconds', (t) async {
      final now = iqamah.add(const Duration(minutes: 5));
      final (_, o) = await start(t, now: now);
      String under(String p) => t.widgetList<Text>(find.descendant(of: find.byKey(Key('home-time-$p')), matching: find.byType(Text))).map((x) => x.data).join(' ');
      final asr = under('asr'), dhuhr = under('dhuhr');
      await t.tap(find.byKey(const Key('home-time-asr')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(under('asr'), matches(RegExp(r'^Iqamah −\d:\d\d:\d\d$')));
      expect(find.byKey(const Key('water-box')), findsNothing);
      expect(o.read(prayerLogProvider).on(now, Prayer.asr), isNull);
      // the iqamah of Dhuhr has been: its time
      await t.tap(find.byKey(const Key('home-time-dhuhr')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(under('asr'), asr);
      expect(under('dhuhr'), matches(RegExp(r'^Iqamah \d+:\d\d$')));
      await t.pump(const Duration(milliseconds: 2100));
      await t.pump(const Duration(seconds: 1));
      expect(under('dhuhr'), dhuhr);
      await close(t);
    });

    testWidgets('from the adhan to the iqamah the circle counts down in turns; the clock shows all five', (t) async {
      var now = iqamah.subtract(const Duration(minutes: 8));
      final (_, _) = await start(t, now: now).then((v) {
        v.$1.skyNow = () => now;
        return v;
      });
      expect(find.text('Dhuhr iqamah in'), findsOneWidget);
      final seen = <bool>[];
      for (var i = 0; i < 16; i++) {
        now = now.add(const Duration(seconds: 1));
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(milliseconds: 1));
        seen.add(find.text('Iqamah').evaluate().isNotEmpty);
      }
      expect(seen.where((x) => x).length, inInclusiveRange(9, 12));
      await t.tap(find.byKey(const Key('prayer-clock')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Iqamah times'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      expect(find.text('Iqamah times'), findsNothing);
      await close(t);
    });
  });

  group('the birds', () {
    SkyView sky({double sun = 30, bool morning = true, double open = 0, bool still = false}) =>
        (w: 390, horizon: 290, head: 112, sun: sun, morning: morning, open: open, sunAt: const Offset(200, 170), sunSize: 15, ink: const Color(0xFF000000), sunColor: const Color(0xFFFFAA00), still: still);
    void fly(SkyBirds b, SkyView v, double from, double seconds) {
      for (var x = from; x <= from + seconds; x += .04) {
        final r = PictureRecorder(), c = Canvas(r);
        b.paintFar(c, v, x);
        b.paintNear(c, v, const Color(0xFFFAF8F3));
        r.endRecording().dispose();
      }
    }

    test('a touched one comes down, sits, and goes back by itself', () {
      final b = SkyBirds(), v = sky(sun: 12);
      fly(b, v, 0, 4);
      expect(b.places.length, 5);
      expect(b.touch(const Offset(5, 285), 390), isFalse);
      expect(b.touch(b.places.first, 390), isTrue);
      fly(b, v, 4, 3);
      expect(b.sitting, 1);
      expect(b.busy, isFalse);
      fly(b, v, 7, 11);
      expect(b.sitting, 0);
    });

    test('at night one sleeps; a touch wakes it for a moment; in the morning it flies', () {
      final b = SkyBirds(), v = sky(sun: -30, morning: false);
      fly(b, v, 0, 1);
      expect((b.sitting, b.asleep), (1, true));
      expect(b.touch(b.places.single, 390), isTrue);
      fly(b, v, 1, 1);
      expect(b.asleep, isFalse);
      fly(b, v, 2, 4);
      expect(b.asleep, isTrue);
      fly(b, sky(sun: 5), 6, 4);
      expect(b.sitting, 0);
    });

    testWidgets('on Home a touch meets the bird, not the sky', (t) async {
      final (_, o) = await start(t, now: DateTime(2027, 1, 2, 12, 30));
      await t.pump(const Duration(seconds: 1));
      final painter = t.widget<CustomPaint>(find.descendant(of: find.byKey(const Key('sky')), matching: find.byType(CustomPaint))).painter! as dynamic;
      final birds = painter.birds as SkyBirds;
      expect(birds.places, isNotEmpty);
      await t.tapAt(t.getTopLeft(find.byKey(const Key('sky'))) + birds.places.first);
      await t.pump(const Duration(milliseconds: 300));
      expect(birds.sitting, 1);
      expect(o.read(skyOpenProvider), isFalse);
      await close(t);
    });
  });

  testWidgets('the beam on Home finds the Kaaba and hums once', (t) async {
    final compass = StreamController<Heading>.broadcast(), hums = <Object?>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'HapticFeedback.vibrate') hums.add(c.arguments);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await start(t, compass: compass.stream);
    final q = qiblaBearing(_riyadh.lat!, _riyadh.lng!);
    Future<void> turn(double deg) async {
      for (var i = 0; i < 40; i++) {
        compass.add((degrees: deg, field: 45, accuracy: 3));
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    await turn(q);
    expect(hums, isEmpty, reason: 'nobody was looking for it');
    await turn(q - 80);
    await turn(q);
    await turn(q + 4);
    await turn(q);
    expect(hums.length, 1);
    expect(find.descendant(of: find.byType(QiblaBeam), matching: find.text('${q.round()}°')), findsOneWidget);
    await close(t);
    expect(compass.hasListener, isFalse);
    await compass.close();
  });

  for (final (size, text) in [(const Size(320, 640), 2.0), (const Size(390, 820), 1.0), (const Size(820, 390), 1.3), (const Size(1200, 800), 1.0)]) {
    testWidgets('fits $size at $text, Home, open sky and Settings', (t) async {
      final (_, o) = await start(t, size: size, text: text);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('sky')));
      await wait(t, const Duration(seconds: 2));
      expect(t.takeException(), isNull);
      o.read(skyOpenProvider.notifier).set(false);
      await wait(t, const Duration(seconds: 2));
      await close(t);
    });
  }

  test('the model day keeps morning, noon and night where they belong', () {
    final d = DateTime.utc(2027, 1, 2);
    SkyScene at(int utcHour, [int m = 0]) => SkyScene.of(_riyadh, d.add(Duration(hours: utcHour, minutes: m)).toLocal());
    final morning = at(5), noon = at(8, 57), sunset = at(13, 40), night = at(19);
    expect([for (final s in [morning, noon, sunset, night]) SkyPassage.at(s)], [SkyPassage.duha, SkyPassage.shams, SkyPassage.asr, SkyPassage.mulk]);
    expect([for (final s in [morning, sunset, night]) natureAt(s)], ['birds', 'birds', 'night']);
    expect(morning.sunX, lessThan(0));
    expect(noon.sunX.abs(), lessThan(.05));
    expect(noon.sun, closeTo(noon.noon, .5));
    expect(sunset.sunX, greaterThan(.7));
    expect(night.sun, lessThan(-20));
  });
}
