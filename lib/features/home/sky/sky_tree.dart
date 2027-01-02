import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'sky_painter.dart';
import 'sky_scene.dart';

typedef _Branch = ({Offset a, Offset b, Offset c, double w});
typedef _Leaf = ({Offset at, double r, double v, double turn, double shade});

/// The tree as it was grown, once, from a fixed seed: always the same tree.
class _Grown {
  _Grown() {
    _grow(Offset.zero, -math.pi / 2 - .07, 84, 15, 8);
    box = leaves.fold(Rect.fromCircle(center: leaves.first.at, radius: 1), (r, l) => r.expandToInclude(Rect.fromCircle(center: l.at, radius: 1)));
    _Branch? pick(double from, double to) {
      double steep(_Branch s) => (s.c.dy - s.a.dy).abs() / math.max(.01, (s.c.dx - s.a.dx).abs());
      final fit = [for (final s in branches) if (s.w > 1.3 && s.w < 7 && s.b.dx > from && s.b.dx < to && s.c.dy > box.top + box.height * .45) s]..sort((p, q) => steep(p).compareTo(steep(q)));
      return fit.firstOrNull;
    }

    perches = [?pick(box.left, box.left * .35), ?pick(box.right * .3, box.right)];
  }

  static final tree = _Grown();
  final branches = <_Branch>[], leaves = <_Leaf>[];
  late final Rect box;

  /// Where the two birds sit.
  late final List<_Branch> perches;

  var _q = 41;
  double _u() => (_q = _q * 16807 % 2147483647) / 2147483647;

  void _grow(Offset at, double an, double l, double wd, int d) {
    final dir = Offset(math.cos(an), math.sin(an)), b = at + dir * (l * .5) + Offset((_u() - .5) * l * .22, 0), end = at + dir * l;
    branches.add((a: at, b: b, c: end, w: wd));
    if (d < 5 && end.dy < -150) {
      for (var i = 0; i < (d > 0 ? 3 : 6); i++) {
        final r = math.sqrt(_u()) * (d > 0 ? 17 : 25), t = _u() * 7;
        leaves.add((at: end + Offset(math.cos(t) * r, math.sin(t) * r * .8), r: 2 + _u() * 3.1, v: _u(), turn: _u() * 3, shade: _u()));
      }
    }
    if (d == 0 || (d < 4 && _u() < .16)) return;
    final k = d > 5 ? 2 : (_u() < .24 ? 3 : 2), side = _u() < .5 ? 1 : -1;
    for (var i = 0; i < k; i++) {
      final t = k == 2 ? (i > 0 ? -1 : 1) * side * (.24 + _u() * .34) : (i - 1) * .52 + (_u() - .5) * .2;
      var to = an + t;
      to += (-math.pi / 2 - to) * .2;
      if (math.sin(to) > .12) to = an - t * .4;
      _grow(end, to, l * (.7 + _u() * .24), wd * (i > 0 ? .62 : .74), d - 1);
    }
  }
}

/// Blossom in the morning, green at noon, gold before sunset, dark at night.
const _foliage = [
  (0.0, Color(0xFF2C404C)), (330.0, Color(0xFF2C404C)), (385.0, Color(0xFFD68C9E)), (410.0, Color(0xFFF6BAC8)), (600.0, Color(0xFFF8C4CE)), (690.0, Color(0xFF7EA660)), //
  (880.0, Color(0xFF6E9852)), (960.0, Color(0xFFDEA442)), (1020.0, Color(0xFFE28034)), (1050.0, Color(0xFF7A4632)), (1095.0, Color(0xFF2C404C)), (1440.0, Color(0xFF2C404C)),
];

class _Petal {
  double x = 0, y = 0, turn = 0, t = -1, fall = 0, ground = 0, size = 1, lies = 0;
}

/// The tree on the open page with its leaves on the wind, the birds in it and the grass round it. Keeps the drawn tree as
/// pictures, made anew when the light has changed; call [dispose].
class SkyTree {
  SkyTree({this.ratio = 2});

  /// Pixels per point of the kept pictures.
  final double ratio;
  static const _w = 680.0, _h = 600.0;
  List<ui.Image> _layers = const [];
  String _drawn = '';
  final _petals = [for (var i = 0; i < 30; i++) _Petal()];
  final _r = math.Random();
  double _last = 0;
  static final _grass = () {
    final r = math.Random(5);
    return [for (var i = 0; i < 90; i++) (r.nextDouble(), r.nextDouble(), r.nextDouble())]..sort((a, b) => a.$2.compareTo(b.$2));
  }();

  void dispose() {
    for (final i in _layers) {
      i.dispose();
    }
    _layers = const [];
    _drawn = '';
  }

