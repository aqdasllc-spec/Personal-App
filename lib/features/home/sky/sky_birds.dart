import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../design_system/tokens.dart';
import 'sky_painter.dart';

/// What the birds need to know of the picture they are in.
typedef SkyView = ({double w, double horizon, double head, double sun, bool morning, double open, Offset sunAt, double sunSize, Color ink, Color sunColor, bool still});

enum _Does { flies, comes, sits, goes }

class _Bird {
  _Bird(this.i) : size = const [1.0, .86, .78, .9, .7, .64, .6][i], phase = i * 1.7;
  final int i;
  final double size, phase;
  _Does does = _Does.flies;

  /// Where it flies, pushed away from there by a fright ([off], [push]), and how well it is seen.
  Offset at = Offset.zero, off = Offset.zero, push = Offset.zero;
  double seen = 0;

  /// Where it was drawn last.
  Offset? drawn;

  /// Its place on the land's edge (a part of the width), since when it does what it does and for how long.
  double spot = 0, since = 0, takes = 1, until = 0, awakeTo = 0, side = 1;
  Offset from = Offset.zero;
}

typedef _Way = ({Offset at, double seen, double beat, double glide, double size});

/// The birds of the sky. They stay with the sun and change with the hour: circling it in the morning, gliding at noon,
/// flying home at sunset, one asleep on the land at night. Touched, they scatter, and one comes to sit on the land.
class SkyBirds {
  final _all = [for (var i = 0; i < 7; i++) _Bird(i)];
  double _t = 2;
  double? _last;
  bool _still = false, _night = false;

  static const _spots = [.24, .37, .65, .79], sitsFor = 10.0;
  static double _cubic(double t, double a, double b, double c, double d) {
    final u = 1 - t;
    return u * u * u * a + 3 * u * u * t * b + 3 * u * t * t * c + t * t * t * d;
  }

  /// The land's edge at [x], as it is painted.
  static double ground(double x, double w, double horizon) {
    final (xs, ys) = x < w * .76 ? (const [0.0, .3, .5, .76], const [3.0, 1.0, 15.0, 9.0]) : (const [.76, .88, .95, 1.0], const [9.0, 6.0, 3.0, 5.0]);
    var lo = 0.0, hi = 1.0;
    for (var i = 0; i < 14; i++) {
      final t = (lo + hi) / 2;
      _cubic(t, xs[0], xs[1], xs[2], xs[3]) * w < x ? lo = t : hi = t;
    }
    return horizon - _cubic(lo, ys[0], ys[1], ys[2], ys[3]);
  }

  /// One is on its way to the land or back.
  bool get busy => _all.any((b) => b.does == _Does.comes || b.does == _Does.goes || b.push.distance > 20);
  int get sitting => _all.where((b) => b.does == _Does.sits || b.does == _Does.comes).length;
  bool get asleep => _night && _all.any((b) => _sleeps(b));
  bool _sleeps(_Bird b) => _night && b.does == _Does.sits && _t - b.since > 5 && _t > b.awakeTo;

  /// Where they can be touched now.
  Iterable<Offset> get places => _all.where(_felt).map((b) => b.drawn!);
  static bool _felt(_Bird b) => b.drawn != null && (b.does != _Does.flies || b.seen > .3);

  /// A finger at [p], in a picture [width] wide: true when it met a bird.
  bool touch(Offset p, double width) {
    final near = _all.where(_felt).toList()..sort((a, b) => (a.drawn! - p).distance.compareTo((b.drawn! - p).distance));
    final b = near.firstOrNull;
    if (b == null || (b.drawn! - p).distance > 30) return false;
    if (b.does == _Does.sits) {
      _night ? b.awakeTo = _t + 4 : _leave(b);
    } else if (b.does == _Does.flies) {
      if (!_still) {
        for (final o in _all) {
          if (o == b || o.does != _Does.flies || o.drawn == null) continue;
          final d = o.drawn! - p, l = math.max(1, d.distance);
          o.push = Offset(d.dx / l * (150 + o.i * 16) + (o.i.isOdd ? 30 : -30), math.min(-30, d.dy / l * 70 - 50));
        }
      }
      b.at = b.drawn!;
      b.off = Offset.zero;
      _come(b, b.at.dx / width);
    }
    return true;
  }

  void _come(_Bird b, double near) {
    final others = _all.where((o) => o != b && (o.does == _Does.sits || o.does == _Does.comes)).toList()..sort((p, q) => p.since.compareTo(q.since));
    if (others.length > 2) _leave(others.first);
    final taken = {for (final o in others) o.spot};
    final free = [for (final s in _spots) if (!taken.contains(s)) s]..sort((p, q) => (p - near).abs().compareTo((q - near).abs()));
    b
      ..spot = free.first
      ..does = _Does.comes
      ..since = _t
      ..from = b.at
      ..side = free.first >= near ? 1 : -1
      ..takes = _still ? .01 : 1.9;
  }

  void _leave(_Bird b) => b
    ..does = _Does.goes
    ..since = _t
    ..takes = _still ? .01 : 1.8
    ..seen = math.max(b.seen, .9);

