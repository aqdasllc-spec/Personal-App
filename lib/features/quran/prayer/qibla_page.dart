import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../design_system/tokens.dart';
import '../presentation/quran_style.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'night.dart';
import 'prayer_ui.dart' show hm;
import 'qibla_beam.dart' show paintBeam;

/// The way the top of the phone points: degrees clockwise from magnetic north, and how strong the magnetic field is
/// (in microtesla; far from 25-65 means the compass needs calibrating or something metal is near).
/// [accuracy] is what the phone says of its compass: 3 good, 2 fair, 1 poor, 0 useless, -1 not known.
typedef Heading = ({double degrees, double field, int accuracy});

/// Works out the heading from the accelerometer (which way is down) and the magnetometer, tilt-compensated
/// (the same arithmetic as Android's SensorManager.getRotationMatrix / getOrientation).
double? headingFrom(List<double> g, List<double> m) {
  final ax = g[0], ay = g[1], az = g[2], ex = m[0], ey = m[1], ez = m[2];
  var hx = ey * az - ez * ay, hy = ez * ax - ex * az, hz = ex * ay - ey * ax;
  final normH = math.sqrt(hx * hx + hy * hy + hz * hz);
  final normA = math.sqrt(ax * ax + ay * ay + az * az);
  if (normH < .1 || normA < .1) return null; // in free fall, or next to a magnet
  hx /= normH;
  hy /= normH;
  hz /= normH;
  final nx = ax / normA, nz = az / normA;
  final my = nz * hx - nx * hz;
  final deg = math.atan2(hy, my) * 180 / math.pi;
  return (deg + 360) % 360;
}

/// The compass: a stream of headings (tests give their own). It can be listened to again and again: the sensors run
/// only while somebody listens.
///
/// Android combines the gyroscope, accelerometer and magnetometer itself (see CompassStream.kt), which is far steadier
/// than the magnetometer alone. Elsewhere the last two are combined here.
final headingStreamProvider = Provider<Stream<Heading>?>((_) {
  if (kIsWeb) return null;
  if (defaultTargetPlatform == TargetPlatform.android) {
    return const EventChannel('auraaq/compass').receiveBroadcastStream().map((e) {
      final l = e as List;
      return (degrees: (l[0] as num).toDouble(), field: (l[1] as num).toDouble(), accuracy: (l[2] as num).toInt());
    });
  }
  return defaultTargetPlatform == TargetPlatform.iOS ? sensorHeadings() : null;
});

/// Headings from the accelerometer and the magnetometer.
Stream<Heading> sensorHeadings({Stream<AccelerometerEvent>? gravity, Stream<MagnetometerEvent>? magnet}) {
  final out = StreamController<Heading>.broadcast();
  List<double>? g;
  StreamSubscription<AccelerometerEvent>? a;
  StreamSubscription<MagnetometerEvent>? m;
  out.onListen = () {
    a = (gravity ?? accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)).listen((e) => g = [e.x, e.y, e.z], onError: out.addError);
    m = (magnet ?? magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval)).listen((e) {
      final gg = g;
      if (gg == null) return;
      final h = headingFrom(gg, [e.x, e.y, e.z]);
      if (h != null) out.add((degrees: h, field: math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z), accuracy: -1));
    }, onError: out.addError);
  };
  out.onCancel = () {
    a?.cancel();
    m?.cancel();
  };
  return out.stream;
}

/// How far true north is from magnetic north here (degrees, east positive), from the phone's model of the Earth's field.
final declinationProvider = FutureProvider.family<double, (double, double)>((ref, at) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return 0;
  try {
    return await const MethodChannel('auraaq/battery').invokeMethod<double>('declination', {'lat': at.$1, 'lng': at.$2}) ?? 0;
  } catch (_) {
    return 0;
  }
});

String compassPoint(double deg) {
  const names = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
  return names[((deg % 360) / 22.5).round() % 16];
}

class QiblaPage extends ConsumerStatefulWidget {
  const QiblaPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<QiblaPage> createState() => _QiblaPageState();
}

class _QiblaPageState extends ConsumerState<QiblaPage> {
  StreamSubscription<Heading>? _sub;
  Timer? _tick, _silent;
  double? _heading; // smoothed, true north
  double _field = 45;
  int _accuracy = -1;
  bool _noSensor = false, _wasFacing = false;

