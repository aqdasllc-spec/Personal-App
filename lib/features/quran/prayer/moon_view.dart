import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The moon as it stands at [age] (0 new, 90 first quarter, 180 full): the disc with its seas and craters, drawn
/// here, and the night over the part that is not lit. South of the equator it stands on its head.
class MoonView extends StatelessWidget {
  const MoonView({super.key, required this.age, required this.size, this.south = false, this.glow = false});
  final double age, size;
  final bool south, glow;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(size: Size.square(size), painter: _MoonPainter(age, south, glow)),
    ),
  );
}

// across, down, half width, half height, how dark: the seas as the eye sees them from the north
const _seas = [
  (-.30, -.48, .30, .24, .62), (.25, -.44, .17, .16, .66), (.42, -.14, .22, .17, .70), (.60, -.02, .12, .12, .50), (.76, -.30, .09, .12, .72), //
  (.70, .12, .12, .19, .56), (.50, .28, .09, .10, .54), (-.66, -.14, .20, .42, .56), (-.46, .06, .22, .16, .50), (-.60, .42, .11, .11, .64), //
  (-.24, .36, .20, .14, .50), (.03, -.80, .40, .05, .42), (.04, -.20, .09, .07, .46), (-.10, -.10, .12, .06, .30),
];
const _craters = [
  (-.33, -.17, .05),
  (-.60, -.14, .035),
  (-.14, .68, .055),
  (.10, .52, .03),
  (.30, .62, .04),
  (.05, .30, .03),
  (-.38, .70, .03),
  (.48, .52, .028),
  (.36, -.70, .03),
  (-.55, -.72, .025),
];

class _MoonPainter extends CustomPainter {
  _MoonPainter(this.age, this.south, this.glow);
  final double age;
  final bool south, glow;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2, a = age * math.pi / 180, lit = (1 - math.cos(a)) / 2;
    final small = r < 24;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (south) canvas.rotate(math.pi);
    if (glow) {
      canvas.drawCircle(
        Offset.zero,
        r * 1.5,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFDDE6FF).withValues(alpha: .06 + .2 * lit),
              const Color(0x00DDE6FF),
            ],
            stops: const [.6, 1],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.5)),
      );
    }
    final disc = Rect.fromCircle(center: Offset.zero, radius: r);
    canvas.clipPath(Path()..addOval(disc));
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(.1, -.1),
          radius: .56,
          colors: [Color(0xFFFAF8F1), Color(0xFFEBE9E2), Color(0xFFC4C4C3)],
          stops: [0, .72, 1],
        ).createShader(disc),
    );
    final soft = MaskFilter.blur(BlurStyle.normal, r * .045);
    for (final (x, y, w, h, dark) in _seas) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x * r, y * r), width: w * 2 * r, height: h * 2 * r),
        Paint()
          ..color = const Color(0xFF82858E).withValues(alpha: dark * .8)
          ..maskFilter = soft,
      );
    }
    if (!small) {
      // the bright rays of Tycho, then the craters: a light rim and a little shade
      final tycho = Offset(-.14 * r, .68 * r);
      for (var i = 0; i < 11; i++) {
        final w = i * 2 * math.pi / 11 + .2, far = r * (.3 + .28 * ((i * 5) % 4) / 3);
        canvas.drawLine(
          tycho,
          tycho + Offset(math.cos(w), math.sin(w)) * far,
          Paint()
            ..color = const Color(0x33FFFFFF)
            ..strokeWidth = r * .022
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .015),
        );
      }
      final rnd = math.Random(7);
      for (var i = 0; i < 90; i++) {
        final w = rnd.nextDouble() * 2 * math.pi, d = math.sqrt(rnd.nextDouble()) * r * .96, k = r * (.006 + .018 * rnd.nextDouble());
        canvas.drawCircle(Offset(math.cos(w), math.sin(w)) * d, k, Paint()..color = i.isEven ? const Color(0x2A5C5F69) : const Color(0x40FFFFFF));
      }
      for (final (x, y, k) in _craters) {
        final o = Offset(x * r, y * r);
        canvas.drawCircle(
          o,
          k * r * 1.5,
          Paint()
            ..color = const Color(0x66FFFFFF)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * .02),
        );
        canvas.drawCircle(o, k * r * .8, Paint()..color = const Color(0x4D70737C));
      }
    }
    // the night side: from the unlit edge to the line between day and night
    final waxing = age < 180,
        side = waxing ? -1.0 : 1.0,
        night = Path()
          ..moveTo(0, -1.4 * r)
          ..lineTo(side * 1.5 * r, -1.4 * r)
          ..lineTo(side * 1.5 * r, 1.4 * r)
          ..lineTo(0, 1.4 * r);
    for (var i = 40; i >= 0; i--) {
      final y = i / 20 - 1;
      night.lineTo((waxing ? 1 : -1) * math.cos(a) * math.sqrt(math.max(0, 1 - y * y)) * r, y * r);
    }
    night.close();
    // softer in the middle of the month; a thin crescent keeps its light
    final edge = r * (.008 + math.min(.07, .5 * math.min(lit, 1 - lit)));
    canvas.drawPath(
      night,
      Paint()
        ..color = const Color(0xF50B1120)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, edge),
    );
    canvas.restore();
    // a hairline, so that the new moon has a place too
    canvas.drawCircle(
      size.center(Offset.zero),
      r - .5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x409DAAC1),
    );
  }

  @override
  bool shouldRepaint(_MoonPainter old) => old.age != age || old.south != south || old.glow != glow;
}
