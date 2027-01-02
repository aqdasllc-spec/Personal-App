import 'dart:convert';

import '../../planner/domain/reminders.dart';
import 'prayer.dart';

// Ids from islamicNotificationIds (planner/domain/reminders.dart): Sunnah surahs and Jumu'ah, "Did you pray?", and
// Islamic dates / fasts, each kind in its own block of 0x2000.
int _id(int kind, DateTime day, int sub) {
  final dayNo = DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  return islamicNotificationIds + kind * 0x2000 + (dayNo % 0x400) * 8 + sub;
}

/// A time of day, "21:30".
typedef Clock = ({int hour, int minute});

Clock? _clock(Object? v) {
  if (v is! String) return null;
  final p = v.split(':');
  final h = p.length == 2 ? int.tryParse(p[0]) : null, m = p.length == 2 ? int.tryParse(p[1]) : null;
  return h == null || m == null ? null : (hour: h.clamp(0, 23), minute: m.clamp(0, 59));
}

String clockText(Clock c) => '${c.hour.toString().padLeft(2, '0')}:${c.minute.toString().padLeft(2, '0')}';

/// The reminders around the day's worship. On from the start: "Did you pray?", the evening check and Islamic dates.
class IslamicSettings {
  const IslamicSettings({
    this.kahf = false,
    this.kahfAt = (hour: 9, minute: 0),
    this.mulk = false,
    this.mulkAt = (hour: 21, minute: 30),
    this.askPrayed = true,
    this.askAfterMinutes = 60,
    this.voice = true,
    this.voiceBefore = 30,
    this.ishaAt = (hour: 22, minute: 30),
    this.review = true,
    this.reviewAt = (hour: 21, minute: 0),
    this.autoQaza = true,
    this.jumuah = false,
    this.khutbahAt = (hour: 13, minute: 30),
    this.jumuahBefore = 30,
    this.dates = true,
    this.monThu = false,
    this.whiteDays = false,
    this.eveningAt = (hour: 21, minute: 0),
    this.dhikr = true,
    this.dhikrEars = false,
  });

  /// Surah Al-Kahf on Fridays, and Surah Al-Mulk every night.
  final bool kahf, mulk;
  final Clock kahfAt, mulkAt;

  /// "Did you pray?" this long after each prayer time, with Prayed / Missed buttons that fill in the prayer log.
  final bool askPrayed;
  final int askAfterMinutes;

  /// Still no answer: asked once more [voiceBefore] minutes before the prayer's time is over, and a minute later an ayah
  /// about leaving prayer and one about coming back are recited. Isha's time ends at Fajr, so for Isha it is [ishaAt].
  final bool voice;
  final int voiceBefore;
  final Clock ishaAt;

  /// Every evening: fill in today's prayers and recite Surah Al-Mulk.
  final bool review;
  final Clock reviewAt;

  /// Prayers not answered by the next Fajr go into the qaza bank.
  final bool autoQaza;

  /// A reminder before the Friday khutbah at the mosque.
  final bool jumuah;
  final Clock khutbahAt;
  final int jumuahBefore;

  /// Reminders the evening before the year's Islamic dates, and before the voluntary fasts chosen.
  final bool dates, monThu, whiteDays;
  final Clock eveningAt;

  /// A few soft words of remembrance three times a day; [dhikrEars]: only when earphones are connected.
  final bool dhikr, dhikrEars;

  IslamicSettings copyWith({
    bool? kahf,
    Clock? kahfAt,
    bool? mulk,
    Clock? mulkAt,
    bool? askPrayed,
    int? askAfterMinutes,
    bool? voice,
    int? voiceBefore,
    Clock? ishaAt,
    bool? review,
    Clock? reviewAt,
    bool? autoQaza,
    bool? jumuah,
    Clock? khutbahAt,
    int? jumuahBefore,
    bool? dates,
    bool? monThu,
    bool? whiteDays,
    Clock? eveningAt,
    bool? dhikr,
    bool? dhikrEars,
  }) => IslamicSettings(
    kahf: kahf ?? this.kahf,
    kahfAt: kahfAt ?? this.kahfAt,
    mulk: mulk ?? this.mulk,
    mulkAt: mulkAt ?? this.mulkAt,
    askPrayed: askPrayed ?? this.askPrayed,
    askAfterMinutes: askAfterMinutes ?? this.askAfterMinutes,
    voice: voice ?? this.voice,
    voiceBefore: voiceBefore ?? this.voiceBefore,
    ishaAt: ishaAt ?? this.ishaAt,
    review: review ?? this.review,
    reviewAt: reviewAt ?? this.reviewAt,
    autoQaza: autoQaza ?? this.autoQaza,
    jumuah: jumuah ?? this.jumuah,
    khutbahAt: khutbahAt ?? this.khutbahAt,
    jumuahBefore: jumuahBefore ?? this.jumuahBefore,
    dates: dates ?? this.dates,
    monThu: monThu ?? this.monThu,
    whiteDays: whiteDays ?? this.whiteDays,
    eveningAt: eveningAt ?? this.eveningAt,
    dhikr: dhikr ?? this.dhikr,
    dhikrEars: dhikrEars ?? this.dhikrEars,
  );

