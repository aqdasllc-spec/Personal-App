import 'dart:convert';
import 'dart:math' as math;

import 'package:adhan/adhan.dart' as adhan;
import 'package:hijri/hijri_calendar.dart';

import '../../planner/domain/reminders.dart';
import '../data/namaz_texts.dart';

/// The five prayers, and sunrise (shown, never reminded: the time Fajr ends).
enum Prayer {
  fajr('Fajr', 'فجر', 'Salat-ul-Fajr', 'نمازِ فجر'),
  sunrise('Sunrise', 'طلوعِ آفتاب', '', ''),
  dhuhr('Dhuhr', 'ظہر', 'Salat-ul-Zuhr', 'نمازِ ظہر'),
  asr('Asr', 'عصر', 'Salat-ul-Asr', 'نمازِ عصر'),
  maghrib('Maghrib', 'مغرب', 'Salat-ul-Maghrib', 'نمازِ مغرب'),
  isha('Isha', 'عشاء', 'Salat-ul-Isha', 'نمازِ عشاء');

  const Prayer(this.english, this.urdu, this.salah, this.salahUrdu);
  final String english, urdu;

  /// The prayer's name as said in a reminder ("Salat-ul-Fajr", "نمازِ فجر").
  final String salah, salahUrdu;
  bool get isPrayer => this != sunrise;

  /// The short name to show on [d]: Jumu'ah in Dhuhr's place on Fridays.
  String shownOn(DateTime d) => this == dhuhr && d.weekday == DateTime.friday ? "Jumu'ah" : english;

  /// On Fridays the midday prayer is Jumu'ah.
  String salahOn(DateTime d) => this == dhuhr && d.weekday == DateTime.friday ? "Salat-ul-Jumu'ah" : salah;
  String salahUrduOn(DateTime d) => this == dhuhr && d.weekday == DateTime.friday ? 'نمازِ جمعہ' : salahUrdu;
}

/// How a prayer reminder sounds. Those that [rings] speak or play a sound through an alarm that sounds even in silent
/// mode and keeps going (if chosen) until "I'm up" is tapped; the rest are ordinary notifications.
enum PrayerTone {
  taha14('Ayah 20:14, Sudais', 'طٰہٰ ۱۴، السدیس', file: 'prayer_ayat/sudais_020014.mp3', from: 'https://everyayah.com/data/Abdurrahmaan_As-Sudais_192kbps/020014.mp3'),
  baqarah43('Ayah 2:43, Yasser Al-Dosari', 'البقرہ ۴۳، یاسر الدوسری', file: 'prayer_ayat/dosari_002043.mp3', from: 'https://everyayah.com/data/Yasser_Ad-Dussary_128kbps/002043.mp3'),
  hayyaSalah('Hayya ala-s-salah', 'حی علی الصلاۃ', asset: 'assets/sounds/hayya_salah.mp3'), // for the adhan
  hayyaFalah('Hayya ala-l-falah', 'حی علی الفلاح', asset: 'assets/sounds/hayya_falah.mp3'), // before the iqamah
  qanun('Qanun, maqam Hijaz', 'قانون، مقام حجاز', asset: qanunSound),
  hijazkar('Qanun, maqam Hijaz Kar', 'قانون، مقام حجاز کار', asset: 'assets/sounds/qanun_hijazkar.mp3'),
  bayati('Qanun, maqam Bayati', 'قانون، مقام بیاتی', asset: 'assets/sounds/qanun_bayati.mp3'),
  rast('Qanun, maqam Rast', 'قانون، مقام راست', asset: 'assets/sounds/qanun_rast.mp3'),
  nahawand('Qanun, maqam Nahawand', 'قانون، مقام نہاوند', asset: 'assets/sounds/qanun_nahawand.mp3'),
  oud('Oud, maqam Hijaz', 'عود، مقام حجاز', asset: 'assets/sounds/oud_hijaz.mp3'),
  nay('Nay (reed flute), maqam Hijaz', 'نے، مقام حجاز', asset: 'assets/sounds/nay_hijaz.mp3'),
  same('The adhan sound', 'اذان والی آواز'), // for the reminder before iqamah: whatever plays at the adhan
  spoken('Says the prayer name', 'نماز کا نام بولے'),
  voice('Says your own words', 'آپ کے الفاظ بولے'),
  own('Your own sound (e.g. an Azan)', 'اپنی آواز (مثلاً اذان)'),
  alarm('Phone alarm sound', 'فون کا الارم'),
  ringtone('Phone ringtone', 'فون کی رنگ ٹون'),
  notification('Phone notification sound', 'نوٹیفکیشن کی آواز'),
  vibrate('Vibrate only', 'صرف وائبریشن');

  const PrayerTone(this.label, this.urdu, {this.asset, this.file, this.from});
  final String label, urdu;

  /// The app's own sound (made by tool/qanun_sound.py and tool/prayer_sounds.py); null for the others.
  final String? asset;

  /// A recitation the phone fetches once, [from] the internet, into [file] (in the app's documents).
  final String? file, from;

  /// Its sound: the app's own or a recitation.
  String? get clip => asset ?? file;
  static PrayerTone? ofFile(String sound) => values.where((t) => t.file == sound).firstOrNull;

  /// Rung by the alarm (speech or a sound file) rather than shown as a notification.
  bool get rings => clip != null || this == spoken || this == voice || this == own;
}

/// How often a reminder's sound plays.
enum Ring {
  once('Once'),
  twice('Twice'),
  untilStopped('Until I stop it');

  const Ring(this.label);
  final String label;
}

/// The sound until another is chosen: a phrase for the qanun in maqam Hijaz.
const qanunSound = 'assets/sounds/qanun_hijaz.mp3';

