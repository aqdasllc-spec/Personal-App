import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../presentation/quran_style.dart';
import 'prayer.dart';
import 'prayer_ui.dart';

/// The day as light: dark before Fajr, a first glow at sunrise, full light at noon, fading to sunset and night. The
/// sun (by night a moon) stands where the day is now, and the five prayers are marked on its way.
class DayArc extends StatelessWidget {
  const DayArc({super.key, required this.day, required this.now, this.mark});
  final PrayerDay day;
  final DateTime now;

  /// The prayer to point out: the one whose time it is, or else the next.
  final Prayer? mark;

  @override
  Widget build(BuildContext context) {
    final labels = {for (final p in Prayer.values) p: p.isPrayer ? p.shownOn(now) : hm(context, day.times[p]!)};
    final sunset = hm(context, day.times[Prayer.maghrib]!), scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    final colors = AppColorsKey.of();
    Widget at(double shown) => CustomPaint(painter: _ArcPainter(day, now, mark, colors, labels, sunset, scale, shown));
    return ExcludeSemantics(
      child: SizedBox(
        height: 222,
        width: double.infinity,
        child: RepaintBoundary(
          // the sun rises to its place when the page opens
          child: MediaQuery.disableAnimationsOf(context) ? at(1) : TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 1400), curve: Curves.easeOutCubic, builder: (_, v, _) => at(v)),
        ),
      ),
    );
  }
}

/// The colours the arc is drawn with (part of deciding whether to draw again).
class AppColorsKey {
  const AppColorsKey(this.line, this.glow, this.dot, this.under);
  factory AppColorsKey.of() => AppColorsKey(QuranColors.creamMuted, QuranColors.goldLight, QuranColors.cream, QuranColors.velvetDeep);
  final Color line, glow, dot, under;
  @override
  bool operator ==(Object other) => other is AppColorsKey && other.line == line && other.glow == glow && other.dot == dot && other.under == under;
  @override
  int get hashCode => Object.hash(line, glow, dot, under);
}

/// Room above the arc for the sun at noon and its light.
const _head = 60.0;

const _rise = .18, _set = .76;

/// How far across the picture [t] is, 0 to 1. The day gets most of the room; the night is folded up at both ends.
double arcAcross(DateTime t, PrayerDay day) {
  double m(DateTime x) => x.difference(day.date).inSeconds / 60;
  final now = m(t);
  final marks = [(0.0, 0.0), (m(day.times[Prayer.fajr]!), .08), (m(day.times[Prayer.sunrise]!), _rise), (m(day.times[Prayer.maghrib]!), _set), (m(day.times[Prayer.isha]!), .9), (1440.0, 1.0)];
  for (var i = 1; i < marks.length; i++) {
    final (a, x) = marks[i - 1];
    final (b, y) = marks[i];
    if (now <= b && b > a) return (x + (y - x) * (now - a) / (b - a)).clamp(0, 1);
  }
  return 1;
}