  String encode() => jsonEncode({
    'kahf': kahf,
    'kahfAt': clockText(kahfAt),
    'mulk': mulk,
    'mulkAt': clockText(mulkAt),
    'ask': askPrayed,
    'askAfter': askAfterMinutes,
    'voice': voice,
    'voiceBefore': voiceBefore,
    'ishaAt': clockText(ishaAt),
    'review': review,
    'reviewAt': clockText(reviewAt),
    'autoQaza': autoQaza,
    'jumuah': jumuah,
    'khutbah': clockText(khutbahAt),
    'before': jumuahBefore,
    'dates': dates,
    'monThu': monThu,
    'white': whiteDays,
    'evening': clockText(eveningAt),
    'dhikr': dhikr,
    'dhikrEars': dhikrEars,
  });

  static IslamicSettings decode(String? raw) {
    const d = IslamicSettings();
    if (raw == null || raw.isEmpty) return d;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return IslamicSettings(
        kahf: j['kahf'] as bool? ?? d.kahf,
        kahfAt: _clock(j['kahfAt']) ?? d.kahfAt,
        mulk: j['mulk'] as bool? ?? d.mulk,
        mulkAt: _clock(j['mulkAt']) ?? d.mulkAt,
        // settings saved before the evening check existed: the questions start with it
        askPrayed: j.containsKey('review') ? j['ask'] as bool? ?? d.askPrayed : true,
        review: j['review'] as bool? ?? d.review,
        reviewAt: _clock(j['reviewAt']) ?? d.reviewAt,
        autoQaza: j['autoQaza'] as bool? ?? d.autoQaza,
        askAfterMinutes: ((j['askAfter'] as num?) ?? d.askAfterMinutes).toInt().clamp(10, 180),
        voice: j['voice'] as bool? ?? d.voice,
        voiceBefore: ((j['voiceBefore'] as num?) ?? d.voiceBefore).toInt().clamp(10, 60),
        ishaAt: _clock(j['ishaAt']) ?? d.ishaAt,
        jumuah: j['jumuah'] as bool? ?? d.jumuah,
        khutbahAt: _clock(j['khutbah']) ?? d.khutbahAt,
        jumuahBefore: ((j['before'] as num?) ?? d.jumuahBefore).toInt().clamp(5, 120),
        dates: j['dates'] as bool? ?? d.dates,
        monThu: j['monThu'] as bool? ?? d.monThu,
        whiteDays: j['white'] as bool? ?? d.whiteDays,
        eveningAt: _clock(j['evening']) ?? d.eveningAt,
        dhikr: j['dhikr'] as bool? ?? d.dhikr,
        dhikrEars: j['dhikrEars'] as bool? ?? d.dhikrEars,
      );
    } catch (_) {
      return d;
    }
  }
}

DateTime _at(DateTime day, Clock c) => DateTime(day.year, day.month, day.day, c.hour, c.minute);

