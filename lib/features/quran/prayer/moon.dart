import 'dart:math' as math;

import 'prayer.dart' show hijriDate;

/// The moon, worked out on the phone: its phase at any moment, the new moons, and whether the young crescent can be
/// seen from a place. The positions are the main terms of J. Meeus, Astronomical Algorithms, chapters 25 and 47.

const _r = math.pi / 180;
double _norm(double d) => (d % 360 + 360) % 360;

/// Julian centuries since J2000. The seventy seconds between clock and dynamical time do not show here.
double _century(DateTime at) => (at.toUtc().millisecondsSinceEpoch / 86400000 - 10957.5) / 36525;

double _sunLongitude(double t) {
  final m = (357.52911 + 35999.05029 * t) * _r;
  final c = (1.914602 - .004817 * t) * math.sin(m) + .019993 * math.sin(2 * m) + .000289 * math.sin(3 * m);
  return _norm(280.46646 + 36000.76983 * t + c - .00569);
}

// multiples of D, M, M', F; then the size in millionths of a degree (longitude), or metres (distance)
const _lon = [
  (0, 0, 1, 0, 6288774), (2, 0, -1, 0, 1274027), (2, 0, 0, 0, 658314), (0, 0, 2, 0, 213618), (0, 1, 0, 0, -185116), (0, 0, 0, 2, -114332), //
  (2, 0, -2, 0, 58793), (2, -1, -1, 0, 57066), (2, 0, 1, 0, 53322), (2, -1, 0, 0, 45758), (0, 1, -1, 0, -40923), (1, 0, 0, 0, -34720), //
  (0, 1, 1, 0, -30383), (2, 0, 0, -2, 15327), (0, 0, 1, 2, -12528), (0, 0, 1, -2, 10980), (4, 0, -1, 0, 10675), (0, 0, 3, 0, 10034), //
  (4, 0, -2, 0, 8548), (2, 1, -1, 0, -7888), (2, 1, 0, 0, -6766), (1, 0, -1, 0, -5163), (1, 1, 0, 0, 4987), (2, -1, 1, 0, 4036), //
  (2, 0, 2, 0, 3994), (4, 0, 0, 0, 3861), (2, 0, -3, 0, 3665),
];
const _lat = [
  (0, 0, 0, 1, 5128122), (0, 0, 1, 1, 280602), (0, 0, 1, -1, 277693), (2, 0, 0, -1, 173237), (2, 0, -1, 1, 55413), (2, 0, -1, -1, 46271), //
  (2, 0, 0, 1, 32573), (0, 0, 2, 1, 17198), (2, 0, 1, -1, 9266), (0, 0, 2, -1, 8822), (2, -1, 0, -1, 8216), (2, 0, -2, -1, 4324), (2, 0, 1, 1, 4200),
];
const _far = [
  (0, 0, 1, 0, -20905355), (2, 0, -1, 0, -3699111), (2, 0, 0, 0, -2955968), (0, 0, 2, 0, -569925), (0, 1, 0, 0, 48888), (2, 0, -2, 0, 246158), //
  (2, -1, -1, 0, -152138), (2, 0, 1, 0, -170733), (2, -1, 0, 0, -204586), (0, 1, -1, 0, -129620), (1, 0, 0, 0, 108743), (0, 1, 1, 0, 104755), (0, 0, 1, -2, 79661),
];

/// Longitude and latitude in degrees, distance in kilometres, from the centre of the earth.
({double lon, double lat, double km}) _moon(double t) {
  final d = 297.8501921 + 445267.1114034 * t - .0018819 * t * t, m = 357.5291092 + 35999.0502909 * t;
  final m1 = 134.9633964 + 477198.8675055 * t + .0087414 * t * t, f = 93.2720950 + 483202.0175233 * t - .0036539 * t * t;
  double sum(List<(int, int, int, int, int)> terms, double Function(double) wave) {
    var s = 0.0;
    for (final (a, b, c, e, size) in terms) {
      s += size * wave((a * d + b * m + c * m1 + e * f) * _r);
    }
    return s;
  }

  return (lon: _norm(218.3164477 + 481267.88123421 * t - .0015786 * t * t + sum(_lon, math.sin) / 1e6), lat: sum(_lat, math.sin) / 1e6, km: 385000.56 + sum(_far, math.cos) / 1000);
}