/// The words the reminder before iqamah says by default; {prayer} becomes the prayer's name, {min} the minutes left.
const defaultGetUpWords = '{prayer} begins in {min} minutes. Get up and pray.';

/// Minutes from the adhan to the iqamah until the user sets those of their mosque.
const usualIqamah = {Prayer.fajr: 20, Prayer.dhuhr: 15, Prayer.asr: 15, Prayer.maghrib: 7, Prayer.isha: 15};

/// A prayer's name the way a voice should say it ("Salat ul Fajr").
String spokenName(Prayer p, DateTime d) => p.salahOn(d).replaceAll('-', ' ');

/// [words] with {prayer} and {min} replaced, ready to be said.
String getUpSpeech(String words, Prayer p, DateTime d, {int minutes = 5}) {
  final w = words.trim().isEmpty ? defaultGetUpWords : words.trim();
  final said = w.replaceAll('{prayer}', spokenName(p, d)).replaceAll('{min}', '$minutes');
  return minutes == 1 ? said.replaceAll('1 minutes', '1 minute') : said;
}

/// Calculation methods (the angles and rules each authority uses). Karachi is the usual choice in Pakistan and India.
enum PrayerMethod {
  karachi('University of Islamic Sciences, Karachi', adhan.CalculationMethod.karachi),
  mwl('Muslim World League', adhan.CalculationMethod.muslim_world_league),
  ummAlQura('Umm al-Qura, Makkah', adhan.CalculationMethod.umm_al_qura),
  egyptian('Egyptian General Authority', adhan.CalculationMethod.egyptian),
  northAmerica('ISNA (North America)', adhan.CalculationMethod.north_america),
  dubai('Dubai', adhan.CalculationMethod.dubai),
  kuwait('Kuwait', adhan.CalculationMethod.kuwait),
  qatar('Qatar', adhan.CalculationMethod.qatar),
  singapore('Singapore', adhan.CalculationMethod.singapore),
  turkey('Turkey (Diyanet)', adhan.CalculationMethod.turkey),
  moonSighting('Moonsighting Committee', adhan.CalculationMethod.moon_sighting_committee);

  const PrayerMethod(this.label, this.method);
  final String label;
  final adhan.CalculationMethod method;

  /// Short enough for one line: "Karachi", "ISNA".
  String get short => switch (this) {
    karachi => 'Karachi',
    ummAlQura => 'Makkah',
    egyptian => 'Egypt',
    northAmerica => 'ISNA',
    turkey => 'Diyanet',
    moonSighting => 'Moonsighting',
    _ => label,
  };
}

/// Everything the prayer times depend on. Stored on this device only.
class PrayerSettings {
  const PrayerSettings({
    this.ramadanLength,
    this.sehri = false,
    this.watch = false,
    this.sehriBefore = 45,
    this.lat,
    this.lng,
    this.place = '',
    this.method = PrayerMethod.karachi,
    this.hanafi = true,
    this.hijriOffset = 0,
    this.alerts = const {},
    this.tones = const {},
    this.sounds = const {},
    this.firstRing = Ring.once,
    this.texts = true,
    this.iqamahOn = false,
    this.iqamahBefore = 5,
    this.iqamah = const {},
    this.iqamahOff = const {},
    this.secondTone = PrayerTone.same,
    this.secondRing = Ring.untilStopped,
    this.secondWords = defaultGetUpWords,
    this.secondSound,
    this.offsets = const {},
  });

  /// How the reminder at each prayer's time sounds (not set = the qanun).
  final Map<Prayer, PrayerTone> tones;
  PrayerTone toneOf(Prayer p) => tones[p] ?? PrayerTone.qanun;

  /// The user's own sound for each prayer ([PrayerTone.own]): a file in the app's documents folder.
  final Map<Prayer, String> sounds;

  /// How often the reminder at the adhan sounds.
  final Ring firstRing;

  /// A short ayah or hadith about prayer comes with the reminder at the adhan.
  final bool texts;

  /// What the reminder before iqamah says ([PrayerTone.voice]).
  final String secondWords;

  /// The second reminder's own sound ([PrayerTone.own]).
  final String? secondSound;

  /// Also a silent message at each ringing reminder, for a watch that does not get alarms.
  final bool watch;

  /// In Ramadan: an alarm this many minutes before Fajr, for sehri.
  final bool sehri;
  final int sehriBefore;

  /// Minutes added to (or taken from) each calculated time, to match the local mosque.
  final Map<Prayer, int> offsets;

  /// A second reminder, this many minutes before the iqamah.
  final bool iqamahOn;
  final int iqamahBefore;

  /// Minutes from the adhan to the iqamah at the user's mosque (not set = [usualIqamah]).
  final Map<Prayer, int> iqamah;
  int iqamahAfter(Prayer p) => iqamah[p] ?? usualIqamah[p] ?? 15;

  /// Prayers without that second reminder.
  final Set<Prayer> iqamahOff;

  /// Minutes from the adhan to the second reminder: never at the adhan itself, even when the iqamah is very soon.
  int remindAfter(Prayer p) => (iqamahAfter(p) - iqamahBefore).clamp(1, 1 << 20);

  bool get hasReminders => hasLocation && (alerts.isNotEmpty || sehri || (iqamahOn && Prayer.values.any((p) => p.isPrayer && !iqamahOff.contains(p))));
  final PrayerTone secondTone;

  /// How often the second reminder sounds.
  final Ring secondRing;

  final double? lat, lng;

  /// What the user calls the place (optional).
  final String place;
  final PrayerMethod method;

  /// Asr time: Hanafi (shadow twice the length) or the majority / Shafi'i (once).
  final bool hanafi;

  /// Days to add to the Umm al-Qura Hijri date, for local moon sighting (-2 .. +2; in Pakistan often -1).
  final int hijriOffset;