/// Surah Al-Kahf on Fridays, Surah Al-Mulk at night, and the Jumu'ah reminder, over the next [days] days.
List<Reminder> sunnahReminders(IslamicSettings s, DateTime now, {int days = 21}) {
  final out = <Reminder>[];
  for (var d = 0; d < days; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    final friday = day.weekday == DateTime.friday;
    if (s.kahf && friday) {
      out.add(Reminder(
        id: _id(0, day, 0),
        at: _at(day, s.kahfAt),
        title: 'Surah Al-Kahf · سورۃ الکہف',
        body: "It's Friday: read Surah Al-Kahf today. · آج جمعہ ہے: سورۃ الکہف پڑھیں۔",
        payload: 'ayah:18:1',
      ));
    }
    if (s.mulk && !s.review) {
      out.add(Reminder(
        id: _id(0, day, 1),
        at: _at(day, s.mulkAt),
        title: 'Surah Al-Mulk · سورۃ الملک',
        body: 'Before sleeping: read Surah Al-Mulk. · سونے سے پہلے سورۃ الملک پڑھیں۔',
        payload: 'ayah:67:1',
      ));
    }
    if (s.jumuah && friday) {
      final khutbah = _at(day, s.khutbahAt);
      out.add(Reminder(
        id: _id(0, day, 2),
        at: khutbah.subtract(Duration(minutes: s.jumuahBefore)),
        title: "Jumu'ah · جمعہ",
        body: 'The khutbah begins in ${s.jumuahBefore} min: time to get ready. · خطبہ ${s.jumuahBefore} منٹ میں شروع ہوگا، تیاری کریں۔',
        payload: 'prayer:dhuhr',
        tone: 'alarm',
      ));
    }
  }
  return [for (final r in out) if (r.at.isAfter(now)) r];
}

/// Every evening: today's prayers to fill in, and Surah Al-Mulk. Not on a day when both are done.
List<Reminder> eveningChecks(PrayerSettings p, IslamicSettings s, DateTime now, {int days = 21, PrayerLog? log}) {
  if (!s.review || !p.hasLocation) return const [];
  final out = <Reminder>[];
  for (var d = 0; d < days; d++) {
    final day = DateTime(now.year, now.month, now.day + d), at = _at(day, s.reviewAt);
    final filled = Prayer.values.where((p) => p.isPrayer).every((p) => log?.on(day, p) != null), mulk = log?.recitedMulk(day) ?? false;
    if (!at.isAfter(now) || (filled && mulk)) continue;
    out.add(Reminder(
      id: _id(0, day, 3),
      at: at,
      title: filled ? 'Surah Al-Mulk · سورۃ الملک' : "Fill in today's prayers · آج کی نمازیں",
      body: filled
          ? 'Recite Surah Al-Mulk before you sleep. · سونے سے پہلے سورۃ الملک پڑھیں۔'
          : (mulk ? 'Which ones did you pray? · کون سی نمازیں ادا کیں؟' : 'Which ones did you pray? Then recite Surah Al-Mulk. · کون سی نمازیں ادا کیں؟ پھر سورۃ الملک پڑھیں۔'),
      payload: 'day:${dayKeyOf(day)}',
    ));
  }
  return out;
}

/// When it is asked about one prayer. [again] is the last question, followed by the ayat; null when that is switched off or
/// there is no room for it. [first] is null when only the last one still fits.
typedef AskTimes = ({DateTime from, DateTime end, DateTime? first, DateTime? again});

AskTimes askTimes(PrayerSettings p, IslamicSettings s, DateTime day, Prayer pr) {
  final t = prayerDay(p, day).times;
  final start = t[pr]!;
  // the prayer's time ends at the next one (Fajr at sunrise, Isha at the next Fajr)
  final end = switch (pr) {
    Prayer.fajr => t[Prayer.sunrise]!,
    Prayer.dhuhr => t[Prayer.asr]!,
    Prayer.asr => t[Prayer.maghrib]!,
    Prayer.maghrib => t[Prayer.isha]!,
    _ => prayerDay(p, DateTime(day.year, day.month, day.day + 1)).times[Prayer.fajr]!,
  };
  DateTime? again;
  if (s.voice) {
    var at = end.subtract(Duration(minutes: s.voiceBefore));
    if (pr == Prayer.isha) {
      // before sleeping, not shortly before Fajr; an hour after midnight belongs to the same night
      final c = s.ishaAt;
      final bed = DateTime(day.year, day.month, day.day + (c.hour < 12 ? 1 : 0), c.hour, c.minute);
      final soonest = start.add(Duration(minutes: s.askAfterMinutes + _askGap));
      final late = bed.isBefore(soonest) ? soonest : bed;
      if (late.isBefore(at)) at = late;
    }
    final soonest = start.add(const Duration(minutes: 15));
    if (at.isBefore(soonest)) at = soonest;
    if (at.isBefore(end.subtract(const Duration(minutes: 5)))) again = at;
  }
  var first = start.add(Duration(minutes: s.askAfterMinutes));
  final latest = again?.subtract(const Duration(minutes: _askGap)) ?? end.subtract(const Duration(minutes: 10));
  if (first.isAfter(latest)) first = latest;
  return (from: start, end: end, first: first.isAfter(start) ? first : null, again: again);
}