  _Way _way(_Bird b, SkyView v) {
    final i = b.i, t = v.still ? 2.0 : _t, z = 1 + v.open * .6, a = v.sun, sx = v.sunAt.dx, sy = v.sunAt.dy, H = v.horizon, w = v.w;
    if (!v.morning && a < 11) {
      // home, in a V, into the sunset
      final p = (t / 26 + .62) % 1, u = p * p * (3 - 2 * p), s = i.isOdd ? -1 : 1, r = (i / 2).ceil(), f = 1 - .45 * u;
      final x = -50 + (sx + 30) * u, y = cl(H * .5, v.head + 8, math.max(v.head + 8, H - 80)) * (1 - u) + (math.min(sy, H - 14) - 16) * u;
      return (at: Offset(x - r * 22 * f * z, y + r * 9.5 * s * f * z + math.sin(t * .7 + i) * 2), seen: a < -6 ? 0 : cl(p * 9) * cl((1 - p) * 9), beat: 3.6, glide: 0, size: 1 - .35 * u);
    }
    final high = a > 28, n = a < -6 ? 0 : (v.morning ? (a < 28 ? 5 : 3) : (high ? 2 : 3)), dir = v.morning ? 1 : -1;
    final angle = t * (high ? .2 : .3) * dir - i * (high ? 1.5 : .6) * dir, top = v.head + 8 + v.open * 20;
    final cx = cl(sx, 84 * z, math.max(84 * z, w - 84 * z)), cy = cl(sy - 6, top, math.max(top, H - 50));
    return (at: Offset(cx + math.cos(angle) * (66 + i % 3 * 10) * z, cy + math.sin(angle) * (high ? 15 : 20) * z + (i.isOdd ? -1 : 1) * (4 + i * 1.8)), seen: i < n ? cl((a + 6) / 5) : 0, beat: high ? 2.6 : 5.6, glide: high ? .72 : -.25, size: high ? 1.2 : 1);
  }

  /// Goes on to [time] (seconds; null = nothing moves) and draws those in the air, behind the land.
  void paintFar(Canvas g, SkyView v, double? time) {
    final last = _last, dt = time == null || last == null || time < last ? 0.0 : math.min(.05, time - last);
    _last = time;
    _t += dt;
    _still = v.still;
    _night = v.sun < -6;
    if (_night && _all.every((b) => b.does == _Does.flies)) {
      final b = _all.first;
      if (b.seen < .05) {
        b
          ..spot = _spots.first
          ..does = _Does.sits
          ..side = 1
          ..since = _t - 9;
      } else {
        _come(b, 0);
      }
    }
    for (final b in _all) {
      final o = _way(b, v);
      if (v.still || (b.seen < .06 && b.does == _Does.flies)) b.at = o.at;
      b.at += (o.at - b.at) * (1 - math.exp(-dt * 3.2));
      b.seen += (o.seen - b.seen) * (v.still || last == null ? 1 : 1 - math.exp(-dt * 4));
      b.off = (b.off + b.push * dt) * math.exp(-dt * .75);
      b.push *= math.exp(-dt * 1.9);
      if (b.does != _Does.flies || b.seen < .02) continue;
      final p = Offset(b.at.dx + b.off.dx, math.max(v.head - 4 - v.open * 30, b.at.dy + b.off.dy)), fright = b.push.distance > 26, s = 10.6 * b.size * o.size * (1 + v.open * .5);
      final beat = fright || math.sin(_t * .8 + b.phase) > o.glide ? math.sin(_t * (fright ? 15 : o.beat) + b.phase) : .35, f = beat * s * .55;
      b.drawn = p;
      g.drawPath(
        Path()
          ..moveTo(p.dx - s, p.dy - f)
          ..quadraticBezierTo(p.dx - s * .42, p.dy - s * .36 - f * .5, p.dx, p.dy)
          ..quadraticBezierTo(p.dx + s * .42, p.dy - s * .36 - f * .5, p.dx + s, p.dy - f),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.7 * (1 + v.open * .35) * (.55 + b.size * .45)
          ..color = fade((p - v.sunAt).distance < v.sunSize ? mix(v.sunColor, const Color(0xFF1E141A), .8) : v.ink, b.seen * .88),
      );
    }
  }

