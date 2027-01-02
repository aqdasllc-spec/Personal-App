import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../presentation/quran_style.dart' show urduDigits;
import 'night.dart';
import 'prayer.dart' show qiblaBearing;
import 'prayer_ui.dart' show prayerText;
import 'qibla_page.dart' show declinationProvider, headingStreamProvider;

/// Degrees to turn from [from] to [to], the short way round.
double shortWay(double from, double to) => ((to - from + 540) % 360) - 180;

/// The beam goes out from the phone, and the Kaaba stands where it really lies. When the beam meets it, both light up.
void paintBeam(Canvas canvas, Offset center, double radius, {required double? off, required bool facing, required Color ink, required Color gold, required Color paper}) {
  final u = radius / 25.4, c = facing ? gold : ink, d = off?.abs() ?? 180;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(u);
  if (facing) canvas.drawCircle(const Offset(0, -16), 18, Paint()..shader = ui.Gradient.radial(const Offset(0, -16), 18, [gold.withValues(alpha: .3), gold.withValues(alpha: 0)]));
  if (off != null) {
    canvas.drawPath(
      Path()..moveTo(0, 0)..lineTo(-10.5, -25.4)..quadraticBezierTo(0, -31.6, 10.5, -25.4)..close(),
      Paint()..shader = ui.Gradient.linear(const Offset(0, -29), Offset.zero, [c.withValues(alpha: 0), c.withValues(alpha: facing ? .4 : .2), c.withValues(alpha: facing ? .9 : .45)], const [0, .35, 1]),
    );
  }
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = 1.5
    ..color = c;
  canvas.drawCircle(Offset.zero, 3.6, Paint()..color = paper);
  canvas.drawCircle(Offset.zero, 3.6, line);
  canvas.drawCircle(Offset.zero, 1.3, Paint()..color = c);

  final a = (off ?? 0) * math.pi / 180, s = d < 30 ? 1.0 : .86, seen = off == null || facing ? 1.0 : .4 + .5 * ((34 - d) / 27).clamp(0.0, 1.0);
  canvas.translate(math.sin(a) * 20, -math.cos(a) * 20);
  canvas.scale(s);
  final cube = Path()..moveTo(-6.5, -4.8)..lineTo(0, -7.4)..lineTo(6.5, -4.8)..lineTo(6.5, 4.8)..lineTo(0, 7.4)..lineTo(-6.5, 4.8)..close();
  canvas.drawPath(cube, Paint()..color = paper);
  canvas.drawPath(cube, line..color = c.withValues(alpha: seen));
  canvas.drawPath(Path()..moveTo(-6.5, -1.7)..lineTo(0, .7)..lineTo(6.5, -1.7), line..strokeWidth = 1.7);
  canvas.restore();
}

/// The small Qibla on Home: turn with the phone until the beam finds the Kaaba. The phone hums once then. A tap opens the
/// whole page.
class QiblaBeam extends ConsumerStatefulWidget {
  const QiblaBeam({super.key, required this.lat, required this.lng, this.urdu = false});
  final double lat, lng;
  final bool urdu;
  @override
  ConsumerState<QiblaBeam> createState() => _QiblaBeamState();
}

class _QiblaBeamState extends ConsumerState<QiblaBeam> {
  StreamSubscription<Object?>? _sub;
  late final AppLifecycleListener _life;
  double? _heading, _shown;
  bool _facing = false, _away = false, _awake = true;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () {
        _awake = false;
        _follow();
      },
      onShow: () {
        _awake = true;
        _follow();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  /// The compass runs only while this is on the screen.
  void _follow() {
    final go = _awake && mounted && TickerMode.valuesOf(context).enabled;
    if (go == (_sub != null)) return;
    if (!go) {
      _sub?.cancel();
      _sub = null;
      return;
    }
    _sub = ref.read(headingStreamProvider)?.listen((h) => _turned(h.degrees), onError: (Object _) {});
  }

  void _turned(double magnetic) {
    if (!mounted) return;
    final deg = (magnetic + (ref.read(declinationProvider((widget.lat, widget.lng))).value ?? 0) + 360) % 360, was = _heading;
    final h = _heading = was == null ? deg : (was + shortWay(was, deg) * .25 + 360) % 360;
    final d = shortWay(h, qiblaBearing(widget.lat, widget.lng)).abs(), facing = _facing ? d < 7 : d < 2.5;
    if (d > 25) _away = true;
    // only when it was looked for: not each time Home opens on a desk that happens to face it
    if (facing && !_facing && _away) {
      _away = false;
      HapticFeedback.mediumImpact();
    }
    if (facing == _facing && _shown != null && shortWay(_shown!, h).abs() < .5) return;
    setState(() {
      _shown = h;
      _facing = facing;
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(declinationProvider((widget.lat, widget.lng)));
    final q = qiblaBearing(widget.lat, widget.lng), h = _shown, deg = (_facing || h == null ? q : h).round() % 360;
    final color = _facing ? Night.gold : Night.muted;
    return Semantics(
      button: true,
      label: _facing ? 'Facing the Qibla' : 'Qibla, ${q.round()} degrees',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('home-qibla'),
        onTap: () => context.push(Routes.qibla),
        borderRadius: BorderRadius.circular(28),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: Text(widget.urdu ? '${urduDigits(deg)}°' : '$deg°', style: prayerText(16, color))),
            const SizedBox(width: 4),
            // without a compass: where it lies when the phone points north
            CustomPaint(size: const Size.square(56), painter: _BeamPainter(h == null ? null : shortWay(h, q), _facing, q)),
          ],
        ),
      ),
    );
  }
}

class _BeamPainter extends CustomPainter {
  _BeamPainter(this.off, this.facing, this.bearing);
  final double? off;
  final bool facing;
  final double bearing;
  @override
  void paint(Canvas canvas, Size size) => paintBeam(canvas, size.center(Offset.zero), 24, off: off ?? bearing, facing: facing, ink: Night.muted, gold: Night.gold, paper: Night.bottom);
  @override
  bool shouldRepaint(_BeamPainter old) => old.off != off || old.facing != facing || old.bearing != bearing;
}