  void _draw(SkyScene s, Color light, double lean, bool lit) {
    final key = '${(s.hour / 3).round()} ${(lean * 4).round()} $lit';
    if (key == _drawn) return;
    dispose();
    _drawn = key;
    final tree = _Grown.tree, n = s.night, f = ramp(_foliage, s.hour), bark = mix(mix(f, const Color(0xFF281E1C), .78), lit ? const Color(0xFF5C4A42) : const Color(0xFF120F10), lit ? .55 : .35 - .1 * n);
    final rec = [for (var i = 0; i < 3; i++) ui.PictureRecorder()];
    final to = [for (final r in rec) Canvas(r)..scale(ratio)..translate(_w / 2, _h - 8)];
    final t = to[0], pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final b in tree.branches) {
      t.drawPath(Path()..moveTo(b.a.dx, b.a.dy)..quadraticBezierTo(b.b.dx, b.b.dy, b.c.dx, b.c.dy), pen..color = bark..strokeWidth = math.max(.7, b.w));
      if (b.w > 3 && n < 1) {
        final o = Offset(lean * b.w * .3, 0), p = b.a + o, q = b.b + o, z = b.c + o;
        t.drawPath(Path()..moveTo(p.dx, p.dy)..quadraticBezierTo(q.dx, q.dy, z.dx, z.dy), pen..color = fade(mix(bark, light, .4), .5 * (1 - n))..strokeWidth = b.w * .22);
      }
    }
    t.drawPath(Path()..moveTo(-8.4, -40)..quadraticBezierTo(-7, -8, -27, 5)..lineTo(25, 5)..quadraticBezierTo(7, -8, 3, -40)..close(), Paint()..color = bark);
    final hi = n > .5 ? const Color(0xFF96ACCE) : mix(Colors.white, light, .35), lo = n > .5 ? const Color(0xFF0C1420) : mix(mix(f, const Color(0xFF28163C), .5), const Color(0xFF141428), lit ? 0 : .25);
    final c = tree.box.center, half = tree.box.size / 2;
    final shaded = [for (final l in tree.leaves) (l, cl(.36 + .27 * (l.at.dx - c.dx) / half.width * lean + .3 * (c.dy - l.at.dy) / half.height + (l.shade - .5) * .62))]..sort((a, b) => a.$2.compareTo(b.$2));
    for (final (l, v) in shaded) {
      final g = to[l.v > .5 ? 2 : 1];
      g.save();
      g.translate(l.at.dx, l.at.dy);
      g.rotate(l.turn);
      g.drawOval(Rect.fromCenter(center: Offset.zero, width: l.r * 2, height: l.r * 1.44), Paint()..color = fade(v < .5 ? mix(mix(f, lo, lit ? .55 : .72), f, v * 2) : mix(f, hi, (v - .5) * (n > .5 ? .5 : 1.15)), lit ? .86 : .9));
      g.restore();
    }
    _layers = [
      for (final r in rec)
        () {
          final p = r.endRecording(), i = p.toImageSync((_w * ratio).round(), (_h * ratio).round());
          p.dispose();
          return i;
        }(),
    ];
  }

  void paint(Canvas g, Size size, {required double horizon, required SkyScene s, required double open, required double? time, required Color land, required Color light, required Offset sunAt, required bool lit}) {
    final w = size.width, h = size.height, H = horizon, e = open, T = time ?? 0, n = s.night, a = s.sun, box = _Grown.tree.box;
    _draw(s, light, a > -4 ? cl((sunAt.dx / w - .62) * 2, -1) : (s.moon > 0 ? -.8 : 0), lit);
    final o = cl((e - .12) / .55), wind = math.sin(T * .55) * .6 + math.sin(T * 1.27) * .4;
    final k = math.min(w * .47 / (box.width / 2 + 8), H * .74 / box.height) * (.86 + .14 * e), at = Offset(w * .52 - box.center.dx * k * .8, H + 26 * e);
    final shade = a > 0 ? cl((at.dx - sunAt.dx) / w, -.6, .6) * 90 : 0.0;
    g.drawOval(Rect.fromCenter(center: at + Offset(shade, 4), width: 190 * k + shade.abs(), height: 14), Paint()..color = fade(Colors.black, o * (lit ? .16 : .3) * (1 - n * .6)));
    for (final (i, l) in _layers.indexed) {
      g.save();
      g.translate(at.dx, at.dy);
      g.skew(-wind * (.004 + .005 * i), 0);
      g.scale(k);
      g.drawImageRect(l, Rect.fromLTWH(0, 0, l.width.toDouble(), l.height.toDouble()), const Rect.fromLTWH(-_w / 2, 8 - _h, _w, _h), Paint()..filterQuality = FilterQuality.medium..color = fade(Colors.black, o));
      g.restore();
    }

    if (s.morning && a > -5) {
      for (final (i, b) in _Grown.tree.perches.indexed) {
        final p = at + (b.a / 4 + b.b / 2 + b.c / 4) * k - Offset(0, b.w * .4 * k);
        _bird(g, p, flip: i > 0, hop: math.max(0, math.sin(T * 1.1 + i * 2.4) - .93) * 40, look: math.sin(T * .9 + i * 3) > .3 ? 1 : -1, o: o, lit: lit);
      }
    }

    final f = ramp(_foliage, s.hour), blade = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final (i, (gx, z, len)) in _grass.indexed) {
      final x = gx * w, y = H + 12 + z * (h - H) * 1.02, l = (7 + len * 11) * (.7 + z), lean = wind * 3 * (.6 + z) + (i % 5 - 2) * 2;
      g.drawPath(Path()..moveTo(x, y)..quadraticBezierTo(x + lean * .3, y - l * .6, x + lean, y - l), blade..color = fade(lit ? mix(land, const Color(0xFF46603A), .5) : mix(land, f, .13), e * (.35 + z * .5))..strokeWidth = 1 + z * .6);
      if (len > .72 && a > -5 && s.hour < 1040) g.drawCircle(Offset(x + lean, y - l - 1), 1.3 + z * 1.1, Paint()..color = fade(s.hour < 690 ? mix(f, Colors.white, .35) : const Color(0xFFF0E8D6), e * .85 * cl((a + 5) / 6)));
    }
    if (time != null) _fall(g, s, f, at, k, wind, o, T, H, h);
  }

  /// Petals and leaves let go, sail down and lie for a while.
  void _fall(Canvas g, SkyScene s, Color f, Offset at, double k, double wind, double o, double now, double H, double h) {
    final m = s.hour, want = ((m < 330 || m > 1060 ? 2 : m < 650 ? 26 : m < 900 ? 5 : 24) * o).round(), dt = cl(now - _last, 0, .05);
    _last = now;
    final leaves = _Grown.tree.leaves;
    for (final (i, q) in _petals.indexed) {
      if (q.t < 0) {
        if (i < want && _r.nextDouble() < dt * .55) {
          final from = at + leaves[_r.nextInt(leaves.length)].at * k;
          q
            ..x = from.dx
            ..y = from.dy
            ..t = 0
            ..lies = 0
            ..turn = _r.nextDouble() * 6
            ..fall = 16 + _r.nextDouble() * 13
            ..ground = H + 16 + _r.nextDouble() * math.max(1, h - H - 24)
            ..size = .8 + _r.nextDouble() * .6;
        }
        continue;
      }
      q.t += dt;
      if (q.y < q.ground) {
        q
          ..y += q.fall * dt * (1 + .35 * math.sin(q.t * 2 + i))
          ..x += (math.sin(q.t * 1.5 + q.turn) * 17 - 9 - wind * 9) * dt
          ..turn += dt * (.9 + i % 3 * .3);
      } else if ((q.lies += dt) > 7) {
        q.t = -1;
        continue;
      }
      final flat = q.y < q.ground ? math.cos(q.t * 2.3 + i) : .45, r = (m > 900 ? 4.6 : 3.9) * q.size;
      g.save();
      g.translate(q.x, q.y);
      g.rotate(q.turn);
      g.scale(1, .25 + .75 * flat.abs());
      g.drawPath(Path()..moveTo(-r, 0)..quadraticBezierTo(-r * .1, -r * .95, r, 0)..quadraticBezierTo(-r * .1, r * .95, -r, 0), Paint()..color = fade(mix(f, Colors.white, flat > 0 ? .22 : .02), cl(q.t * 2) * cl(7 - q.lies) * o * (s.night > .5 ? .5 : .95)));
      g.restore();
    }
  }

  static void _bird(Canvas g, Offset at, {required bool flip, required double hop, required int look, required double o, required bool lit}) {
    final body = Paint()..color = fade(lit ? const Color(0xFF3A2E36) : const Color(0xFF0E0C12), o);
    g.save();
    g.translate(at.dx, at.dy - hop);
    g.scale(flip ? -.85 : .85, .85);
    g.save();
    g.translate(0, -5.5);
    g.rotate(-.35);
    g.drawOval(const Rect.fromLTRB(-7, -4.3, 7, 4.3), body);
    g.restore();
    g.drawCircle(const Offset(5.4, -10), 3.2, body);
    g.drawPath(Path()..moveTo(-5, -4)..lineTo(-14, 1.5 + hop * .2)..lineTo(-12, -2.5)..close(), body);
    final b = look.toDouble();
    g.drawPath(Path()..moveTo(5.4 + b * 2.6, -11.2)..lineTo(5.4 + b * 6.6, -9.8)..lineTo(5.4 + b * 2.6, -9)..close(), Paint()..color = fade(const Color(0xFFE8A454), o));
    g.restore();
  }
}
