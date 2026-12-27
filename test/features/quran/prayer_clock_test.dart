import 'dart:async';
import 'dart:io';
import 'dart:ui' show IsolateNameServer;

import 'package:auraaq/app/app.dart';
import 'package:auraaq/features/quran/prayer/qibla_page.dart';
import 'package:auraaq/features/quran/prayer/night.dart';
import 'package:auraaq/features/planner/data/notification_answers.dart';
import 'package:auraaq/features/quran/application/quran_providers.dart';
import 'package:auraaq/features/quran/prayer/countdown.dart';
import 'package:auraaq/features/quran/prayer/day_arc.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_page.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

void main() {
  // a place where noon is noon on this machine's clock
  final place = PrayerSettings(lat: 24.7, lng: DateTime(2026, 12, 23).timeZoneOffset.inMinutes / 4, hanafi: false);
  final day = prayerDay(place, DateTime(2026, 12, 23));

  test('the buttons on a notification: Android is told who hears them', () {
    final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m, contains('com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver'));
  });

  test('an answer tapped while the app is open is kept, and the app hears of it at once', () async {
    SharedPreferences.setMockInitialValues({});
    var heard = 0;
    listenForAnswers(() => heard++);
    await keepNotificationAnswer('check:asr:2026-12-23', 'prayed');
    IsolateNameServer.lookupPortByName('auraaq_notification_answers')!.send(null);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(heard, 1);
    expect(await takeNotificationAnswers(), [('prayed', 'check:asr:2026-12-23')]);
    expect(await takeNotificationAnswers(), isEmpty);
  });

  test('the sun: low at sunrise, highest between sunrise and sunset, under the horizon at night', () {
    final rise = day.times[Prayer.sunrise]!, set = day.times[Prayer.maghrib]!;
    double h(DateTime t) => arcHeight(arcAcross(t, day));
    expect(h(rise).abs() < .01 && h(set).abs() < .01, isTrue);
    expect(h(rise.add(set.difference(rise) ~/ 2)), closeTo(1, .001));
    expect(h(rise.add(const Duration(minutes: 40))), inExclusiveRange(0, .6));
    expect(h(day.times[Prayer.isha]!), lessThan(-.5));
    var last = -1.0;
    for (var m = 0; m < 1440; m += 10) {
      final x = arcAcross(day.date.add(Duration(minutes: m)), day);
      expect(x, greaterThan(last));
      last = x;
    }
    expect(clockLeft(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    expect(clockLeft(const Duration(minutes: 5, seconds: 9), urdu: true), '۰:۰۵:۰۹');
  });

  testWidgets('the language of the ayah leaves the greeting and prayer card alone; those have their own in Settings', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 2400);
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    await t.pumpWidget(env.app);
    await io(t);
    final box = ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false);
    box.read(prayerSettingsProvider.notifier).set(place);
    await io(t);
    String text(String key) => t.widget<Text>(find.byKey(Key(key))).data!;
    final latin = RegExp('^[A-Za-z]');
    await t.tap(find.byKey(const Key('daily-lang-english')));
    await io(t);
    expect(box.read(dailyLangProvider), DailyLang.english);
    await t.tap(find.byKey(const Key('daily-lang-urdu')));
    await io(t);
    expect(box.read(dailyLangProvider), DailyLang.urdu);
    expect(text('home-greeting'), matches(latin));
    expect(text('prayer-strip-now'), matches(latin));

    await t.tap(find.text('Settings').last);
    await io(t);
    await t.tap(find.text('Appearance and language'));
    await io(t);
    await t.tap(find.descendant(of: find.byKey(const Key('lang-home')), matching: find.text('Urdu')));
    await t.tap(find.descendant(of: find.byKey(const Key('lang-daily')), matching: find.text('English')));
    await io(t);
    expect((box.read(homeLangProvider), box.read(dailyLangProvider)), (DailyLang.urdu, DailyLang.english));
    expect(await t.runAsync(() => env.store.state('home_lang')), 'ur');
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('counts down by the second; the prayer stays lit until its time ends, then the next', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 1500);
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    var now = day.times[Prayer.maghrib]!.subtract(const Duration(hours: 1, seconds: 2));
    await t.pumpWidget(env.app);
    await io(t);
    final at = t.element(find.byType(Scaffold).first);
    ProviderScope.containerOf(at, listen: false).read(prayerSettingsProvider.notifier).set(place);
    Navigator.of(at).push(MaterialPageRoute<void>(builder: (_) => PrayerPage(now: () => now)));
    await io(t);
    await io(t);
    String text(String key) => t.widget<Text>(find.byKey(Key(key))).data!;
    Finder spent(Prayer p) => find.descendant(of: find.byKey(Key('prayer-row-${p.name}')), matching: find.byKey(const Key('prayer-spent')));
    expect(text('prayer-now'), 'Asr ends in');
    expect((text('left-h'), text('left-m'), text('left-s')), ('1', '00', '02'));
    expect(text('prayer-next'), startsWith('Next: Maghrib at'));
    expect(spent(Prayer.asr), findsOneWidget);
    // every time ends on one line, sunrise too
    double right(Prayer p) => t.getTopRight(find.byKey(Key('prayer-time-${p.name}'))).dx;
    for (final p in Prayer.values) {
      expect(right(p), closeTo(right(Prayer.fajr), 1.5), reason: p.name);
    }
    now = now.add(const Duration(seconds: 3));
    await t.pump(const Duration(seconds: 1));
    expect((text('left-m'), text('left-s')), ('59', '59'));
    expect(find.byKey(const Key('left-h')), findsNothing, reason: 'no hours left to show');
    expect(spent(Prayer.asr), findsOneWidget);
    now = day.times[Prayer.maghrib]!;
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(text('prayer-now'), 'Maghrib ends in', reason: 'at once, without waiting for the page');
    expect(spent(Prayer.maghrib), findsOneWidget);
    expect(spent(Prayer.asr), findsNothing);
    now = day.times[Prayer.sunrise]!.add(const Duration(hours: 1));
    await t.pump(const Duration(seconds: 31));
    await t.pump();
    expect(text('prayer-now'), 'Until Dhuhr', reason: "between sunrise and noon it is no prayer's time");
    expect(find.byKey(const Key('prayer-spent')), findsNothing);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('Home: a small card whose Qibla turns with the phone, opens the large one, and rests when not seen', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(411, 890);
    addTearDown(t.view.reset);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    final compass = StreamController<Heading>.broadcast();
    addTearDown(compass.close);
    await t.pumpWidget(ProviderScope(overrides: (env..compass = compass.stream).overrides, child: const AuraaqApp()));
    await io(t);
    final box = ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false);
    expect(compass.hasListener, isFalse, reason: 'no place yet: nothing to point at');
    box.read(prayerSettingsProvider.notifier).set(const PrayerSettings(lat: 24.7136, lng: 46.6753));
    await io(t);
    expect(t.getSize(find.byType(PrayerStrip)).height, lessThan(300), reason: 'about a third of the screen (in the last hour of a prayer the clock is a little larger in the wide test font)');
    NeedlePainter needle() => t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((w) => w.painter).whereType<NeedlePainter>().single;
    expect((needle().turn.round(), needle().facing), (244, false), reason: 'no compass yet: north is up');
    compass.add((degrees: 90, field: 45, accuracy: 3));
    await t.pump();
    expect(needle().turn.round(), 154);
    for (var i = 0; i < 40; i++) {
      compass.add((degrees: 244, field: 45, accuracy: 3));
    }
    await t.pump();
    expect(needle().facing, isTrue);
    await t.tap(find.text('Settings').last);
    await io(t);
    expect(compass.hasListener, isFalse, reason: 'the sensors rest on another tab');
    await t.tap(find.text('Home').last);
    await io(t);
    expect(compass.hasListener, isTrue);
    await t.tap(find.byKey(const Key('prayer-strip-qibla')));
    await io(t);
    expect(find.byKey(const Key('qibla-page')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
