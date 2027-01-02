import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../app/providers.dart';
import '../../planner/application/planner_controller.dart' show reminderSchedulerProvider;
import '../../planner/domain/reminders.dart';
import 'battery.dart';
import 'masjid_quiet.dart';
import 'night.dart';
import 'prayer.dart';
import 'prayer_voice.dart';
import 'prayer_ringer.dart';
import 'occasion.dart';
import 'dhikr.dart';
import 'islamic.dart';
import '../../planner/data/notification_answers.dart' show takeNotificationAnswers;

/// What the home-screen widget is given: the days from [now] on (times of Fajr, sunrise, Dhuhr, Asr, Maghrib and Isha,
/// and the ids of "Did you pray?"), what is marked today, and the colours of the prayer card.
String prayerWidgetData(PrayerSettings s, PrayerLog log, DateTime now) {
  final days = <String, Object>{}, marks = <String, Object>{};
  for (var i = 0; i <= prayerScheduleDays; i++) {
    final d = DateTime(now.year, now.month, now.day + i), k = PrayerLog.dayKey(d);
    if (s.hasLocation) {
      final t = prayerDay(s, d).times;
      days[k] = {
        't': [for (final p in Prayer.values) t[p]!.millisecondsSinceEpoch],
        'h': hijriEnglish(d, s.hijriOffset),
        'ask': [for (final p in Prayer.values.where((p) => p.isPrayer)) askIdOf(d, p)],
        if (d.weekday == DateTime.friday) 'fri': true,
        if (hijriDate(d, s.hijriOffset).month == 9) 'ram': true,
      };
    }
    if (log.days[k] case final m?) marks[k] = {for (final e in m.entries) e.key.name: e.value};
  }
  return jsonEncode({
    'c': {'bottom': Night.bottom.toARGB32(), 'gold': Night.gold.toARGB32(), 'goldLight': Night.goldLight.toARGB32(), 'cream': Night.text.toARGB32(), 'muted': Night.muted.toARGB32()},
    // for the weather on the always-on screen: only to about 10 km
    if (s.hasLocation) 'at': [for (final x in [s.lat!, s.lng!]) (x * 10).round() / 10],
    if (days.isNotEmpty) 'days': days,
    'log': marks,
    'qaza': log.owedTotal,
  });
}

/// Brings the home-screen widget up to date (called when the times, the marks or the colours change).
final prayerWidgetProvider = Provider<void Function()>((ref) {
  var waiting = false;
  return () {
    if (waiting) return; // several changes at once are sent once
    waiting = true;
    scheduleMicrotask(() async {
      // never half: without the saved times and marks the widget would lose what it shows
      await ref.read(prayerSettingsProvider.notifier).ready;
      if (!ref.mounted) return;
      await ref.read(prayerLogProvider.notifier).ready;
      waiting = false;
      if (!ref.mounted) return;
      final data = prayerWidgetData(ref.read(prayerSettingsProvider), ref.read(prayerLogProvider), DateTime.now());
      unawaited(ref.read(prayerWidgetUpdaterProvider)(data));
    });
  };
});

/// Prayer-time settings, remembered on this device.
class PrayerSettingsController extends Notifier<PrayerSettings> {
  static const key = 'prayer_settings';
  late Future<void> ready;
  @override
  PrayerSettings build() {
    Future<void> load() async {
      try {
        final raw = await ref.read(syncedStoreProvider).state(key);
        final s = raw == null ? null : PrayerSettings.decode(raw);
        if (s != null) state = s;
        await ref.read(occasionProvider.notifier).ready;
        resync();
      } catch (_) {}
    }

    ready = Future.microtask(load);
    reloadOnRemote(ref, key, load);
    return const PrayerSettings();
  }

  /// The settings now (for work that ends after its page has gone).
  PrayerSettings get current => state;

  void set(PrayerSettings s) {
    state = s;
    try {
      ref.read(syncedStoreProvider).setState(key, s.encode());
    } catch (_) {}
    resync();
  }

