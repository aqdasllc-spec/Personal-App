import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/book_painter.dart';
import '../design_system/tokens.dart';
import 'providers.dart';
import 'router.dart';

/// The three moments at which the book opens and closes.
enum BookMoment {
  /// The app starts: it opens, the name flies out, and the page turns to Home.
  opening(.04, .57, Duration(milliseconds: 1500)),

  /// A book from the Library is opened: short, while the PDF loads behind it.
  book(.10, .36, Duration(milliseconds: 600)),

  /// The last page was read: it closes.
  finished(.52, 1, Duration(milliseconds: 1700));

  const BookMoment(this.from, this.to, this.time);

  /// The part of the whole animation that is shown.
  final double from, to;
  final Duration time;
}

/// What is playing. [turning] = it is on its way out: the page turns.
@immutable
class BookShow {
  const BookShow(this.moment, {this.title = '', this.pages = 0, this.turning = false});
  final BookMoment moment;
  final String title;
  final int pages;
  final bool turning;
}

const bookShowKey = 'book_animation';

class BookShowController extends Notifier<BookShow?> {
  BookShowController({this.enabled = true, this.atStart = false});

  /// The choice in Settings (kept on this device).
  bool enabled;

  /// Play the opening straight from the first frame.
  final bool atStart;

  @override
  BookShow? build() => enabled && atStart ? const BookShow(BookMoment.opening) : null;

  void play(BookMoment m, {String title = '', int pages = 0}) {
    if (enabled && state == null) state = BookShow(m, title: title, pages: pages);
  }

  /// Turns the page away, now.
  void turn() {
    final s = state;
    if (s != null && !s.turning) state = BookShow(s.moment, title: s.title, pages: s.pages, turning: true);
  }

  void done() => state = null;

  void setEnabled(bool on) {
    enabled = on;
    ref.read(syncedStoreProvider).setState(bookShowKey, on ? '1' : '0');
  }
}

final bookShowProvider = NotifierProvider<BookShowController, BookShow?>(BookShowController.new);

/// Shows the animation over the whole app; the app below is already there when the page turns.
class BookStage extends ConsumerWidget {
  const BookStage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(bookShowProvider);
    return Stack(
      children: [
        ExcludeSemantics(excluding: show != null, child: child),
        if (show != null) Positioned.fill(child: _Show(show, key: ValueKey(show.moment))),
      ],
    );
  }
}

class _Show extends ConsumerStatefulWidget {
  const _Show(this.show, {super.key});
  final BookShow show;
  @override
  ConsumerState<_Show> createState() => _ShowState();
}

class _ShowState extends ConsumerState<_Show> with TickerProviderStateMixin {
  late final _play = AnimationController(vsync: this, duration: widget.show.moment.time);
  late final _turn = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  bool _started = false;

  BookMoment get _m => widget.show.moment;
  BookShowController get _c => ref.read(bookShowProvider.notifier);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _turn.addStatusListener((s) {
      if (s == AnimationStatus.completed) _c.done();
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      // no movement wanted: only the "finished" page is shown, still
      if (_m == BookMoment.finished) {
        _play.value = 1;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _c.done();
        });
      }
      return;
    }
    _play.addStatusListener((s) {
      if (s == AnimationStatus.completed && _m != BookMoment.finished) _c.turn();
    });
    _play.forward();
  }

  @override
  void didUpdateWidget(_Show old) {
    super.didUpdateWidget(old);
    if (widget.show.turning && !old.show.turning) {
      if (MediaQuery.disableAnimationsOf(context)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _c.done();
        });
      } else {
        _turn.forward();
      }
    }
  }

  @override
  void dispose() {
    _play.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      container: true,
      label: switch (_m) {
        BookMoment.opening => 'Auraaq is opening',
        BookMoment.book => 'Opening ${widget.show.title}',
        BookMoment.finished => null,
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_play, _turn]),
        builder: (context, _) {
          final turn = Curves.easeInOutCubic.transform(_turn.value);
          return IgnorePointer(
            ignoring: widget.show.turning,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // the shadow the turning page throws on the screen below
                if (turn > 0) ColoredBox(color: Colors.black.withValues(alpha: .38 * (1 - turn))),
                Transform(
                  key: const Key('book-show'),
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, -.0007)
                    ..rotateY(-turn * math.pi / 2),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _m == BookMoment.finished ? null : _c.turn,
                    child: Opacity(
                      opacity: _m == BookMoment.opening || widget.show.turning ? 1 : (_play.value / .15).clamp(0.0, 1.0),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            child: ClipRect(
                              child: CustomPaint(
                                painter: BookPainter(
                                  t: _m.from + (_m.to - _m.from) * _play.value,
                                  palette: AppPalette.active,
                                  dark: dark,
                                  clock: _play.value * _m.time.inMilliseconds / 1000 + _turn.value * .5,
                                  letters: _m == BookMoment.opening,
                                ),
                              ),
                            ),
                          ),
                          if (_m != BookMoment.opening) _words(context, dark),
                          // it fades in from the colour the phone shows while the app starts, or from the screen below
                          if (_m == BookMoment.opening && _play.value < .12) ColoredBox(color: context.colors.bg.withValues(alpha: 1 - _play.value / .12)),
                          // the page darkens towards its fold as it turns
                          if (turn > 0)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.black.withValues(alpha: .55 * turn),
                                    Colors.black.withValues(alpha: .12 * turn),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _words(BuildContext context, bool dark) {
    final t = Theme.of(context).textTheme, ink = bookSceneText(dark), s = widget.show, end = _m == BookMoment.finished;
    final o = end ? ((_play.value - .72) / .28).clamp(0.0, 1.0) : (_play.value / .35).clamp(0.0, 1.0);
    return SafeArea(
      child: Opacity(
        opacity: o,
        child: Padding(
          padding: const EdgeInsets.all(Space.s24),
          child: Column(
            children: [
              Expanded(
                child: Align(
                  alignment: const Alignment(0, -.62),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (end) ...[
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              'Finished',
                              textAlign: TextAlign.center,
                              style: t.displaySmall!.copyWith(color: ink),
                            ),
                          ),
                          const SizedBox(height: Space.s8),
                        ],
                        Text(
                          s.title,
                          maxLines: end ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: (end ? t.titleMedium : t.headlineSmall)!.copyWith(color: ink),
                        ),
                        if (end)
                          Text(
                            '${s.pages} pages',
                            textAlign: TextAlign.center,
                            style: t.bodyMedium!.copyWith(color: ink),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (end)
                IgnorePointer(
                  ignoring: o < 1,
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: Space.s12,
                    runSpacing: Space.s8,
                    children: [
                      FilledButton(
                        key: const Key('finished-home'),
                        style: FilledButton.styleFrom(backgroundColor: AppPalette.active.deep.gold, foregroundColor: AppPalette.active.deep.bottom),
                        onPressed: () {
                          ref.read(routerProvider).go(Routes.home);
                          _c.turn();
                        },
                        child: const Text('Go to Home'),
                      ),
                      OutlinedButton(
                        key: const Key('finished-stay'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ink,
                          side: BorderSide(color: ink.withValues(alpha: .6)),
                        ),
                        onPressed: _c.turn,
                        child: const Text('Stay in the book'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
