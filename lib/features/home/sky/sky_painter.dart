import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../design_system/tokens.dart';
import 'sky_birds.dart';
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

const _white = Color(0xFFFFFFFF);

/// The open page at night.
const _darkTop = [(-18.0, Color(0xFF050811)), (-9.0, Color(0xFF0D152A)), (-3.0, Color(0xFF12192C)), (1.0, Color(0xFF18243C)), (8.0, Color(0xFF1B2F4C))];
const _darkLow = [(-18.0, Color(0xFF11192E)), (-9.0, Color(0xFF201E34)), (-3.0, Color(0xFF5C3234)), (1.0, Color(0xFF8A4E2E)), (8.0, Color(0xFF74604A))];

/// On paper: pale blue by day, rose at both ends of it, lavender at night.
const _top = [(-18.0, Color(0xFFDCDFE9)), (-9.0, Color(0xFFD3D8EA)), (-3.0, Color(0xFFDADDEE)), (1.0, Color(0xFFDDE4F2)), (8.0, Color(0xFFD6E6F5)), (20.0, Color(0xFFCFE4F6)), (45.0, Color(0xFFCAE2F6))];
const _low = [(-18.0, Color(0xFFFAF8F3)), (-9.0, Color(0xFFE9DEE6)), (-3.0, Color(0xFFF8D4C0)), (1.0, Color(0xFFFBD2AD)), (8.0, Color(0xFFFBE6CA)), (20.0, Color(0xFFF1F6F8)), (45.0, Color(0xFFEEF6FA))];
const _sun = [(-1.0, Color(0xFFE86234)), (6.0, Color(0xFFF08C3C)), (18.0, Color(0xFFF3AC40)), (45.0, Color(0xFFF5B846))];

/// How dark the sky is, 0 to 1: always light over Home, and by night it darkens as it opens.
double skyDark(SkyScene s, double open) => open * cl((3 - s.sun) / 9);

final List<(double, double, double, double)> _stars = () {
  final r = math.Random(7);
  return [for (var i = 0; i < 90; i++) (r.nextDouble(), r.nextDouble(), .4 + r.nextDouble() * .75, .35 + r.nextDouble() * .65)];
}();

/// Draws the sky down to [horizon] and the land under it. With [open] going from 0 to 1 it becomes the full page: the
/// land comes up in layers and the tree on it. [time] in seconds moves birds, leaves and wind; null = all still.
void paintSky(Canvas g, Size size, {required double horizon, required SkyScene s, double open = 0, double? time, double head = 112, SkyTree? tree, SkyBirds? birds}) {
  final w = size.width, h = size.height, H = horizon, e = open, a = s.sun, T = time ?? 0;
  double x(double v) => w * (.5 + v * .4);
  double y(double v) => H - v * (H - 10 - head - e * 40) / math.max(40, s.noon);
  final paper = AppPalette.calm.light.bg, dark = skyDark(s, e), lit = dark < .5, ink = lit ? AppPalette.calm.light.text : const Color(0xFFF4F4F2);
  final low0 = mix(ramp(_low, a), ramp(_darkLow, a), dark), low = a > -12 && a < 9 ? mix(low0, s.morning ? const Color(0xFFD6788C) : const Color(0xFFE25C30), .13) : low0;
  g.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, H), [mix(ramp(_top, a), ramp(_darkTop, a), dark), low]));

  final n = s.night;
  if (n > 0) {
    for (final (i, (sx, sy, r, o)) in _stars.indexed) {
      final py = sy * (H - 20), twinkle = time == null ? 1.0 : .8 + .2 * math.sin(T * (.6 + o) + i);
      g.drawCircle(Offset((sx + s.turn) % 1 * w, py), r * (1 + e * .25), Paint()..color = fade(ink, n * o * (lit ? .35 : .8) * cl(1.15 - py / H) * twinkle));
    }
  }

  final at = Offset(x(s.sunX), y(a)), c = ramp(_sun, a), big = 15 + e * 7;
  if (a > -14 && a < 14) {
    // the glow along the horizon
    final o = cl(1 - (a - .5).abs() / 13) * (lit ? .55 : .6), q = 1 + e * .9;
    g.save();
    g.translate(at.dx, H);
    g.scale(2.1 * q, q);
    g.drawCircle(Offset.zero, 120, Paint()..shader = ui.Gradient.radial(Offset.zero, 120, [fade(c, o), fade(c, 0)]));
    g.restore();
  }
  if (a > -3) {
    final r = 150 + e * 110;
    g.drawCircle(at, r, Paint()..shader = ui.Gradient.radial(at, r, [fade(c, .52), fade(c, .2), fade(c, .06), fade(c, 0)], const [0, .16, .45, 1]));
    g.drawOval(Rect.fromCenter(center: at, width: big * 2, height: big * 2 * (a < 4 ? .9 + .1 * cl(a / 4) : 1)), Paint()..color = mix(c, _white, lit ? .05 : .25));
  }

  if (s.moon > -3 && s.moonX.abs() < 1.5) {
    final m = Offset(x(s.moonX), y(s.moon * .78)), q = 14 + e * 6, o = (lit && a > 0 ? .5 : 1) * cl(.25 + (-a - 2) / 8, .2) * cl((s.moon + 3) / 5);
    final full = (1 - math.cos(s.moonAge * math.pi / 180)) / 2;
    if (n > 0 && e > 0) g.drawCircle(m, q * 6, Paint()..shader = ui.Gradient.radial(m, q * 6, [fade(const Color(0xFFC8D4F0), (.2 * e) * n * (.4 + .6 * full)), const Color(0x00C8D4F0)]));
    g.save();
    g.translate(m.dx, m.dy);
    g.rotate(math.atan2(at.dy - m.dy, at.dx - m.dx)); // its bright side looks to the sun
    g.drawCircle(Offset.zero, q, Paint()..color = fade(ink, .07 * o + .02));
    final edge = q * math.cos(s.moonAge * math.pi / 180), p = Path();
    for (var i = 0; i <= 40; i++) {
      final t = -math.pi / 2 + math.pi * i / 40, pt = Offset(q * math.cos(t), q * math.sin(t));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    for (var i = 40; i >= 0; i--) {
      final t = -math.pi / 2 + math.pi * i / 40;
      p.lineTo(edge * math.cos(t), q * math.sin(t));
    }
    g.drawPath(p..close(), Paint()..color = fade(lit ? ink : const Color(0xFFFAF4E4), o));
    g.restore();
  }

  final view = (w: w, horizon: H, head: head, sun: a, morning: s.morning, open: e, sunAt: at, sunSize: big, ink: ink, sunColor: c, still: time == null);
  birds?.paintFar(g, view, time);

  final land = mix(paper, lit ? mix(low, const Color(0xFF788468), .45) : mix(low, const Color(0xFF06090C), .8), e), z = 1 + e * 1.4;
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
  if (e > .05) tree?.paint(g, size, horizon: H, s: s, open: e, time: time, land: land, light: c, sunAt: at, lit: lit);
  birds?.paintNear(g, view, land);
}
