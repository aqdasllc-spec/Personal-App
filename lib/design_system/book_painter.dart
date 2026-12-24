import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'tokens.dart';

/// The colours of the book scene that a scheme does not have itself: the light, the cover, and the books below.
class _Scene {
  const _Scene(this.top, this.bottom, this.dayEdge, this.dayMid, this.ray, this.cover, this.coverDark, this.book1, this.book2);
  final Color top, bottom, dayEdge, dayMid, ray, cover, coverDark, book1, book2;

  static const _all = {
    AppPalette.emerald: _Scene(Color(0xFF0F5240), Color(0xFF041A12), Color(0xFFF4F8EA), Color(0xFFA9CF6B), Color(0xFFE6E59A), Color(0xFF0C5A43), Color(0xFF07382A), Color(0xFF7A2540), Color(0xFF1D3F73)),
    AppPalette.plum: _Scene(Color(0xFF5B2050), Color(0xFF1A0717), Color(0xFFFDF3EE), Color(0xFFE6A9C4), Color(0xFFFFC98A), Color(0xFF6A2459), Color(0xFF3A1433), Color(0xFF0F5A49), Color(0xFFA45A1C)),
    AppPalette.midnight: _Scene(Color(0xFF1D3A78), Color(0xFF060D20), Color(0xFFF1F5FD), Color(0xFF93B4EA), Color(0xFFFFE2A0), Color(0xFF24468F), Color(0xFF14274F), Color(0xFF8A2F3A), Color(0xFF1F6A5C)),
    AppPalette.ink: _Scene(Color(0xFF3B3A38), Color(0xFF0C0C0C), Color(0xFFFAFAF7), Color(0xFFCFC8BD), Color(0xFFF3CF9C), Color(0xFF2F2F2F), Color(0xFF171717), Color(0xFF8A5A1E), Color(0xFF55534E)),
  };
  static _Scene of(AppPalette p) => _all[p]!;
}

/// The background behind the book, so text over it can be chosen to be readable.
Color bookSceneText(bool dark) => dark ? const Color(0xFFFDF6E4) : const Color(0xFF1C1A17);

typedef _P = ({double x, double y});
typedef _Page = ({double angle, int k, List<_P> pts});

/// A book on a stack: at [t] = 0 it is closed, then the cover opens, the pages fan over from the first to the last with
/// light behind them while the letters of اوراق fly out, and at 1 it is closed again on its other side.
/// It is seen from its lower edge; x runs right, y up and z away from the viewer.
class BookPainter extends CustomPainter {
  BookPainter({required this.t, required this.palette, required this.dark, this.clock = 0, this.letters = true});
  final double t, clock;
  final AppPalette palette;
  final bool dark, letters;

  static const _pages = 60, _len = 150.0, _deep = 210.0, _thick = 26.0;
  static double _clamp(double x, [double a = 0, double b = 1]) => x < a ? a : (x > b ? b : x);
  static double _mix(double a, double b, double k) => a + (b - a) * k;
  static double _soft(double x) {
    x = _clamp(x);
    return x * x * (3 - 2 * x);
  }

  static double _ease(double x) {
    x = _clamp(x);
    return x < .5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
  }

  static Color _shade(Color c, double k) => Color.from(alpha: 1, red: _clamp(c.r * k), green: _clamp(c.g * k), blue: _clamp(c.b * k));

  /// Fixed scatter for the dust and the soft spots.
  static final _motes = List.generate(60, (i) {
    double r(double k) {
      final x = math.sin(i * k) * 43758.5;
      return x - x.floorToDouble();
    }

    return (a: r(12.9), b: r(78.2), c: r(37.7), d: r(93.9));
  });

  static const _word = ['ا', 'و', 'ر', 'ا', 'ق'];

