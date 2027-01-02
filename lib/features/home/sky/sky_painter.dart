import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'sky_scene.dart';
import 'sky_tree.dart';

double cl(double v, [double a = 0, double b = 1]) => math.min(b, math.max(a, v));
Color mix(Color a, Color b, double t) => Color.lerp(a, b, cl(t))!;
Color fade(Color c, double a) => c.withValues(alpha: cl(a));

/// The colour at [v] on a scale of colours.
Color ramp(List<(double, Color)> k, double v) {
  var i = 0;
  while (i < k.length - 2 && v > k[i + 1].$1) {
    i++;
  }
  return mix(k[i].$2, k[i + 1].$2, (v - k[i].$1) / (k[i + 1].$1 - k[i].$1));
}

const _white = Color(0xFFFFFFFF), _ink = Color(0xFFF4F4F2), _black = Color(0xFF000000);
const _top = [(-18.0, Color(0xFF05070E)), (-9.0, Color(0xFF0C1223)), (-3.0, Color(0xFF12192C)), (1.0, Color(0xFF18243C)), (8.0, Color(0xFF1B2F4C)), (20.0, Color(0xFF1B3656)), (45.0, Color(0xFF1B3A5C))];
const _low = [(-18.0, Color(0xFF0E131E)), (-9.0, Color(0xFF201E34)), (-3.0, Color(0xFF5C3234)), (1.0, Color(0xFF8A4E2E)), (8.0, Color(0xFF74604A)), (20.0, Color(0xFF3E5C74)), (45.0, Color(0xFF365A76))];
const _sun = [(-1.0, Color(0xFFFF703A)), (6.0, Color(0xFFFFAA5C)), (18.0, Color(0xFFFFDEA0)), (45.0, Color(0xFFFFF4DC))];

final List<(double, double, double, double)> _stars = () {
  final r = math.Random(7);
  return [for (var i = 0; i < 90; i++) (r.nextDouble(), r.nextDouble(), .4 + r.nextDouble() * .75, .35 + r.nextDouble() * .65)];
}();