  /// How many days a Ramadan really had, when the moon said otherwise than the calendar.
  final ({int year, int days})? ramadanLength;

  /// Both of them as one number, for [hijriDate].
  int get hijri => hijriOffset + (ramadanLength == null ? 0 : 10 * (ramadanLength!.year * 2 + (ramadanLength!.days == 30 ? 1 : 0)));

  /// Prayers that get a reminder at their time.
  final Set<Prayer> alerts;

  bool get hasLocation => lat != null && lng != null;

  PrayerSettings copyWith({
    double? lat,
    double? lng,
    String? place,
    PrayerMethod? method,
    bool? hanafi,
    int? hijriOffset,
    ({int year, int days})? ramadanLength,
    Set<Prayer>? alerts,
    Map<Prayer, PrayerTone>? tones,
    Map<Prayer, String>? sounds,
    Ring? firstRing,
    bool? texts,
    bool? iqamahOn,
    int? iqamahBefore,
    Map<Prayer, int>? iqamah,
    Set<Prayer>? iqamahOff,
    PrayerTone? secondTone,
    Ring? secondRing,
    String? secondWords,
    String? secondSound,
    Map<Prayer, int>? offsets,
    bool? sehri,
    bool? watch,
    int? sehriBefore,
  }) => PrayerSettings(
    sehri: sehri ?? this.sehri,
    watch: watch ?? this.watch,
    sehriBefore: sehriBefore ?? this.sehriBefore,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    place: place ?? this.place,
    method: method ?? this.method,
    hanafi: hanafi ?? this.hanafi,
    hijriOffset: hijriOffset ?? this.hijriOffset,
    ramadanLength: ramadanLength ?? this.ramadanLength,
    alerts: alerts ?? this.alerts,
    tones: tones ?? this.tones,
    sounds: sounds ?? this.sounds,
    firstRing: firstRing ?? this.firstRing,
    texts: texts ?? this.texts,
    iqamahOn: iqamahOn ?? this.iqamahOn,
    iqamahBefore: iqamahBefore ?? this.iqamahBefore,
    iqamah: iqamah ?? this.iqamah,
    iqamahOff: iqamahOff ?? this.iqamahOff,
    secondTone: secondTone ?? this.secondTone,
    secondRing: secondRing ?? this.secondRing,
    secondWords: secondWords ?? this.secondWords,
    secondSound: secondSound ?? this.secondSound,
    offsets: offsets ?? this.offsets,
  );

  /// The same tone (and file) for every prayer.
  PrayerSettings withToneForAll(PrayerTone t, {String? sound}) => copyWith(
    tones: {for (final p in Prayer.values.where((p) => p.isPrayer)) p: t},
    sounds: sound == null ? null : {for (final p in Prayer.values.where((p) => p.isPrayer)) p: sound},
  );

  /// One prayer's tone changed (and, for [PrayerTone.own], its file).
  PrayerSettings withTone(Prayer p, PrayerTone t, {String? sound}) =>
      copyWith(tones: {...tones, p: t}, sounds: sound == null ? null : {...sounds, p: sound});

  String encode() => jsonEncode({
    'v': 2,
    'lat': lat,
    'lng': lng,
    'place': place,
    'method': method.name,
    'hanafi': hanafi,
    'hijri': hijriOffset,
    'alerts': [for (final p in alerts) p.name],
    'tones': {for (final e in tones.entries) e.key.name: e.value.name},
    'sounds': {for (final e in sounds.entries) e.key.name: e.value},
    'firstRing': firstRing.name,
    'texts': texts,
    'iqamahOn': iqamahOn,
    'before': iqamahBefore,
    'iqamah': {for (final e in iqamah.entries) e.key.name: e.value},
    'iqamahOff': [for (final p in iqamahOff) p.name],
    'secondTone': secondTone.name,
    'secondRing': secondRing.name,
    'words': secondWords,
    'secondSound': secondSound,
    'offsets': {for (final e in offsets.entries) e.key.name: e.value},
    'sehri': sehri,
    'watch': watch,
    'sehriBefore': sehriBefore,
    if (ramadanLength case final r?) 'ramadan': [r.year, r.days],
  });

