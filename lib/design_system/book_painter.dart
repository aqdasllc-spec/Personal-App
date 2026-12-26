import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'tokens.dart';

const _covers = {
  AppPalette.emerald: (Color(0xFF12694F), Color(0xFF073B2C)),
  AppPalette.plum: (Color(0xFF6A2459), Color(0xFF36102F)),
  AppPalette.midnight: (Color(0xFF24406E), Color(0xFF101D38)),
  AppPalette.ink: (Color(0xFF3A3938), Color(0xFF191818)),
};

/// Text over the book's quiet background.
Color bookSceneText(bool dark) => dark ? const Color(0xFFFDF6E4) : const Color(0xFF1C1A17);

typedef _On = Offset Function(double u, double v);

/// One book, seen straight from the front. At [t] = 0 it is closed; the cover opens (.12 to .36), the pages turn one after
/// the other (.24 to .62) up to the title page; from .74 the book closes on its other side.
/// With [into] going from 0 to 1 the viewer moves into the right page until it is the whole screen, in the colour [bg].
class BookPainter extends CustomPainter {
  BookPainter({required this.t, required this.palette, required this.dark, required this.bg, this.into = 0, this.title = true, this.quran = false});
  final double t, into;
  final AppPalette palette;
  final bool dark;
  final Color bg;

  /// The name on the title page (not when one of the reader's own books opens).
  final bool title;

  /// The Quran: bound on its right side, its own cover, and pages with nothing on them but a frame and lines.
  final bool quran;

  static const _leaves = 7, _strips = 14;
  static const _paper = Color(0xFFFBF5E8), _inkLine = Color(0xFF6B5D4C);