  @override
  void paint(Canvas canvas, Size size) {
    final s = _Scene.of(palette), gold = palette.deep.gold;
    final w = size.width, h = size.height;
    const pi = math.pi;
    final front = _ease((t - .07) / .20) * pi, back = _ease((t - .77) / .17) * pi;
    final open = _clamp(math.sin(front / 2) * math.cos(back / 2));
    final light = _soft((t - .14) / .26) * (1 - _soft((t - .72) / .2));
    final pitch = _mix(.86, .20, _soft((t - .02) / .24) * (1 - _soft((t - .78) / .2)));
    final sc = math.min(math.min(w / 400, h / 640), 1.7), cp = math.cos(pitch), sp = math.sin(pitch);
    final ox = w / 2, oy = h * .74 + pitch * 40 * sc;

    Offset pj(double x, double y, double z) {
      final yy = y * cp + z * sp, zz = z * cp - y * sp, k = sc * 900 / (900 + zz);
      return Offset(ox + x * k, oy - yy * k);
    }

    final fill = Paint(), line = Paint()..style = PaintingStyle.stroke;
    void poly(List<Offset> p, Color c) => canvas.drawPath(Path()..addPolygon(p, true), fill..shader = null..color = c);
    void polyG(List<Offset> p, ui.Gradient g) => canvas.drawPath(Path()..addPolygon(p, true), fill..color = const Color(0xFF000000)..shader = g);
    void stroke(List<Offset> p, Color c, double width) => canvas.drawPath(Path()..addPolygon(p, false), line..color = c..strokeWidth = width);
    void glow(Offset at, double r, List<Color> cs, [List<double>? stops]) => canvas.drawRect(Rect.fromCircle(center: at, radius: r), fill..color = const Color(0xFF000000)..shader = ui.Gradient.radial(at, r, cs, stops ?? const [0, 1]));

    // the hinges of the back and the front cover: the spine tips over, lies flat, and stands up again
    final centre = (math.cos(front) + math.cos(back)) / 2 * _len / 2;
    final _P hb, hf;
    if (back == 0) {
      final phi = front / 2 + pi / 2;
      hb = (x: -centre + _thick / 2 * open, y: 0);
      hf = (x: hb.x + _thick * math.cos(phi), y: _thick * math.sin(phi));
    } else {
      hf = (x: -centre - _thick / 2 * open, y: 0);
      hb = (x: hf.x + _thick * math.cos(back / 2), y: _thick * math.sin(back / 2));
    }
    final heart = pj((hb.x + hf.x) / 2, 14, _deep / 2);

    // ---- sky, soft spots and rays
    final far = math.max(w, h) * .85;
    canvas.drawRect(
      Offset.zero & size,
      fill
        ..color = const Color(0xFF000000)
        ..shader = dark ? ui.Gradient.radial(heart, far, [s.top, s.bottom]) : ui.Gradient.radial(heart, far, [Colors.white, s.dayMid, s.dayEdge], const [0, .35, 1]),
    );
    for (final m in _motes.take(8)) {
      final c = dark ? s.ray : Colors.white;
      glow(Offset(m.a * w, m.b * h * .75), (40 + m.c * 110) * sc, [c.withValues(alpha: dark ? .07 : .45), c.withValues(alpha: dark ? .05 : .25), c.withValues(alpha: 0)], const [0, .75, 1]);
    }
    if (light > .01) {
      final reach = math.sqrt(w * w + h * h), c = dark ? s.ray : Colors.white;
      for (var i = 0; i < 19; i++) {
        final m = _motes[i + 20], a = pi * (i + .5) / 19 + math.sin(clock / 3.8 + i * 1.7) * .045, wide = .018 + m.a * .05;
        final al = light * (dark ? .10 + .16 * m.b : .16 + .3 * m.b);
        fill
          ..color = const Color(0xFF000000)
          ..blendMode = dark ? BlendMode.plus : BlendMode.srcOver
          ..shader = ui.Gradient.radial(heart, reach * .75, [c.withValues(alpha: al), c.withValues(alpha: 0)]);
        for (final k in const [1.0, .55]) {
          Offset at(double g) => heart + Offset(math.cos(g), -math.sin(g)) * reach;
          canvas.drawPath(Path()..addPolygon([heart, at(a - wide * k), at(a + wide * k)], true), fill);
        }
      }
      fill.blendMode = BlendMode.srcOver;
      final g = dark ? gold : Colors.white;
      glow(heart, 260 * sc, [g.withValues(alpha: .4 * light), g.withValues(alpha: 0)]);
    }

    // ---- the two books below
    void shadow(Offset at, double r, double flat, double al) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(1, flat);
      glow(Offset.zero, r * sc, [Colors.black.withValues(alpha: al), Colors.black.withValues(alpha: 0)]);
      canvas.restore();
    }