/// Minutes between the two questions, at least.
const _askGap = 25;

String askTitle(Prayer p, DateTime day) => 'Did you pray ${p.salahOn(day)}? · کیا آپ نے ${p.salahUrduOn(day)} ادا کی؟';

const _five = [Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha];

/// "Did you pray?" after each of the five prayers over the next [days] days (asked before the next prayer begins).
List<Reminder> prayedChecks(PrayerSettings p, IslamicSettings s, DateTime now, {int days = 7, PrayerLog? log}) {
  if (!s.askPrayed || !p.hasLocation) return const [];
  final out = <Reminder>[];
  for (var d = 0; d < days; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    for (final pr in _five) {
      final at = askTimes(p, s, day, pr).first;
      if (at == null || !at.isAfter(now)) continue;
      if (log?.on(day, pr) != null) continue; // already marked: no need to ask
      out.add(Reminder(
        id: _id(1, day, pr.index),
        at: at,
        title: askTitle(pr, day),
        body: 'Missed goes into your Qaza bank. · ادا نہ کی ہو تو قضا میں لکھی جائے گی۔',
        payload: 'check:${pr.name}:${dayKeyOf(day)}',
      ));
    }
  }
  return out;
}

/// On a journey or in a meeting, up to [until]: one more message half an hour before the next adhan, if the prayer is not
/// marked yet (after Isha at the user's bedtime for it).
List<Reminder> shortAsks(PrayerSettings p, IslamicSettings s, DateTime now, DateTime until, {int days = 7, PrayerLog? log}) {
  if (!p.hasLocation) return const [];
  final plain = s.copyWith(voice: true, voiceBefore: 30);
  return [
    for (var d = -1; d < days; d++)
      for (final pr in _five)
        if ((day: DateTime(now.year, now.month, now.day + d), pr: pr) case final x)
          if (askTimes(p, plain, x.day, pr).again case final at? when at.isAfter(now) && at.isBefore(until) && log?.on(x.day, pr) == null)
            Reminder(id: _id(1, x.day, pr.index), at: at, title: askTitle(pr, x.day), body: 'Its time is almost over. · اس کا وقت ختم ہونے والا ہے۔', payload: 'check:${pr.name}:${dayKeyOf(x.day)}', tone: 'short'),
  ];
}

/// The last questions of the coming days for the phone: [what, from, at, end, id of the first question, title].
/// Those just missed are sent as well: the phone knows best whether it has asked them.
List<List<Object>> lastQuestions(PrayerSettings p, IslamicSettings s, DateTime now, {int days = 21, PrayerLog? log, DateTime? shortUntil}) {
  if (!s.askPrayed || !s.voice || !p.hasLocation) return const [];
  return [
    for (var d = -1; d < days; d++)
      for (final pr in _five)
        if ((day: DateTime(now.year, now.month, now.day + d), pr: pr) case final x)
          if (askTimes(p, s, x.day, pr) case final t when t.again != null && !(shortUntil != null && t.again!.isBefore(shortUntil)) && t.end.isAfter(now) && log?.on(x.day, pr) == null)
            ['check:${pr.name}:${dayKeyOf(x.day)}', t.from.millisecondsSinceEpoch, t.again!.millisecondsSinceEpoch, t.end.millisecondsSinceEpoch, _id(1, x.day, pr.index), askTitle(pr, x.day)],
  ];
}