  /// Schedules the reminders for the coming days (called on every change and whenever Home shows the cabinet, so
  /// they keep rolling forward while the app is used). Spoken / own-sound reminders are rung by the alarm; the rest
  /// are notifications. If the alarm cannot be used, those become loud notifications instead.
  void resync() {
    final android = defaultTargetPlatform == TargetPlatform.android;
    final days = android ? prayerScheduleDays : 1; // iOS allows only 64 pending in all
    final now = DateTime.now();
    final s = state;
    final short = ref.read(occasionProvider).shortUntil(now);
    final all = [...prayerAlarms(s, now, days: days, shortUntil: short), ..._tests.where((r) => r.at.isAfter(now))]..sort((a, b) => a.at.compareTo(b.at));
    bool rings(Reminder r) => PrayerTone.values.where((t) => t.name == r.tone).firstOrNull?.rings ?? false;
    final ringing = all.where(rings).toList(), quiet = all.where((r) => !rings(r)).toList();
    final nudge = [if (android && (s.hasReminders || (short != null && s.hasLocation))) prayerRenewalNudge(now, days)];
    final sched = ref.read(reminderSchedulerProvider);
    final ringer = ref.read(prayerRingerProvider);
    final gen = ++_generation;
    ref.read(prayerWidgetProvider)();
    unawaited(() async {
      final r = await ringer.replace(ringing).catchError((Object _) => const RingResult(ok: false));
      if (gen != _generation) return;
      final fallback = r.ok ? const <Reminder>[] : [for (final a in ringing) _asNotification(a)];
      await sched.replacePrayerAlarms([...quiet, ...fallback, if (r.ok) ...watchNotes(s, ringing, now), ...nudge]).catchError((Object _) {});
      if (!ref.mounted) return;
      // set anew while at a masjid: they must not ring there
      final masjid = ref.read(masjidPortProvider);
      if (masjid.available) unawaited(masjid.call('hush'));
      ref.read(prayerRingProblemProvider.notifier).set(
        r.ok ? r.problem : (ringing.isEmpty ? null : 'Spoken reminders could not be set on this phone, so they come as loud alarm notifications.'),
      );
      ref.read(prayerScheduledUntilProvider.notifier).set(all.isEmpty ? null : all.last.at);
    }());
    ref.read(islamicRemindersProvider.notifier).resync(); // "Did you pray?" follows the prayer times
  }

  int _generation = 0;
  List<Reminder> _tests = const [];

  /// A full test through the same path as the real reminders: the reminder at the time in 2 minutes, and the second
  /// reminder a minute after it, each with the sound chosen for them.
  List<Reminder> fullTest({DateTime? now}) {
    final t = now ?? DateTime.now();
    final s = state;
    final n = prayerNow(s, t);
    final p = n.next == Prayer.sunrise ? Prayer.dhuhr : n.next;
    final at = DateTime(t.year, t.month, t.day, t.hour, t.minute).add(const Duration(minutes: 2));
    _tests = [
      adhanReminder(s, p, at, id: prayerNotificationIds + 0xfff2, payload: 'prayer:test'),
      iqamahReminder(s, p, at.add(const Duration(minutes: 1)), id: prayerNotificationIds + 0xfff3, payload: 'prayer-again:test'),
    ];
    resync();
    return _tests;
  }

  static Reminder _asNotification(Reminder r) =>
      Reminder(id: r.id, at: r.at, title: r.title, body: r.body, payload: r.payload, tone: PrayerTone.alarm.name, insistent: r.insistent);
}

/// When the last reminder now set will come (null = none).
class ScheduledUntil extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;
  void set(DateTime? v) => state = v;
}

final prayerScheduledUntilProvider = NotifierProvider<ScheduledUntil, DateTime?>(ScheduledUntil.new);

final prayerSettingsProvider = NotifierProvider<PrayerSettingsController, PrayerSettings>(PrayerSettingsController.new);

/// Where the phone is (for prayer times). An interface so tests need no GPS.
abstract class LocationPort {
  /// The position, or a sentence saying why there is none.
  Future<({double lat, double lng})?> current(void Function(String why) onProblem);
}

class GeolocatorLocation implements LocationPort {
  @override
  Future<({double lat, double lng})?> current(void Function(String why) onProblem) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        onProblem('Location is switched off on this phone. Turn it on in the quick settings, or enter the place by hand.');
        return null;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        onProblem('Auraaq may not use your location. You can allow it in the phone\'s settings, or enter the place by hand.');
        return null;
      }
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 20)),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) {
        onProblem('The phone could not find where you are just now. Try again near a window or outside, or type your city.');
        return null;
      }
      return (lat: pos.latitude, lng: pos.longitude);
    } catch (_) {
      onProblem('The phone could not find where you are just now. Try again near a window or outside, or type your city.');
      return null;
    }
  }
}

final locationPortProvider = Provider<LocationPort>((_) => GeolocatorLocation());

/// Which prayers were prayed, and the qaza still to make up. Synced and backed up.
class PrayerLogController extends Notifier<PrayerLog> {
  static const key = 'prayer_log';

  /// The saved log has been read (true). Before that, or if it failed, nothing may be saved over it.
  late Future<bool> ready;
  @override
  PrayerLog build() {
    Future<bool> load() async {
      try {
        state = PrayerLog.decode(await ref.read(syncedStoreProvider).state(key));
        ref.read(prayerWidgetProvider)();
        return true;
      } catch (_) {
        return false;
      }
    }

    ready = Future.microtask(load);
    reloadOnRemote(ref, key, load);
    return const PrayerLog();
  }

  void set(PrayerLog v) {
    state = v;
    try {
      ref.read(syncedStoreProvider).setState(key, v.encode());
    } catch (_) {}
    ref.read(islamicRemindersProvider.notifier).resync(); // no "Did you pray?" for what is marked now
    ref.read(prayerWidgetProvider)();
  }
}

final prayerLogProvider = NotifierProvider<PrayerLogController, PrayerLog>(PrayerLogController.new);