/// The height there: 1 at midday, 0 at sunrise and sunset, down to -1 in the night.
double arcHeight(double x) {
  if (x < _rise) return -math.sin(math.pi / 2 * (_rise - x) / _rise);
  if (x > _set) return -math.sin(math.pi / 2 * (x - _set) / (1 - _set));
  return math.sin(math.pi * (x - _rise) / (_set - _rise));
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.day, this.now, this.mark, this.k, this.labels, this.sunset, this.scale, this.shown);
  final PrayerDay day;
  final DateTime now;
  final Prayer? mark;
  final AppColorsKey k;
  final Map<Prayer, String> labels;
  final String sunset;
  final TextScaler scale;

  /// 0 to 1 while the picture opens.
  final double shown;

  static const _light = [Color(0xFF6A4C93), Color(0xFFE8793F), Color(0xFFF9B94E), Color(0xFFFFDF7E), Color(0xFFFFF4B8), Color(0xFFFFDF7E), Color(0xFFF9B04A), Color(0xFFE5622F), Color(0xFF5F3E85)];
  static const _stops = [.08, _rise, .27, .37, .47, .57, .67, _set, .9];
  static const _stars = [(.03, .14), (.07, .42), (.12, .22), (.16, .08), (.82, .10), (.86, .34), (.91, .18), (.95, .46), (.98, .08)];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, horizon = size.height - 64, up = horizon - _head;
    Offset at(double x) {
      final h = arcHeight(x);
      return Offset(w * x, horizon - (h > 0 ? up : 26) * h);
    }

    Path path(double a, double b) {
      final p = Path()..moveTo(at(a).dx, at(a).dy);
      for (var x = a; x < b; x += .006) {
        p.lineTo(at(x).dx, at(x).dy);
      }
      return p..lineTo(at(b).dx, at(b).dy);
    }

    final target = arcAcross(now, day), here = target * shown, o = at(here), high = arcHeight(here);
    final box = Offset.zero & size;
    Shader light(double alpha) => LinearGradient(colors: [for (final c in _light) c.withValues(alpha: alpha)], stops: _stops).createShader(box);

    // stars, fainter while the sun is up
    for (final (x, y) in _stars) {
      canvas.drawCircle(Offset(w * x, horizon * y), x * 10 % 1 > .5 ? 1.4 : 1, Paint()..color = k.dot.withValues(alpha: high > 0 ? .28 : .8));
    }

    // the light of the day under the arc: clear up to now, faint for what is still to come
    final hill = path(_rise, _set)..close();
    void fill(double from, double to, double alpha) {
      if (to <= from) return;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(w * from, 0, w * to, horizon));
      canvas.saveLayer(box, Paint());
      canvas.drawPath(hill, Paint()..shader = light(alpha));
      canvas.drawRect(box, Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0xFF000000), Color(0x73000000)], stops: [_head / size.height, horizon / size.height]).createShader(box));
      canvas.restore();
      canvas.restore();
    }

    final split = here.clamp(_rise, _set);
    fill(_rise, split, .95);
    fill(split, _set, .34);

    canvas.drawLine(Offset(0, horizon), Offset(w, horizon), Paint()..color = k.line.withValues(alpha: .35));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path(0, 1), line..color = k.line.withValues(alpha: .4));
    canvas.drawPath(path(_rise, _set), line
      ..strokeWidth = 2.5
      ..color = const Color(0xFFFFFFFF)
      ..shader = light(1));

    // the sun shines more the higher it stands
    if (high >= 0) {
      final r = 32 + 26 * high;
      canvas.drawCircle(o, r, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFF3C4).withValues(alpha: .55 + .35 * high), const Color(0x00FFD27A)]).createShader(Rect.fromCircle(center: o, radius: r)));
      final ray = Paint()
        ..color = const Color(0xFFFFE9A8).withValues(alpha: .35 + .6 * high)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 12; i++) {
        final a = Offset.fromDirection(i * math.pi / 6 + shown * .6);
        canvas.drawLine(o + a * 15, o + a * (18 + 6 * high), ray);
      }
    } else {
      canvas.drawCircle(o, 26, Paint()..shader = RadialGradient(colors: [k.dot.withValues(alpha: .35), k.dot.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: o, radius: 26)));
    }

    // the prayers, and when the sun rises and sets
    for (final p in Prayer.values.where((p) => p.isPrayer)) {
      final x = arcAcross(day.times[p]!, day), d = at(x), on = p == mark;
      canvas.drawCircle(d, on ? 7 : 5, Paint()..color = k.under);
      canvas.drawCircle(d, on ? 6 : 4, Paint()..color = on ? k.glow : k.dot);
      if (on) {
        canvas.drawCircle(d, 9.5, Paint()
          ..color = k.glow
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6);
      }
      final t = _text(labels[p]!, on ? k.glow : k.dot, on ? 13 : 12, on ? FontWeight.w700 : FontWeight.w500);
      // out of the light, and clear of the sun when it stands here
      final sun = (o - d).distance < 26 ? 14 : 0;
      final Offset to = switch (p) {
        Prayer.fajr || Prayer.isha => Offset(d.dx - t.width / 2, d.dy + 11 + sun / 2),
        Prayer.dhuhr => Offset(d.dx - t.width / 2, d.dy - t.height - 11 - sun),
        _ => Offset(d.dx + 9 + sun, d.dy - t.height - 2),
      };
      t.paint(canvas, Offset(to.dx.clamp(4, math.max(4, w - t.width - 4)), math.max(0, to.dy)));
    }
    final a = _text(labels[Prayer.sunrise]!, k.line, 11, FontWeight.w500), b = _text(sunset, k.line, 11, FontWeight.w500);
    double clear(double x) => (o - at(x)).distance < 34 ? 18 : 6;
    a.paint(canvas, Offset(w * _rise + clear(_rise), horizon + 6));
    b.paint(canvas, Offset(w * _set - b.width - clear(_set), horizon + 6));

    if (high >= 0) {
      canvas.drawCircle(o, 11, Paint()..shader = const RadialGradient(colors: [Color(0xFFFFFDF2), Color(0xFFFFD45E)]).createShader(Rect.fromCircle(center: o, radius: 11)));
    } else {
      final moon = Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: o, radius: 10)), Path()..addOval(Rect.fromCircle(center: o + const Offset(5, -4), radius: 8.5)));
      canvas.drawCircle(o, 12, Paint()..color = k.under);
      canvas.drawPath(moon, Paint()..color = k.dot);
    }
  }

  TextPainter _text(String s, Color c, double size, FontWeight weight) => TextPainter(text: TextSpan(text: s, style: TextStyle(fontFamily: 'Inter', color: c, fontSize: size, fontWeight: weight)), textDirection: TextDirection.ltr, textScaler: scale, maxLines: 1)..layout();

  @override
  bool shouldRepaint(_ArcPainter o) => o.now != now || o.shown != shown || o.mark != mark || o.k != k || o.scale != scale || o.sunset != sunset || o.day.date != day.date || o.day.times[Prayer.fajr] != day.times[Prayer.fajr] || o.labels.toString() != labels.toString();
}