  /// The user is pointing the top of the phone at the sun: without a compass the dial is then right as it is; with
  /// one, the difference becomes [_fix].
  bool _bySun = false;

  /// Degrees added to the compass since it was set by the sun (for this visit: the error changes with the place).
  double? _fix;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {}); // the sun moves on
    });
    final stream = ref.read(headingStreamProvider);
    if (stream == null) {
      _noSensor = true;
      return;
    }
    _silent = Timer(const Duration(seconds: 5), () {
      if (mounted && _heading == null) setState(() => _noSensor = true);
    });
    _sub = stream.listen((h) {
      final s = ref.read(prayerSettingsProvider);
      final decl = s.hasLocation ? (ref.read(declinationProvider((s.lat!, s.lng!))).value ?? 0) : 0;
      final trueDeg = (h.degrees + decl + 360) % 360;
      final prev = _heading;
      // smooth the needle, going the short way round
      final next = prev == null ? trueDeg : (prev + _shortest(prev, trueDeg) * .25 + 360) % 360;
      if (mounted) {
        setState(() {
          _noSensor = false;
          _heading = next;
          _field = h.field;
          _accuracy = h.accuracy;
        });
      }
    }, onError: (Object _) {
      if (mounted) setState(() => _noSensor = true);
    });
  }

  static double _shortest(double from, double to) => ((to - from + 540) % 360) - 180;

  @override
  void dispose() {
    _tick?.cancel();
    _silent?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider);
    if (s.hasLocation) ref.watch(declinationProvider((s.lat!, s.lng!)));
    final body = TextStyle(color: QuranColors.creamMuted, fontSize: 15, height: 1.45);
    return Scaffold(
      backgroundColor: QuranColors.velvetDeep,
      appBar: AppBar(backgroundColor: QuranColors.velvetDeep, surfaceTintColor: Colors.transparent, foregroundColor: QuranColors.cream, title: const Text('Qibla')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            key: const Key('qibla-page'),
            padding: const EdgeInsets.fromLTRB(Space.s24, Space.s8, Space.s24, Space.s32),
            children: s.hasLocation ? _finder(s, body) : [Text('Set your place on the prayer times page first.', style: body)],
          ),
        ),
      ),
    );
  }

  List<Widget> _finder(PrayerSettings s, TextStyle body) {
    final now = (widget.now ?? DateTime.now)();
    final qibla = qiblaBearing(s.lat!, s.lng!), sun = sunPosition(s.lat!, s.lng!, now);
    final sunUp = sun.altitude > 0, overhead = sun.altitude > 70;
    final bySun = _bySun && sunUp && !overhead;
    final live = !_noSensor && _heading != null, aimed = bySun && !live;
    final h = aimed ? sun.azimuth : (live ? (_heading! + (_fix ?? 0) + 360) % 360 : 0.0);
    final off = live ? _shortest(h, qibla) : null;
    final facing = live && !bySun && off!.abs() <= 4;
    if (facing && !_wasFacing) HapticFeedback.mediumImpact();
    _wasFacing = facing;
    final poor = live && _fix == null && (_field < 20 || _field > 75 || _accuracy == 0 || _accuracy == 1);
    final atSun = live && sunUp && _shortest(h, sun.azimuth).abs() <= 8;
    final hint = bySun
        ? 'Point the top of the phone at the sun'
        : _noSensor
        ? 'This phone has no working compass.'
        : !live
        ? 'Looking for the compass…'
        : facing
        ? 'You are facing the Qibla'
        : 'Turn ${off! > 0 ? 'right' : 'left'} ${off.abs().round()}°';
    var sunrise = prayerDay(s, now).times[Prayer.sunrise]!;
    if (!sunrise.isAfter(now)) sunrise = prayerDay(s, DateTime(now.year, now.month, now.day + 1)).times[Prayer.sunrise]!;
    final tip = aimed
        ? 'Now the Kaaba mark shows the way. Use your shadow to line up; do not look straight at the sun.'
        : bySun
        ? 'Hold it flat and use your shadow to line up; do not look straight at the sun.'
        : poor
        ? 'The compass is disturbed. Move away from metal and magnets, and wave the phone in a figure 8.'
        : _fix != null
        ? 'Set by the sun: the compass was ${_fix!.abs().round()}° off.'
        : !sunUp
        ? 'The sun is down. You can check with it after ${hm(context, sunrise)}.'
        : overhead
        ? 'The sun is almost overhead now. To check with it, try when it is lower.'
        : _noSensor
        ? 'You can use the sun instead.'
        : atSun
        ? 'The real sun should be straight ahead now. If it is not, set the compass by it.'
        : 'To check: turn until the sun mark is at the top. The real sun should be straight ahead.';
    final km = '${kaabaDistance(s.lat!, s.lng!)}'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          hint,
          key: const Key('qibla-hint'),
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: Faces.title, fontSize: bySun ? 22 : 28, height: 1.3, fontWeight: FontWeight.w600, color: facing ? QuranColors.gold : QuranColors.cream),
        ),
      ),
      const SizedBox(height: Space.s24),
      ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            key: const Key('qibla-dial'),
            painter: AppPalette.isCalm
                ? _BeamDial(heading: h, qibla: qibla, sun: sunUp ? sun.azimuth : null, facing: facing, off: live || aimed ? _shortest(h, qibla) : null)
                : _DialPainter(heading: h, qibla: qibla, sun: sunUp ? sun.azimuth : null, facing: facing, turn: live && !bySun ? off : null, colors: (QuranColors.gold, QuranColors.cream, QuranColors.creamMuted, QuranColors.velvet)),
          ),
        ),
      ),
      const SizedBox(height: Space.s24),
      Text('${qibla.round()}° from north, ${compassPoint(qibla)} · $km km', key: const Key('qibla-bearing'), textAlign: TextAlign.center, style: body.copyWith(color: QuranColors.goldLight, fontWeight: FontWeight.w600)),
      const SizedBox(height: Space.s8),
      Text(tip, key: const Key('qibla-tip'), textAlign: TextAlign.center, style: body.copyWith(color: poor ? QuranColors.gold : null)),
      if ((sunUp && !overhead) || _fix != null)
        Padding(
          padding: const EdgeInsets.only(top: Space.s16),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: Space.s12,
            runSpacing: Space.s8,
            children: [
              if (bySun && live)
                FilledButton(
                  key: const Key('qibla-sun-set'),
                  style: FilledButton.styleFrom(backgroundColor: QuranColors.gold, foregroundColor: QuranColors.velvetDeep, shape: const StadiumBorder()),
                  onPressed: () => setState(() {
                    _fix = _shortest(_heading!, sun.azimuth);
                    _bySun = false;
                  }),
                  child: const Text('It points at the sun'),
                ),
              OutlinedButton.icon(
                key: const Key('qibla-sun'),
                style: OutlinedButton.styleFrom(foregroundColor: QuranColors.cream, side: BorderSide(color: QuranColors.creamMuted.withValues(alpha: .5)), minimumSize: const Size(48, 48)),
                onPressed: () => setState(() {
                  if (_fix != null) {
                    _fix = null;
                  } else {
                    _bySun = !_bySun;
                  }
                }),
                icon: Icon(bySun || _fix != null ? Icons.close : Icons.wb_sunny_outlined, size: 20),
                label: Text(bySun ? 'Cancel' : (_fix != null ? 'Undo' : (live ? 'Set it by the sun' : 'Find it by the sun'))),
              ),
            ],
          ),
        ),
    ];
  }
}