  static PrayerSettings? decode(String raw) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      Set<Prayer> set(Object? v) => {for (final a in (v is List ? v : const [])) ...Prayer.values.where((p) => p.name == a)};
      final alerts = set(j['alerts']);
      var tones = _byPrayer(j['tones'], (v) => PrayerTone.values.where((t) => t.name == v).firstOrNull);
      var secondTone = PrayerTone.values.where((t) => t.name == j['secondTone']).firstOrNull ?? PrayerTone.same;
      var iqamahOn = j['iqamahOn'] as bool? ?? false;
      var iqamah = _byPrayer(j['iqamah'], (v) => v is num ? v.toInt().clamp(1, 120) : null);
      var iqamahOff = set(j['iqamahOff']);
      if (j['v'] == null) {
        // Saved before the qanun came: it now plays at every adhan, except where the user had chosen a file of their
        // own. A second reminder keeps its minute: 10 min after the adhan becomes 5 min before an iqamah at 15.
        tones = {for (final e in tones.entries) if (e.value == PrayerTone.own) e.key: e.value};
        secondTone = secondTone == PrayerTone.own || secondTone == PrayerTone.voice ? secondTone : PrayerTone.same;
        final after = ((j['second'] as num?) ?? 0).toInt().clamp(0, 3599);
        if (after > 0) {
          iqamahOn = true;
          iqamah = {for (final p in Prayer.values) if (p.isPrayer) p: (after / 60).round().clamp(1, 60) + 5};
          iqamahOff = {for (final p in Prayer.values) if (p.isPrayer && (!alerts.contains(p) || (j['secondFajr'] == true && p != Prayer.fajr))) p};
        }
      }
      return PrayerSettings(
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        place: (j['place'] as String?) ?? '',
        method: PrayerMethod.values.where((m) => m.name == j['method']).firstOrNull ?? PrayerMethod.karachi,
        hanafi: j['hanafi'] as bool? ?? true,
        sehri: j['sehri'] as bool? ?? false,
        watch: j['watch'] as bool? ?? false,
        sehriBefore: ((j['sehriBefore'] as num?) ?? 45).toInt().clamp(10, 180),
        hijriOffset: ((j['hijri'] as num?) ?? 0).toInt().clamp(-2, 2),
        ramadanLength: switch (j['ramadan']) { [final int y, final int d] when d == 29 || d == 30 => (year: y, days: d), _ => null },
        alerts: alerts,
        tones: tones,
        sounds: _byPrayer(j['sounds'], (v) => v is String && v.isNotEmpty ? v : null),
        firstRing: Ring.values.asNameMap()[j['firstRing']] ?? (j['firstLoop'] == true ? Ring.untilStopped : Ring.once),
        texts: j['texts'] as bool? ?? true,
        iqamahOn: iqamahOn,
        iqamahBefore: ((j['before'] as num?) ?? 5).toInt().clamp(1, 60),
        iqamah: iqamah,
        iqamahOff: iqamahOff,
        secondTone: secondTone,
        secondRing: Ring.values.asNameMap()[j['secondRing']] ?? (j['insistent'] == false ? Ring.once : Ring.untilStopped),
        secondWords: (j['words'] as String?) ?? defaultGetUpWords,
        secondSound: j['secondSound'] as String?,
        offsets: _byPrayer(j['offsets'], (v) => v is num ? v.toInt().clamp(-60, 60) : null),
      );
    } catch (_) {
      return null;
    }
  }
}

Map<Prayer, T> _byPrayer<T>(Object? j, T? Function(Object?) read) {
  if (j is! Map) return const {};
  return {for (final p in Prayer.values) p: ?read(j[p.name])};
}

/// One day's times, in local time.
class PrayerDay {
  const PrayerDay(this.date, this.times);
  final DateTime date;
  final Map<Prayer, DateTime> times;
}

/// Calculates a day's times on the phone (no internet), with the adhan library (checked against an independent
/// implementation of the same astronomical formulas: within a minute).
PrayerDay prayerDay(PrayerSettings s, DateTime date) {
  final params = s.method.method.getParameters()..madhab = s.hanafi ? adhan.Madhab.hanafi : adhan.Madhab.shafi;
  // Makkah: two hours after Maghrib in Ramadan, so that there is time for iftar; an hour and a half else
  if (s.method == PrayerMethod.ummAlQura && hijriDate(date, s.hijri).month == 9) params.ishaInterval = 120;
  final t = adhan.PrayerTimes(adhan.Coordinates(s.lat!, s.lng!), adhan.DateComponents(date.year, date.month, date.day), params);
  DateTime at(Prayer p, DateTime utc) => utc.toLocal().add(Duration(minutes: s.offsets[p] ?? 0));
  return PrayerDay(DateTime(date.year, date.month, date.day), {
    Prayer.fajr: at(Prayer.fajr, t.fajr),
    Prayer.sunrise: at(Prayer.sunrise, t.sunrise),
    Prayer.dhuhr: at(Prayer.dhuhr, t.dhuhr),
    Prayer.asr: at(Prayer.asr, t.asr),
    Prayer.maghrib: at(Prayer.maghrib, t.maghrib),
    Prayer.isha: at(Prayer.isha, t.isha),
  });
}

/// The prayer whose time it is now (Isha lasts until Fajr; null between sunrise and Dhuhr) and the next one.
({Prayer? current, Prayer next, DateTime nextAt}) prayerNow(PrayerSettings s, DateTime now) {
  final today = prayerDay(s, now);
  Prayer? current;
  for (final p in Prayer.values) {
    final at = today.times[p]!;
    if (!at.isAfter(now)) {
      current = p;
    } else {
      final cur = current == null ? Prayer.isha : (current == Prayer.sunrise ? null : current);
      return (current: cur, next: p, nextAt: at);
    }
  }
  final tomorrow = prayerDay(s, now.add(const Duration(days: 1)));
  return (current: Prayer.isha, next: Prayer.fajr, nextAt: tomorrow.times[Prayer.fajr]!);
}

/// The reminder at [p]'s adhan ([at]).
Reminder adhanReminder(PrayerSettings s, Prayer p, DateTime at, {required int id, String? payload}) {
  final name = p.salahOn(at), nameUrdu = p.salahUrduOn(at), tone = s.toneOf(p);
  final text = s.texts ? namazTextFor(p, at) : null;
  String line(String t) => t.replaceAll('\n', ' ');
  return Reminder(
    id: id,
    at: at,
    title: '$name · $nameUrdu',
    // both languages, split by " · " on the ringing screen
    body: 'It is time for $name.${text == null ? '' : '\n${line(text.english)} (${text.source})'} · $nameUrdu کا وقت ہو گیا ہے۔${text == null ? '' : '\n${line(text.urdu)}'}',
    payload: payload ?? 'prayer:${p.name}',
    tone: tone.name,
    insistent: s.firstRing == Ring.untilStopped,
    times: s.firstRing == Ring.twice ? 2 : 1,
    speech: tone == PrayerTone.spoken ? spokenName(p, at) : null,
    sound: _soundOf(tone, s.sounds[p]),
  );
}

/// The adhan on a journey or in a meeting: a message with a sound of a second or two.
Reminder shortAdhan(PrayerSettings s, Prayer p, DateTime at, {required int id}) {
  final r = adhanReminder(s, p, at, id: id);
  return Reminder(id: id, at: at, title: r.title, body: r.body, payload: r.payload, tone: 'short');
}

