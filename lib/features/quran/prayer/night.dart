import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../design_system/tokens.dart';
import 'prayer.dart';

/// The look of the prayer times, the same in every colour scheme: a night-blue sky with the gold of the sun;
/// in the calm look paper, with ink and one gold.
abstract final class Night {
  static bool get _calm => AppPalette.isCalm;
  static Color _c(int night, int calm) => Color(_calm ? calm : night);
  static Color get top => _c(0xFF172A45, 0xFFFFFFFF);
  static Color get bottom => _c(0xFF0A1122, 0xFFFAF8F3);
  static Color get line => _c(0xFF33445F, 0xFFE2DED4);
  static Color get text => _c(0xFFFFFFFF, 0xFF1C1B19);
  static Color get soft => _c(0xFFD5DCEA, 0xFF45423D);
  static Color get muted => _c(0xFF9DAAC1, 0xFF65615A);
  static Color get gold => _c(0xFFF5B83D, 0xFF7E5A18);
  static Color get goldLight => _c(0xFFFFD983, 0xFF7E5A18);
  static Color get dusk => _c(0xFFEE8A5A, 0xFFA84A17);

  /// The rings of the prayers.
  static Color get prayed => _c(0xFF86D9B0, 0xFF1C1B19);
  static Color get missed => _c(0xFFF09C8E, 0xFFA8432F);

  static BoxDecoration get box => BoxDecoration(
    borderRadius: const BorderRadius.all(Radius.circular(24)),
    border: Border.fromBorderSide(BorderSide(color: line)),
    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
  );

  /// Around the prayer whose time it is.
  static BoxDecoration lit(double radius) => _calm
      ? BoxDecoration(borderRadius: BorderRadius.circular(radius), border: Border.all(color: gold.withValues(alpha: .45)), color: top)
      : BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: const Color(0xFF9A8152)),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A2C5C), Color(0xFF33304A), Color(0xFF5B4524)]),
          boxShadow: [BoxShadow(color: gold.withValues(alpha: .22), blurRadius: 14)],
        );

  static AuraaqColors get colors => _calm ? AppPalette.calm.light : _night;
  static const _night = AuraaqColors(
    bg: Color(0xFF0A1122), surface: Color(0xFF111D33), surface2: Color(0xFF1B2A45), border: Color(0xFF33445F), text: Color(0xFFFFFFFF), textMuted: Color(0xFF9DAAC1), accent: Color(0xFFF5B83D), //
    accentSoft: Color(0xFF2A2C5C), onAccent: Color(0xFF0A1122), brass: Color(0xFFFFD983), danger: Color(0xFFF09A86), warn: Color(0xFFF5B83D), ok: Color(0xFF8FD3A8), info: Color(0xFF8DBBEA),
  );
}

/// The circle of one prayer: its hour of the day as a small picture. The ring says how it stands: green =
/// prayed; red = missed, or its time is over and it is not ticked; gold = its time is now, and how much of it
/// has gone; grey = still to come.
class PrayerDot extends StatelessWidget {
  const PrayerDot({super.key, required this.prayer, required this.value, this.lit = false, this.over = false, this.spent, this.size = 40});
  final Prayer prayer;
  final bool? value;
  final bool lit;

  /// Its time has passed.
  final bool over;

  /// 0 to 1; null when it is not its time.
  final double? spent;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: _DotPainter(prayer, value, lit, over, spent),
    ),
  );
}