  /// Those close by: coming, sitting, asleep and leaving, in front of the land.
  void paintNear(Canvas g, SkyView v, Color land) {
    for (final b in _all) {
      if (b.does == _Does.flies) continue;
      final end = Offset(b.spot * v.w, ground(b.spot * v.w, v.w, v.horizon) + .5), full = 1.42 + v.open * .5, t = cl((_t - b.since) / b.takes);
      var p = end, s = full, lean = 0.0;
      double? wing;
      if (b.does == _Does.comes) {
        final u = t < .5 ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t);
        p = Offset(_cubic(u, b.from.dx, b.from.dx + b.side * 26, end.dx - b.side * 46, end.dx), _cubic(u, b.from.dy, b.from.dy - 30, end.dy - 52, end.dy));
        s = full * (.5 + .5 * u);
        wing = math.sin(_t * (t > .7 ? 24 : 17));
        lean = -.5 * math.sin(t * math.pi);
        if (t >= 1) {
          b
            ..does = _Does.sits
            ..since = _t
            ..until = _t + sitsFor;
          wing = null;
        }
      } else if (b.does == _Does.goes) {
        final u = t * t * (3 - 2 * t);
        p = Offset(_cubic(u, end.dx, end.dx + b.side * 34, b.at.dx - b.side * 20, b.at.dx), _cubic(u, end.dy, end.dy - 50, b.at.dy + 20, b.at.dy));
        s = full * (1 - .5 * u);
        wing = math.sin(_t * 19);
        lean = -.35 * (1 - t);
        if (t >= 1) {
          b
            ..does = _Does.flies
            ..off = Offset.zero
            ..push = Offset.zero;
        }
      } else if (!_night && _t >= b.until) {
        _leave(b);
      }
      final still = v.still ? 0.0 : _t, sits = b.does == _Does.sits, sleeps = _sleeps(b);
      final hop = sits && !sleeps ? math.max(0.0, math.sin(still * 1.3 + b.phase) - .94) * 60 : 0.0, look = sleeps || math.sin(still * .8 + b.phase) > -.35 ? 1.0 : -1.0;
      final peck = sits && !sleeps && math.sin(still * .55 + b.phase) > .86 ? .5 * math.sin(still * 7).abs() : 0.0;
      p -= Offset(0, hop);
      b.drawn = p - Offset(0, 7 * s);
      _close(g, p, s, b.side, v, land, sleeps: sleeps, sits: sits, hop: hop, look: look, lean: lean + peck, wing: wing, breath: sleeps ? 1 + .035 * math.sin(still * 1.4) : 1, seen: b.does == _Does.goes && v.sun < -6 ? 1 - t : 1);
      if (sleeps) {
        for (var i = 0; i < 3; i++) {
          final q = v.still ? .25 + i * .25 : ((_t + .01 - b.since) / 4.2 + i / 3) % 1;
          final z = TextPainter(text: TextSpan(text: 'z', style: TextStyle(fontFamily: Faces.ui, fontWeight: FontWeight.w500, fontSize: (7 + q * 7) * (1 + v.open * .35), color: fade(v.ink, math.sin(q * math.pi) * .75))), textDirection: TextDirection.ltr)..layout();
          z.paint(g, Offset(p.dx + b.side * (9 + q * 17) * s * .8 + math.sin(q * 6 + i) * 2 - z.width / 2, p.dy - 15 * s - q * 30 * s * .8 - z.height * .8));
          z.dispose();
        }
      }
    }
  }

  void _close(Canvas g, Offset at, double s, double side, SkyView v, Color land, {required bool sleeps, required bool sits, required double hop, required double look, required double lean, required double? wing, required double breath, required double seen}) {
    final body = Paint()..color = fade(mix(land, v.ink, _night ? .5 : .86), seen), dark = Paint()..color = fade(mix(land, v.ink, _night ? .34 : .56), seen);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = dark.color;
    void oval(Offset c, double w, double h, double turn, Paint p) {
      g.save();
      g.translate(c.dx, c.dy);
      g.rotate(turn);
      g.drawOval(Rect.fromCenter(center: Offset.zero, width: w * 2, height: h * 2), p);
      g.restore();
    }

    g.save();
    g.translate(at.dx, at.dy);
    g.scale(side * s, s);
    if (sits && !sleeps) {
      line.strokeWidth = .9;
      g.drawLine(const Offset(-.6, -2), const Offset(-.2, 0), line);
      g.drawLine(const Offset(1.9, -2.2), const Offset(2.3, 0), line);
    }
    g.rotate(lean);
    g.drawPath(Path()..moveTo(-4, -7)..lineTo(-14.5, -2.6 - hop * .3)..lineTo(-13, -.6 - hop * .3)..lineTo(-3, -3)..close(), dark);
    oval(const Offset(0, -5.6), 7, 4.6 * breath, -.34, body);
    if (sleeps) {
      g.drawCircle(const Offset(3.2, -8.6), 3.5, body);
      g.drawArc(Rect.fromCircle(center: const Offset(4.2, -9), radius: 1.1), .2, 2.7, false, line..strokeWidth = .8);
    } else {
      g.drawCircle(const Offset(5, -10.4), 3.5, body);
      g.drawPath(Path()..moveTo(5 + look * 3, -11.5)..lineTo(5 + look * 6.8, -10)..lineTo(5 + look * 3, -9.2)..close(), Paint()..color = fade(AppPalette.calm.light.accent, seen));
      g.drawCircle(Offset(5 + look * 1.3, -11), .75, Paint()..color = fade(land, seen));
    }
    if (wing == null) {
      oval(const Offset(-1.8, -5.9), 5.1, 2.7, -.2, dark);
    } else {
      g.drawPath(Path()..moveTo(-3.5, -6.5)..quadraticBezierTo(-7, -8 - 7 * wing, -9, -8 - 12 * wing)..quadraticBezierTo(0, -9 - 6 * wing, 3.4, -7)..close(), dark);
    }
    g.restore();
  }
}