/// The reminder before [p]'s iqamah ([at] is when it comes): the adhan's sound again, another one, or the user's own words.
Reminder iqamahReminder(PrayerSettings s, Prayer p, DateTime at, {required int id, String? payload}) {
  final name = p.salahOn(at), nameUrdu = p.salahUrduOn(at);
  final same = s.secondTone == PrayerTone.same, tone = same ? s.toneOf(p) : s.secondTone;
  final left = s.iqamahAfter(p) - s.remindAfter(p);
  return Reminder(
    id: id,
    at: at,
    title: left > 0 ? '$name in $left min · $nameUrdu $left منٹ میں' : '$name now · $nameUrdu کا وقت',
    body: 'The iqamah is near. Get up and pray. · اقامت قریب ہے، نماز کے لیے اٹھیں۔',
    payload: payload ?? 'prayer-again:${p.name}',
    tone: tone.name,
    insistent: s.secondRing == Ring.untilStopped,
    times: s.secondRing == Ring.twice ? 2 : 1,
    speech: switch (tone) {
      PrayerTone.voice => getUpSpeech(s.secondWords, p, at, minutes: left < 1 ? 1 : left),
      PrayerTone.spoken => spokenName(p, at),
      _ => null,
    },
    sound: _soundOf(tone, same ? s.sounds[p] : s.secondSound),
  );
}

/// Wakes its owner for sehri: the sound of Fajr's adhan, until it is stopped.
Reminder sehriAlarm(PrayerSettings s, DateTime at, {required int id}) {
  final t = s.toneOf(Prayer.fajr), tone = t == PrayerTone.own || t.clip != null ? t : PrayerTone.qanun;
  return Reminder(
    id: id,
    at: at,
    title: 'Sehri · سحری',
    body: 'Fajr is in ${s.sehriBefore} minutes. · فجر میں ${s.sehriBefore} منٹ باقی ہیں۔',
    payload: 'prayer-again:sehri',
    tone: tone.name,
    insistent: true,
    sound: _soundOf(tone, s.sounds[Prayer.fajr]),
  );
}

String? _soundOf(PrayerTone t, String? own) => t == PrayerTone.own ? own : t.clip;

/// Texts that speak of one prayer come only with that prayer.
const _textFor = <String, Set<Prayer>>{
  'Quran 2:238': {Prayer.asr},
  'Quran 62:9': {},
  'Sahih Muslim 865': {},
  'Sahih al-Bukhari 552': {Prayer.asr},
  'Sahih al-Bukhari 553': {Prayer.asr},
  'Sahih al-Bukhari 574': {Prayer.fajr, Prayer.asr},
  'Sahih al-Bukhari 657': {Prayer.fajr, Prayer.isha},
};

/// Those about Friday's prayer.
const _fridayTexts = {'Quran 62:9', 'Sahih Muslim 865'};

/// A short ayah or hadith for [p] on [d]: another one at each prayer, going round all that fit.
NamazText namazTextFor(Prayer p, DateTime d) {
  final jumuah = p == Prayer.dhuhr && d.weekday == DateTime.friday;
  final day = DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  if (jumuah) {
    final l = namazTexts.where((t) => _fridayTexts.contains(t.source)).toList();
    return l[(day ~/ 7) % l.length];
  }
  final l = [for (final t in namazTexts) if (t.english.length <= 150 && (_textFor[t.source]?.contains(p) ?? true)) t];
  return l[(day * 5 + p.index) % l.length];
}

