import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../presentation/quran_style.dart';
import 'prayer.dart';

/// The whole day as one line: the sun's way over the horizon and under it, the five prayers as dots on it, and where
/// the day is now (a sun by day, a moon by night).
class DayArc extends StatelessWidget {
  const DayArc({super.key, required this.day, required this.now, this.next});
  final PrayerDay day;
  final DateTime now;
  final Prayer? next;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(height: 104, child: CustomPaint(painter: _ArcPainter(day, now, next, AppColorsKey.of()))),
  );
}

/// The colours the arc is drawn with (part of deciding whether to draw again).
class AppColorsKey {
  const AppColorsKey(this.line, this.glow, this.dot, this.under);
  factory AppColorsKey.of() => AppColorsKey(QuranColors.creamMuted, QuranColors.gold, QuranColors.cream, QuranColors.velvetDeep);
  final Color line, glow, dot, under;
  @override
  bool operator ==(Object other) => other is AppColorsKey && other.line == line && other.glow == glow && other.dot == dot && other.under == under;
  @override
  int get hashCode => Object.hash(line, glow, dot, under);
}

double _minute(DateTime t) => t.hour * 60 + t.minute + t.second / 60;

/// The height on the arc at [minute] of the day: 1 at midday, 0 at sunrise and sunset, about -.45 at midnight.
double arcHeight(double minute, double sunrise, double sunset) {
  final light = (sunset - sunrise + 1440) % 1440, since = (minute - sunrise + 1440) % 1440;
  return since <= light ? math.sin(math.pi * since / light) : -.45 * math.sin(math.pi * (since - light) / (1440 - light));
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.day, this.now, this.next, this.k);
  final PrayerDay day;
  final DateTime now;
  final Prayer? next;
  final AppColorsKey k;

  @override
  void paint(Canvas canvas, Size size) {
    final rise = _minute(day.times[Prayer.sunrise]!), set = _minute(day.times[Prayer.maghrib]!);
    final horizon = size.height * .66, up = horizon - 14;
    Offset at(double m) => Offset(8 + (size.width - 16) * m / 1440, horizon - up * arcHeight(m, rise, set));
    final t = _minute(now);
    Path path(double a, double b) {
      final p = Path()..moveTo(at(a).dx, at(a).dy);
      for (var m = a; m < b; m += 8) {
        p.lineTo(at(m).dx, at(m).dy);
      }
      return p..lineTo(at(b).dx, at(b).dy);
    }

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, horizon), Offset(size.width, horizon), Paint()..color = k.line.withValues(alpha: .28));
    canvas.drawPath(path(0, 1440), line..color = k.line.withValues(alpha: .35));
    canvas.drawPath(path(0, t), line..color = k.glow);
    for (final p in Prayer.values.where((p) => p.isPrayer)) {
      final o = at(_minute(day.times[p]!));
      canvas.drawCircle(o, p == next ? 6 : 4.5, Paint()..color = k.under);
      canvas.drawCircle(o, p == next ? 6 : 4, Paint()
        ..color = p == next ? k.glow : k.dot
        ..style = p == next ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = 2);
    }
    final here = at(t), sun = arcHeight(t, rise, set) >= 0;
    canvas.drawCircle(here, 20, Paint()..shader = RadialGradient(colors: [k.glow.withValues(alpha: .5), k.glow.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: here, radius: 20)));
    if (sun) {
      canvas.drawCircle(here, 8, Paint()..color = k.glow);
    } else {
      final moon = Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: here, radius: 8)), Path()..addOval(Rect.fromCircle(center: here + const Offset(4, -3), radius: 7)));
      canvas.drawCircle(here, 10, Paint()..color = k.under);
      canvas.drawPath(moon, Paint()..color = k.dot);
    }
  }

  @override
  bool shouldRepaint(_ArcPainter o) => o.now != now || o.day.date != day.date || o.next != next || o.k != k || o.day.times[Prayer.fajr] != day.times[Prayer.fajr];
}