class _DotPainter extends CustomPainter {
  _DotPainter(this.p, this.value, this.lit, this.over, this.spent);
  final Prayer p;
  final bool? value;
  final bool lit, over;
  final double? spent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 - 1.5, u = size.width / 40;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = value != null || over ? 1.7 * u : (lit ? 2.6 * u : 1.6 * u)
      ..strokeCap = StrokeCap.round;
    final plain = Night._calm;
    final said = value == true ? Night.prayed : (value == false || over ? Night.missed : null);
    if (plain) {
      // one thin ring and nothing else: whole when prayed, filling while it is its time
      ring.strokeWidth = 1.5 * u;
      canvas.drawCircle(c, r * .62, ring..color = said ?? Night.line);
      if (lit && said == null) canvas.drawArc(Rect.fromCircle(center: c, radius: r * .62), -math.pi / 2, 2 * math.pi * (spent ?? 0).clamp(0.0, 1.0), false, ring..color = Night.gold);
      return;
    }
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF14213A).withValues(alpha: lit ? .35 : 1));
    // a soft light in the ring's colour, strongest at the ring and gone a little way outside it
    final light = said ?? (lit ? Night.gold : null);
    if (light != null) {
      final far = r * (said == null ? 1.36 : 1.5), at = r / far, strong = said == null ? .42 : .30;
      canvas.drawCircle(
        c,
        far,
        Paint()..shader = RadialGradient(colors: [light.withValues(alpha: .05), light.withValues(alpha: .1), light.withValues(alpha: strong), light.withValues(alpha: strong * .4), light.withValues(alpha: 0)], stops: [0, at * .6, at, at + (1 - at) * .4, 1]).createShader(Rect.fromCircle(center: c, radius: far)),
      );
    }
    canvas.drawCircle(c, r, ring..color = said?.withValues(alpha: .62) ?? (lit ? Night.gold.withValues(alpha: .3) : const Color(0xFF465672)));
    if (lit && said == null) canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * (spent ?? 0).clamp(0.0, 1.0), false, ring..color = Night.gold);

    final color = switch (p) {
      Prayer.dhuhr => Night.gold,
      Prayer.asr => Night.gold,
      Prayer.maghrib => Night.dusk,
      _ => Night.soft,
    };
    final fill = Paint()..color = color;
    final ray = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7 * u
      ..strokeCap = StrokeCap.round;
    void rays(Offset o, double from, double to, int n, double a, double b) {
      for (var i = 0; i < n; i++) {
        final x = a + (b - a) * i / (n - 1), d = Offset(math.cos(x), math.sin(x));
        canvas.drawLine(o + d * from, o + d * to, ray);
      }
    }

    void moon(Offset o, double r) => canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: o, radius: r)), Path()..addOval(Rect.fromCircle(center: o + Offset(r * .5, -r * .38), radius: r * .86))),
      Paint()..color = Night.soft,
    );

    switch (p) {
      case Prayer.dhuhr || Prayer.sunrise:
        canvas.drawCircle(c, 5 * u, fill);
        rays(c, 8 * u, 10.5 * u, 9, 0, 2 * math.pi);
      case Prayer.isha:
        moon(c + Offset(-1.5, 1.5) * u, 8 * u);
        canvas.drawCircle(c + Offset(6.5, -5) * u, 1.4 * u, Paint()..color = Night.soft);
        canvas.drawCircle(c + Offset(8.5, .5) * u, 1 * u, Paint()..color = Night.soft);
      default:
        // half a sun on the horizon; at Fajr and Maghrib with the moon
        final o = c + Offset(0, 5) * u;
        canvas.drawArc(Rect.fromCircle(center: o, radius: 5.5 * u), math.pi, math.pi, true, fill);
        canvas.drawLine(o + Offset(-10, 3) * u, o + Offset(10, 3) * u, ray);
        if (p == Prayer.asr) {
          rays(o, 8 * u, 10.5 * u, 5, math.pi * 1.08, math.pi * 1.92);
        } else {
          rays(o, 8 * u, 10 * u, 2, math.pi * 1.12, math.pi * 1.88);
          moon(c + Offset(0, -7) * u, 4 * u);
        }
    }
  }

  @override
  bool shouldRepaint(_DotPainter o) => o.p != p || o.value != value || o.lit != lit || o.over != over || o.spent != spent;
}

/// Whether [p]'s time on that day has passed at [now]: Fajr's at sunrise, the others' when the next one begins.
bool isOver(PrayerDay day, Prayer p, DateTime now) => p != Prayer.isha && !day.times[Prayer.values[p.index + 1]]!.isAfter(now);

/// How much of [p]'s time has gone at [now], 0 to 1.
double spentOf(DateTime at, DateTime until, DateTime now) {
  // after midnight it is still last night's Isha
  final from = at.isAfter(now) ? at.subtract(const Duration(days: 1)) : at;
  return (now.difference(from).inSeconds / math.max(1, until.difference(from).inSeconds)).clamp(0, 1).toDouble();
}

/// "WSW" for 254 degrees.
String windOf(double bearing) => const ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'][((bearing % 360) / 22.5).round() % 16];

/// A small compass whose red end points to the Qibla. It turns with [heading], the way the top of the phone points;
/// without one north is up. The ring is gold when the phone faces the Qibla.
class QiblaNeedle extends StatelessWidget {
  const QiblaNeedle({super.key, required this.bearing, required this.heading, this.size = 34});
  final double bearing, size;
  final ValueNotifier<double?> heading;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: NeedlePainter(bearing, heading));
}

class NeedlePainter extends CustomPainter {
  NeedlePainter(this.bearing, this.heading) : super(repaint: heading);
  final double bearing;
  final ValueNotifier<double?> heading;

  /// How far the arrow is turned from straight up, 0 to 360.
  double get turn => (bearing - (heading.value ?? 0) + 360) % 360;
  bool get facing => heading.value != null && (turn <= 5 || turn >= 355);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 - 1;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = facing ? 2.2 : 1.6
      ..color = facing ? Night.gold : Night.muted.withValues(alpha: .7);
    if (facing) canvas.drawCircle(c, r, Paint()..color = Night.gold.withValues(alpha: .2));
    canvas.drawCircle(c, r, line);
    canvas.translate(c.dx, c.dy);
    canvas.save();
    canvas.rotate(-(heading.value ?? 0) * math.pi / 180);
    for (var i = 0; i < 4; i++) {
      final d = Offset.fromDirection(i * math.pi / 2);
      canvas.drawLine(d * (r - 4.5), d * (r - 2), line);
    }
    canvas.restore();
    canvas.rotate(turn * math.pi / 180);
    Path half(double y) => Path()..addPolygon([Offset(0, y), Offset(r * .24, 0), Offset(-r * .24, 0)], true);
    canvas.drawPath(half(-r * .72), Paint()..color = const Color(0xFFF0624D));
    canvas.drawPath(half(r * .72), Paint()..color = Night.soft);
    canvas.drawCircle(Offset.zero, 1.6, Paint()..color = Night.bottom);
  }

  @override
  bool shouldRepaint(NeedlePainter o) => o.bearing != bearing || o.heading != heading;
}