/// Reminders over the next [days] days (from [now] on): one at the adhan of each prayer with a bell, and one before the
/// iqamah where that is on.
/// Before [shortUntil] (a journey or a meeting) only the adhan comes, as a short sound.
List<Reminder> prayerAlarms(PrayerSettings s, DateTime now, {int days = 7, DateTime? shortUntil}) {
  if (!s.hasReminders && (shortUntil == null || !s.hasLocation)) return const [];
  final out = <Reminder>[];
  for (var d = 0; d < days; d++) {
    final date = DateTime(now.year, now.month, now.day + d);
    final day = prayerDay(s, date);
    final dayNo = DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final base = prayerNotificationIds + (dayNo % 4000) * 16; // 16 ids a day: 0-5 at the time, 8-13 before iqamah, 6 sehri
    if (s.sehri && hijriDate(date, s.hijri).month == 9) {
      final at = day.times[Prayer.fajr]!.subtract(Duration(minutes: s.sehriBefore));
      if (at.isAfter(now)) out.add(sehriAlarm(s, at, id: base + 6));
    }
    for (final p in Prayer.values.where((p) => p.isPrayer)) {
      final at = day.times[p]!;
      final short = shortUntil != null && at.isBefore(shortUntil);
      if ((s.alerts.contains(p) || (short && s.alerts.isEmpty)) && at.isAfter(now)) out.add(short ? shortAdhan(s, p, at, id: base + p.index) : adhanReminder(s, p, at, id: base + p.index));
      final later = at.add(Duration(minutes: s.remindAfter(p)));
      if (s.iqamahOn && !s.iqamahOff.contains(p) && later.isAfter(now) && (shortUntil == null || !later.isBefore(shortUntil))) out.add(iqamahReminder(s, p, later, id: base + 8 + p.index));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// For a watch: the [ringing] reminders of the next week once more as silent messages, because watches seldom get alarms.
List<Reminder> watchNotes(PrayerSettings s, List<Reminder> ringing, DateTime now) => !s.watch
    ? const []
    : [
        for (final (i, r) in ringing.where((r) => r.at.isBefore(now.add(const Duration(days: 7)))).indexed)
          // 0xfa00 and up: past the ids of the days, so it never takes the place of the ringing one
          Reminder(id: prayerNotificationIds + 0xfa00 + i, at: r.at, title: r.title, body: r.body.split(RegExp(r'\n| · ')).first, payload: r.payload, tone: 'watch'),
      ];

/// How far ahead prayer reminders are set on Android (each visit to Auraaq moves the window forward).
const prayerScheduleDays = 21;

/// If Auraaq is not opened for almost [days] days, the reminders would run out: two days before, a notification asks
/// to open it once (which sets the next weeks).
Reminder prayerRenewalNudge(DateTime now, int days) {
  final at = DateTime(now.year, now.month, now.day + days - 2, 21, 30);
  return Reminder(
    id: prayerNotificationIds + 0xffe0,
    at: at,
    title: 'Keep your prayer reminders coming · نماز کی یاد دہانیاں جاری رکھیں',
    body: 'Open Auraaq once so the next weeks are set. · اگلے ہفتوں کے لیے اوراق ایک بار کھولیں۔',
    payload: 'prayer-renew',
  );
}

const hijriMonthsEnglish = [
  'Muharram', 'Safar', "Rabi' al-Awwal", "Rabi' al-Thani", 'Jumada al-Ula', 'Jumada al-Akhirah', //
  'Rajab', "Sha'ban", 'Ramadan', 'Shawwal', "Dhu al-Qa'dah", 'Dhu al-Hijjah',
];
const hijriMonthsUrdu = [
  'محرم', 'صفر', 'ربیع الاول', 'ربیع الثانی', 'جمادی الاول', 'جمادی الثانی', //
  'رجب', 'شعبان', 'رمضان', 'شوال', 'ذوالقعدہ', 'ذوالحجہ',
];

/// The Hijri date (Umm al-Qura calendar, moved by [moon] days for local moon sighting; or [PrayerSettings.hijri], which
/// also knows a Ramadan that was a day longer or shorter than in the calendar: then Shawwal makes up for it).
({int day, int month, int year}) hijriDate(DateTime date, int moon) {
  final n = (moon + 5) ~/ 10, offset = n <= 0 ? moon : moon - 10 * n;
  final h = HijriCalendar.fromDate(DateTime(date.year, date.month, date.day + offset));
  final plain = (day: h.hDay, month: h.hMonth, year: h.hYear);
  if (n <= 0 || n ~/ 2 != h.hYear || (h.hMonth != 9 && h.hMonth != 10)) return plain;
  final has = h.getDaysInMonth(h.hYear, 9), had = n.isOdd ? 30 : 29;
  if (has == had) return plain;
  if (had == 30) return h.hMonth == 9 ? plain : (h.hDay == 1 ? (day: 30, month: 9, year: h.hYear) : (day: h.hDay - 1, month: 10, year: h.hYear));
  if (h.hMonth == 9) return h.hDay == 30 ? (day: 1, month: 10, year: h.hYear) : plain;
  return (day: h.hDay == 30 ? 30 : h.hDay + 1, month: 10, year: h.hYear);
}

String hijriEnglish(DateTime date, int offset) {
  final h = hijriDate(date, offset);
  return '${h.day} ${hijriMonthsEnglish[h.month - 1]} ${h.year} AH';
}

String hijriUrdu(DateTime date, int offset, String Function(int) digits) {
  final h = hijriDate(date, offset);
  return '${digits(h.day)} ${hijriMonthsUrdu[h.month - 1]} ${digits(h.year)} ھ';
}

/// Times beyond the five prayers, worked out from the day's prayer times (so mosque adjustments carry through).
/// The fixed minutes are the common rule of thumb, shown as approximate.
class ExtraTimes {
  const ExtraTimes({
    required this.sehriEnds,
    required this.iftar,
    required this.ishraq,
    required this.zawalFrom,
    required this.zawalTo,
    required this.sunriseFrom,
    required this.sunriseTo,
    required this.sunsetFrom,
    required this.sunsetTo,
    required this.midnight,
    required this.lastThird,
    required this.nextFajr,
    required this.ramadan,
  });

  /// Eating stops at Fajr; the fast opens at Maghrib.
  final DateTime sehriEnds, iftar;

  /// Ishraq / Chasht (Duha) begin when the sun is well up: about 20 minutes after sunrise.
  final DateTime ishraq;

  /// Prayer is disliked while the sun rises, at its height and while it sets.
  final DateTime sunriseFrom, sunriseTo, zawalFrom, zawalTo, sunsetFrom, sunsetTo;

  /// The night (Maghrib to the next Fajr): its middle, and the start of its last third (best for Tahajjud).
  final DateTime midnight, lastThird, nextFajr;

  /// The Hijri month is Ramadan (Sehri and Iftar are shown then).
  final bool ramadan;
}

ExtraTimes extraTimes(PrayerSettings s, DateTime date) {
  final d = prayerDay(s, date), next = prayerDay(s, DateTime(date.year, date.month, date.day + 1));
  final sunrise = d.times[Prayer.sunrise]!, dhuhr = d.times[Prayer.dhuhr]!, maghrib = d.times[Prayer.maghrib]!;
  final fajr2 = next.times[Prayer.fajr]!;
  final night = fajr2.difference(maghrib);
  return ExtraTimes(
    sehriEnds: d.times[Prayer.fajr]!,
    iftar: maghrib,
    ishraq: sunrise.add(const Duration(minutes: 20)),
    sunriseFrom: sunrise,
    sunriseTo: sunrise.add(const Duration(minutes: 20)),
    zawalFrom: dhuhr.subtract(const Duration(minutes: 10)),
    zawalTo: dhuhr,
    sunsetFrom: maghrib.subtract(const Duration(minutes: 20)),
    sunsetTo: maghrib,
    midnight: maghrib.add(night ~/ 2),
    lastThird: maghrib.add(night * 2 ~/ 3),
    nextFajr: fajr2,
    ramadan: hijriDate(date, s.hijri).month == 9,
  );
}

/// The direction of the Kaaba from [lat], [lng]: degrees clockwise from true north.
double qiblaBearing(double lat, double lng) => adhan.Qibla(adhan.Coordinates(lat, lng)).direction;

/// The day whose prayers are asked about: until Fajr it is still yesterday's.
DateTime openPrayerDay(PrayerSettings s, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final fajr = s.hasLocation ? prayerDay(s, today).times[Prayer.fajr]! : today.add(const Duration(hours: 5));
  return now.isBefore(fajr) ? DateTime(now.year, now.month, now.day - 1) : today;
}

/// Whether each prayer was prayed, day by day, and the qaza bank (missed prayers still to make up, with their dates).
class PrayerLog {
  const PrayerLog({this.days = const {}, this.pastOwed = const {}, this.madeUpOn = const {}, this.notAnswered = const {}, this.mulk = const {}, this.masjid = const {}, this.closedTo});

  /// 'yyyy-mm-dd' -> prayer -> true (prayed) / false (missed).
  final Map<String, Map<Prayer, bool>> days;

  /// Missed prayers without a date, entered by hand: still to make up.
  final Map<Prayer, int> pastOwed;

  /// 'yyyy-mm-dd:asr' of missed prayers: those made up since, and those that are here only because nobody answered.
  final Set<String> madeUpOn, notAnswered;

  /// Of the prayed ones, those prayed at a masjid ('yyyy-mm-dd:asr').
  final Set<String> masjid;

  /// Days on which Surah Al-Mulk was recited.
  final Set<String> mulk;

  /// Every day before this one is closed: what was not answered by then has been counted. Null = never yet.
  final String? closedTo;

  static String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  static String _one(DateTime d, Prayer p) => '${dayKey(d)}:${p.name}';

  PrayerLog _with({Map<String, Map<Prayer, bool>>? days, Map<Prayer, int>? pastOwed, Set<String>? madeUpOn, Set<String>? notAnswered, Set<String>? mulk, Set<String>? masjid, String? closedTo}) => PrayerLog(
    masjid: masjid ?? this.masjid,
    days: days ?? this.days,
    pastOwed: pastOwed ?? this.pastOwed,
    madeUpOn: madeUpOn ?? this.madeUpOn,
    notAnswered: notAnswered ?? this.notAnswered,
    mulk: mulk ?? this.mulk,
    closedTo: closedTo ?? this.closedTo,
  );

  bool? on(DateTime d, Prayer p) => days[dayKey(d)]?[p];
  bool isMadeUp(DateTime d, Prayer p) => madeUpOn.contains(_one(d, p));
  bool unanswered(DateTime d, Prayer p) => notAnswered.contains(_one(d, p));
  bool atMasjid(DateTime d, Prayer p) => masjid.contains(_one(d, p));
  bool recitedMulk(DateTime d) => mulk.contains(dayKey(d));

  /// Marks [p] on [d] as prayed (true), missed (false) or not marked (null).
  PrayerLog mark(DateTime d, Prayer p, bool? prayed) {
    final k = dayKey(d), one = _one(d, p);
    final day = {...?days[k]};
    if (prayed == null) {
      day.remove(p);
    } else {
      day[p] = prayed;
    }
    final all = {...days};
    if (day.isEmpty) {
      all.remove(k);
    } else {
      all[k] = day;
    }
    return _with(days: all, madeUpOn: {...madeUpOn}..remove(one), notAnswered: {...notAnswered}..remove(one), masjid: prayed == true ? null : ({...masjid}..remove(one)));
  }

  /// A prayed one was at a masjid, or not.
  PrayerLog markMasjid(DateTime d, Prayer p, bool there) => on(d, p) != true ? this : _with(masjid: there ? {...masjid, _one(d, p)} : ({...masjid}..remove(_one(d, p))));

  PrayerLog markMulk(DateTime d, bool done) => _with(mulk: done ? {...mulk, dayKey(d)} : ({...mulk}..remove(dayKey(d))));

  /// The missed prayer of that day has been prayed since.
  PrayerLog makeUpOn(DateTime d, Prayer p) => on(d, p) != false ? this : _with(madeUpOn: {...madeUpOn, _one(d, p)});

  /// Closes the days before [day]: with [count], prayers nobody answered go into the qaza bank, once. The first time
  /// nothing is counted, and after a long silence only the last two weeks are.
  PrayerLog closeDays(DateTime day, {required bool count}) {
    final to = DateTime(day.year, day.month, day.day);
    final from = closedTo == null ? null : DateTime.tryParse(closedTo!);
    if (closedTo == dayKey(to)) return this;
    // a day back is the hours before Fajr; more than that, the phone's clock was wrong once
    if (from != null && from.isAfter(to) && from.difference(to).inDays < 3) return this;
    var log = this;
    if (count && from != null && from.isBefore(to)) {
      final oldest = DateTime(to.year, to.month, to.day - 14);
      for (var d = from.isBefore(oldest) ? oldest : from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
        for (final p in Prayer.values.where((p) => p.isPrayer && log.on(d, p) == null)) {
          final next = log.mark(d, p, false);
          log = next._with(notAnswered: {...next.notAnswered, _one(d, p)});
        }
      }
    }
    return log._with(closedTo: dayKey(to));
  }

  /// The missed prayers still to make up, by day, the newest day first.
  List<(DateTime, List<Prayer>)> get bank {
    final out = <(DateTime, List<Prayer>)>[];
    for (final k in days.keys.toList()..sort((a, b) => b.compareTo(a))) {
      final d = DateTime.tryParse(k);
      if (d == null) continue;
      final day = DateTime(d.year, d.month, d.day);
      final missed = [for (final p in Prayer.values) if (p.isPrayer && days[k]![p] == false && !isMadeUp(day, p)) p];
      if (missed.isNotEmpty) out.add((day, missed));
    }
    return out;
  }

  /// Still to make up for [p].
  int owed(Prayer p) => (pastOwed[p] ?? 0) + days.entries.where((e) => e.value[p] == false && !madeUpOn.contains('${e.key}:${p.name}')).length;
  int get owedTotal => Prayer.values.where((p) => p.isPrayer).fold(0, (n, p) => n + owed(p));

  /// Makes up [n] of [p]: those without a date (they are the oldest) first, then the oldest days.
  PrayerLog makeUp(Prayer p, [int n = 1]) {
    final past = (pastOwed[p] ?? 0).clamp(0, n);
    final dated = [for (final (d, l) in bank.reversed) if (l.contains(p)) _one(d, p)].take(n - past);
    return _with(pastOwed: {...pastOwed, p: (pastOwed[p] ?? 0) - past}, madeUpOn: {...madeUpOn, ...dated});
  }

  PrayerLog addPast(Prayer p, int n) => _with(pastOwed: {...pastOwed, p: ((pastOwed[p] ?? 0) + n).clamp(0, 1 << 30)});

  /// Days in a row, up to [today], with every one of the five prayers marked prayed (today counts once complete).
  int streak(DateTime today) {
    bool full(DateTime d) => Prayer.values.where((p) => p.isPrayer).every((p) => on(d, p) == true);
    var d = DateTime(today.year, today.month, today.day);
    if (!full(d)) d = DateTime(d.year, d.month, d.day - 1);
    var n = 0;
    while (full(d)) {
      n++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return n;
  }

  /// 1 = prayed, 0 = missed, 2 = missed because not answered, 3 = missed and made up since, 4 = prayed at a masjid.
  String encode() => jsonEncode({
    for (final e in days.entries)
      e.key: {for (final x in e.value.entries) x.key.name: x.value ? (masjid.contains('${e.key}:${x.key.name}') ? 4 : 1) : (madeUpOn.contains('${e.key}:${x.key.name}') ? 3 : (notAnswered.contains('${e.key}:${x.key.name}') ? 2 : 0))},
    '_past': {for (final e in pastOwed.entries) e.key.name: e.value},
    '_mulk': (mulk.toList()..sort()).reversed.take(400).toList(),
    '_closed': ?closedTo,
  });

  static PrayerLog decode(String? raw) {
    if (raw == null || raw.isEmpty) return const PrayerLog();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final days = <String, Map<Prayer, bool>>{}, made = <String>{}, silent = <String>{}, there = <String>{};
      for (final e in j.entries) {
        if (e.key.startsWith('_') || e.value is! Map) continue;
        final marks = _byPrayer(e.value, (v) => v is num ? v.toInt() : null);
        days[e.key] = {for (final m in marks.entries) m.key: m.value == 1 || m.value == 4};
        for (final m in marks.entries) {
          if (m.value == 3) made.add('${e.key}:${m.key.name}');
          if (m.value == 4) there.add('${e.key}:${m.key.name}');
          if (m.value == 2) silent.add('${e.key}:${m.key.name}');
        }
      }
      int? count(Object? v) => v is num && v >= 0 ? v.toInt() : null;
      var log = PrayerLog(
        days: days,
        pastOwed: _byPrayer(j['_past'], count),
        madeUpOn: made,
        notAnswered: silent,
        masjid: there,
        mulk: {for (final d in (j['_mulk'] as List?) ?? const []) '$d'},
        closedTo: j['_closed'] as String?,
      );
      // logs from before version 1.6 only counted what was made up
      for (final m in _byPrayer(j['_made'], count).entries) {
        log = log.makeUp(m.key, m.value);
      }
      return log;
    } catch (_) {
      return const PrayerLog();
    }
  }
}

/// Where the sun stands seen from [lat], [lng] at [at]: degrees clockwise from true north, and its height over the
/// horizon (negative at night). The low-precision formulas of the Astronomical Almanac, good to about a tenth of a
/// degree: a way to check the compass, or to find the Qibla without one.
({double azimuth, double altitude}) sunPosition(double lat, double lng, DateTime at) {
  const r = math.pi / 180;
  final n = at.toUtc().millisecondsSinceEpoch / 86400000 - 10957.5; // days since J2000
  final l = 280.460 + .9856474 * n, g = (357.528 + .9856003 * n) * r;
  final lam = (l + 1.915 * math.sin(g) + .020 * math.sin(2 * g)) * r, eps = (23.439 - .0000004 * n) * r;
  final ra = math.atan2(math.cos(eps) * math.sin(lam), math.cos(lam)), dec = math.asin(math.sin(eps) * math.sin(lam));
  final hour = (280.46061837 + 360.98564736629 * n + lng) * r - ra;
  final alt = math.asin(math.sin(lat * r) * math.sin(dec) + math.cos(lat * r) * math.cos(dec) * math.cos(hour));
  final az = math.atan2(-math.sin(hour), math.tan(dec) * math.cos(lat * r) - math.sin(lat * r) * math.cos(hour));
  return (azimuth: (az / r + 360) % 360, altitude: alt / r);
}

/// Kilometres to the Kaaba along the shortest way.
int kaabaDistance(double lat, double lng) {
  const r = math.pi / 180, kLat = 21.4225 * r, kLng = 39.8262 * r;
  final a = lat * r, x = math.sin(a) * math.sin(kLat) + math.cos(a) * math.cos(kLat) * math.cos(lng * r - kLng);
  return (6371 * math.acos(x.clamp(-1, 1))).round();
}
