import 'dart:convert';
import 'package:auraaq/features/quran/prayer/islamic.dart';
import 'package:auraaq/features/quran/prayer/occasion.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/quran/prayer/always_on.dart';
import 'package:auraaq/features/quran/prayer/prayer_reminders_page.dart';
import 'package:auraaq/features/quran/prayer/prayer_ringer.dart';
import 'package:auraaq/app/router.dart';
import 'package:go_router/go_router.dart';
import 'package:auraaq/app/app.dart';
import 'package:auraaq/features/planner/application/planner_controller.dart' show reminderSchedulerProvider;
import 'package:auraaq/features/planner/data/reminder_scheduler.dart';
import 'package:auraaq/features/planner/domain/reminders.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/features/quran/prayer/prayer_page.dart' show urduClock;
import 'package:auraaq/features/quran/prayer/prayer_providers.dart';

import '../../helpers.dart';

/// Lahore, 10 Nov 2026, Karachi method, Hanafi Asr. Reference times (Pakistan time, UTC+5) from an independent
/// implementation of the standard formulas (PrayTimes / NOAA): Fajr 05:02, Sunrise 06:26, Dhuhr 11:46, Asr 15:30,
/// Maghrib 17:07, Isha 18:30. A minute either way is rounding.
const lahore = PrayerSettings(lat: 31.5204, lng: 74.3587, place: 'Lahore');

DateTime pkt(DateTime t) => t.toUtc().add(const Duration(hours: 5));
int minutes(DateTime t) => pkt(t).hour * 60 + pkt(t).minute;

class _Scheduler extends NoopReminderScheduler {
  final tapped = StreamController<String>.broadcast();
  @override
  Stream<String> get taps => tapped.stream;
  List<Reminder> prayer = [];
  final tests = <Reminder>[];
  @override
  Future<bool> testPrayerAlarm(Reminder r) async {
    tests.add(r);
    return true;
  }

  bool asked = false;
  @override
  Future<bool> hasPermission() async => asked;
  @override
  Future<bool> requestPermission() async => asked = true;
  @override
  Future<void> replacePrayerAlarms(List<Reminder> alarms) async => prayer = alarms;
  @override
  Future<Set<int>> pendingIds() async => {for (final r in prayer) r.id};
  List<Reminder> islamic = [];
  @override
  Future<void> replaceIslamicReminders(List<Reminder> reminders) async => islamic = reminders;
}

class _Location implements LocationPort {
  _Location(this.result, [this.problem]);
  final ({double lat, double lng})? result;
  final String? problem;
  @override
  Future<({double lat, double lng})?> current(void Function(String why) onProblem) async {
    if (problem != null) onProblem(problem!);
    return result;
  }
}