/// Draws the sky down to [horizon] and the land under it. With [open] going from 0 to 1 it becomes the full page: the
/// land comes up in layers and the tree on it. [time] in seconds moves birds, leaves and wind; null = all still.
void paintSky(Canvas g, Size size, {required double horizon, required SkyScene s, double open = 0, double? time, double head = 112, SkyTree? tree}) {
  final w = size.width, h = size.height, H = horizon, e = open, a = s.sun, T = time ?? 0;
  double x(double v) => w * (.5 + v * .4);
  double y(double v) => H - v * (H - 10 - head - e * 40) / math.max(40, s.noon);
  final low0 = ramp(_low, a), low = a > -12 && a < 9 ? mix(low0, s.morning ? const Color(0xFFD6788C) : const Color(0xFFE25C30), .13) : low0;
  g.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, H), [ramp(_top, a), low]));

  final n = s.night;
  if (n > 0) {
    for (final (i, (sx, sy, r, o)) in _stars.indexed) {
      final py = sy * (H - 20), twinkle = time == null ? 1.0 : .8 + .2 * math.sin(T * (.6 + o) + i);
      g.drawCircle(Offset((sx + s.turn) % 1 * w, py), r * (1 + e * .25), Paint()..color = fade(_ink, n * o * .8 * cl(1.15 - py / H) * twinkle));
    }
  }

  final at = Offset(x(s.sunX), y(a)), c = ramp(_sun, a), big = 15 + e * 7;
  if (a > -14 && a < 14) {
    // the glow along the horizon
    final o = cl(1 - (a - .5).abs() / 13) * .6, q = 1 + e * .9;
    g.save();
    g.translate(at.dx, H);
    g.scale(2.1 * q, q);
    g.drawCircle(Offset.zero, 120, Paint()..shader = ui.Gradient.radial(Offset.zero, 120, [fade(c, o), fade(c, 0)]));
    g.restore();
  }
  if (a > -3) {
    final r = 150 + e * 110;
    g.drawCircle(at, r, Paint()..shader = ui.Gradient.radial(at, r, [fade(c, .52), fade(c, .2), fade(c, .06), fade(c, 0)], const [0, .16, .45, 1]));
    g.drawOval(Rect.fromCenter(center: at, width: big * 2, height: big * 2 * (a < 4 ? .9 + .1 * cl(a / 4) : 1)), Paint()..color = mix(c, _white, .25));
  }

  if (s.moon > -3 && s.moonX.abs() < 1.5) {
    final m = Offset(x(s.moonX), y(s.moon * .78)), q = 14 + e * 6, o = cl(.25 + (-a - 2) / 8, .2) * cl((s.moon + 3) / 5);
    final lit = (1 - math.cos(s.moonAge * math.pi / 180)) / 2;
    if (n > 0) g.drawCircle(m, q * 6, Paint()..shader = ui.Gradient.radial(m, q * 6, [fade(const Color(0xFFC8D4F0), (.06 + .14 * e) * n * (.4 + .6 * lit)), const Color(0x00C8D4F0)]));
    g.save();
    g.translate(m.dx, m.dy);
    g.rotate(math.atan2(at.dy - m.dy, at.dx - m.dx)); // its bright side looks to the sun
    g.drawCircle(Offset.zero, q, Paint()..color = fade(_ink, .07 * o + .02));
    final edge = q * math.cos(s.moonAge * math.pi / 180), p = Path();
    for (var i = 0; i <= 40; i++) {
      final t = -math.pi / 2 + math.pi * i / 40, pt = Offset(q * math.cos(t), q * math.sin(t));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    for (var i = 40; i >= 0; i--) {
      final t = -math.pi / 2 + math.pi * i / 40;
      p.lineTo(edge * math.cos(t), q * math.sin(t));
    }
    g.drawPath(p..close(), Paint()..color = fade(const Color(0xFFFAF4E4), o));
    g.restore();
  }

  final evening = s.hour > 950 && a > -6;
  if (time != null && ((s.morning && a > -4 && a < 24) || (evening && e > .3))) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..color = fade(_ink, (s.morning ? cl((a + 4) / 5) * cl((24 - a) / 8) : cl((a + 6) / 5) * e) * .75);
    const flock = [(0.0, 0.0, 1.0), (19.0, 9.0, .8), (33.0, -4.0, .7), (52.0, 6.0, .6), (61.0, -9.0, .55)];
    for (final (i, (dx, dy, k)) in flock.take(e > .3 ? 5 : 3).indexed) {
      final bx = (T * (13 + e * 6) + i * 2) % (w + 190) - 60 + dx * (1 + e * .5), by = head + 20 + e * 40 + dy + math.sin(T * .5 + i) * 5;
      final f = math.sin(T * 5.4 + i * 1.7) * 3.2 * k * (math.sin(T * .7 + i) > -.35 ? 1 : .15);
      g.drawPath(
        Path()
          ..moveTo(bx - 6.5 * k, by - f)
          ..quadraticBezierTo(bx - 2.5 * k, by - 2.6 * k, bx, by)
          ..quadraticBezierTo(bx + 2.5 * k, by - 2.6 * k, bx + 6.5 * k, by - f),
        pen,
      );
    }
  }

  final land = mix(_black, mix(low, const Color(0xFF06090C), .8), e), z = 1 + e * 1.4;
  void hill(List<double> p, Color c) => g.drawPath(
    Path()
      ..moveTo(0, H + p[0] * z)
      ..cubicTo(w * .22, H + p[1] * z, w * .4, H + p[2] * z, w * .62, H + p[3] * z)
      ..cubicTo(w * .8, H + p[4] * z, w * .9, H + p[5] * z, w, H + p[6] * z)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close(),
    Paint()..color = c,
  );
  if (e > 0) hill(const [-20, -30, -16, -24, -34, -28, -20], mix(low, land, .28 * e));
  hill(const [-13, -27, -3, -9, -15, -20, -14], mix(land, low, .34));
  g.drawPath(
    Path()
      ..moveTo(0, H - 3)
      ..cubicTo(w * .3, H - 1, w * .5, H - 15, w * .76, H - 9)
      ..cubicTo(w * .88, H - 6, w * .95, H - 3, w, H - 5)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close(),
    Paint()..color = land,
  );
  if (e > .05) tree?.paint(g, size, horizon: H, s: s, open: e, time: time, land: land, light: c, sunAt: at);
}
