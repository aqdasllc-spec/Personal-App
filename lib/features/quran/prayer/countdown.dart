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
  const BigClock({super.key, required this.left});
  final Duration left;

  @override
  Widget build(BuildContext context) {
    final digits = TextStyle(fontFamily: 'Inter', color: QuranColors.cream, fontSize: 46, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -1, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget part(String key, int n, String name, Color color) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_two(n), key: Key(key), style: digits.copyWith(color: color)),
        Text(name, style: TextStyle(color: QuranColors.creamMuted, fontSize: 13, height: 1.3)),
      ],
    );
    final colon = Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(':', style: digits.copyWith(color: QuranColors.creamMuted.withValues(alpha: .6), fontWeight: FontWeight.w400)));
    return Semantics(
      label: '${leftText(left, false)} left',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            part('left-h', left.inHours, 'hr', QuranColors.cream),
            colon,
            part('left-m', left.inMinutes % 60, 'min', QuranColors.cream),
            colon,
            part('left-s', left.inSeconds % 60, 'sec', QuranColors.goldLight),
          ],
        ),
      ),
    );
  }
}
