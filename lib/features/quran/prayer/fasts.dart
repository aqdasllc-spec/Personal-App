import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import 'prayer.dart';

/// Which days were fasted, and the fasts still to make up. Nothing is counted by itself: only what its owner marks.
class FastLog {
  const FastLog({this.days = const {}, this.past = 0});

  /// 'yyyy-mm-dd' -> 1 (fasted), 0 (not fasted, to make up) or 2 (not fasted, made up since).
  final Map<String, int> days;

  /// To make up from before this log, entered by hand.
  final int past;

  static String _key(DateTime d) => PrayerLog.dayKey(d);

  /// True: fasted. False: not fasted. Null: not marked.
  bool? on(DateTime d) => switch (days[_key(d)]) { 1 => true, null => null, _ => false };
  bool madeUp(DateTime d) => days[_key(d)] == 2;

  FastLog mark(DateTime d, bool? fasted) {
    final all = {...days};
    fasted == null ? all.remove(_key(d)) : all[_key(d)] = fasted ? 1 : 0;
    return FastLog(days: all, past: past);
  }

  int get owed => past + days.values.where((v) => v == 0).length;
  FastLog addPast([int n = 1]) => FastLog(days: days, past: (past + n).clamp(0, 9999));

  /// One has been made up: those from before the log first, then the oldest day.
  FastLog makeUp() {
    if (past > 0) return addPast(-1);
    final open = [for (final e in days.entries) if (e.value == 0) e.key]..sort();
    return open.isEmpty ? this : FastLog(days: {...days, open.first: 2}, past: past);
  }

  String encode() => jsonEncode({...days, '_past': past});

  static FastLog decode(String? raw) {
    if (raw == null || raw.isEmpty) return const FastLog();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>, p = j['_past'];
      return FastLog(
        days: {for (final e in j.entries) if (!e.key.startsWith('_') && (e.value == 0 || e.value == 1 || e.value == 2)) e.key: e.value as int},
        past: p is num && p > 0 ? p.toInt() : 0,
      );
    } catch (_) {
      return const FastLog();
    }
  }
}

class FastLogController extends Notifier<FastLog> {
  static const key = 'fast_log';
  late Future<bool> ready;
  @override
  FastLog build() {
    Future<bool> load() async {
      try {
        state = FastLog.decode(await ref.read(syncedStoreProvider).state(key));
        return true;
      } catch (_) {
        return false;
      }
    }

    ready = Future.microtask(load);
    reloadOnRemote(ref, key, load);
    return const FastLog();
  }

  /// Changes what is there now; never on top of a log that could not be read.
  Future<void> change(FastLog Function(FastLog) f) async {
    if (!await ready || !ref.mounted) return;
    state = f(state);
    await ref.read(syncedStoreProvider).setState(key, state.encode());
  }
}

final fastLogProvider = NotifierProvider<FastLogController, FastLog>(FastLogController.new);

/// What is counted down to in Ramadan. [day] is the day of the fast, [number] its day of the month; [sehri]: until eating
/// stops at Fajr, otherwise until iftar at Maghrib.
typedef RamadanNow = ({DateTime day, int number, bool sehri, DateTime until, DateTime fajr, DateTime maghrib});

/// Null outside Ramadan. It starts at the Maghrib before the first fast and ends with the last iftar.
RamadanNow? ramadanNow(PrayerSettings s, DateTime now) {
  if (!s.hasLocation) return null;
  for (var i = 0; i < 2; i++) {
    final d = DateTime(now.year, now.month, now.day + i), h = hijriDate(d, s.hijriOffset);
    if (h.month != 9) continue;
    final t = prayerDay(s, d).times, fajr = t[Prayer.fajr]!, maghrib = t[Prayer.maghrib]!;
    if (!now.isBefore(maghrib)) continue; // today's fast is over: tomorrow's
    if (i == 1 && now.isBefore(prayerDay(s, now).times[Prayer.maghrib]!)) return null; // the day before the first fast
    final sehri = now.isBefore(fajr);
    return (day: d, number: h.day, sehri: sehri, until: sehri ? fajr : maghrib, fajr: fajr, maghrib: maghrib);
  }
  return null;
}

/// The days of the Ramadan it is, or of the next one, by the Hijri calendar.
List<DateTime> ramadanDays(DateTime now, int offset) {
  var d = DateTime(now.year, now.month, now.day);
  final h = hijriDate(d, offset);
  if (h.month == 9) d = DateTime(d.year, d.month, d.day - h.day + 1);
  while (hijriDate(d, offset).month != 9) {
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return [for (var i = 0; hijriDate(DateTime(d.year, d.month, d.day + i), offset).month == 9; i++) DateTime(d.year, d.month, d.day + i)];
}