/// How far the moon has gone round from the new moon, in degrees: 0 new, 90 first quarter, 180 full, 270 last quarter.
double moonAge(DateTime at) {
  final t = _century(at);
  return _norm(_moon(t).lon - _sunLongitude(t));
}

/// The part of the disc that is lit, 0 to 1.
double moonLit(double age) => (1 - math.cos(age * _r)) / 2;

String moonName(double age) => switch (_norm(age)) {
  < 6 || >= 354 => 'New moon',
  < 84 => 'Waxing crescent',
  < 96 => 'First quarter',
  < 174 => 'Waxing gibbous',
  < 186 => 'Full moon',
  < 264 => 'Waning gibbous',
  < 276 => 'Last quarter',
  _ => 'Waning crescent',
};

/// The next moment after [from] when the moon stands at [age] (0 = new, 180 = full).
DateTime nextMoon(DateTime from, double age) {
  const perDay = 360 / 29.530589;
  var at = from.add(Duration(minutes: (_norm(age - moonAge(from)) / perDay * 1440).round()));
  for (var i = 0; i < 6; i++) {
    final off = _norm(age - moonAge(at) + 180) - 180;
    at = at.add(Duration(seconds: (off / perDay * 86400).round()));
  }
  return at.isAfter(from) ? at : nextMoon(from.add(const Duration(days: 2)), age);
}

/// Height over the horizon seen from the centre of the earth, in degrees.
double _height(double lon, double lat, double place, double east, double t) {
  final eps = (23.439291 - .0130042 * t) * _r, l = lon * _r, b = lat * _r;
  final dec = math.asin(math.sin(b) * math.cos(eps) + math.cos(b) * math.sin(eps) * math.sin(l));
  final ra = math.atan2(math.sin(l) * math.cos(eps) - math.tan(b) * math.sin(eps), math.cos(l));
  final hour = (280.46061837 + 360.98564736629 * 36525 * t + east) * _r - ra, p = place * _r;
  return math.asin(math.sin(p) * math.sin(dec) + math.cos(p) * math.cos(dec) * math.cos(hour)) / _r;
}

/// Where a body at ecliptic [lon] and [lat] stands over a place: its height in degrees, and how far it is past its highest
/// point in degrees of the day's turning (negative before, in the east).
({double alt, double hour}) _over(double lon, double lat, double place, double east, double t) {
  final eps = (23.439291 - .0130042 * t) * _r, l = lon * _r, b = lat * _r;
  final ra = math.atan2(math.sin(l) * math.cos(eps) - math.tan(b) * math.sin(eps), math.cos(l));
  final hour = _norm(280.46061837 + 360.98564736629 * 36525 * t + east - ra / _r + 180) - 180;
  return (alt: _height(lon, lat, place, east, t), hour: hour);
}

/// The sun over a place, with the lift the air gives it near the horizon.
({double alt, double hour}) sunOver(DateTime at, double lat, double lng) {
  final t = _century(at), s = _over(_sunLongitude(t), 0, lat, lng, t);
  return (alt: s.alt + (s.alt > -2 ? .5 : 0), hour: s.hour);
}

/// The moon over a place.
({double alt, double hour}) moonOver(DateTime at, double lat, double lng) {
  final t = _century(at), m = _moon(t);
  return _over(m.lon, m.lat, lat, lng, t);
}

/// Whether the crescent can be seen with the eye.
enum Crescent {
  easy('Easy to see', 'if the sky is clear'),
  maybe('Hard to see', 'only in a very clear sky'),
  aid('With a telescope', 'too thin for the eye alone'),
  no('Cannot be seen', 'too close to the sun');

  const Crescent(this.title, this.why);
  final String title, why;
}

class CrescentEvening {
  const CrescentEvening({required this.seen, required this.sunset, this.moonset, required this.height});
  final Crescent seen;
  final DateTime sunset;

