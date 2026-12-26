import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../presentation/quran_style.dart';
import 'night.dart';
import 'prayer.dart';
import 'prayer_ui.dart';

/// The day as light: dark before Fajr, a first glow at sunrise, full light at noon, fading to sunset and night. The
/// sun (by night a moon) stands where the day is now, and the five prayers are marked on its way.
class DayArc extends StatelessWidget {
  const DayArc({super.key, required this.day, required this.now, this.mark, this.height = 176, this.urdu = false, this.words = true});
  final PrayerDay day;
  final DateTime now;

  /// The prayer to point out: the one whose time it is, or else the next.
  final Prayer? mark;
  final double height;

  /// With the names and the times of sunrise and sunset; without them it is low and quiet.
  final bool words;

  /// In Urdu, and running from right to left.
  final bool urdu;

  @override
  Widget build(BuildContext context) {
    final labels = {for (final p in Prayer.values) p: urdu ? p.urdu : (p.isPrayer ? p.shownOn(now) : p.english)};
    final edges = [
      for (final (p, name) in [(Prayer.sunrise, urdu ? 'طلوع' : 'Sunrise'), (Prayer.maghrib, urdu ? 'غروب' : 'Sunset')]) (name, urdu ? urduClock(day.times[p]!) : hm(context, day.times[p]!)),
    ];
    final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);
    Widget at(double shown) => CustomPaint(painter: _ArcPainter(day, now, mark, labels, edges, scale, shown, urdu, words));
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: RepaintBoundary(
          // the sun rises to its place when the page opens
          child: MediaQuery.disableAnimationsOf(context) ? at(1) : TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 1400), curve: Curves.easeOutCubic, builder: (_, v, _) => at(v)),
        ),
      ),
    );
  }
}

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
  _ArcPainter(this.day, this.now, this.mark, this.labels, this.edges, this.scale, this.shown, this.urdu, this.words);
  final PrayerDay day;
  final DateTime now;
  final Prayer? mark;
  final Map<Prayer, String> labels;

  /// Sunrise and sunset: the word and the time.
  final List<(String, String)> edges;
  final TextScaler scale;
  final bool urdu, words;

  /// 0 to 1 while the picture opens.
  final double shown;

  static const _light = [Color(0xFF6E7C95), Color(0xFFE9A860), Color(0xFFFFD27A), Color(0xFFFFE08F), Color(0xFFFFE9A8), Color(0xFFFFDC86), Color(0xFFF7B463), Color(0xFFEE8A5A), Color(0xFF6E7C95)];
  static const _stops = [.08, _rise, .27, .37, .47, .57, .67, _set, .9];
  static const _stars = [(.03, .14), (.07, .42), (.12, .22), (.16, .08), (.30, .12), (.62, .06), (.82, .10), (.86, .34), (.91, .18), (.95, .46), (.98, .08)];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, head = words ? scale.scale(34.0) : 12.0, horizon = size.height - (words ? scale.scale(48) : 14), up = horizon - head, small = words ? 1.0 : .62;
    Offset at(double x) {
      final h = arcHeight(x);
      return Offset(w * x, horizon - (h > 0 ? up : (words ? 24 : 9)) * h);
    }

    Path path(double a, double b) {
      final p = Path()..moveTo(at(a).dx, at(a).dy);
      for (var x = a; x < b; x += .006) {
        p.lineTo(at(x).dx, at(x).dy);
      }
      return p..lineTo(at(b).dx, at(b).dy);
    }

    final here = arcAcross(now, day) * shown, o = at(here), high = arcHeight(here), box = Offset.zero & size;
    Shader light(double alpha) => LinearGradient(colors: [for (final c in _light) c.withValues(alpha: alpha)], stops: _stops).createShader(box);
    void glow(Offset c, double r, Color color) => canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)));

    canvas.save();
    if (urdu) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    // stars, at night
    for (final (x, y) in high > 0 || !words ? const <(double, double)>[] : _stars) {
      canvas.drawCircle(Offset(w * x, horizon * y), x * 10 % 1 > .5 ? 1.4 : 1, Paint()..color = Night.soft.withValues(alpha: .7));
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
        ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0xFF000000), Color(0x1A000000)], stops: [head / size.height, horizon / size.height]).createShader(box));
      canvas.restore();
      canvas.restore();
    }

    final split = here.clamp(_rise, _set);
    fill(_rise, split, high >= 0 ? .62 : .24); // the day is over: only a memory of its light
    fill(split, _set, .1);

    canvas.drawLine(Offset(0, horizon), Offset(w, horizon), Paint()..color = Night.muted.withValues(alpha: .28));
    canvas.drawPath(
      path(0, 1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = words ? 2.6 : 2
        ..strokeCap = StrokeCap.round
        ..shader = light(1),
    );

    // the prayers and the sunrise, each in the light of its hour
    for (final p in Prayer.values) {
      final d = at(arcAcross(day.times[p]!, day));
      final color = switch (p) { Prayer.fajr || Prayer.isha => Night.muted, Prayer.sunrise || Prayer.dhuhr => Night.goldLight, Prayer.asr => const Color(0xFFF7B463), _ => Night.dusk };
      if (p != Prayer.fajr && p != Prayer.isha) glow(d, 11 * small, color.withValues(alpha: .4));
      canvas.drawCircle(d, (p == mark ? 5.5 : 4.5) * small, Paint()..color = color);
    }

    // the sun shines more the higher it stands
    if (high >= 0) {
      glow(o, (26 + 14 * high) * small, const Color(0xFFFFE7A0).withValues(alpha: .55 + .35 * high));
      canvas.drawCircle(o, 10 * small, Paint()..shader = const RadialGradient(colors: [Color(0xFFFFF6D0), Color(0xFFFFCB52)]).createShader(Rect.fromCircle(center: o, radius: 10 * small)));
    } else {
      glow(o, 24 * small, const Color(0xFF8FA6FF).withValues(alpha: .45));
      canvas.drawCircle(o, 11 * small, Paint()..color = Night.bottom);
      canvas.drawPath(Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: o, radius: 9.5 * small)), Path()..addOval(Rect.fromCircle(center: o + const Offset(5, -4) * small, radius: 8 * small))), Paint()..color = const Color(0xFFFFF1CF));
    }
    canvas.restore();

    // the words, never mirrored
    if (!words) return;
    void put(TextPainter t, double x, double y) {
      final left = urdu ? w - x - t.width : x;
      t.paint(canvas, Offset(left.clamp(0, math.max(0, w - t.width)), math.max(0, y)));
    }

    for (final p in Prayer.values.where((p) => p.isPrayer)) {
      final d = at(arcAcross(day.times[p]!, day)), on = p == mark;
      final t = _text(labels[p]!, on ? Night.goldLight : Night.soft, 13, on ? FontWeight.w700 : FontWeight.w500);
      // clear of the sun when it stands here
      final sun = (o - d).distance < 26 ? 8.0 : 0.0;
      final (double x, double y) = switch (p) {
        Prayer.fajr || Prayer.isha => (d.dx - t.width / 2, d.dy + 8 + sun / 2),
        Prayer.dhuhr => (d.dx - t.width / 2, d.dy - t.height - 8 - sun),
        _ => (d.dx + 10 + sun, d.dy - t.height - (p == Prayer.maghrib ? 5 : -2)),
      };
      put(t, x, y);
    }
    for (final (i, (name, time)) in edges.indexed) {
      final a = _text(name, Night.muted, 12, FontWeight.w500), b = _text(time, Night.text, 13, FontWeight.w600), x = at(i == 0 ? _rise : _set).dx;
      final wide = math.max(a.width, b.width), left = i == 0 ? x - 6 : x + 6 - wide;
      put(a, left + (wide - a.width) / 2, horizon + 7);
      put(b, left + (wide - b.width) / 2, horizon + 7 + a.height + (urdu ? 3 : 0));
    }
  }

  TextPainter _text(String s, Color c, double size, FontWeight weight) => TextPainter(
    text: TextSpan(text: s, style: urdu ? urduText(size - 2, color: c, weight: weight).copyWith(height: 1.5) : prayerText(size, c, weight: weight)),
    textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
    textScaler: scale,
    maxLines: 1,
  )..layout();

  @override
  bool shouldRepaint(_ArcPainter o) => o.now != now || o.shown != shown || o.mark != mark || o.urdu != urdu || o.words != words || o.scale != scale || o.day.date != day.date || o.day.times[Prayer.fajr] != day.times[Prayer.fajr] || o.labels.toString() != labels.toString() || o.edges.toString() != edges.toString();
}
