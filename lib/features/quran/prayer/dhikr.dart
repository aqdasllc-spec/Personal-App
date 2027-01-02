import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'islamic.dart';
import 'prayer.dart';

/// Words of remembrance, with their meaning and their recording (android res/raw).
typedef DhikrWords = ({String arabic, String english, String urdu, String sound});

const dhikrWords = <DhikrWords>[
  (arabic: 'سُبْحَانَ اللّٰه', english: 'Glory be to Allah', urdu: 'اللہ پاک ہے', sound: 'dhikr_subhanallah'),
  (arabic: 'الْحَمْدُ لِلّٰهِ حَمْدًا كَثِيرًا طَيِّبًا مُبَارَكًا فِيه', english: 'All praise is for Allah: abundant, good and blessed', urdu: 'تمام تعریف اللہ کے لیے ہے: بہت زیادہ، پاکیزہ اور بابرکت', sound: 'dhikr_alhamdulillah'),
  (arabic: 'اللّٰهُ أَكْبَر', english: 'Allah is the greatest', urdu: 'اللہ سب سے بڑا ہے', sound: 'dhikr_allahuakbar'),
  (arabic: 'لَا إِلٰهَ إِلَّا اللّٰه', english: 'There is no god but Allah', urdu: 'اللہ کے سوا کوئی معبود نہیں', sound: 'dhikr_tahlil'),
  (arabic: 'أَسْتَغْفِرُ اللّٰهَ وَأَتُوبُ إِلَيْه', english: 'I ask Allah to forgive me, and turn to Him', urdu: 'میں اللہ سے بخشش مانگتا ہوں اور اس کی طرف لوٹتا ہوں', sound: 'dhikr_istighfar'),
];

/// Three times a day: twice between sunrise and Dhuhr, once between Dhuhr and Asr. Then none until the next morning.
List<DateTime> dhikrTimes(PrayerSettings p, DateTime day) {
  final t = prayerDay(p, day).times;
  final sunrise = t[Prayer.sunrise]!, dhuhr = t[Prayer.dhuhr]!, asr = t[Prayer.asr]!;
  DateTime part(DateTime a, DateTime b, double f) => a.add(Duration(minutes: (b.difference(a).inMinutes * f).round()));
  // well after the time at the masjid, which is longer on Friday
  return [part(sunrise, dhuhr, 1 / 3), part(sunrise, dhuhr, 2 / 3), part(dhuhr, asr, day.weekday == DateTime.friday ? .8 : .6)];
}

/// What the phone is told: the coming times with the words of each, changing from one to the next.
String dhikrPlan(PrayerSettings p, IslamicSettings s, DateTime now, {DateTime? shortUntil, int days = 21}) {
  if (!s.dhikr || !p.hasLocation) return '{}';
  return jsonEncode({
    'ears': s.dhikrEars,
    'at': [
      for (var d = 0; d < days; d++)
        for (final (i, at) in dhikrTimes(p, DateTime(now.year, now.month, now.day + d)).indexed)
          if (at.isAfter(now) && (shortUntil == null || !at.isBefore(shortUntil))) [at.millisecondsSinceEpoch, (DateTime.utc(at.year, at.month, at.day).millisecondsSinceEpoch ~/ 86400000 * 3 + i) % dhikrWords.length],
    ],
    'words': [for (final w in dhikrWords) {'ar': w.arabic, 'text': '${w.english} · ${w.urdu}', 'sound': w.sound}],
  });
}

/// The part that runs in the phone while the app is closed (android Dhikr.kt).
abstract class DhikrPort {
  bool get available;
  Future<void> set(String plan);

  /// Says one now. Why it cannot be heard ("quiet", "call", "masjid", "ears", "refused"), or null.
  Future<String?> tryIt();
}

class AndroidDhikr implements DhikrPort {
  static const _ch = MethodChannel('auraaq/dhikr');
  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  @override
  Future<void> set(String plan) => _ch.invokeMethod<void>('set', plan);
  @override
  Future<String?> tryIt() => _ch.invokeMethod<String>('try');
}

final dhikrPortProvider = Provider<DhikrPort>((_) => AndroidDhikr());