void main() {
  group('calculation', () {
    test('Lahore times match an independent calculation within a minute', () {
      final d = prayerDay(lahore, DateTime(2026, 11, 10));
      final want = {Prayer.fajr: 5 * 60 + 2, Prayer.sunrise: 6 * 60 + 26, Prayer.dhuhr: 11 * 60 + 46, Prayer.asr: 15 * 60 + 30, Prayer.maghrib: 17 * 60 + 7, Prayer.isha: 18 * 60 + 30};
      for (final e in want.entries) {
        expect((minutes(d.times[e.key]!) - e.value).abs(), lessThanOrEqualTo(1), reason: e.key.english);
      }
    });

    test('Shafi\'i Asr is earlier than Hanafi; other methods change Fajr and Isha', () {
      final h = prayerDay(lahore, DateTime(2026, 11, 10));
      final s = prayerDay(lahore.copyWith(hanafi: false), DateTime(2026, 11, 10));
      expect(s.times[Prayer.asr]!.isBefore(h.times[Prayer.asr]!), isTrue);
      expect(s.times[Prayer.dhuhr], h.times[Prayer.dhuhr]);
      final u = prayerDay(lahore.copyWith(method: PrayerMethod.ummAlQura), DateTime(2026, 11, 10));
      expect(u.times[Prayer.isha]!.difference(u.times[Prayer.maghrib]!).inMinutes, 90, reason: 'Umm al-Qura: Isha 90 min after Maghrib');
    });

    test('the next prayer: before Fajr, between prayers, and after Isha (tomorrow\'s Fajr)', () {
      final d = prayerDay(lahore, DateTime(2026, 11, 10));
      final early = prayerNow(lahore, d.times[Prayer.fajr]!.subtract(const Duration(minutes: 10)));
      expect(early.next, Prayer.fajr);
      expect(early.current, Prayer.isha, reason: 'Isha lasts until Fajr');
      final morning = prayerNow(lahore, d.times[Prayer.sunrise]!.add(const Duration(minutes: 30)));
      expect(morning.current, isNull, reason: 'no prayer between sunrise and Dhuhr');
      expect(morning.next, Prayer.dhuhr);
      final midday = prayerNow(lahore, d.times[Prayer.dhuhr]!.add(const Duration(minutes: 5)));
      expect(midday.current, Prayer.dhuhr);
      expect(midday.next, Prayer.asr);
      final night = prayerNow(lahore, d.times[Prayer.isha]!.add(const Duration(hours: 1)));
      expect(night.current, Prayer.isha);
      expect(night.next, Prayer.fajr);
      expect(night.nextAt.day, isNot(d.times[Prayer.fajr]!.day));
    });

    test('reminders: only the chosen prayers, only future ones, ids in the prayer range and unique', () {
      final s = lahore.copyWith(alerts: {Prayer.fajr, Prayer.maghrib});
      final now = prayerDay(lahore, DateTime(2026, 11, 10)).times[Prayer.dhuhr]!;
      final a = prayerAlarms(s, now, days: 7);
      expect(a.length, 13, reason: "today's Maghrib, then Fajr and Maghrib for 6 more days");
      expect(a.every((r) => r.at.isAfter(now)), isTrue);
      expect(a.map((r) => r.id).toSet().length, a.length);
      expect(a.every((r) => r.id >= prayerNotificationIds && r.id < prayerNotificationIds + 0x10000), isTrue);
      expect(a.first.title, contains('Maghrib'));
      expect(prayerAlarms(lahore, now), isEmpty, reason: 'no prayer chosen');
      expect(prayerAlarms(const PrayerSettings(alerts: {Prayer.fajr}), now), isEmpty, reason: 'no place');
    });

    test('reminders say the prayer\'s name (Salat-ul-Fajr, نمازِ فجر); on Fridays Zuhr is Jumu\'ah', () {
      final s = lahore.copyWith(alerts: {Prayer.fajr, Prayer.dhuhr});
      final a = prayerAlarms(s, DateTime(2026, 11, 9), days: 7); // Monday 9 Nov .. Sunday 15 Nov
      expect(a.first.title, 'Salat-ul-Fajr · نمازِ فجر');
      expect(a.first.body, contains('It is time for Salat-ul-Fajr'));
      final friday = a.where((r) => r.at.weekday == DateTime.friday && r.payload == 'prayer:dhuhr').single;
      expect(friday.title, "Salat-ul-Jumu'ah · نمازِ جمعہ");
      final monday = a.where((r) => r.at.weekday == DateTime.monday && r.payload == 'prayer:dhuhr').single;
      expect(monday.title, 'Salat-ul-Zuhr · نمازِ ظہر');
    });

    test('at the adhan: the qanun by default; one sound for all, or spoken, or your own file', () {
      final s = lahore.copyWith(alerts: {Prayer.fajr, Prayer.maghrib});
      Reminder maghrib(PrayerSettings s) => prayerAlarms(s, DateTime(2026, 11, 13), days: 1).singleWhere((r) => r.payload == 'prayer:maghrib');
      final q = maghrib(s);
      expect((q.tone, q.sound, q.speech, q.insistent), ('qanun', qanunSound, null, false));
      expect(PrayerTone.qanun.rings, isTrue, reason: 'it sounds like an alarm, also in silent mode');
      expect(maghrib(s.withToneForAll(PrayerTone.spoken)).speech, 'Salat ul Maghrib');
      final own = maghrib(s.withToneForAll(PrayerTone.own, sound: 'prayer_sounds/1_azan.mp3').copyWith(firstRing: Ring.untilStopped));
      final twice = maghrib(s.copyWith(firstRing: Ring.twice));
      expect((twice.times, twice.insistent), (2, false));
      expect((own.tone, own.sound, own.insistent), ('own', 'prayer_sounds/1_azan.mp3', true));
    });

    test('before the iqamah: so many minutes before it, for the chosen prayers, the same sound or your words', () {
      final now = DateTime(2026, 11, 10), day = prayerDay(lahore, now);
      final s = lahore.copyWith(alerts: {Prayer.asr}, iqamahOn: true, iqamahBefore: 5, iqamah: {Prayer.fajr: 25}, iqamahOff: {Prayer.isha});
      final a = prayerAlarms(s, now, days: 1);
      Reminder of(Prayer p) => a.singleWhere((r) => r.payload == 'prayer-again:${p.name}');
      expect(a.length, 5, reason: "Asr's adhan, and four before the iqamah (not Isha); the bell does not matter to these");
      expect(of(Prayer.fajr).at, day.times[Prayer.fajr]!.add(const Duration(minutes: 20)));
      expect(of(Prayer.dhuhr).at, day.times[Prayer.dhuhr]!.add(Duration(minutes: usualIqamah[Prayer.dhuhr]! - 5)));
      expect(of(Prayer.fajr).title, startsWith('Salat-ul-Fajr in 5 min'));
      expect((of(Prayer.fajr).tone, of(Prayer.fajr).sound, of(Prayer.fajr).insistent), ('qanun', qanunSound, true), reason: 'the same sound as the adhan');
      final words = prayerAlarms(s.copyWith(secondTone: PrayerTone.voice, secondWords: 'Get up, {prayer} is in {min} minutes'), now, days: 1).singleWhere((r) => r.payload == 'prayer-again:fajr');
      expect((words.tone, words.speech, words.sound), ('voice', 'Get up, Salat ul Fajr is in 5 minutes', null));
      // more minutes than there are between adhan and iqamah: right after the adhan, and it says how long is really left
      final soon = prayerAlarms(s.copyWith(iqamahBefore: 30), now, days: 1).singleWhere((r) => r.payload == 'prayer-again:maghrib');
      expect(soon.at, day.times[Prayer.maghrib]!.add(const Duration(minutes: 1)));
      expect(soon.title, contains('in 6 min'));
      expect(getUpSpeech('', Prayer.dhuhr, DateTime(2026, 11, 13), minutes: 1), "Salat ul Jumu'ah begins in 1 minute. Get up and pray.");
      final ids = prayerAlarms(s.copyWith(alerts: {...Prayer.values.where((p) => p.isPrayer)}), now, days: 21).map((r) => r.id).toList();
      expect(ids.toSet().length, ids.length, reason: 'unique over three weeks');
      expect(ids.every((i) => i >= prayerNotificationIds && i < prayerNotificationIds + 0x10000), isTrue);
    });

    test('settings from before the qanun: it plays now, own files stay, the second reminder keeps its minute and its prayers', () {
      final o = PrayerSettings.decode('{"lat":31.5,"lng":74.3,"alerts":["fajr","isha"],"tones":{"fajr":"spoken","isha":"own"},"sounds":{"isha":"x.mp3"},"second":600,"secondFajr":true,"secondTone":"alarm"}')!;
      expect((o.toneOf(Prayer.fajr), o.toneOf(Prayer.isha), o.secondTone), (PrayerTone.qanun, PrayerTone.own, PrayerTone.same));
      expect((o.iqamahOn, o.iqamahBefore, o.remindAfter(Prayer.fajr)), (true, 5, 10));
      expect(o.iqamahOff, {Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha});
      final words = PrayerSettings.decode('{"lat":1,"lng":2,"alerts":["fajr"],"second":600,"secondTone":"voice","words":"Uth jao"}')!;
      expect((words.secondTone, words.secondWords, words.iqamahOff.contains(Prayer.fajr)), (PrayerTone.voice, 'Uth jao', false));
      expect(PrayerSettings.decode('{"lat":1,"lng":2,"alerts":["fajr"]}')!.iqamahOn, isFalse);
      expect(PrayerSettings.decode(o.encode())!.encode(), o.encode(), reason: 'moved over once, then left alone');
    });

    test('the sun: due south and highest at midday, in the east at sunrise, below the horizon at night', () {
      final day = prayerDay(lahore, DateTime(2026, 11, 10));
      // the test machine may be in any time zone: ask at the instant
      final noon = sunPosition(31.5204, 74.3587, day.times[Prayer.dhuhr]!);
      expect(noon.azimuth, closeTo(180, 2));
      expect(noon.altitude, closeTo(90 - 31.52 - 17.1, .7), reason: 'declination about -17.1 on 10 November');
      final rise = sunPosition(31.5204, 74.3587, day.times[Prayer.sunrise]!);
      expect(rise.altitude, closeTo(-.83, .5));
      expect(rise.azimuth, closeTo(110, 2));
      // the sun stands over the Kaaba on 28 May at 12:18 Makkah time: from anywhere it then lies towards the Qibla
      final over = DateTime.utc(2026, 5, 28, 9, 18);
      expect(sunPosition(31.5204, 74.3587, over).azimuth, closeTo(qiblaBearing(31.5204, 74.3587), .5));
      expect(kaabaDistance(31.5204, 74.3587), closeTo(3510, 120));
    });

    test('an alarm that is ringing (or just rang) is never cancelled when the reminders are set again', () {
      final now = DateTime(2026, 11, 10, 5, 12);
      expect(mayCancel(now.subtract(const Duration(seconds: 30)), now), isFalse, reason: 'ringing now');
      expect(mayCancel(now.subtract(const Duration(minutes: 40)), now), isFalse, reason: 'may still be going');
      expect(mayCancel(now.add(const Duration(hours: 1)), now), isTrue, reason: 'a future one no longer wanted');
      expect(mayCancel(now.subtract(const Duration(hours: 5)), now), isTrue, reason: 'an old leftover');
    });

    test('mosque times: minutes added to or taken from a prayer move its time and its reminders', () {
      final d = DateTime(2026, 11, 10);
      final plain = prayerDay(lahore, d), moved = prayerDay(lahore.copyWith(offsets: {Prayer.isha: 15, Prayer.fajr: -2}), d);
      expect(moved.times[Prayer.isha]!.difference(plain.times[Prayer.isha]!), const Duration(minutes: 15));
      expect(moved.times[Prayer.fajr]!.difference(plain.times[Prayer.fajr]!), const Duration(minutes: -2));
      expect(moved.times[Prayer.asr], plain.times[Prayer.asr]);
    });

    test('three weeks of reminders, and a nudge two days before they run out', () {
      final now = DateTime(2026, 11, 10, 12);
      final a = prayerAlarms(lahore.copyWith(alerts: {Prayer.fajr}), now, days: prayerScheduleDays);
      expect(a.length, 20, reason: "today's Fajr has passed at noon");
      final n = prayerRenewalNudge(now, prayerScheduleDays);
      expect(n.at, DateTime(2026, 11, 29, 21, 30));
      expect(n.payload, 'prayer-renew');
      expect(a.any((r) => r.id == n.id), isFalse);
    });

    test('planner reminder ids never fall in the prayer range', () {
      for (var i = 0; i < 5000; i++) {
        expect(stableId('task:$i:${i * 7919}'), lessThan(reservedNotificationIds));
      }
    });

    test('Hijri date (Umm al-Qura, checked against another converter) and the moon-sighting adjustment', () {
      expect(hijriDate(DateTime(2026, 11, 10), 0), (day: 30, month: 5, year: 1448));
      expect(hijriEnglish(DateTime(2026, 11, 10), 0), '30 Jumada al-Ula 1448 AH');
      expect(hijriDate(DateTime(2026, 11, 10), -1).day, 29);
      expect(hijriUrdu(DateTime(2026, 11, 10), 0, (n) => '$n'), '30 جمادی الاول 1448 ھ');
    });

    test('Urdu clock: 12-hour with the part of the day', () {
      expect(urduClock(DateTime(2026, 1, 1, 5, 2)), '۵:۰۲ صبح');
      expect(urduClock(DateTime(2026, 1, 1, 12, 15)), '۱۲:۱۵ دوپہر');
      expect(urduClock(DateTime(2026, 1, 1, 17, 7)), '۵:۰۷ شام');
      expect(urduClock(DateTime(2026, 1, 1, 20, 30)), '۸:۳۰ رات');
    });

    test('settings survive saving', () {
      final s = lahore.copyWith(
        method: PrayerMethod.mwl,
        hanafi: false,
        hijriOffset: -1,
        alerts: {Prayer.isha},
        tones: {Prayer.isha: PrayerTone.own, Prayer.fajr: PrayerTone.ringtone},
        sounds: {Prayer.isha: 'prayer_sounds/1_azan.mp3'},
        firstRing: Ring.twice,
        iqamahOn: true,
        iqamahBefore: 7,
        iqamah: {Prayer.asr: 22},
        iqamahOff: {Prayer.dhuhr},
        secondTone: PrayerTone.vibrate,
        secondRing: Ring.once,
        secondWords: 'Uth jao',
        secondSound: 'prayer_sounds/2_x.mp3',
        offsets: {Prayer.isha: 15, Prayer.fajr: -3},
      );
      final back = PrayerSettings.decode(s.encode())!;
      expect((back.iqamahOn, back.iqamahBefore, back.iqamahAfter(Prayer.asr), back.iqamahOff.single, back.secondTone, back.secondRing), (true, 7, 22, Prayer.dhuhr, PrayerTone.vibrate, Ring.once));
      expect((back.firstRing, back.secondWords, back.secondSound), (Ring.twice, 'Uth jao', s.secondSound));
      expect(back.tones, s.tones);
      expect(back.sounds, s.sounds);
      expect(back.offsets, s.offsets);
      expect(back.toneOf(Prayer.asr), PrayerTone.qanun, reason: 'not chosen: the qanun');
      final before = PrayerSettings.decode('{"firstLoop":true,"insistent":false}')!;
      expect((before.firstRing, before.secondRing), (Ring.untilStopped, Ring.once), reason: 'as chosen in an older version');
      final old = PrayerSettings.decode('{"lat":1,"lng":2,"tone":"alarm","secondTone":"alarm"}')!;
      expect((old.toneOf(Prayer.fajr), old.secondTone, old.secondWords), (PrayerTone.qanun, PrayerTone.same, defaultGetUpWords), reason: 'settings saved by the last version');
      expect((back.lat, back.lng, back.place, back.method, back.hanafi, back.hijriOffset), (s.lat, s.lng, s.place, s.method, s.hanafi, s.hijriOffset));
      expect(back.alerts, s.alerts);
      expect(PrayerSettings.decode('not json'), isNull);
    });
  });

  group('on Home and the prayer page', () {
    Future<void> wait(WidgetTester t, [int rounds = 10]) async {
      for (var i = 0; i < rounds; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<(TestEnv, _Scheduler)> open(WidgetTester t, {LocationPort? location, void Function(TestEnv)? before, List<Override> more = const []}) async {
      t.view.physicalSize = const Size(411, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final env = await TestEnv.create();
      addTearDown(env.db.close);
      before?.call(env);
      final sched = _Scheduler();
      await t.pumpWidget(ProviderScope(
        overrides: [
          ...env.overrides,
          reminderSchedulerProvider.overrideWithValue(sched),
          locationPortProvider.overrideWithValue(location ?? _Location((lat: 31.5204, lng: 74.3587))),
          ...more,
        ],
        child: const AuraaqApp(),
      ));
      await wait(t, 12);
      return (env, sched);
    }

    Future<void> endIt(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }

    testWidgets('tapping a reminder opens its screen: a prayer reminder the prayer times, the ayah of the day that ayah', (t) async {
      final (_, sched) = await open(t);
      sched.tapped.add('prayer-again:fajr');
      await wait(t, 8);
      expect(find.text('Prayer times'), findsWidgets);
      sched.tapped.add('ayah:2:255');
      await wait(t, 25);
      expect(find.byKey(const Key('ayah-list')), findsOneWidget);
      expect(find.byKey(const Key('mark-2-255')), findsOneWidget, reason: 'scrolled to the ayah');
      await endIt(t);
    });

    Future<void> center(WidgetTester t, Finder f) async {
      var page = find.byKey(const Key('prayer-page'));
      for (final k in ['prayer-reminders', 'reminder-page', 'islamic-dates-card', 'prayer-place-page']) {
        if (find.byKey(Key(k)).evaluate().isNotEmpty) page = find.byKey(Key(k));
      }
      if (f.evaluate().isEmpty && page.evaluate().isNotEmpty) {
        // the page is a lazy list: scroll down until the item has been built
        await t.scrollUntilVisible(f, 300, scrollable: find.descendant(of: page, matching: find.byType(Scrollable)).first);
      }
      await Scrollable.ensureVisible(t.element(f), alignment: .5);
      await t.pump();
    }

    Future<void> toPrayerPageWithPlace(WidgetTester t, TestEnv env) async {
      await t.runAsync(() => env.store.setState('prayer_settings', const PrayerSettings(lat: 31.5204, lng: 74.3587, alerts: {Prayer.fajr, Prayer.isha}).encode()));
      env.store.announcePrefChange('prayer_settings');
      await wait(t, 4);
      unawaited(GoRouter.of(t.element(find.byType(Scaffold).first)).push(Routes.prayer));
      await wait(t, 8);
    }

    Future<void> to(WidgetTester t, String key) async {
      await center(t, find.byKey(Key(key)));
      await t.tap(find.byKey(Key(key)));
      await wait(t, 5);
    }

    testWidgets('reminders: the qanun, or your own Azan file, for every prayer; bells per prayer', (t) async {
      var picks = 0;
      final (env, _) = await open(t, more: [
        prayerSoundPickerProvider.overrideWithValue(() async {
          picks++;
          return 'prayer_sounds/123_my azan.mp3';
        }),
      ]);
      await toPrayerPageWithPlace(t, env);
      expect(env.ringer.alarms.firstWhere((r) => r.payload == 'prayer:isha').sound, qanunSound);
      await to(t, 'reminders-open');
      expect(find.byType(FilterChip), findsNothing, reason: 'the list only says what is set');
      expect(find.textContaining('Qanun, maqam Hijaz'), findsOneWidget);
      await to(t, 'open-adhan-on');
      expect(t.widget<Text>(find.byKey(const Key('adhan-sound-name'))).data, 'Qanun, maqam Hijaz');
      await to(t, 'adhan-sound');
      await t.tap(find.byKey(const Key('sound-own')));
      await wait(t, 6);
      expect(picks, 1);
      expect(find.text('my azan.mp3'), findsOneWidget);
      final isha = env.ringer.alarms.firstWhere((r) => r.payload == 'prayer:isha');
      expect((isha.tone, isha.sound), ('own', 'prayer_sounds/123_my azan.mp3'));
      expect(env.ringer.alarms.any((r) => r.payload == 'prayer:asr'), isFalse);
      await to(t, 'bell-asr');
      expect(env.ringer.alarms.any((r) => r.payload == 'prayer:asr'), isTrue);
      await endIt(t);
    });

    testWidgets('before the iqamah: on, minutes, my words with a sample, and the iqamah of each prayer', (t) async {
      final (env, _) = await open(t);
      await toPrayerPageWithPlace(t, env);
      await to(t, 'reminders-open');
      await to(t, 'prayer-second');
      await to(t, 'open-prayer-second');
      Iterable<Reminder> again() => env.ringer.alarms.where((r) => r.payload.startsWith('prayer-again:'));
      expect(again().first.sound, qanunSound, reason: 'the same sound unless you choose words');
      await to(t, 'before-plus');
      expect(t.widget<Text>(find.byKey(const Key('before-value'))).data, '6 min before');
      await center(t, find.text('My words'));
      await t.tap(find.text('My words'));
      await wait(t, 3);
      await t.enterText(find.byKey(const Key('second-words')), 'Chalo, {prayer} in {min} minutes');
      await t.pump(const Duration(seconds: 1));
      await wait(t, 4);
      expect(t.widget<Text>(find.byKey(const Key('second-sample'))).data, contains('Chalo, Salat ul Fajr in 6 minutes'));
      expect(again().firstWhere((r) => r.payload.endsWith('fajr')).speech, 'Chalo, Salat ul Fajr in 6 minutes');
      await to(t, 'iqamah-times');
      await t.tap(find.byKey(const Key('iqamah-fajr-plus')));
      await t.tap(find.byKey(const Key('iqamah-on-isha')));
      await wait(t, 4);
      expect(t.widget<Text>(find.byKey(const Key('iqamah-fajr-value'))).data, '21 min');
      expect(again().any((r) => r.payload.endsWith('isha')), isFalse);
      final raw = await t.runAsync(() => env.store.state('prayer_settings'));
      final saved = PrayerSettings.decode(raw ?? '')!;
      expect((saved.iqamahOn, saved.iqamahBefore, saved.iqamahAfter(Prayer.fajr), saved.secondTone), (true, 6, 21, PrayerTone.voice));
      await endIt(t);
    });

    testWidgets('when the alarm cannot be used, spoken reminders come as loud alarm notifications and it says so', (t) async {
      final (env, sched) = await open(t, before: (e) => e.ringer.works = false);
      await toPrayerPageWithPlace(t, env);
      expect(sched.prayer.where((r) => r.payload == 'prayer:fajr').every((r) => r.tone == 'alarm'), isTrue);
      expect(sched.prayer.where((r) => r.payload == 'prayer:fajr'), isNotEmpty);
      expect(find.textContaining('Needs a look'), findsOneWidget);
      await to(t, 'reminders-open');
      expect(find.byKey(const Key('ring-problem')), findsOneWidget);
      await endIt(t);
    });

    testWidgets('coming reminders show as set; Full test sets a reminder in 2 minutes and the second a minute later, like real ones', (t) async {
      final (env, _) = await open(t);
      await toPrayerPageWithPlace(t, env);
      await to(t, 'reminders-open');
      await to(t, 'reliability');
      await center(t, find.byKey(const Key('prayer-coming')));
      await wait(t, 3);
      expect(find.text('set ✓'), findsWidgets);
      await center(t, find.byKey(const Key('prayer-full-test')));
      await t.tap(find.byKey(const Key('prayer-full-test')));
      await wait(t, 4);
      final tests = env.ringer.alarms.where((r) => r.payload.endsWith(':test')).toList();
      expect(tests.length, 2);
      expect(tests[1].at.difference(tests[0].at), const Duration(minutes: 1));
      expect(tests[0].at.difference(DateTime.now()).inSeconds, inInclusiveRange(55, 125));
      expect(tests[0].sound, qanunSound);
      expect((tests[1].tone, tests[1].insistent), ('qanun', true));
      expect(env.ringer.alarms.where((r) => !r.payload.endsWith(':test')), isNotEmpty, reason: 'the real ones stay set');
      await endIt(t);
    });

    testWidgets('dhikr through the day: on, softly or in the earphones only, "Hear it now"', (t) async {
      final (env, _) = await open(t);
      env.dhikr.on = true;
      await toPrayerPageWithPlace(t, env);
      await to(t, 'reminders-open');
      await center(t, find.text('Remember Allah'));
      expect(find.text('3 times · softly'), findsOneWidget);
      expect((env.dhikr.plan['at'] as List).length, greaterThan(50));
      await to(t, 'open-dhikr');
      await center(t, find.byKey(const Key('dhikr-try')));
      await to(t, 'dhikr-try');
      expect(env.dhikr.tried, 1);
      env.dhikr.why = 'masjid';
      await to(t, 'dhikr-try');
      expect(find.textContaining('You are at a masjid'), findsOneWidget);
      await t.tap(find.text('Earphones only'));
      await wait(t);
      expect(env.dhikr.plan['ears'], isTrue);
      await endIt(t);
    });

    testWidgets('no answer: ask again and recite; its times, "Hear it now", and why it stays quiet', (t) async {
      final (env, _) = await open(t);
      env.voice.on = true;
      await toPrayerPageWithPlace(t, env);
      await to(t, 'reminders-open');
      expect(find.text('Asks twice, then recites'), findsOneWidget);
      await to(t, 'open-ask-prayed');
      await center(t, find.byKey(const Key('voice-try')));
      expect(find.text('30 min before end'), findsWidgets);
      await to(t, 'voice-try');
      expect(find.textContaining('It begins in two seconds'), findsOneWidget);
      env.voice.why = 'quiet';
      await to(t, 'voice-try');
      expect(find.textContaining('on silent or vibrate'), findsOneWidget);
      expect(env.voice.tried.length, 2);
      await center(t, find.byKey(const Key('voice')));
      await to(t, 'voice');
      expect(await t.runAsync(() => env.store.state('islamic_reminders')), contains('"voice":false'));
      expect(find.byKey(const Key('voice-try')), findsNothing);
      await endIt(t);
    });

    test('what the widget and the always-on screen are sent: the Islamic date, and the place only roughly', () {
      final now = DateTime(2026, 12, 26, 12);
      final d = jsonDecode(prayerWidgetData(const PrayerSettings(lat: 51.50735, lng: -0.12776, hijriOffset: -1), const PrayerLog(), now)) as Map<String, dynamic>;
      expect(d['at'], [51.5, -0.1]);
      expect(((d['days'] as Map)['2026-12-26'] as Map)['h'], hijriEnglish(now, -1));
      expect(jsonEncode(d), isNot(contains('51.507')));
      expect((jsonDecode(prayerWidgetData(const PrayerSettings(), const PrayerLog(), now)) as Map).containsKey('at'), isFalse);
    });

    test('in safar or in a meeting: a short adhan, one message half an hour before the next, and nothing else', () {
      const p = PrayerSettings(lat: 24.71, lng: 46.68, alerts: {Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha}, iqamahOn: true, firstRing: Ring.untilStopped);
      final now = DateTime(2026, 12, 26, 6), t = prayerDay(p, now).times, always = const Occasion(safar: true).shortUntil(now);
      final all = prayerAlarms(p, now, days: 2, shortUntil: always);
      expect(all.every((r) => r.tone == 'short' && !r.insistent && r.sound == null && r.payload.startsWith('prayer:')), isTrue);
      expect(all.length, 9);
      // Fajr's own rule: before sunrise; the others before the next adhan; Isha at bedtime
      final asks = shortAsks(p, const IslamicSettings(askPrayed: false), now, always!, days: 1);
      expect(asks.firstWhere((r) => r.payload.startsWith('check:dhuhr')).at, t[Prayer.asr]!.subtract(const Duration(minutes: 30)));
      expect(asks.firstWhere((r) => r.payload.startsWith('check:maghrib')).at, t[Prayer.isha]!.subtract(const Duration(minutes: 30)));
      expect(shortAsks(p, const IslamicSettings(), now, always, days: 1, log: const PrayerLog().mark(now, Prayer.dhuhr, true)).any((r) => r.payload.startsWith('check:dhuhr')), isFalse);
      expect(lastQuestions(p, const IslamicSettings(askPrayed: true), now, shortUntil: always), isEmpty);
      // a meeting over Dhuhr only: from its end on, everything as usual
      final end = t[Prayer.dhuhr]!.add(const Duration(minutes: 1));
      final day = prayerAlarms(p, now, days: 1, shortUntil: end);
      expect(day.firstWhere((r) => r.payload == 'prayer:dhuhr').tone, 'short');
      expect(day.firstWhere((r) => r.payload == 'prayer:asr').tone, 'qanun');
      expect(day.where((r) => r.payload.startsWith('prayer-again:')).length, 4);
      expect(shortAsks(p, const IslamicSettings(), now, end, days: 1), isEmpty);
      expect(Occasion(meetingUntil: end).shortUntil(end), isNull);
      expect(prayerAlarms(p, now, days: 1).any((r) => r.tone == 'short'), isFalse);
      // a journey is kept, with the way home
      const h = (lat: 24.7, lng: 46.6, place: 'Riyadh', offsets: {Prayer.asr: 3});
      final back = Occasion.decode(const Occasion(safar: true, home: h).encode());
      expect((back.safar, back.home!.place, back.home!.offsets[Prayer.asr]), (true, 'Riyadh', 3));
      expect(Occasion.decode('x').safar, isFalse);
      expect(kmBetween(24.7136, 46.6753, 21.4858, 39.1925), closeTo(847, 8));
    });

    testWidgets('In safar: the times come along, home brings them back, and "Yes" ends it; In meeting for two hours', (t) async {
      final (env, _) = await open(t, before: (e) => e.safar.on = true);
      await toPrayerPageWithPlace(t, env);
      await t.pageBack();
      await wait(t, 6);
      final r = ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false);
      expect(env.ringer.alarms, isNotEmpty);
      await to(t, 'home-occasions');
      await to(t, 'home-meeting');
      expect(find.textContaining('In meeting until '), findsOneWidget);
      expect(find.byKey(const Key('home-occasion')), findsOneWidget);
      await to(t, 'home-occasion-end');
      expect(find.byKey(const Key('home-occasion')), findsNothing);

      env.safar.now = (over: false, lat: 33.6844, lng: 73.0479, allowed: true);
      await to(t, 'home-occasions');
      await to(t, 'home-safar');
      await wait(t, 4);
      expect(env.ringer.alarms, isEmpty, reason: 'only short messages');
      expect((env.safar.watching, env.safar.home, env.safar.placed), (true, '31.5204,74.3587', '33.6844,73.0479'));
      expect(r.read(prayerSettingsProvider).place, OccasionController.awayPlace);
      expect(await t.runAsync(() => env.store.state('occasion')), contains('"safar":true'));

      env.safar.now = (over: false, lat: 31.55, lng: 74.35, allowed: true);
      unawaited(r.read(occasionProvider.notifier).follow());
      await wait(t, 4);
      expect(r.read(prayerSettingsProvider).lat, 31.5204, reason: 'near home: the times of home');
      expect(r.read(occasionProvider).safar, isTrue, reason: 'until its owner says so');

      env.safar.now = (over: true, lat: 33.6844, lng: 73.0479, allowed: true);
      unawaited(r.read(occasionProvider.notifier).follow());
      await wait(t, 4);
      await wait(t, 4);
      expect((r.read(occasionProvider).safar, env.safar.watching, r.read(prayerSettingsProvider).lat), (false, false, 31.5204));
      expect(env.ringer.alarms, isNotEmpty);
      await endIt(t);
    });

    testWidgets('Settings: both switches, and the location permission when it is missing', (t) async {
      final (env, _) = await open(t, before: (e) => e.safar.on = true);
      await toPrayerPageWithPlace(t, env);
      await t.pageBack();
      await wait(t, 6);
      GoRouter.of(t.element(find.byType(Scaffold).first)).go(Routes.settings);
      await wait(t, 6);
      env.safar.now = (over: false, lat: null, lng: null, allowed: false);
      await to(t, 'settings-safar');
      await to(t, 'safar-allow');
      expect(env.safar.allowed, 1);
      await to(t, 'settings-meeting');
      expect(find.textContaining('Only short alerts until '), findsOneWidget);
      await endIt(t);
    });

    testWidgets('always-on screen: on, the permission it needs, its choices, and "See it now"', (t) async {
      final (env, _) = await open(t, before: (e) => e.always
        ..on = true
        ..now = AlwaysOnState.of(const {'allowed': false}));
      await toPrayerPageWithPlace(t, env);
      await to(t, 'always-on-open');
      expect(find.byKey(const Key('always-on-night')), findsNothing);
      await t.tap(find.byKey(const Key('always-on')));
      await wait(t, 4);
      expect((env.always.now.enabled, env.always.asked), (true, 1));
      expect(find.byKey(const Key('always-on-refused')), findsOneWidget);
      await t.tap(find.byKey(const Key('always-on-weather')));
      await wait(t, 4);
      await t.tap(find.byKey(const Key('always-on-night')));
      await wait(t, 4);
      expect((env.always.now.weather, env.always.now.night, env.always.now.charging), (false, false, false));
      await t.tap(find.byKey(const Key('always-on-try')));
      await wait(t, 2);
      expect(env.always.tried, 1);
      env.always.now = AlwaysOnState.of({'enabled': true, 'last': 'unlocked', 'lastAt': DateTime(2026, 12, 26, 20).millisecondsSinceEpoch});
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(t, 4);
      expect(t.widget<Text>(find.byKey(const Key('always-on-last'))).data, contains('had not locked'));
      env.always.now = AlwaysOnState.of(const {'enabled': true, 'allowed': false});
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wait(t, 4);
      await t.pageBack();
      await wait(t, 5);
      expect(find.text('Needs your permission'), findsOneWidget);
      await endIt(t);
    });

    testWidgets('Sunnah and Islamic dates: "Did you pray?" asks after the prayers; the coming dates are listed', (t) async {
      final (env, sched) = await open(t);
      await toPrayerPageWithPlace(t, env);
      await to(t, 'reminders-open');
      await center(t, find.byKey(const Key('ask-prayed')));
      for (var i = 0; i < 2; i++) {
        await t.tap(find.byKey(const Key('ask-prayed'))); // on from the start: off, and on again
        await wait(t, 4);
        expect(sched.islamic.any((r) => r.payload.startsWith('check:')), i == 1);
      }
      expect(sched.islamic.where((r) => r.payload.startsWith('day:')), isNotEmpty);
      expect(sched.islamic.where((r) => r.payload.startsWith('check:')), isNotEmpty);
      expect(sched.islamic.where((r) => r.payload.startsWith('check:')).every((r) => r.title.startsWith('Did you pray')), isTrue);
      await t.pageBack();
      await wait(t, 5);
      await to(t, 'dates-open');
      expect(find.text('Ramadan'), findsWidgets);
      expect(await t.runAsync(() => env.store.state('islamic_reminders')), contains('"ask":true'));
      // marking a prayer in the log stops its question
      final today = DateTime.now();
      final before = sched.islamic.where((r) => r.payload.startsWith('check:fajr:${today.add(const Duration(days: 1)).toString().substring(0, 10)}')).length;
      expect(before, 1);
      await endIt(t);
    });

    testWidgets('battery saving: a warning and a button to the setting; how far ahead reminders are set', (t) async {
      final (env, _) = await open(t, before: (e) => e.battery.unrestricted = false);
      await toPrayerPageWithPlace(t, env);
      await to(t, 'reminders-open');
      expect(find.byKey(const Key('battery-warning')), findsOneWidget);
      await t.tap(find.byKey(const Key('battery-allow')));
      await wait(t, 2);
      expect(env.battery.asked, 1);
      await to(t, 'reliability');
      await center(t, find.byKey(const Key('prayer-until')));
      await center(t, find.byKey(const Key('app-settings')));
      await t.tap(find.byKey(const Key('app-settings')));
      await wait(t, 2);
      expect(env.battery.opened, 1);
      await endIt(t);
    });

    testWidgets('a prayer alarm sounding: full screen, the prayer\'s name, and "I\'m up" stops it', (t) async {
      final (env, _) = await open(t);
      env.ringer.ring(const [RingingAlarm(prayerNotificationIds + 8, 'Get up for Salat-ul-Fajr · اٹھیں، نمازِ فجر ادا کریں', 'Its time began 10 min ago. Pray now. · وقت شروع ہوئے', 'prayer-again:fajr')]);
      await wait(t, 3);
      expect(find.byKey(const Key('prayer-ringing')), findsOneWidget);
      expect(find.text('Get up for Salat-ul-Fajr'), findsOneWidget);
      await t.tap(find.byKey(const Key('im-up')));
      await wait(t, 3);
      expect(env.ringer.stopped, [prayerNotificationIds + 8]);
      expect(find.byKey(const Key('prayer-ringing')), findsNothing);
      await endIt(t);
    });

    testWidgets('no place yet: the strip asks for it; Use my location fills the times; a bell schedules reminders', (t) async {
      final (env, sched) = await open(t);
      expect(find.byKey(const Key('prayer-strip-setup')), findsOneWidget);
      expect(find.byKey(const Key('prayer-strip-hijri')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('prayer-strip')));
      await t.pump();
      await t.tap(find.byKey(const Key('prayer-strip')));
      await wait(t, 6);
      expect(find.byKey(const Key('prayer-page')), findsOneWidget);
      await t.tap(find.byKey(const Key('prayer-locate')));
      await wait(t, 6);
      for (final p in Prayer.values) {
        expect(find.byKey(Key('prayer-time-${p.name}')), findsOneWidget);
      }
      expect(await t.runAsync(() => env.store.state('prayer_settings')), contains('31.5204'));

      await t.tap(find.byKey(const Key('prayer-alert-asr')));
      await wait(t, 4);
      expect(sched.asked, isTrue, reason: 'notification permission asked when the first reminder is turned on');
      expect(env.ringer.alarms, isNotEmpty, reason: 'the qanun: rung by the alarm');
      expect(env.ringer.alarms.every((r) => r.title.contains('Asr') && r.sound == qanunSound), isTrue);
      expect(sched.prayer.single.payload, 'prayer-renew', reason: 'only the "open Auraaq" nudge is a notification');

      // the one before the iqamah can be tried at once
      await to(t, 'reminders-open');
      await to(t, 'prayer-second');
      await to(t, 'open-prayer-second');
      await to(t, 'prayer-test-second');
      expect(env.ringer.tests.single.insistent, isTrue);
      expect(env.ringer.tests.single.sound, qanunSound);
      expect(env.ringer.tests.single.at.difference(DateTime.now()).inSeconds, lessThanOrEqualTo(5));
      await to(t, 'second-ring-once');
      await to(t, 'prayer-test-second');
      expect((env.ringer.tests.last.insistent, env.ringer.tests.last.times), (false, 1));
      await t.pageBack();
      await wait(t, 6);
      await to(t, 'open-adhan-on');
      await to(t, 'first-ring-twice');
      expect(env.ringer.alarms.where((r) => r.payload == 'prayer:asr').every((r) => r.times == 2 && !r.insistent), isTrue);
      await t.pageBack();
      await wait(t, 6);
      await t.pageBack();
      await wait(t, 6);

      await t.pageBack();
      await wait(t, 6);
      expect(find.byKey(const Key('prayer-strip-next')), findsOneWidget);
      await endIt(t);
    });

    testWidgets('location refused: says why; entering the place by hand works; bad numbers are explained', (t) async {
      final (env, _) = await open(t, location: _Location(null, 'Auraaq may not use your location.'));
      await t.ensureVisible(find.byKey(const Key('prayer-strip')));
      await t.pump();
      await t.tap(find.byKey(const Key('prayer-strip')));
      await wait(t, 6);
      await t.tap(find.byKey(const Key('prayer-locate')));
      await wait(t, 4);
      expect(find.byKey(const Key('prayer-problem')), findsOneWidget);
      await t.tap(find.byKey(const Key('prayer-manual')));
      await wait(t, 4);
      await t.enterText(find.byKey(const Key('place-name')), 'Karachi');
      await t.enterText(find.byKey(const Key('place-lat')), '124');
      await t.enterText(find.byKey(const Key('place-lng')), '67');
      await t.tap(find.byKey(const Key('place-save')));
      await wait(t, 3);
      expect(find.textContaining('Latitude is -90 to 90'), findsOneWidget);
      await t.enterText(find.byKey(const Key('place-lat')), '24,86');
      await t.tap(find.byKey(const Key('place-save')));
      await wait(t, 4);
      expect(await t.runAsync(() => env.store.state('prayer_settings')), allOf(contains('"place":"Karachi"'), contains('24.86')));
      expect(find.byKey(const Key('prayer-time-fajr')), findsOneWidget);

      // Hijri adjustment
      final before = t.widget<Text>(find.byKey(const Key('prayer-hijri'))).data;
      await to(t, 'dates-open');
      await to(t, 'hijri-minus');
      expect(t.widget<Text>(find.byKey(const Key('hijri-value'))).data, '-1');
      await t.pageBack();
      await wait(t, 6);
      t.state<ScrollableState>(find.descendant(of: find.byKey(const Key('prayer-page')), matching: find.byType(Scrollable)).first).position.jumpTo(0);
      await wait(t, 2);
      expect(t.widget<Text>(find.byKey(const Key('prayer-hijri'))).data, isNot(before));
      await endIt(t);
    });
  });
}
