import 'dart:async';

import 'package:flutter/material.dart';

import '../presentation/quran_style.dart';
import 'prayer_ui.dart';

/// Rebuilds [builder] every second with the time left until [until]; only this, not the page around it. [onDone] is
/// called once when the time has come.
class Countdown extends StatefulWidget {
  const Countdown({super.key, required this.until, required this.builder, this.now, this.onDone});
  final DateTime until;
  final DateTime Function()? now;
  final Widget Function(BuildContext, Duration left) builder;
  final VoidCallback? onDone;
  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _tick;
  DateTime? _told;

  Duration get _left {
    final d = widget.until.difference((widget.now ?? DateTime.now)());
    return d.isNegative ? Duration.zero : d;
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_left == Duration.zero && _told != widget.until) {
        _told = widget.until;
        widget.onDone?.call();
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _left);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// "1:12:33", in Urdu digits where wanted.
String clockLeft(Duration d, {bool urdu = false}) {
  final h = d.inHours, m = _two(d.inMinutes % 60), s = _two(d.inSeconds % 60);
  if (!urdu) return '$h:$m:$s';
  return '$h:$m:$s'.split('').map((x) => x == ':' ? x : urduDigits(int.parse(x))).join();
}

/// Hours, minutes and seconds, big.
class BigClock extends StatelessWidget {
  const BigClock({super.key, required this.left, this.size = 54});
  final Duration left;
  final double size;

  @override
  Widget build(BuildContext context) {
    final digits = prayerText(size, QuranColors.cream, weight: FontWeight.w600).copyWith(height: 1.1, letterSpacing: -size / 56);
    final unit = prayerText(size < 50 ? 15 : 18, QuranColors.creamMuted);
    List<Widget> part(String key, String n, String name) => [Text(n, key: Key(key), style: digits), const SizedBox(width: 3), Text(name, style: unit)];
    return Semantics(
      label: '${leftText(left, false)} left',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (left.inHours > 0) ...[...part('left-h', '${left.inHours}', 'hr'), SizedBox(width: size / 5)],
            ...part('left-m', _two(left.inMinutes % 60), 'min'),
            SizedBox(width: size / 5),
            ...part('left-s', _two(left.inSeconds % 60), 'sec'),
          ],
        ),
      ),
    );
  }
}