/// The Sunnah surahs, Jumu'ah, "Did you pray?" and Islamic-date reminders: their settings (synced) and scheduling.
class IslamicRemindersController extends Notifier<IslamicSettings> {
  static const key = 'islamic_reminders';
  late Future<void> ready;
  @override
  IslamicSettings build() {
    Future<void> load() async {
      try {
        state = IslamicSettings.decode(await ref.read(syncedStoreProvider).state(key));
        await ref.read(prayerLogProvider.notifier).ready; // what is answered is not asked again
        await ref.read(occasionProvider.notifier).ready;
        resync();
      } catch (_) {}
    }

    ready = Future.microtask(load);
    reloadOnRemote(ref, key, load);
    return const IslamicSettings();
  }

  Future<void> set(IslamicSettings v) async {
    final asking = v.askPrayed && !state.askPrayed;
    state = v;
    try {
      ref.read(syncedStoreProvider).setState(key, v.encode());
    } catch (_) {}
    if (asking || v.review || v.kahf || v.mulk || v.jumuah || v.monThu || v.whiteDays) {
      final s = ref.read(reminderSchedulerProvider);
      if (!await s.hasPermission()) await s.requestPermission();
    }
    resync();
  }

  /// The coming reminders: three weeks of Sunnah / Jumu'ah, a week of "Did you pray?", a month of Islamic dates.
  void resync({DateTime? now}) {
    final t = now ?? DateTime.now();
    final s = state;
    final p = ref.read(prayerSettingsProvider);
    final short = ref.read(occasionProvider).shortUntil(t), log = ref.read(prayerLogProvider);
    final all = [
      if (short != null) ...shortAsks(p, s, t, short, log: log),
      for (final r in [
        ...sunnahReminders(s, t),
        ...eveningChecks(p, s, t, log: log),
        ...prayedChecks(p, s, t, log: log),
        ...islamicDateReminders(s, p.hijriOffset, t),
      ])
        if (short == null || !r.at.isBefore(short)) r,
    ];
    unawaited(ref.read(reminderSchedulerProvider).replaceIslamicReminders(all).catchError((Object _) {}));
    unawaited(ref.read(prayerVoiceProvider.notifier).sync());
    final dhikr = ref.read(dhikrPortProvider);
    if (dhikr.available) unawaited(dhikr.set(dhikrPlan(p, s, t, shortUntil: short)).catchError((Object _) {}));
    final masjid = ref.read(masjidPortProvider);
    if (masjid.available) unawaited(masjid.call('windows', {'windows': jsonEncode(masjidWindows(p, s, t))}));
  }
}

final islamicRemindersProvider = NotifierProvider<IslamicRemindersController, IslamicSettings>(IslamicRemindersController.new);

/// Where answers given with notification buttons and on the home-screen widget come from (a function so tests can give their own).
final notificationAnswersProvider = Provider<Future<List<(String, String)>> Function()>((_) => () async => [...await takeNotificationAnswers(), ...await takeWidgetTicks()]);

/// Puts the "Did you pray?" answers (Prayed / Missed, possibly given while the app was closed) into the prayer log.
/// Then closes the days that are over. Returns how many answers were applied.
Future<int> applyPrayerAnswers(Ref ref) async {
  // never on top of a log that has not been read yet: that would lose it
  if (!await ref.read(prayerLogProvider.notifier).ready) return 0;
  await ref.read(prayerSettingsProvider.notifier).ready;
  await ref.read(islamicRemindersProvider.notifier).ready;
  if (!ref.mounted) return 0;
  final answers = await ref.read(notificationAnswersProvider)().catchError((Object _) => const <(String, String)>[]);
  var n = 0;
  var log = ref.read(prayerLogProvider);
  for (final (action, payload) in answers) {
    final p = payload.split(':');
    if (p.length != 3 || p[0] != 'check' || !const {'prayed', 'missed', 'clear', 'masjid', 'elsewhere'}.contains(action)) continue;
    final prayer = Prayer.values.where((x) => x.name == p[1] && x.isPrayer).firstOrNull;
    final d = DateTime.tryParse(p[2]);
    if (prayer == null || d == null) continue;
    log = action == 'masjid' || action == 'elsewhere' ? log.markMasjid(d, prayer, action == 'masjid') : log.mark(d, prayer, action == 'clear' ? null : action == 'prayed');
    n++;
  }
  if (n > 0) ref.read(prayerLogProvider.notifier).set(log);
  // only somebody who could be asked can have left a question open
  final s = ref.read(islamicRemindersProvider), p = ref.read(prayerSettingsProvider);
  final asked = s.autoQaza && p.hasLocation && (s.review || s.askPrayed) && await ref.read(reminderSchedulerProvider).hasPermission().catchError((Object _) => false);
  if (!ref.mounted) return n;
  final before = ref.read(prayerLogProvider), after = before.closeDays(openPrayerDay(p, DateTime.now()), count: asked);
  if (!identical(before, after)) ref.read(prayerLogProvider.notifier).set(after);
  return n;
}

/// Lets widgets call [applyPrayerAnswers].
final applyPrayerAnswersProvider = Provider<Future<int> Function()>((ref) => () => applyPrayerAnswers(ref));
