import 'dart:io';

import 'package:auraaq/app/router.dart';
import 'package:auraaq/features/quran/data/namaz_texts.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_reminders_page.dart';
import 'package:auraaq/features/quran/prayer/prayer_ringer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../library/library_look_test.dart' show close;
import '../library/reader_settings_test.dart' show io;

Future<TestEnv> _open(WidgetTester t, {double scale = 1, double width = 390, Brightness mode = Brightness.light}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 844);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  t.platformDispatcher.platformBrightnessTestValue = mode;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  final env = await TestEnv.create();
  addTearDown(env.db.close);
  await t.runAsync(() => env.store.setState('prayer_settings', const PrayerSettings(lat: 31.52, lng: 74.36, place: 'Lahore', alerts: {Prayer.fajr, Prayer.asr}).encode()));
  await t.pumpWidget(env.app);
  await io(t);
  ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false).read(routerProvider).push(Routes.prayer);
  await io(t);
  return env;
}

Future<void> _tap(WidgetTester t, String key, String list) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 150, scrollable: find.descendant(of: find.byKey(Key(list)), matching: find.byType(Scrollable)).first);
  await t.ensureVisible(f);
  await io(t, rounds: 2);
  // a card with a long ayah (on Fridays) can be taller than the screen: then its top is tapped
  final tall = t.getSize(f).height > t.view.physicalSize.height / 2;
  tall ? await t.tapAt(t.getTopLeft(f) + const Offset(40, 40)) : await t.tap(f);
  await io(t);
}

