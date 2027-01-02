import 'dart:math' as math;

import '../../quran/prayer/moon.dart' as sky show moonAge, moonOver, sunOver;
import '../../quran/prayer/prayer.dart';

/// What the sky over a place holds at a moment: the sun and the moon where they really stand, and the hour of the day as
/// the tree and the sounds know it.
class SkyScene {
  const SkyScene({required this.sun, required this.sunX, required this.noon, required this.moon, required this.moonX, required this.moonAge, required this.hour, required this.turn, this.next});

  /// Heights over the horizon in degrees; [noon] the sun's highest today.
  final double sun, noon, moon;

  /// Where they stand from side to side: 0 in the middle, -1 where the sun rises, 1 where it sets.
  final double sunX, moonX;

  /// Degrees from the new moon.
  final double moonAge;

  /// Minutes of a model day in which Fajr is always at 315, sunrise at 398, Dhuhr at 717, Asr at 897, Maghrib at 1036 and
  /// Isha at 1126, so that the morning is morning in every season and place.
  final double hour;

  /// The stars turn with the day: 0 to 1.
  final double turn;

  /// The sunrise or sunset that comes next.
  final ({bool rise, DateTime at})? next;

  bool get morning => hour < 717;
  double get night => ((-sun - 6) / 8).clamp(0, 1);

  /// Without a place set: the sky of Makkah.
  factory SkyScene.of(PrayerSettings s, DateTime now) {
    final lat = s.lat ?? 21.42, lng = s.lng ?? 39.83;
    final set = s.hasLocation ? s : PrayerSettings(lat: lat, lng: lng, method: s.method);
    final t = prayerDay(set, now).times;
    final at = [for (final p in const [Prayer.fajr, Prayer.sunrise, Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha]) t[p]!];
    final day = DateTime(now.year, now.month, now.day), m = now.difference(day).inSeconds / 60;
    final real = [0.0, for (final x in at) x.difference(day).inSeconds / 60, 1440.0];
    const model = [0.0, 315.0, 398.0, 717.0, 897.0, 1036.0, 1126.0, 1440.0];
    var hour = m;
    for (var i = 0; i + 1 < real.length; i++) {
      if (m >= real[i] && m <= real[i + 1] && real[i + 1] > real[i]) {
        hour = model[i] + (model[i + 1] - model[i]) * (m - real[i]) / (real[i + 1] - real[i]);
        break;
      }
    }
    final sun = sky.sunOver(now, lat, lng), moon = sky.moonOver(now, lat, lng), age = sky.moonAge(now);
    final half = math.max(20, at[4].difference(at[1]).inMinutes / 8); // degrees from sunrise to noon
    return SkyScene(
      sun: sun.alt,
      sunX: sun.hour / half,
      noon: sky.sunOver(at[2], lat, lng).alt,
      moon: moon.alt,
      moonX: moon.hour / 92,
      moonAge: age,
      hour: hour,
      turn: m / 1440,
      next: !s.hasLocation
          ? null
          : now.isBefore(at[1])
          ? (rise: true, at: at[1])
          : now.isBefore(at[4])
          ? (rise: false, at: at[4])
          : (rise: true, at: prayerDay(set, now.add(const Duration(days: 1))).times[Prayer.sunrise]!),
    );
  }
}
