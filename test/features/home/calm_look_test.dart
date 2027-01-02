import 'dart:io';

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
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

const _riyadh = PrayerSettings(lat: 24.7136, lng: 46.6753, place: 'Riyadh', method: PrayerMethod.ummAlQura, hanafi: false);

void main() {
  final fetched = <String>[];
  var online = true;

  /// The app at [size], as on a phone with this [text] size.
  Future<(TestEnv, ProviderContainer)> start(WidgetTester t, {bool calm = true, double text = 1, Size size = const Size(390, 820), DateTime? now}) async {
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
    expect(Theme.of(t.element(find.byKey(const Key('home-greeting')))).textTheme.bodyMedium!.fontFamily, 'Geist');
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