  static double _c(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
  static double _mix(double a, double b, double k) => a + (b - a) * k;
  static double _ease(double a, double b, double x) => Curves.easeInOutCubic.transform(_c((x - a) / (b - a)));

  @override
  void paint(Canvas canvas, Size size) {
    const pi = math.pi;
    final (cover, coverDark) = _covers[palette]!;
    final gold = palette.deep.gold;
    final w = size.width, h = size.height;
    final front = _ease(.12, .36, t) * pi, back = _ease(.74, .96, t) * pi;
    final open = math.sin(front / 2) * math.cos(back / 2);
    final rise = Curves.easeOutCubic.transform(_c(t / .10));

    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    // a soft light behind the book
    final mid = Offset(w / 2, h * .5), halo = math.max(w, h) * .55;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = ui.Gradient.radial(mid, halo, [Color.lerp(cover, gold, .35)!.withValues(alpha: (dark ? .34 : .16) * rise), cover.withValues(alpha: 0)]),
    );

    final pw = math.min(w * .42, h * .30) * _mix(1.28, 1, open), ph = pw * 1.42;
    final spine = Offset(mid.dx - pw / 2 * (math.cos(front) + math.cos(back)) / 2, mid.dy + (1 - rise) * 26);

    // moving into the right page
    canvas.save();
    if (quran) {
      canvas
        ..translate(w, 0)
        ..scale(-1, 1);
    }
    if (into > 0) {
      final k = _mix(1, math.max(w / pw, h / ph) * 1.25, Curves.easeInQuad.transform(_c(into / .85)));
      final at = spine + Offset(pw / 2, 0), to = Offset.lerp(at, mid, Curves.easeInOut.transform(into))!;
      canvas
        ..translate(to.dx, to.dy)
        ..scale(k)
        ..translate(-at.dx, -at.dy);
    }

    // x to the right, y down from the middle, z towards the viewer
    final eye = pw * 5;
    Offset pj(double x, double y, double z) {
      final k = eye / (eye - z);
      return Offset(spine.dx + x * k, spine.dy + y * k);
    }

    final fill = Paint(), line = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    void quad(Offset a, Offset b, Offset c, Offset d, Color col) => canvas.drawPath(Path()..addPolygon([a, b, c, d], true), fill..shader = null..color = col);
    void stroke(List<Offset> p, Color c, double width, {bool close = false}) => canvas.drawPath(Path()..addPolygon(p, close), line..color = c..strokeWidth = width * pw);

    /// A stiff or bent sheet hinged on the spine; gives the place of a point on it.
    _On sheet(double a, {double bend = 0, double grow = 0, double lift = 0}) {
      final xs = <double>[0], zs = <double>[lift];
      final len = (pw + grow) / _strips;
      for (var i = 0; i < _strips; i++) {
        final u = (i + .5) / _strips, g = (a + bend * (2 * u - 1)).clamp(0.0, pi);
        xs.add(xs.last + math.cos(g) * len);
        zs.add(zs.last + math.sin(g) * len);
      }
      return (u, v) {
        final p = _c(u) * _strips, i = math.min(p.floor(), _strips - 1), f = p - i;
        return pj(_mix(xs[i], xs[i + 1], f), (v - .5) * (ph + grow * 2), _mix(zs[i], zs[i + 1], f));
      };
    }

    void surface(_On on, Color c, double Function(double u) lit) {
      for (var i = 0; i < _strips; i++) {
        final a = i / _strips, b = math.min(1.0, (i + 1.06) / _strips); // a hair of overlap: no seams
        quad(on(a, 0), on(b, 0), on(b, 1), on(a, 1), Color.lerp(Colors.black, c, _c(lit((a + b) / 2)))!);
      }
    }

    /// What is printed on a page: the things the app is for, only hinted at.
    void print(_On on, int n, bool leftHand, double strength) {
      double x(double u) => leftHand ? 1 - u : u; // u counts from the reader's left
      Offset at(double u, double v) => on(x(u), v);
      final ink = _inkLine.withValues(alpha: .34 * strength), rich = Color.lerp(cover, _paper, .12)!.withValues(alpha: .75 * strength), g = gold.withValues(alpha: strength);
      void row(double v, double a, double b, [Color? c, double t = .012]) => stroke([for (var i = 0; i <= 6; i++) at(_mix(a, b, i / 6), v)], c ?? ink, t);
      if (quran) {
        stroke([at(.09, .07), at(.91, .07), at(.91, .93), at(.09, .93)], g, .012, close: true);
        stroke([at(.13, .098), at(.87, .098), at(.87, .902), at(.13, .902)], rich, .006, close: true);
        for (var i = 0; i < 9; i++) {
          row(.20 + i * .075, .20, .80);
        }
        return;
      }
      switch (n % 4) {
        case 0: // a chapter
          row(.17, .16, .58, rich, .024);
          for (var i = 0; i < 11; i++) {
            row(.27 + i * .056, .16, i % 5 == 4 ? .55 : .84);
          }
        case 1: // a list with ticks
          row(.17, .16, .46, rich, .024);
          for (var i = 0; i < 6; i++) {
            final v = .30 + i * .1;
            stroke([at(.16, v), at(.195, v + .022), at(.26, v - .028)], i < 4 ? g : ink, .016);
            row(v, .34, i.isOdd ? .70 : .84);
          }
        case 2: // an arch
          List<Offset> arch(double k) => [
            at(.5 - .24 * k, .5 + .24 * k),
            for (var i = 0; i <= 14; i++) at(.5 - math.cos(pi * i / 14) * .24 * k, .5 - (.02 + math.pow(math.sin(pi * i / 14), .8) * .22) * k),
            at(.5 + .24 * k, .5 + .24 * k),
          ];
          stroke([at(.12, .09), at(.5, .09), at(.88, .09), at(.88, .91), at(.5, .91), at(.12, .91)], g, .010, close: true);
          stroke(arch(1), g, .016, close: true);
          stroke(arch(.78), rich, .010, close: true);
        default: // a paper with its picture
          stroke([at(.16, .15), at(.84, .15), at(.84, .43), at(.16, .43)], rich, .013, close: true);
          stroke([at(.24, .22), at(.40, .22), at(.40, .36), at(.24, .36)], g, .013, close: true);
          row(.25, .49, .76);
          row(.32, .49, .67);
          for (var i = 0; i < 7; i++) {
            row(.53 + i * .056, .16, i == 6 ? .5 : .84);
          }
      }
    }

    double angle(int k) => _ease(.24 + .036 * k, .40 + .036 * k, t) * pi;
    final turned = [for (var k = 0; k < _leaves; k++) angle(k)];
    final gone = turned.where((a) => a >= pi - .001).length, lying = turned.where((a) => a <= .001).length;

    // ---- the shadow under the book
    final l = back > 0 ? -pw : -pw * _c(-math.cos(front)), r = pw * _c(math.cos(back));
    if (r - l > 1) {
      final box = Rect.fromLTRB(spine.dx + l - pw * .02, spine.dy - ph / 2, spine.dx + r + pw * .02, spine.dy + ph / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.translate(0, ph * .045), Radius.circular(pw * .06)),
        Paint()
          ..color = Colors.black.withValues(alpha: (dark ? .55 : .26) * rise)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, pw * .09),
      );
    }

    // ---- covers
    void board(double a, {required bool isFront}) {
      final on = sheet(a, grow: pw * .035), outside = isFront ? a < pi / 2 : a > pi / 2;
      final glare = .80 + .20 * math.cos(a).abs();
      if (!outside) {
        surface(on, Color.lerp(cover, _paper, .12)!, (u) => glare);
        return;
      }
      surface(on, cover, (u) => glare * (u < .07 ? .72 : 1.0 - .16 * u));
      final fade = _c((math.cos(a).abs() - .08) * 4);
      if (fade <= 0) return;
      final g = gold.withValues(alpha: fade);
      double x(double u) => isFront ? u : 1 - u;
      stroke([on(.075, 0), on(.075, 1)], coverDark.withValues(alpha: .7 * fade), .012);
      stroke([on(.14, .055), on(.93, .055), on(.93, .945), on(.14, .945)], g, .011, close: true);
      stroke([on(.17, .076), on(.90, .076), on(.90, .924), on(.17, .924)], gold.withValues(alpha: .45 * fade), .005, close: true);
      if (quran) {
        final m = on(.535, .5), side = pw * .30 * math.cos(a).abs();
        for (final (k, width) in const [(1.0, .013), (.86, .006)]) {
          for (final turn in const [0.0, pi / 4]) {
            stroke([for (var i = 0; i < 4; i++) m + Offset(math.cos(turn + i * pi / 2) * side * k, math.sin(turn + i * pi / 2) * pw * .30 * k)], gold.withValues(alpha: fade * (width > .01 ? 1 : .6)), width, close: true);
          }
        }
        if (isFront) _onSheet(canvas, on, .535, .485, 'قرآن', TextStyle(fontFamily: 'ScheherazadeNew', color: g), pw * .20, mirrored: true);
      } else {
        // the logo: a page with a folded corner, and a door with light inside
        Offset at(double px, double py) => on(x(.535) + (px - 50) * .0088, .42 + (py - 50) * .0062);
        List<Offset> curve(List<double> p) => [
          for (var i = 0; i <= 8; i++)
            () {
              final q = i / 8, r = 1 - q;
              double b(int o) => r * r * r * p[o] + 3 * r * r * q * p[o + 2] + 3 * r * q * q * p[o + 4] + q * q * q * p[o + 6];
              return at(b(0), b(1));
            }(),
        ];
        void shape(List<Offset> p, Color c) => canvas.drawPath(Path()..addPolygon(p, true), fill..shader = null..color = c.withValues(alpha: fade));
        if (isFront) {
          shape([at(23, 20), at(28, 15), at(57, 15), at(77, 35), at(77, 80), at(72, 85), at(28, 85), at(23, 80)], const Color(0xFFFFF6E6));
          shape([at(57, 15), at(77, 35), at(61, 35), at(57, 31)], gold);
        }
        shape([at(36.5, 85), ...curve(const [36.5, 60.5, 36.5, 51.5, 42, 46, 50, 40]), ...curve(const [50, 40, 58, 46, 63.5, 51.5, 63.5, 60.5]), at(63.5, 85)], coverDark);
        shape([at(41.5, 85), ...curve(const [41.5, 61.5, 41.5, 55, 45, 51, 50, 46.8]), ...curve(const [50, 46.8, 55, 51, 58.5, 55, 58.5, 61.5]), at(58.5, 85)], gold);
        if (isFront) _onSheet(canvas, on, .535, .765, 'Auraaq', TextStyle(fontFamily: 'Fraunces', fontWeight: FontWeight.w600, color: g), pw * .135);
      }
      // a glint that passes once over the closed book
      final gl = _c((t - .01) / .13);
      if (isFront && gl > 0 && gl < 1) {
        final a0 = on(0, 0), b0 = on(1, 1), p = _mix(-.4, 1.4, gl);
        canvas.drawPath(
          Path()..addPolygon([on(0, 0), on(1, 0), on(1, 1), on(0, 1)], true),
          Paint()..shader = ui.Gradient.linear(Offset.lerp(a0, b0, p - .22)!, Offset.lerp(a0, b0, p + .22)!, [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .22), Colors.white.withValues(alpha: 0)], const [0, .5, 1]),
        );
      }
    }

    /// The pages that lie flat on one side, with their edges.
    void block(double side, int sheets, int? page) {
      final flat = sheet(side > 0 ? 0 : pi), edge = 2 + sheets * .55;
      for (var i = edge.ceil(); i >= 1; i--) {
        final d = i * pw * .006 * side;
        final a = flat(0, 0), b = flat(1, 1);
        canvas.drawRect(Rect.fromPoints(a, b.translate(d, i * pw * .003)), fill..shader = null..color = Color.lerp(_paper, _inkLine, i.isEven ? .16 : .34)!);
      }
      final near = flat(0, 0), far = flat(1, 1);
      canvas.drawRect(Rect.fromPoints(near, far), fill..color = _paper);
      // the page dips softly into the fold
      canvas.drawRect(
        Rect.fromPoints(near, far),
        Paint()..shader = ui.Gradient.linear(near, Offset(far.dx, near.dy), [_inkLine.withValues(alpha: .42), _inkLine.withValues(alpha: .12), _inkLine.withValues(alpha: 0), _inkLine.withValues(alpha: .05)], const [0, .06, .2, 1]),
      );
      if (page != null) print(flat, page, side < 0, 1);
    }

    if (back < pi / 2) board(back, isFront: false);
    if (front >= pi / 2) board(front, isFront: true);
    if (back < .02) {
      block(1, lying, lying == 0 ? null : (_leaves - lying) * 2);
    } else if (back < pi / 2) {
      surface(sheet(back), _paper, (u) => .8 + .2 * math.cos(back));
    }
    if (gone > 0 && back < pi - .02) block(-1, gone, gone * 2 - 1);
    if (lying == 0 && title && back < .02) {
      final o = _ease(.50, .66, t) * (1 - _c(into * 2.4));
      if (o > 0) {
        _onSheet(canvas, sheet(0), .5, .47, quran ? 'القرآن الكريم' : 'اوراق', TextStyle(fontFamily: 'ScheherazadeNew', color: Color.lerp(cover, coverDark, .4)!.withValues(alpha: o)), pw * (quran ? .17 : .34), mirrored: quran);
        stroke([sheet(0)(.40, .70), sheet(0)(.60, .70)], gold.withValues(alpha: o), .012);
      }
    }

    // ---- the pages in the air: right ones from the lowest up, then left ones
    void leaf(int k) {
      final a = turned[k];
      if (a <= .001 || a >= pi - .001) return;
      final s = math.sin(a), left = a > pi / 2;
      // its shadow on the page below it
      final below = sheet(left ? pi : 0), reach = _c(math.cos(a).abs() + .25);
      canvas.drawRect(
        Rect.fromPoints(below(0, 0), below(reach, 1)),
        Paint()..shader = ui.Gradient.linear(below(0, .5), below(reach, .5), [Colors.black.withValues(alpha: .22 * s), Colors.black.withValues(alpha: 0)]),
      );
      final on = sheet(a, bend: math.sin(2 * a) * .55 + s * .18);
      surface(on, _paper, (u) => (left ? .90 : .97) - .16 * s * (left ? 1 - u : u) - .10 * (1 - _c(u / .14)));
      print(on, left ? k * 2 + 1 : k * 2, left, _c(math.cos(a).abs() * 2.2));
    }

    for (var k = _leaves - 1; k >= 0; k--) {
      if (turned[k] <= pi / 2) leaf(k);
    }
    for (var k = 0; k < _leaves; k++) {
      if (turned[k] > pi / 2) leaf(k);
    }
    if (front < pi / 2) board(front, isFront: true);
    if (back >= pi / 2) board(back, isFront: false);

    // ---- a little gold dust out of the open book
    final dust = open * (1 - into) * _c((t - .2) / .1);
    if (dust > .05) {
      for (var i = 0; i < 22; i++) {
        double f(double k) {
          final x = math.sin((i + 1) * k) * 43758.5;
          return x - x.floorToDouble();
        }

        final p = (t * 1.1 * (.6 + f(3.7)) + f(12.9)) % 1;
        canvas.drawCircle(
          spine + Offset((f(78.2) - .5) * pw * 1.7, ph * (.25 - p * 1.0)),
          pw * (.004 + .007 * f(9.1)),
          fill..shader = null..color = gold.withValues(alpha: dust * math.sin(p * pi) * .8),
        );
      }
    }
    canvas.restore();
    // the page takes on the colour of the screen that follows
    if (into > .35) canvas.drawRect(Offset.zero & size, Paint()..color = bg.withValues(alpha: _c((into - .35) / .4)));
  }

  /// Text lying on a sheet: [high] is its size.
  static void _onSheet(Canvas canvas, _On on, double u, double v, String s, TextStyle style, double high, {bool mirrored = false}) {
    final p = TextPainter(text: TextSpan(text: s, style: style.copyWith(fontSize: high)), textDirection: TextDirection.ltr)..layout();
    final o = on(u, v), full = on(1, .5) - on(0, .5), side = on(0, 1) - on(0, 0);
    final unit = side.distance / 1.42;
    if (unit > 0) {
      canvas
        ..save()
        ..transform((Matrix4.identity()
              ..setEntry(0, 0, full.dx / unit)
              ..setEntry(1, 0, full.dy / unit)
              ..setEntry(0, 3, o.dx)
              ..setEntry(1, 3, o.dy))
            .storage);
      if (mirrored) canvas.scale(-1, 1); // the whole picture is mirrored: the letters back again
      p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
      canvas.restore();
    }
    p.dispose();
  }

  @override
  bool shouldRepaint(BookPainter o) => o.t != t || o.into != into || o.palette != palette || o.dark != dark || o.bg != bg || o.title != title || o.quran != quran;
}