/// A quiet dial: it turns so that everything on it lies in its real direction. The notch at the top is the phone; the
/// gold arc is how far to turn.
class _DialPainter extends CustomPainter {
  _DialPainter({required this.heading, required this.qibla, this.sun, required this.facing, this.turn, required this.colors});
  final double heading, qibla;
  final double? sun, turn;
  final bool facing;
  final (Color gold, Color cream, Color muted, Color fill) colors;

  @override
  void paint(Canvas canvas, Size size) {
    final (gold, cream, muted, fill) = colors;
    final ctr = size.center(Offset.zero), r = size.shortestSide / 2 - 24;
    Offset at(double deg, double radius) {
      final a = (deg - heading) * math.pi / 180;
      return ctr + Offset(math.sin(a) * radius, -math.cos(a) * radius);
    }

    canvas.drawCircle(ctr, r, Paint()..color = facing ? Color.alphaBlend(gold.withValues(alpha: .22), fill) : fill);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = facing ? gold : muted.withValues(alpha: .4);
    canvas.drawCircle(ctr, r, ring);
    for (var d = 0; d < 360; d += 30) {
      if (d % 90 != 0) canvas.drawCircle(at(d.toDouble(), r - 24), 1.8, Paint()..color = muted.withValues(alpha: .7));
    }
    for (final (d, l) in const [(0.0, 'N'), (90.0, 'E'), (180.0, 'S'), (270.0, 'W')]) {
      _text(canvas, l, at(d, r - 24), TextStyle(fontFamily: Faces.ui, color: d == 0 ? cream : muted, fontSize: 17, fontWeight: d == 0 ? FontWeight.w700 : FontWeight.w500));
    }
    final t = turn;
    if (t != null && !facing) {
      canvas.drawArc(Rect.fromCircle(center: ctr, radius: r), -math.pi / 2, t * math.pi / 180, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..color = gold);
    }
    // the way to the Kaaba
    final k = at(qibla, r);
    canvas.drawLine(ctr, Offset.lerp(ctr, k, .62)!, Paint()
      ..color = gold
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round);
    canvas.drawCircle(ctr, 5, Paint()..color = gold);
    canvas.drawCircle(k, 23, Paint()..color = gold);
    final box = Rect.fromCenter(center: k, width: 22, height: 22);
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = const Color(0xFF15100F));
    canvas.drawRect(Rect.fromLTWH(box.left, box.top + 5, box.width, 3), Paint()..color = gold);
    if (sun case final sun?) {
      // on the rim, to line up with the notch; further in when it would cover the Kaaba
      final near = (((sun - qibla + 540) % 360) - 180).abs() < 22;
      final o = at(sun, near ? r * .62 : r), p = Paint()
        ..color = const Color(0xFFFFD54A)
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(o, 21, Paint()..color = fill);
      canvas.drawCircle(o, 9, p);
      for (var i = 0; i < 8; i++) {
        final u = Offset(math.cos(i * math.pi / 4), math.sin(i * math.pi / 4));
        canvas.drawLine(o + u * 13.5, o + u * 17.5, p);
      }
    }
    // the top of the phone
    final top = ctr.dy - r;
    canvas.drawPath(
      Path()
        ..moveTo(ctr.dx, top - 5)
        ..lineTo(ctr.dx - 9, top - 20)
        ..lineTo(ctr.dx + 9, top - 20)
        ..close(),
      Paint()..color = facing ? gold : cream,
    );
  }

  void _text(Canvas canvas, String s, Offset at, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_DialPainter o) => o.heading != heading || o.qibla != qibla || o.facing != facing || o.sun != sun || o.turn != turn || o.colors != colors;
}