    void book(double x0, double x1, double y0, double y1, double z0, double z1, Color c) {
      const e = 5.0;
      void top(double a, double b, double y, double za, double zb, Color c) => poly([pj(a, y, za), pj(b, y, za), pj(b, y, zb), pj(a, y, zb)], c);
      List<Offset> face(double a, double b, double ya, double yb, double z) => [pj(a, ya, z), pj(b, ya, z), pj(b, yb, z), pj(a, yb, z)];
      final under = _shade(c, .62), lit = _shade(c, 1.18);
      top(x0, x1, y0 + e, z0, z1, under);
      poly(face(x0, x1, y0, y0 + e, z0), under);
      top(x0 + 4, x1 - 7, y1 - e, z0 + 7, z1 - 7, const Color(0xFFE9D8B5));
      final l = pj(x0 + 4, y0, z0 + 7), r = pj(x1 - 7, y0, z0 + 7);
      polyG(face(x0 + 4, x1 - 7, y0 + e, y1 - e, z0 + 7), ui.Gradient.linear(Offset(l.dx, 0), Offset(r.dx, 0), const [Color(0xFFA8875C), Color(0xFFECD9B4), Color(0xFFF3E4C4), Color(0xFFB8986A)], const [0, .12, .8, 1]));
      for (var i = 1; i < 11; i++) {
        final y = _mix(y0 + e, y1 - e, i / 11);
        stroke([pj(x0 + 4, y, z0 + 7), pj(x1 - 7, y, z0 + 7)], const Color(0x477C5B34), .7);
      }
      top(x0, x1, y1, z0, z1, lit);
      poly(face(x0, x1, y1 - e, y1, z0), c);
      top(x0 - 3, x0 + 4, y1, z0, z1, lit);
      poly(face(x0 - 3, x0 + 4, y0, y1, z0), c);
    }

    shadow(pj(0, -104, _deep / 2), 215, .32, dark ? .55 : .35);
    book(-92, 100, -104, -55, -2, _deep - 4, s.book1);
    book(-98, 88, -54, -6, 2, _deep - 14, s.book2);
    shadow(pj(0, -5, _deep * .4), 130, .3, .4);

    // ---- covers
    void cover(_P hinge, double a, {required bool isFront}) {
      const cl = _len + 7, z0 = -6.0, z1 = _deep + 6;
      final ca = math.cos(a), sa = math.sin(a), ex = hinge.x + cl * ca, ey = hinge.y + cl * sa;
      Offset on(double u, double v) => pj(_mix(hinge.x, ex, u), _mix(hinge.y, ey, u), _mix(z0, z1, v));
      final outside = isFront ? a < pi / 2 : a > pi / 2;
      final board = [on(0, 0), on(1, 0), on(1, 1), on(0, 1)];
      poly([on(0, 0), on(1, 0), pj(ex, ey - 4, z0), pj(hinge.x, hinge.y - 4, z0)], _shade(s.coverDark, .8));
      polyG(board, outside ? ui.Gradient.linear(board[0], board[2], [s.coverDark, s.cover, _shade(s.cover, .82)], const [0, .12, 1]) : ui.Gradient.linear(board[0], board[2], const [Color(0xFFD8C096), Color(0xFFF0E0BD)]));
      stroke([on(0, 0), on(1, 0)], _shade(s.cover, 1.25), 2.6 * sc);
      if (!outside || (a - pi / 2).abs() < .12) return;
      List<Offset> art(List<(double, double)> p) => [for (final (u, v) in p) on(u, v)];
      stroke(art(const [(.07, .05), (.93, .05), (.93, .95), (.07, .95), (.07, .05)]), gold.withValues(alpha: .9), 1.6 * sc);
      stroke(art(const [(.105, .075), (.895, .075), (.895, .925), (.105, .925), (.105, .075)]), gold.withValues(alpha: .45), .8 * sc);
      if (!isFront) {
        final star = art([
          for (var i = 0; i <= 16; i++) (.5 + math.cos(i * pi / 8 + pi / 8) * (i.isOdd ? .13 : .2), .5 + math.sin(i * pi / 8 + pi / 8) * (i.isOdd ? .13 : .2) * .71),
        ]);
        poly(star, gold.withValues(alpha: .22));
        stroke(star, gold.withValues(alpha: .9), 1.2 * sc);
        return;
      }
      // the logo: a page with a folded corner and an arched door
      poly(art(const [(.27, .33), (.27, .83), (.6, .83), (.73, .73), (.73, .33)]), const Color(0xFFFFF4E3));
      poly(art(const [(.6, .83), (.6, .73), (.73, .73)]), gold);
      poly(
        art([
          const (.375, .33),
          for (var i = 0; i <= 12; i++) (.5 + math.cos(pi - pi * i / 12) * .125, .33 + .33 * (.55 + math.sin(pi * i / 12) * .33 + (i == 6 ? .12 : 0))),
          const (.625, .33),
        ]),
        s.coverDark,
      );
      final o = on(.5, .17), dx = (on(.6, .17) - o) / (cl * .1), dz = (on(.5, .27) - o) / ((z1 - z0) * .1);
      final name = _text('Auraaq', TextStyle(fontFamily: 'Fraunces', fontSize: 26, fontWeight: FontWeight.w600, color: gold));
      canvas
        ..save()
        ..transform((Matrix4.identity()
              ..setEntry(0, 0, dx.dx)
              ..setEntry(1, 0, dx.dy)
              ..setEntry(0, 1, -dz.dx)
              ..setEntry(1, 1, -dz.dy)
              ..setEntry(0, 3, o.dx)
              ..setEntry(1, 3, o.dy))
            .storage);
      name.paint(canvas, Offset(-name.width / 2, -name.height / 2));
      canvas.restore();
      name.dispose();
    }

