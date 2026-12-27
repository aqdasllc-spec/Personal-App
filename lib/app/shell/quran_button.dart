import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design_system/tokens.dart';
import '../book_show.dart';
import '../router.dart';

/// Opens the Quran: its cover opens and the pages turn, and the last one becomes the Quran's own screen.
void openQuran(WidgetRef ref) {
  if (ref.read(bookShowProvider) != null) return; // already on its way
  HapticFeedback.lightImpact();
  ref.read(bookShowProvider.notifier).play(BookMoment.quran);
  ref.read(routerProvider).push(Routes.quran);
}

/// The seal in the middle of the bar: قرآن in gold inside an eight-pointed star. It rests inside the bar; at a tap it
/// rises out of it, grows and lights up, and then the Quran opens.
class QuranButton extends ConsumerStatefulWidget {
  const QuranButton({super.key});

  static const rest = 42.0, risen = 1.75;
  static final place = GlobalKey<QuranButtonState>();

  /// As a tap on the seal; straight away where there is none (wide screens, or while typing).
  static void open(WidgetRef ref) {
    final s = place.currentState;
    s == null ? openQuran(ref) : s.rise();
  }

  @override
  ConsumerState<QuranButton> createState() => QuranButtonState();
}

class QuranButtonState extends ConsumerState<QuranButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 340), reverseDuration: const Duration(milliseconds: 420));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> rise() async {
    if (_c.isAnimating) return;
    if (!MediaQuery.disableAnimationsOf(context)) await _c.forward();
    if (!mounted) return;
    openQuran(ref);
    // back into the bar behind the opening book, or when the Quran is closed again
    _c.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final deep = AppPalette.active.deep;
    const s = QuranButton.rest;
    final seal = SizedBox.square(
      dimension: s,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: s * .06),
          child: Text(
            'قرآن',
            textDirection: TextDirection.rtl,
            textScaler: TextScaler.noScaling, // it is a sign, not a text; the word below it grows
            style: TextStyle(fontFamily: 'ScheherazadeNew', fontSize: s * .40, height: 1, color: deep.gold),
          ),
        ),
      ),
    );
    // the bar's own "Quran" says it already
    return ExcludeSemantics(
      child: GestureDetector(
        key: const Key('quran-open'),
        behavior: HitTestBehavior.opaque,
        onTap: rise,
        child: AnimatedBuilder(
          animation: _c,
          child: seal,
          builder: (_, child) {
            final up = Curves.easeOutBack.transform(_c.value), light = _c.value;
            return Transform.translate(
              offset: Offset(0, -34 * up),
              child: Transform.scale(
                scale: 1 + (QuranButton.risen - 1) * up,
                child: CustomPaint(
                  painter: SealPainter(top: deep.top, bottom: deep.bottom, gold: deep.gold, ring: context.colors.bg, light: light),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class SealPainter extends CustomPainter {
  const SealPainter({required this.top, required this.bottom, required this.gold, required this.ring, this.light = 0});
  final Color top, bottom, gold, ring;

  /// 0 resting in the bar, 1 risen and shining.
  final double light;

  @override
  void paint(Canvas canvas, Size size) {
    final m = size.center(Offset.zero), r = size.width / 2;
    if (light > 0) {
      final far = Rect.fromCircle(center: m, radius: r * 1.9);
      canvas
        ..drawCircle(m, r * 1.9, Paint()..shader = RadialGradient(colors: [gold.withValues(alpha: .6 * light), gold.withValues(alpha: 0)], stops: const [.45, 1]).createShader(far))
        ..drawCircle(m, r, Paint()..color = ring);
    }
    canvas
      ..drawCircle(m, r - 3, Paint()..shader = RadialGradient(center: const Alignment(-.3, -.5), radius: 1.1, colors: [Color.lerp(top, gold, .16 + .34 * light)!, top, bottom], stops: const [0, .45, 1]).createShader(Rect.fromCircle(center: m, radius: r - 3)))
      ..drawCircle(m, r - 3.8, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = gold);
    drawStar(canvas, m, r * .80, Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeWidth = 1..color = gold.withValues(alpha: .4 + .5 * light));
  }

  @override
  bool shouldRepaint(SealPainter o) => o.top != top || o.bottom != bottom || o.gold != gold || o.ring != ring || o.light != light;
}

/// Two squares, one turned: the star that marks the parts of the Quran.
void drawStar(Canvas canvas, Offset m, double r, Paint p) {
  for (final turn in const [0.0, math.pi / 4]) {
    canvas.drawPath(Path()..addPolygon([for (var i = 0; i < 4; i++) m + Offset.fromDirection(turn + i * math.pi / 2, r)], true), p);
  }
}

/// In the middle, inside the bar, over its own word.
class QuranButtonPlace extends FloatingActionButtonLocation {
  const QuranButtonPlace();
  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) => Offset((g.scaffoldSize.width - g.floatingActionButtonSize.width) / 2, g.contentBottom + 6);
}
