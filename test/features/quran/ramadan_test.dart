import 'dart:io';

import 'package:auraaq/features/quran/prayer/ramadan_timetable.dart';
import 'package:auraaq/design_system/theme.dart';
import 'package:auraaq/features/backup/backup_service.dart' show mergePref;
import 'package:auraaq/features/quran/prayer/fasts.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';
import 'package:auraaq/features/quran/prayer/prayer_strip.dart';
import 'package:auraaq/features/quran/prayer/ramadan_page.dart';
import 'package:auraaq/features/quran/prayer/record_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

const riyadh = PrayerSettings(lat: 24.7, lng: 46.7);

void main() {
  final days = ramadanDays(DateTime(2026, 12, 26), 0), first = days.first;
  DateTime at(DateTime d, Prayer p) => prayerDay(riyadh, d).times[p]!;
  const min = Duration(minutes: 1);

  test('the days of the next Ramadan, moved with the moon sighting', () {
    expect(first, DateTime(2027, 2, 8));
    expect(days.length, inInclusiveRange(29, 30));
    expect(ramadanDays(days[9], 0), days, reason: 'in the middle of it: the same days');
    expect(ramadanDays(DateTime(2026, 12, 26), -1).first, DateTime(2027, 2, 9));
  });

  test('counts to the end of sehri, then to iftar, from the evening before the first fast to the last iftar', () {
    final eve = DateTime(first.year, first.month, first.day - 1), last = days.last;
    expect(ramadanNow(riyadh, at(eve, Prayer.maghrib).subtract(min)), isNull);
    final night = ramadanNow(riyadh, at(eve, Prayer.maghrib).add(min))!;
    expect((night.number, night.sehri, night.until), (1, true, at(first, Prayer.fajr)));
    final day = ramadanNow(riyadh, at(first, Prayer.fajr))!;
    expect((day.number, day.sehri, day.until), (1, false, at(first, Prayer.maghrib)));
    expect(ramadanNow(riyadh, at(first, Prayer.maghrib))!.number, 2);
    expect(ramadanNow(riyadh, at(last, Prayer.maghrib).subtract(min))!.number, days.length);
    expect(ramadanNow(riyadh, at(last, Prayer.maghrib)), isNull);
    expect(ramadanNow(const PrayerSettings(), day.until), isNull, reason: 'no place, no times');
  });

  test('the sehri alarm comes only in Ramadan, rings until stopped, and survives saving', () {
    final s = PrayerSettings.decode(riyadh.copyWith(sehri: true, sehriBefore: 60).encode())!;
    expect((s.sehri, s.sehriBefore), (true, 60));
    final l = prayerAlarms(s, DateTime(first.year, first.month, first.day - 2, 12), days: 5);
    expect([for (final r in l) r.at], [for (final d in days.take(3)) at(d, Prayer.fajr).subtract(const Duration(hours: 1))]);
    expect(l.every((r) => r.insistent && r.sound != null), isTrue);
    expect(l.map((r) => r.id).toSet(), hasLength(3));
    expect(prayerAlarms(s, DateTime(2026, 12, 1), days: 21), isEmpty);
  });

  test('fasts: marked, made up oldest first, saved, and joined with a backup', () {
    final d = DateTime(2027, 2, 10), e = DateTime(2027, 2, 12);
    var l = const FastLog().mark(d, false).mark(e, false).mark(DateTime(2027, 2, 11), true).addPast();
    expect(l.owed, 3);
    l = l.makeUp();
    expect((l.past, l.owed), (0, 2));
    l = l.makeUp();
    expect((l.madeUp(d), l.madeUp(e), l.owed), (true, false, 1));
    final back = FastLog.decode(l.encode());
    expect((back.owed, back.on(DateTime(2027, 2, 11)), back.madeUp(d)), (1, true, true));
    expect(l.makeUp().makeUp().owed, 0);
    expect(FastLog.decode('nonsense').owed, 0);
    expect(FastLog.decode(mergePref(l.encode(), const FastLog().addPast(4).encode())).owed, 5);
  });

  test('a prayer at a masjid is kept as such, and only while it is a prayed one', () {
    final d = DateTime(2026, 12, 20);
    var l = const PrayerLog().mark(d, Prayer.asr, true).markMasjid(d, Prayer.asr, true).markMasjid(d, Prayer.isha, true);
    expect((l.atMasjid(d, Prayer.asr), l.atMasjid(d, Prayer.isha)), (true, false));
    l = PrayerLog.decode(l.encode());
    expect((l.on(d, Prayer.asr), l.atMasjid(d, Prayer.asr)), (true, true));
    expect(l.mark(d, Prayer.asr, false).mark(d, Prayer.asr, true).atMasjid(d, Prayer.asr), isFalse);
  });

  testWidgets('the phone saw its owner at a masjid: prayed there, also when they had ticked it themselves', (t) async {
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    env.answers.addAll([('prayed', 'check:asr:2026-12-20'), ('masjid', 'check:asr:2026-12-20'), ('masjid', 'check:isha:2026-12-20'), ('prayed', 'check:fajr:2026-12-20'), ('masjid', 'check:fajr:2026-12-20'), ('elsewhere', 'check:fajr:2026-12-20')]);
    await t.pumpWidget(env.app);
    await io(t);
    final l = ProviderScope.containerOf(t.element(find.byType(Scaffold).first)).read(prayerLogProvider), d = DateTime(2026, 12, 20);
    expect((l.on(d, Prayer.asr), l.atMasjid(d, Prayer.asr), l.on(d, Prayer.isha)), (true, true, null));
    expect((l.on(d, Prayer.fajr), l.atMasjid(d, Prayer.fajr)), (true, false), reason: 'they said they were not at a masjid');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  Future<(TestEnv, ProviderContainer)> show(WidgetTester t, Widget w, {double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 2400);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    await t.runAsync(() => env.store.setState(PrayerSettingsController.key, riyadh.encode()));
    await t.pumpWidget(ProviderScope(overrides: env.overrides, child: MaterialApp(theme: buildTheme(Brightness.dark), home: w)));
    await io(t);
    return (env, ProviderScope.containerOf(t.element(find.byWidget(w))));
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }

  testWidgets('the days to mark: none before Ramadan, and still those of the month that ended after Eid', (t) async {
    var now = DateTime(2026, 12, 26, 12);
    await show(t, RamadanPage(now: () => now));
    expect(find.byKey(const Key('ramadan-wait')), findsOneWidget);
    expect(find.byKey(const Key('fast-1')), findsNothing);
    expect(find.byKey(const Key('fasts-owed')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    now = DateTime(days.last.year, days.last.month, days.last.day + 2, 12);
    final (_, c) = await show(t, RamadanPage(now: () => now));
    await t.tap(find.byKey(Key('fast-${days.length}')));
    await io(t, rounds: 2);
    expect(c.read(fastLogProvider).on(days.last), isTrue);
    await close(t);
  });

  final noon = DateTime(2027, 2, 14, 12);
  for (final scale in const [1.0, 2.0]) {
    testWidgets('Ramadan page at $scale letters: iftar, marking days, making up with undo, the alarm', (t) async {
      final (_, c) = await show(t, RamadanPage(now: () => noon), scale: scale);
      expect(find.text('7 Ramadan'), findsOneWidget);
      expect(find.text('Iftar in'), findsOneWidget);
      FastLog log() => c.read(fastLogProvider);
      Future<void> tap(String k) async {
        await t.ensureVisible(find.byKey(Key(k)));
        await t.pump();
        await t.tap(find.byKey(Key(k)));
        await io(t, rounds: 2);
      }

      await tap('fast-3');
      expect(log().on(DateTime(2027, 2, 10)), isTrue);
      await tap('fast-3');
      expect((log().on(DateTime(2027, 2, 10)), log().owed), (false, 1));
      await tap('fast-8');
      expect(log().days, hasLength(1), reason: 'tomorrow cannot be marked');
      await tap('fasts-made');
      expect(log().owed, 0);
      await t.tap(find.text('Undo'));
      await io(t, rounds: 2);
      expect(log().owed, 1);
      await tap('sehri-on');
      await tap('sehri-60');
      expect((c.read(prayerSettingsProvider).sehri, c.read(prayerSettingsProvider).sehriBefore), (true, 60));
      await close(t);
    });

    testWidgets('Home card in Ramadan at $scale letters: time to iftar and today\'s fast to tick; nothing before', (t) async {
      var now = noon;
      final (_, c) = await show(t, Scaffold(body: SingleChildScrollView(child: Column(children: [for (final u in [false, true]) PrayerStrip(urdu: u, now: () => now)]))), scale: scale);
      expect(find.textContaining('Iftar in '), findsOneWidget);
      expect(find.textContaining('افطار میں'), findsOneWidget);
      await t.tap(find.byKey(const Key('home-fasting')).first);
      await io(t, rounds: 2);
      expect(c.read(fastLogProvider).on(DateTime(2027, 2, 14)), isTrue);
      now = DateTime(2026, 12, 26, 12);
      await t.pump(const Duration(seconds: 31));
      expect(find.byKey(const Key('home-ramadan')), findsNothing);
      await close(t);
    });

    testWidgets('Prayer record at $scale letters: counts, months, and a day to change', (t) async {
      final (_, c) = await show(t, PrayerRecordPage(now: () => DateTime(2026, 12, 26, 22)), scale: scale);
      expect(find.text('Nothing marked this month'), findsOneWidget);
      final d = DateTime(2026, 12, 20);
      c.read(prayerLogProvider.notifier).set(const PrayerLog().mark(d, Prayer.fajr, false).mark(d, Prayer.asr, true).mark(d, Prayer.isha, true).markMasjid(d, Prayer.isha, true));
      await io(t, rounds: 2);
      expect(find.text('2 prayed'), findsOneWidget);
      expect(find.text('1 at a masjid · 1 missed'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('record-isha'))).data, '1 of 1 · 1 at a masjid');
      await t.tap(find.byKey(const Key('record-back')));
      await t.pump();
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('Nothing marked this month'), findsOneWidget);
      await t.tap(find.byKey(const Key('record-next')));
      await t.pump();
      await t.tap(find.byKey(const Key('record-day-20')));
      await io(t);
      await t.tap(find.byKey(const Key('day-masjid-asr')));
      await io(t, rounds: 2);
      expect(c.read(prayerLogProvider).atMasjid(d, Prayer.asr), isTrue);
      await close(t);
    });
  }


  for (final scale in [1.0, 2.0]) {
    testWidgets('the timetable of the month, in English and Urdu, is sent as a picture (letters x$scale)', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 1400);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      await t.pumpWidget(ProviderScope(overrides: env.overrides, child: MaterialApp(theme: buildTheme(Brightness.dark), home: RamadanTimetablePage(now: () => DateTime(2026, 12, 27)))));
      await io(t);
      ProviderScope.containerOf(t.element(find.byType(RamadanTimetablePage))).read(prayerSettingsProvider.notifier).set(riyadh.copyWith(place: 'Riyadh'));
      await io(t);
      final card = find.byKey(const Key('timetable-card'));
      Finder inCard(String x) => find.descendant(of: card, matching: find.text(x));
      expect(find.textContaining('Set your place'), findsNothing);
      expect(inCard('Feb 8'), findsOneWidget);
      expect(inCard('Riyadh'), findsOneWidget);
      expect(inCard(TimeOfDay.fromDateTime(at(first, Prayer.maghrib)).format(t.element(card))), findsWidgets);
      expect(inCard('30'), findsOneWidget, reason: 'the calendar has 29, the moon may give 30');
      expect(inCard('31'), findsNothing);
      await t.tap(find.byKey(const Key('timetable-urdu')));
      await io(t);
      expect(inCard('۸ فروری'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('timetable-share')));
      await t.tap(find.byKey(const Key('timetable-share')));
      await io(t);
      await t.ensureVisible(find.byKey(const Key('timetable-place')));
      await t.tap(find.byKey(const Key('timetable-place')));
      await io(t);
      expect(inCard('Riyadh'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  test('the privacy policy names every service the app talks to', () {
    final policy = File('docs/PRIVACY.md').readAsStringSync();
    final hosts = <String>{};
    for (final d in ['lib', 'android/app/src/main/kotlin']) {
      for (final f in Directory(d).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') || f.path.endsWith('.kt'))) {
        for (final m in RegExp('https://([a-z0-9.-]+[a-z])').allMatches(f.readAsStringSync())) {
          hosts.add(m[1]!);
        }
      }
    }
    const names = {
      'api.met.no': 'MET Norway', 'nominatim.openstreetmap.org': 'Nominatim', 'overpass-api.de': 'Overpass', 'photon.komoot.io': 'Photon', 'www.openstreetmap.org': 'OpenStreetMap',
      'cdn.islamic.network': 'Islamic Network', 'everyayah.com': 'EveryAyah', 'cdn.jsdelivr.net': 'jsDelivr', 'raw.githubusercontent.com': 'GitHub', 'github.com': 'GitHub', 'api.github.com': 'GitHub',
    };
    for (final h in hosts) {
      expect(names[h], isNotNull, reason: '$h is new: say in docs/PRIVACY.md what it gets');
      expect(policy, contains(names[h]!));
    }
  });
}