void main() {
  test('every instrument has its file, within the 30 seconds a reminder may ring', () {
    final withFile = [for (final x in PrayerTone.values) if (x.asset != null) x];
    expect(withFile.length, 9);
    for (final x in withFile) {
      expect(File(x.asset!).lengthSync(), greaterThan(50000), reason: x.asset);
      expect(x.rings, isTrue);
      final s = PrayerSettings.decode(PrayerSettings(lat: 1, lng: 1, alerts: const {Prayer.asr}, tones: {Prayer.asr: x}).encode())!;
      expect(s.toneOf(Prayer.asr), x);
      expect(adhanReminder(s, Prayer.asr, DateTime(2026, 12, 21, 16), id: 1).sound, x.asset);
    }
  });

  test('a recitation is fetched once, and kept; without internet it is not there', () async {
    final d = await Directory.systemTemp.createTemp('ayat');
    addTearDown(() => d.delete(recursive: true));
    final asked = <Uri>[];
    expect(await recitation(PrayerTone.taha14, d, (u, f) async => throw const SocketException('offline')), isFalse);
    expect(await recitation(PrayerTone.taha14, d, (u, f) async => f.writeAsBytes(List.filled(300, 1))), isFalse, reason: 'an error page is no recitation');
    Future<void> net(Uri u, File f) async {
      asked.add(u);
      await f.writeAsBytes(List.filled(30000, 1));
    }

    expect(await recitation(PrayerTone.taha14, d, net), isTrue);
    expect(await recitation(PrayerTone.taha14, d, net), isTrue);
    expect(asked.single.path, endsWith('/020014.mp3'));
    for (final x in [PrayerTone.taha14, PrayerTone.baqarah43]) {
      final s = PrayerSettings.decode(PrayerSettings(lat: 1, lng: 1, alerts: const {Prayer.asr}, secondTone: x).encode())!;
      expect(iqamahReminder(s, Prayer.asr, DateTime(2026, 12, 21, 16), id: 1).sound, x.file);
      expect((x.rings, PrayerTone.ofFile(x.file!)), (true, x));
    }
  });

  testWidgets('the reminder before the iqamah has its own sound', (t) async {
    final env = await _open(t);
    await _tap(t, 'reminders-open', 'prayer-page');
    await _tap(t, 'open-adhan-on', 'prayer-reminders');
    await t.tap(find.byKey(const Key('adhan-sound')));
    await io(t);
    expect(find.byKey(const Key('sound-hayyaSalah')), findsOneWidget);
    expect(find.byKey(const Key('sound-hayyaFalah')), findsNothing);
    await _tap(t, 'sound-taha14', 'sound-sheet');
    await t.pageBack();
    await io(t);
    await _tap(t, 'prayer-second', 'prayer-reminders');
    await _tap(t, 'open-prayer-second', 'prayer-reminders');
    expect(t.widget<Text>(find.byKey(const Key('second-sound-name'))).data, 'Same as at the adhan');
    await _tap(t, 'second-sound', 'reminder-page');
    expect(find.byKey(const Key('sound-hayyaSalah')), findsNothing);
    expect(find.byKey(const Key('sound-baqarah43')), findsOneWidget);
    await _tap(t, 'sound-hayyaFalah', 'sound-sheet');
    expect(t.widget<Text>(find.byKey(const Key('second-sound-name'))).data, 'Hayya ala-l-falah');
    final saved = PrayerSettings.decode((await t.runAsync<String?>(() => env.store.state('prayer_settings')))!)!;
    expect((saved.toneOf(Prayer.isha), saved.secondTone), (PrayerTone.taha14, PrayerTone.hayyaFalah));
    await close(t);
  });

  test('every text has its source and all three languages; both kinds are there', () {
    for (final x in namazTexts) {
      expect(x.source, matches(RegExp(r'\d')));
      for (final w in [x.arabic, x.english, x.urdu]) {
        expect(w.trim(), isNotEmpty, reason: x.source);
      }
    }
    expect({for (final x in namazTexts) x.source}.length, namazTexts.length, reason: 'none twice');
    for (final topic in NamazTopic.values) {
      expect(namazTexts.where((x) => x.topic == topic && x.isAyah), isNotEmpty);
      expect(namazTexts.where((x) => x.topic == topic && !x.isAyah), isNotEmpty);
    }
  });

  test('each prayer gets a short text that suits it, another the next day', () {
    final seen = <String>{};
    for (var d = 0; d < 40; d++) {
      final day = DateTime(2026, 12, 1 + d);
      for (final p in Prayer.values.where((p) => p.isPrayer)) {
        final x = namazTextFor(p, day);
        seen.add(x.source);
        if (x.source == 'Sahih al-Bukhari 552' || x.source == 'Sahih al-Bukhari 553') expect(p, Prayer.asr);
        if (p == Prayer.dhuhr && day.weekday == DateTime.friday) {
          expect(['Quran 62:9', 'Sahih Muslim 865'], contains(x.source));
        } else {
          expect(x.english.length, lessThanOrEqualTo(150));
        }
      }
      expect(namazTextFor(Prayer.fajr, day).source, isNot(namazTextFor(Prayer.fajr, day.add(const Duration(days: 1))).source));
    }
    expect(seen.length, greaterThan(8));
  });

  test('the adhan reminder carries the text, or not', () {
    const s = PrayerSettings(lat: 1, lng: 1);
    final at = DateTime(2026, 12, 21, 16);
    expect(adhanReminder(s, Prayer.asr, at, id: 1).body, contains(namazTextFor(Prayer.asr, at).source));
    final off = PrayerSettings.decode(s.copyWith(texts: false).encode())!;
    expect(off.texts, isFalse);
    expect(adhanReminder(off, Prayer.asr, at, id: 1).body, 'It is time for ${Prayer.asr.salahOn(at)}. · ${Prayer.asr.salahUrduOn(at)} کا وقت ہو گیا ہے۔');
  });

  testWidgets('the prayer page leads to the texts: three groups, two languages', (t) async {
    await _open(t);
    await _tap(t, 'namaz-card', 'prayer-page');
    expect(find.text('About prayer'), findsOneWidget);
    await _tap(t, 'namaz-leaving', 'namaz-texts');
    final first = namazTexts.firstWhere((x) => x.topic == NamazTopic.leaving);
    expect(find.byKey(Key('namaz-text-${first.source}')), findsOneWidget);
    expect(find.text(first.urdu).evaluate().length + find.text(first.english).evaluate().length, 1);
    final urdu = find.text(first.urdu).evaluate().isNotEmpty;
    await t.tap(find.byKey(const Key('namaz-lang')));
    await io(t);
    expect(find.text(urdu ? first.english : first.urdu), findsOneWidget);
    await close(t);
  });

  testWidgets('choosing another sound for a prayer; the texts can be switched off', (t) async {
    final env = await _open(t);
    await _tap(t, 'reminders-open', 'prayer-page');
    await _tap(t, 'open-adhan-on', 'prayer-reminders');
    await t.tap(find.byKey(const Key('adhan-sound')));
    await io(t);
    expect(find.byKey(const Key('sound-sheet')), findsOneWidget);
    expect(find.byKey(const Key('listen-oud')), findsOneWidget);
    await _tap(t, 'sound-bayati', 'sound-sheet');
    final saved = PrayerSettings.decode((await t.runAsync<String?>(() => env.store.state('prayer_settings')))!)!;
    expect(saved.toneOf(Prayer.fajr), PrayerTone.bayati);
    expect(ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false).read(soundPreviewProvider), isNull);
    await _tap(t, 'adhan-text', 'reminder-page');
    expect(PrayerSettings.decode((await t.runAsync<String?>(() => env.store.state('prayer_settings')))!)!.texts, isFalse);
    await close(t);
  });

  for (final mode in Brightness.values) {
    testWidgets('texts and sounds fit at double text size, ${mode.name}', (t) async {
      await _open(t, scale: 2, width: 460, mode: mode);
      await _tap(t, 'namaz-card', 'prayer-page');
      for (final k in ['namaz-leaving', 'namaz-back']) {
        await _tap(t, k, 'namaz-texts');
        await t.drag(find.byKey(const Key('namaz-texts')), const Offset(0, -900));
        await io(t, rounds: 2);
        expect(t.takeException(), isNull);
        await t.drag(find.byKey(const Key('namaz-texts')), const Offset(0, 3000));
        await io(t, rounds: 2);
      }
      await close(t);
    });
  }
}