String dayKeyOf(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The id of the question "Did you pray?" for [p] on [day].
int askIdOf(DateTime day, Prayer p) => _id(1, day, p.index);

/// The year's Islamic dates, by the Hijri date (Umm al-Qura, moved by the moon-sighting adjustment).
enum IslamicDay {
  newYear(1, 1, 'Islamic New Year', 'اسلامی نیا سال', false),
  ashura9(1, 9, '9 Muharram (fast with Ashura)', '۹ محرم (عاشورہ کے ساتھ روزہ)', true),
  ashura(1, 10, 'Ashura', 'یوم عاشورہ', true),
  shabEBarat(8, 15, "Shab-e-Barat (the night of 15 Sha'ban)", 'شب برات', false, night: true),
  ramadan(9, 1, 'Ramadan begins', 'رمضان المبارک کا آغاز', true),
  lastTen(9, 21, 'The last ten nights of Ramadan', 'رمضان کا آخری عشرہ', false, night: true),
  qadr(9, 27, 'Laylat al-Qadr (the 27th night; seek it in the odd nights)', 'لیلۃ القدر (۲۷ویں شب)', false, night: true),
  eidFitr(10, 1, 'Eid al-Fitr', 'عید الفطر', false),
  arafah(12, 9, 'Day of Arafah (fast)', 'یوم عرفہ (روزہ)', true),
  eidAdha(12, 10, 'Eid al-Adha', 'عید الاضحیٰ', false);

  const IslamicDay(this.month, this.day, this.english, this.urdu, this.fast, {this.night = false});
  final int month, day;
  final String english, urdu;

  /// The name without its explanation.
  String get short => switch (this) {
    ashura9 => '9 Muharram',
    shabEBarat => 'Shab-e-Barat',
    lastTen => 'Last ten nights',
    qadr => 'Laylat al-Qadr',
    arafah => 'Day of Arafah',
    ramadan => 'Ramadan',
    _ => english,
  };

  /// A recommended fast that day.
  final bool fast;

  /// Its night (the evening before) is the time to remember.
  final bool night;
}

/// "today", "tomorrow", "in 12 days".
String inDays(int d) => d == 0 ? 'today' : (d == 1 ? 'tomorrow' : 'in $d days');

/// An Islamic date on the calendar: the Gregorian day it falls on.
typedef IslamicDate = ({DateTime date, IslamicDay day, int hijriYear});

/// The Islamic dates from [from] for [days] days, in order.
List<IslamicDate> upcomingIslamicDates(DateTime from, int offset, {int days = 400}) {
  final out = <IslamicDate>[];
  for (var d = 0; d < days; d++) {
    final date = DateTime(from.year, from.month, from.day + d);
    final h = hijriDate(date, offset);
    for (final e in IslamicDay.values) {
      if (h.month == e.month && h.day == e.day) out.add((date: date, day: e, hijriYear: h.year));
    }
  }
  return out;
}

/// Days on which fasting is not allowed: the two Eids and the days of Tashreeq.
bool fastingForbidden(DateTime date, int offset) {
  final h = hijriDate(date, offset);
  return (h.month == 10 && h.day == 1) || (h.month == 12 && h.day >= 10 && h.day <= 13);
}

/// Reminders the evening before each Islamic date (and before the chosen voluntary fasts) over the next [days] days.
/// Mondays/Thursdays and the 13th-15th are not reminded in Ramadan (every day is a fast) or on forbidden days.
List<Reminder> islamicDateReminders(IslamicSettings s, int offset, DateTime now, {int days = 30}) {
  final out = <Reminder>[];
  if (s.dates) {
    for (final e in upcomingIslamicDates(now, offset, days: days + 1)) {
      final eve = DateTime(e.date.year, e.date.month, e.date.day - 1);
      final fast = e.day.fast ? ' Sehri before Fajr if you fast. · روزہ رکھیں تو سحری فجر سے پہلے۔' : '';
      out.add(Reminder(
        id: _id(2, e.date, 0),
        at: _at(eve, s.eveningAt),
        title: e.day.night ? 'Tonight: ${e.day.english} · ${e.day.urdu}' : 'Tomorrow: ${e.day.english} · ${e.day.urdu}',
        body: 'By the Hijri calendar (it can move a day with the moon sighting).$fast',
        payload: 'prayer:islamic',
      ));
    }
  }
  for (var d = 1; d <= days; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    final h = hijriDate(day, offset);
    if (h.month == 9 || fastingForbidden(day, offset)) continue;
    final white = s.whiteDays && h.day >= 13 && h.day <= 15;
    final monThu = s.monThu && (day.weekday == DateTime.monday || day.weekday == DateTime.thursday);
    if (!white && !monThu) continue;
    if (IslamicDay.values.any((e) => e.fast && e.month == h.month && e.day == h.day) && s.dates) continue; // already reminded
    final eve = DateTime(day.year, day.month, day.day - 1);
    final why = white ? 'the ${h.day}th of the month (the white days)' : (day.weekday == DateTime.monday ? 'Monday' : 'Thursday');
    out.add(Reminder(
      id: _id(2, day, 1),
      at: _at(eve, s.eveningAt),
      title: 'Fast tomorrow? · کل نفلی روزہ',
      body: 'Tomorrow is $why, a day the Prophet ﷺ used to fast. Sehri ends at Fajr.',
      payload: 'prayer:islamic',
    ));
  }
  return [for (final r in out) if (r.at.isAfter(now)) r]..sort((a, b) => a.at.compareTo(b.at));
}