  /// Null when the moon sets before the sun.
  final DateTime? moonset;

  /// Of the moon at sunset, in degrees, as it looks from the place.
  final double height;
  int get minutes => moonset == null ? 0 : moonset!.difference(sunset).inMinutes;
}

/// The young crescent on the evening of [date] seen from a place; null where the sun does not set that day. After
/// B. D. Yallop, NAO Technical Note 69: the height over the sun against the width of the crescent.
CrescentEvening? crescentOn(DateTime date, double lat, double lng) {
  double sun(DateTime at) {
    final t = _century(at);
    return _height(_sunLongitude(t), 0, lat, lng, t);
  }

  double moon(DateTime at) {
    final t = _century(at), m = _moon(t);
    return _height(m.lon, m.lat, lat, lng, t);
  }

  double parallax(DateTime at) => math.asin(6378.14 / _moon(_century(at)).km) / _r;
  // the moment between two others when a falling height passes a line
  DateTime cross(DateTime a, DateTime b, double Function(DateTime) over) {
    for (var i = 0; i < 16; i++) {
      final mid = a.add(b.difference(a) ~/ 2);
      over(mid) > 0 ? a = mid : b = mid;
    }
    return a;
  }

  final noon = DateTime.utc(date.year, date.month, date.day, 12).subtract(Duration(minutes: (lng * 4).round()));
  final night = noon.add(const Duration(hours: 12));
  double sunOver(DateTime at) => sun(at) + .8333;
  double moonOver(DateTime at) => moon(at) - (.7275 * parallax(at) - .5667);
  if (sunOver(noon) <= 0 || sunOver(night) >= 0) return null;
  final sunset = cross(noon, night, sunOver);
  final height = moon(sunset) - parallax(sunset) * math.cos(moon(sunset) * _r);
  if (moonOver(sunset) <= 0) return CrescentEvening(seen: Crescent.no, sunset: sunset.toLocal(), height: height);
  var late = sunset;
  while (moonOver(late) > 0 && late.difference(sunset).inHours < 14) {
    late = late.add(const Duration(minutes: 10));
  }
  final moonset = cross(sunset, late, moonOver);
  final best = sunset.add(moonset.difference(sunset) * 4 ~/ 9), t = _century(best), m = _moon(t);
  final over = moon(best) - sun(best);
  final apart = math.acos((math.cos(m.lat * _r) * math.cos((m.lon - _sunLongitude(t)) * _r)).clamp(-1.0, 1.0));
  final p = parallax(best), radius = .27245 * p * 60 * (1 + math.sin(moon(best) * _r) * math.sin(p * _r));
  final w = radius * (1 - math.cos(apart));
  final q = (over - (11.8371 - 6.3226 * w + .7319 * w * w - .1018 * w * w * w)) / 10;
  // before the new moon there is only the old one
  final young = moonAge(best) < 180;
  final seen = !young ? Crescent.no : (q > .216 ? Crescent.easy : (q > -.014 ? Crescent.maybe : (q > -.232 ? Crescent.aid : Crescent.no)));
  return CrescentEvening(seen: seen, sunset: sunset.toLocal(), moonset: moonset.toLocal(), height: height);
}

/// One month of the Hijri calendar as the phone counts it.
class MoonMonth {
  MoonMonth._(this.first, this.length, this.month, this.year);

  /// The month that [date] is in.
  factory MoonMonth.of(DateTime date, int offset) {
    final h = hijriDate(date, offset), first = DateTime(date.year, date.month, date.day - h.day + 1);
    var n = 29;
    if (hijriDate(DateTime(first.year, first.month, first.day + 29), offset).month == h.month) n = 30;
    return MoonMonth._(first, n, h.month, h.year);
  }

  final DateTime first;
  final int length, month, year;

  DateTime day(int n) => DateTime(first.year, first.month, first.day + n - 1);
  MoonMonth next(int offset) => MoonMonth.of(day(length + 1), offset);
  MoonMonth before(int offset) => MoonMonth.of(day(0), offset);
}