/// In the calm look: the beam of the phone, and the Kaaba where it lies.
class _BeamDial extends CustomPainter {
  _BeamDial({required this.heading, required this.qibla, this.sun, required this.facing, this.off});
  final double heading, qibla;
  final double? sun, off;
  final bool facing;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2 - 24;
    Offset at(double deg, double radius) {
      final a = (deg - heading) * math.pi / 180;
      return c + Offset(math.sin(a) * radius, -math.cos(a) * radius);
    }

    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = facing ? Night.gold : Night.line,
    );
    for (final (d, l) in const [(0.0, 'N'), (90.0, 'E'), (180.0, 'S'), (270.0, 'W')]) {
      final tp = TextPainter(text: TextSpan(text: l, style: TextStyle(fontFamily: Faces.ui, color: d == 0 ? Night.text : Night.muted, fontSize: 15, fontWeight: FontWeight.w500)), textDirection: TextDirection.ltr)..layout();
      final o = at(d, r);
      canvas.drawCircle(o, 14, Paint()..color = Night.bottom);
      tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
      tp.dispose();
    }
    if (sun case final sun?) {
      final o = at(sun, r), p = Paint()
        ..color = const Color(0xFFF3AC40)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(o, 20, Paint()..color = Night.bottom);
      canvas.drawCircle(o, 8, p);
      for (var i = 0; i < 8; i++) {
        final u = Offset(math.cos(i * math.pi / 4), math.sin(i * math.pi / 4));
        canvas.drawLine(o + u * 12.5, o + u * 16, p);
      }
    }
    paintBeam(canvas, c, r * .74, off: off ?? _QiblaPageState._shortest(heading, qibla), facing: facing, ink: Night.muted, gold: Night.gold, paper: Night.bottom);
  }

  @override
  bool shouldRepaint(_BeamDial o) => o.heading != heading || o.qibla != qibla || o.facing != facing || o.sun != sun || o.off != off;
}
