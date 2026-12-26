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

/// The seal in the middle of the bar: قرآن in gold inside an eight-pointed star.
class QuranButton extends ConsumerStatefulWidget {
  const QuranButton({super.key, this.size = 62});
  final double size;
  @override
  ConsumerState<QuranButton> createState() => _QuranButtonState();
}

class _QuranButtonState extends ConsumerState<QuranButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final deep = AppPalette.active.deep, s = widget.size;
    // the bar's own "Quran" says it already
    return ExcludeSemantics(
      child: GestureDetector(
        key: const Key('quran-open'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () => openQuran(ref),
        child: AnimatedScale(
          scale: _down ? .92 : 1,
          duration: const Duration(milliseconds: 120),
          child: CustomPaint(
            size: Size.square(s),
            painter: SealPainter(top: deep.top, bottom: deep.bottom, gold: deep.gold, ring: context.colors.bg),
            child: SizedBox.square(
              dimension: s,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.only(bottom: s * .06),
                  child: Text(
                    'قرآن',
                    textDirection: TextDirection.rtl,
                    textScaler: TextScaler.noScaling, // it is a sign, not a text; the word below it grows
                    style: TextStyle(fontFamily: 'ScheherazadeNew', fontSize: s * .34, height: 1, color: deep.gold),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SealPainter extends CustomPainter {
  const SealPainter({required this.top, required this.bottom, required this.gold, required this.ring});
  final Color top, bottom, gold, ring;

  @override
  void paint(Canvas canvas, Size size) {
    final m = size.center(Offset.zero), r = size.width / 2;
    canvas
      ..drawCircle(m.translate(0, 3), r, Paint()..color = Colors.black.withValues(alpha: .28)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7))
      ..drawCircle(m, r, Paint()..color = ring)
      ..drawCircle(m, r - 3, Paint()..shader = RadialGradient(center: const Alignment(-.3, -.5), radius: 1.1, colors: [Color.lerp(top, gold, .16)!, top, bottom], stops: const [0, .45, 1]).createShader(Rect.fromCircle(center: m, radius: r - 3)))
      ..drawCircle(m, r - 3.8, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = gold);
    drawStar(canvas, m, r * .80, Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeWidth = 1..color = gold.withValues(alpha: .55));
  }

  @override
  bool shouldRepaint(SealPainter o) => o.top != top || o.bottom != bottom || o.gold != gold || o.ring != ring;
}

/// Two squares, one turned: the star that marks the parts of the Quran.
void drawStar(Canvas canvas, Offset m, double r, Paint p) {
  for (final turn in const [0.0, math.pi / 4]) {
    canvas.drawPath(Path()..addPolygon([for (var i = 0; i < 4; i++) m + Offset.fromDirection(turn + i * math.pi / 2, r)], true), p);
  }
}

/// In the middle, half above the bar.
class QuranButtonPlace extends FloatingActionButtonLocation {
  const QuranButtonPlace();
  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) => Offset((g.scaffoldSize.width - g.floatingActionButtonSize.width) / 2, g.contentBottom - 20);
}
