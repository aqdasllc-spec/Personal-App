import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/quran/prayer/dhikr.dart';
import 'package:auraaq/features/quran/prayer/islamic.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';

import 'dart:io';

void main() {
  const lahore = PrayerSettings(lat: 31.5204, lng: 74.3587);
  final now = DateTime(2026, 11, 11, 3); // a Wednesday

  test('twice between sunrise and Dhuhr, once between Dhuhr and Asr, none later', () {
    for (var d = 0; d < 365; d++) {
      final day = DateTime(2026, 11, 11 + d), t = prayerDay(lahore, day).times, at = dhikrTimes(lahore, day);
      expect(at.length, 3);
      expect(at[0].isAfter(t[Prayer.sunrise]!) && at[1].isAfter(at[0].add(const Duration(minutes: 60))) && at[1].isBefore(t[Prayer.dhuhr]!), isTrue);
      expect(at[2].isAfter(t[Prayer.dhuhr]!.add(const Duration(minutes: 60))) && at[2].isBefore(t[Prayer.asr]!), isTrue);
    }
  });

  test('the phone gets the coming times and the words, a different one each time', () {
    final p = jsonDecode(dhikrPlan(lahore, const IslamicSettings(), now)) as Map<String, dynamic>;
    final at = (p['at'] as List).cast<List>();
    expect(at.length, 63);
    expect((p['words'] as List).length, dhikrWords.length);
    for (var i = 1; i < at.length; i++) {
      expect(at[i][0] as int, greaterThan(at[i - 1][0] as int));
      expect(at[i][1], isNot(at[i - 1][1]));
    }
    expect({for (final x in at) x[1]}.length, dhikrWords.length);
    for (final w in dhikrWords) {
      expect(File('android/app/src/main/res/raw/${w.sound}.ogg').existsSync(), isTrue, reason: w.sound);
    }
  });

  test('none when switched off, without a place, in a meeting or on a journey', () {
    expect(dhikrPlan(lahore, const IslamicSettings(dhikr: false), now), '{}');
    expect(dhikrPlan(const PrayerSettings(), const IslamicSettings(), now), '{}');
    final until = DateTime(2026, 11, 13);
    final at = ((jsonDecode(dhikrPlan(lahore, const IslamicSettings(), now, shortUntil: until)) as Map)['at'] as List).cast<List>();
    expect(at.first[0] as int, greaterThan(until.millisecondsSinceEpoch));
  });

  test('the choice survives saving, and is on for settings from before', () {
    final s = IslamicSettings.decode(const IslamicSettings(dhikr: false, dhikrEars: true).encode());
    expect((s.dhikr, s.dhikrEars), (false, true));
    expect(IslamicSettings.decode('{"ask":true}').dhikr, isTrue);
  });
}
