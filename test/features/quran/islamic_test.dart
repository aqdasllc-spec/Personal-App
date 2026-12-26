import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/app/notification_taps.dart' show routeForNotification;
import 'package:auraaq/app/router.dart' show Routes;
import 'package:auraaq/features/planner/application/planner_controller.dart' show reminderSchedulerProvider;
import 'package:auraaq/features/planner/data/reminder_scheduler.dart';
import 'package:auraaq/features/quran/application/quran_downloads.dart';
import 'package:auraaq/features/quran/application/quran_providers.dart';
import 'package:auraaq/features/quran/data/quran_data.dart';
import 'package:auraaq/features/quran/prayer/islamic.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';
import 'package:auraaq/features/quran/prayer/prayer_voice.dart';

import '../../helpers.dart';

/// A phone that lets the app notify.
class _Allowed extends NoopReminderScheduler {
  @override
  Future<bool> hasPermission() async => true;
}

void main() {
  const lahore = PrayerSettings(lat: 31.5204, lng: 74.3587, alerts: {Prayer.fajr});
  final now = DateTime(2026, 11, 11, 10); // a Wednesday

  test('settings survive saving; rubbish gives the defaults', () {
    const s = IslamicSettings(kahf: true, kahfAt: (hour: 7, minute: 15), askPrayed: true, askAfterMinutes: 45, jumuah: true, khutbahAt: (hour: 13, minute: 15), jumuahBefore: 20, dates: false, monThu: true, whiteDays: true, eveningAt: (hour: 20, minute: 30));
    final b = IslamicSettings.decode(s.encode());
    expect((b.kahf, b.kahfAt, b.askPrayed, b.askAfterMinutes, b.jumuah, b.khutbahAt, b.jumuahBefore, b.dates, b.monThu, b.whiteDays, b.eveningAt), (true, (hour: 7, minute: 15), true, 45, true, (hour: 13, minute: 15), 20, false, true, true, (hour: 20, minute: 30)));
    expect(IslamicSettings.decode('x').dates, isTrue);
    const e = IslamicSettings(askPrayed: false, review: false, reviewAt: (hour: 20, minute: 45), autoQaza: false);
    final f = IslamicSettings.decode(e.encode());
    expect((f.askPrayed, f.review, f.reviewAt, f.autoQaza), (false, false, (hour: 20, minute: 45), false));
    final old = IslamicSettings.decode('{"ask":false,"mulk":true}');
    expect((old.askPrayed, old.review, old.reviewAt), (true, true, (hour: 21, minute: 0)), reason: 'settings from before: the questions start');
  });

  test("Sunnah: Al-Kahf on Fridays, Al-Mulk every night, Jumu'ah before the khutbah", () {
    const s = IslamicSettings(kahf: true, mulk: true, review: false, jumuah: true, khutbahAt: (hour: 13, minute: 30), jumuahBefore: 30);
    final r = sunnahReminders(s, now, days: 7);
    final kahf = r.where((x) => x.payload == 'ayah:18:1').toList();
    expect(kahf.single.at, DateTime(2026, 11, 13, 9), reason: 'Friday 13 November');
    expect(r.where((x) => x.payload == 'ayah:67:1').length, 7);
    final j = r.singleWhere((x) => x.title.startsWith("Jumu'ah"));
    expect(j.at, DateTime(2026, 11, 13, 13));
    expect(r.map((x) => x.id).toSet().length, r.length);
    expect(sunnahReminders(const IslamicSettings(), now), isEmpty, reason: 'all off by default');
    expect(sunnahReminders(const IslamicSettings(mulk: true), now), isEmpty, reason: 'the evening check already says it');
  });

  test('9 PM: fill in the day and recite Al-Mulk; only Al-Mulk once filled in; nothing once both are done', () {
    const s = IslamicSettings();
    final r = eveningChecks(lahore, s, now, days: 7);
    expect(r.map((x) => x.at), [for (var d = 11; d < 18; d++) DateTime(2026, 11, d, 21)]);
    expect((r.first.payload, r.first.title.startsWith("Fill in today's prayers"), r.first.body.contains('Al-Mulk')), ('day:2026-11-11', true, true));
    var log = const PrayerLog();
    for (final p in Prayer.values.where((p) => p.isPrayer)) {
      log = log.mark(now, p, true);
    }
    expect(eveningChecks(lahore, s, now, days: 1, log: log).single.title, startsWith('Surah Al-Mulk'));
    expect(eveningChecks(lahore, s, now, days: 1, log: log.markMulk(now, true)), isEmpty);
    expect(eveningChecks(const PrayerSettings(), s, now), isEmpty, reason: 'prayer times not set up');
    expect(eveningChecks(lahore, s.copyWith(review: false), now), isEmpty);
    final all = [...r, ...sunnahReminders(const IslamicSettings(kahf: true, jumuah: true), now), ...prayedChecks(lahore, s, now), ...islamicDateReminders(s, 0, now)];
    expect(all.map((x) => x.id).toSet().length, all.length, reason: 'no two share an id');
  });

  test('"Did you pray?": after each prayer, before the next one begins; not for prayers already marked', () {
    const s = IslamicSettings(askPrayed: true, askAfterMinutes: 120, voice: false);
    final r = prayedChecks(lahore, s, now, days: 2);
    final day = prayerDay(lahore, DateTime(2026, 11, 12));
    final fajr = r.singleWhere((x) => x.payload == 'check:fajr:2026-11-12');
    expect(fajr.at, day.times[Prayer.sunrise]!.subtract(const Duration(minutes: 10)), reason: 'Fajr ends at sunrise: asked before');
    final dhuhr = r.singleWhere((x) => x.payload == 'check:dhuhr:2026-11-12');
    expect(dhuhr.at, day.times[Prayer.dhuhr]!.add(const Duration(minutes: 120)));
    final asr = r.singleWhere((x) => x.payload == 'check:asr:2026-11-12');
    expect(asr.at, day.times[Prayer.maghrib]!.subtract(const Duration(minutes: 10)), reason: 'Asr ends at Maghrib: asked before');
    expect(r.where((x) => x.payload.endsWith('2026-11-11')).every((x) => x.at.isAfter(now)), isTrue);
    final log = const PrayerLog().mark(DateTime(2026, 11, 12), Prayer.asr, true);
    expect(prayedChecks(lahore, s, now, days: 2, log: log).any((x) => x.payload == 'check:asr:2026-11-12'), isFalse);
    expect(prayedChecks(const PrayerSettings(), s, now), isEmpty, reason: 'no place, no times');
  });

  test('Islamic dates: the year in order, each on its Hijri date; Ramadan, both Eids and Arafah are there', () {
    final list = upcomingIslamicDates(now, 0, days: 400);
    for (final e in list) {
      final h = hijriDate(e.date, 0);
      expect((h.month, h.day), (e.day.month, e.day.day));
    }
    for (final d in [IslamicDay.ramadan, IslamicDay.eidFitr, IslamicDay.arafah, IslamicDay.eidAdha, IslamicDay.ashura, IslamicDay.shabEBarat, IslamicDay.qadr]) {
      expect(list.any((e) => e.day == d), isTrue, reason: d.english);
    }
    final ramadan = list.firstWhere((e) => e.day == IslamicDay.ramadan).date;
    final eid = list.firstWhere((e) => e.day == IslamicDay.eidFitr).date;
    expect(eid.difference(ramadan).inDays, inInclusiveRange(29, 30));
    // the moon-sighting adjustment moves them
    expect(upcomingIslamicDates(now, -1, days: 400).firstWhere((e) => e.day == IslamicDay.ramadan).date, ramadan.add(const Duration(days: 1)));
  });

  test('date reminders: the evening before; nights say "Tonight"; fasts not in Ramadan or on Eid', () {
    final ramadan = upcomingIslamicDates(now, 0).firstWhere((e) => e.day == IslamicDay.ramadan).date;
    final from = ramadan.subtract(const Duration(days: 3));
    const s = IslamicSettings(monThu: true, whiteDays: true, eveningAt: (hour: 21, minute: 0));
    final r = islamicDateReminders(s, 0, from, days: 40);
    final rem = r.firstWhere((x) => x.title.contains('Ramadan begins'));
    expect(rem.at, DateTime(ramadan.year, ramadan.month, ramadan.day - 1, 21));
    expect(rem.title, startsWith('Tomorrow'));
    expect(r.any((x) => x.title.startsWith('Tonight: Laylat al-Qadr')), isTrue);
    final fasts = r.where((x) => x.title.startsWith('Fast tomorrow')).map((x) => DateTime(x.at.year, x.at.month, x.at.day + 1));
    for (final d in fasts) {
      expect(hijriDate(d, 0).month, isNot(9), reason: 'not in Ramadan');
      expect(fastingForbidden(d, 0), isFalse);
    }
    expect(fastingForbidden(upcomingIslamicDates(now, 0).firstWhere((e) => e.day == IslamicDay.eidFitr).date, 0), isTrue);
    expect(r.map((x) => x.id).toSet().length, r.length);
  });

  test('the last question: half an hour before the time is over, Isha before sleeping, the first one well before it', () {
    const s = IslamicSettings();
    final day = DateTime(2026, 11, 12);
    final t = prayerDay(lahore, day).times;
    AskTimes of(Prayer p, [IslamicSettings x = s]) => askTimes(lahore, x, day, p);
    const half = Duration(minutes: 30);
    expect(of(Prayer.fajr).again, t[Prayer.sunrise]!.subtract(half));
    expect(of(Prayer.dhuhr).again, t[Prayer.asr]!.subtract(half));
    expect(of(Prayer.asr).again, t[Prayer.maghrib]!.subtract(half));
    expect(of(Prayer.maghrib).again, t[Prayer.isha]!.subtract(half));
    expect(of(Prayer.isha).again, DateTime(2026, 11, 12, 22, 30), reason: 'nobody is woken before Fajr');
    const london = PrayerSettings(lat: 51.5, lng: -0.1);
    expect(askTimes(london, s.copyWith(ishaAt: (hour: 0, minute: 15)), day, Prayer.isha).again, DateTime(2026, 11, 13, 0, 15));
    expect(askTimes(london, s.copyWith(ishaAt: (hour: 17, minute: 0)), day, Prayer.isha).again, prayerDay(london, day).times[Prayer.isha]!.add(const Duration(minutes: 85)), reason: 'not before the first one');
    for (final p in Prayer.values.where((p) => p.isPrayer)) {
      final x = of(p);
      expect(x.first!.isAfter(x.from), isTrue);
      expect(x.again!.difference(x.first!).inMinutes, greaterThanOrEqualTo(25), reason: p.name);
      expect(x.again!.isBefore(x.end), isTrue);
    }
    expect(of(Prayer.asr, s.copyWith(voice: false)).again, isNull);
    final v = IslamicSettings.decode(s.copyWith(voice: false, voiceBefore: 20, ishaAt: (hour: 23, minute: 15)).encode());
    expect((v.voice, v.voiceBefore, v.ishaAt), (false, 20, (hour: 23, minute: 15)));

    final all = lastQuestions(lahore, s, now, days: 3);
    expect(all.map((x) => x.first).toSet().length, all.length);
    final log = const PrayerLog().mark(day, Prayer.asr, false);
    expect(lastQuestions(lahore, s, now, days: 3, log: log).length, all.length - 1);
    expect(lastQuestions(lahore, s.copyWith(askPrayed: false), now), isEmpty);
    expect(lastQuestions(const PrayerSettings(), s, now), isEmpty);
    final asked = prayedChecks(lahore, s, now, days: 3).singleWhere((x) => x.payload == 'check:asr:2026-11-12');
    expect(all.singleWhere((x) => x.first == 'check:asr:2026-11-12')[4], asked.id, reason: 'the last question takes the place of the first');
  });

  test('the phone gets the questions and ayat at once, then the recordings; a failed download is tried again', () async {
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    final dir = Directory.systemTemp.createTempSync('voice');
    addTearDown(() => dir.deleteSync(recursive: true));
    env.voice.on = true;
    env.voice.ready = false;
    var online = false;
    final got = <String>[];
    await env.store.setState('prayer_settings', lahore.encode());
    final c = ProviderContainer(overrides: [
      ...env.overrides,
      quranBaseProvider.overrideWith((_) async => QuranData.fromJson(jsonDecode(utf8.decode(gzip.decode(File('assets/quran/quran.json.gz').readAsBytesSync()))) as Map<String, dynamic>)),
      quranAudioDirProvider.overrideWith((_) async => dir),
      fileFetcherProvider.overrideWithValue((u, f) async {
        if (!online) throw const SocketException('off');
        got.add(u.toString());
        f.writeAsStringSync('x');
      }),
    ]);
    addTearDown(c.dispose);
    final sync = c.read(prayerVoiceProvider.notifier);
    await sync.sync();
    expect(c.read(prayerVoiceProvider), isFalse);
    final asr = env.voice.sent.last['ayat']['asr'] as List;
    expect((asr[0] as Map)['s'], endsWith('107:4-5'));
    expect(((asr[0] as Map)['f'] as List).map((f) => f.toString().substring(dir.path.length)), ['/ar.alafasy/6201.mp3', '/ar.alafasy/6202.mp3', '/ur.khan/6201.mp3', '/ur.khan/6202.mp3']);
    expect((asr[1] as Map)['ur'], contains('نماز'));
    expect(env.voice.sent.last['asks'], isNotEmpty);
    online = true;
    await sync.sync();
    expect(got.length, 26);
    expect(got, contains('https://cdn.islamic.network/quran/audio/64/ur.khan/2309.mp3'));
    await sync.sync();
    expect(got.length, 26, reason: 'once is enough');
    await c.read(islamicRemindersProvider.notifier).set(const IslamicSettings(voice: false));
    await sync.sync();
    expect(env.voice.sent.last, isEmpty);
    env.answers.add(('prayed', 'check:asr:2026-11-11'));
    env.voice.heard!();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(c.read(prayerLogProvider).on(DateTime(2026, 11, 11), Prayer.asr), isTrue, reason: 'answered on the last question while the app is open');
  });

  test('Prayed / Missed answers (given while the app was closed) go into the prayer log', () async {
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    final c = ProviderContainer(overrides: env.overrides);
    addTearDown(c.dispose);
    env.answers.addAll([('prayed', 'check:fajr:2026-11-11'), ('missed', 'check:asr:2026-11-11'), ('prayed', 'nonsense'), ('other', 'check:isha:2026-11-11')]);
    final n = await c.read(applyPrayerAnswersProvider)();
    expect(n, 2);
    final log = c.read(prayerLogProvider);
    final d = DateTime(2026, 11, 11);
    expect((log.on(d, Prayer.fajr), log.on(d, Prayer.asr), log.on(d, Prayer.isha)), (true, false, null));
    expect(log.owed(Prayer.asr), 1, reason: 'a missed prayer is qaza');
    expect(await c.read(applyPrayerAnswersProvider)(), 0, reason: 'taken once');
    await Future<void>.delayed(const Duration(milliseconds: 300)); // let the saves finish before the database closes
  });

  test('opening the app the next day puts yesterday\'s unanswered prayers into the qaza bank, and keeps the rest of the log', () async {
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    final t = DateTime.now(), open = openPrayerDay(lahore, t), y = DateTime(open.year, open.month, open.day - 1);
    final before = const PrayerLog().closeDays(y, count: true).mark(y, Prayer.fajr, true).addPast(Prayer.isha, 3);
    await env.store.setState('prayer_settings', lahore.encode());
    await env.store.setState('prayer_log', before.encode());
    final c = ProviderContainer(overrides: [...env.overrides, reminderSchedulerProvider.overrideWithValue(_Allowed())]);
    addTearDown(c.dispose);
    env.answers.add(('missed', 'check:dhuhr:${dayKeyOf(y)}'));
    expect(await c.read(applyPrayerAnswersProvider)(), 1);
    final log = c.read(prayerLogProvider);
    expect(log.bank.single.$1, y);
    expect(log.bank.single.$2, [Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha]);
    expect((log.unanswered(y, Prayer.dhuhr), log.unanswered(y, Prayer.asr), log.pastOwed[Prayer.isha]), (false, true, 3));
    await c.read(applyPrayerAnswersProvider)();
    expect(c.read(prayerLogProvider).owedTotal, 7, reason: 'counted once');
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  test('turning on "Did you pray?" and the fasts is remembered', () async {
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    final c = ProviderContainer(overrides: env.overrides);
    addTearDown(c.dispose);
    await c.read(islamicRemindersProvider.notifier).set(const IslamicSettings(askPrayed: true, monThu: true));
    expect(await env.store.state('islamic_reminders'), contains('"ask":true'));
    expect(c.read(islamicRemindersProvider).monThu, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  test('tapping the evening reminder or a question opens that day', () {
    expect(routeForNotification('day:2026-11-11'), '${Routes.prayerDay}?d=2026-11-11');
    expect(routeForNotification('check:asr:2026-11-11'), '${Routes.prayerDay}?d=2026-11-11');
    expect(routeForNotification('day:x'), Routes.prayer);
  });
}