    // ---- pages
    _Page page(int k) {
      final u = k / (_pages - 1);
      final a = _clamp(_ease((t - .17 - .40 * u) / .27) * pi, back, math.max(back, front));
      final rx = _mix(hf.x, hb.x, u), ry = _mix(hf.y, hb.y, u) + 1, ca = math.cos(a), sa = math.sin(a), flat = ca * ca;
      final rest = (ca > 0 ? 1 - u : u) * _thick * .92 + 2, len = _len * (1 - .035 * open * flat * (2 * u - 1).abs());
      final ex = rx + len * ca, ey = ry + len * sa * .97 + flat * (rest - ry);
      final root = _mix(a, pi / 2, .8 * open);
      final x1 = rx + len * .34 * math.cos(root), y1 = ry + len * .30 * open * math.sin(root) * _mix(1, .55, flat) + (1 - open) * len * .34 * sa;
      final tip = a - .42 * sa * open * _clamp(ca * 1.6, -1, 1);
      final x2 = ex - len * .42 * math.cos(tip), y2 = ey - len * .42 * math.sin(tip) * _mix(1, .9, flat);
      return (
        angle: a,
        k: k,
        pts: [
          for (var i = 0; i <= 8; i++)
            () {
              final q = i / 8, v = 1 - q, c0 = v * v * v, c1 = 3 * v * v * q, c2 = 3 * v * q * q, c3 = q * q * q;
              return (x: c0 * rx + c1 * x1 + c2 * x2 + c3 * ex, y: c0 * ry + c1 * y1 + c2 * y2 + c3 * ey);
            }(),
        ],
      );
    }

    void paintPage(_Page p, {required bool top}) {
      final near = [for (final q in p.pts) pj(q.x, q.y, 0)], back = [for (final q in p.pts.reversed) pj(q.x, q.y, _deep)];
      final lit = (.80 + .20 * math.cos(p.angle).abs()) * (p.k.isOdd ? 1 : .965);
      Color c(double k) => _shade(const Color(0xFFFCEED0), lit * k);
      polyG([...near, ...back], ui.Gradient.linear(near.first, near.last + const Offset(.01, 0), [c(.56), c(.86), c(1)], const [0, .28, 1]));
      stroke(near, p.k % 3 == 0 ? const Color(0xE6CE8C5C) : const Color(0x9E784E2C), .9 * sc);
      if (!top || open <= .5) return;
      final ink = const Color(0xFF5B4A38).withValues(alpha: .34 * _clamp((open - .5) * 3));
      for (var i = 0; i < 11; i++) {
        stroke([for (final q in p.pts.sublist(2, i % 4 == 3 ? 6 : 8)) pj(q.x, q.y + .4, _deep * (.12 + .07 * i))], ink, 1.5 * sc);
      }
    }

    final right = <_Page>[], left = <_Page>[];
    for (var k = 0; k < _pages; k++) {
      final p = page(k);
      (p.angle < pi / 2 ? right : left).add(p);
    }
    // each side from the bottom up
    if (back < pi / 2) cover(hb, back, isFront: false);
    if (front >= pi / 2) cover(hf, front, isFront: true);
    poly([pj(hf.x, hf.y, -6), pj(hb.x, hb.y, -6), pj(hb.x, hb.y, _deep + 6), pj(hf.x, hf.y, _deep + 6)], s.coverDark);
    for (var i = right.length - 1; i >= 0; i--) {
      paintPage(right[i], top: i == 0);
    }
    for (var i = 0; i < left.length; i++) {
      paintPage(left[i], top: i == left.length - 1);
    }
    if (front < pi / 2) cover(hf, front, isFront: true);
    if (back >= pi / 2) cover(hb, back, isFront: false);
    stroke([pj(hf.x, hf.y, -6), pj(hb.x, hb.y, -6)], _shade(s.cover, 1.1), 4 * sc);

    // ---- dust in the light, and the letters
    if (light > .01) {
      final c = dark ? const Color(0xFFFFE9B0) : gold;
      for (final m in _motes) {
        final p = (clock / 9 * (.5 + m.c) + m.d) % 1, a = pi * (.12 + .76 * m.a) + math.sin(clock / 1.3 + m.b * 9) * .06, r = (60 + p * 330) * sc;
        canvas.drawCircle(heart + Offset(math.cos(a), -math.sin(a)) * r, (.7 + m.c * 1.9) * sc, fill..shader = null..color = c.withValues(alpha: _clamp(light * math.sin(p * pi) * (.35 + .6 * m.b))));
      }
    }
    if (letters && t > .24 && t < .9) _paintWord(canvas, heart, sc, s, gold);
  }

  /// The five letters of the name never join, so each can fly out of the pages by itself.
  void _paintWord(Canvas canvas, Offset heart, double sc, _Scene s, Color gold) {
    final style = TextStyle(fontFamily: 'ScheherazadeNew', fontSize: 82 * sc, color: dark ? const Color(0xFFFFF3D0) : s.coverDark, shadows: dark ? [Shadow(color: gold, blurRadius: 18 * sc)] : null);
    final glyphs = [for (final ch in _word) _text(ch, style, TextDirection.rtl)];
    var x = heart.dx + glyphs.fold(0.0, (a, g) => a + g.width) / 2;
    for (var i = 0; i < glyphs.length; i++) {
      final g = glyphs[i], home = Offset(x - g.width / 2, heart.dy - 222 * sc), side = i.isOdd ? -1.0 : 1.0;
      x -= g.width;
      final k = _ease((t - .24 - i * .03) / .17) * (1 - _ease((t - .70 - i * .015) / .13));
      if (k < .01) continue;
      final from = heart + Offset(side * (18 + i * 7) * sc, -30 * sc);
      final at = Offset.lerp(from, home, k)! + Offset(math.sin(k * math.pi) * side * 46 * sc, math.sin(clock / .9 + i) * 3 * sc * k);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate((1 - k) * side * 1.1)
        ..scale(_mix(.25, 1, k));
      final base = g.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      if (k > .6) {
        g.paint(canvas, Offset(-g.width / 2, -base));
      } else {
        canvas.saveLayer(Rect.fromLTWH(-g.width, -base - 20 * sc, g.width * 2, g.height + 40 * sc), Paint()..color = Colors.black.withValues(alpha: _clamp(k * 1.67)));
        g.paint(canvas, Offset(-g.width / 2, -base));
        canvas.restore();
      }
      canvas.restore();
    }
    for (final g in glyphs) {
      g.dispose();
    }
  }

  static TextPainter _text(String s, TextStyle style, [TextDirection dir = TextDirection.ltr]) => TextPainter(text: TextSpan(text: s, style: style), textDirection: dir)..layout();

  @override
  bool shouldRepaint(BookPainter o) => o.t != t || o.clock != clock || o.palette != palette || o.dark != dark || o.letters != letters;
}
