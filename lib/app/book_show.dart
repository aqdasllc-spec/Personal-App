import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_system/book_painter.dart';
import '../design_system/tokens.dart';
import 'providers.dart';
import 'router.dart';

/// The three moments at which the book opens and closes.
enum BookMoment {
  /// The app starts: it opens, its pages turn to the title page, and that page becomes Home.
  opening(0, .68, Duration(milliseconds: 1650)),

  /// A book from the Library is opened: short, while the PDF loads behind it.
  book(.12, .50, Duration(milliseconds: 650)),

  /// The Quran is opened from the middle of the bar; it opens from the right, as it is read.
  quran(0, .68, Duration(milliseconds: 1350)),

  /// The last page was read: it closes.
  finished(.36, 1, Duration(milliseconds: 1800));

  const BookMoment(this.from, this.to, this.time);

  /// The part of the whole animation that is shown.
  final double from, to;
  final Duration time;
}

/// What is playing. [turning] = it is on its way out: the page grows into the screen below.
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

  /// Ends it, now.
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

/// Shows the animation over the whole app; the app below is already there when it ends.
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
        BookMoment.quran => 'The Quran is opening',
        BookMoment.finished => null,
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_play, _turn]),
        builder: (context, _) {
          final out = _turn.value, end = _m == BookMoment.finished;
          final seen = (_m == BookMoment.opening ? 1.0 : (_play.value / .15).clamp(0.0, 1.0)) * (1 - Curves.easeInOut.transform(((out - (end ? 0 : .5)) / (end ? 1 : .5)).clamp(0.0, 1.0)));
          return IgnorePointer(
            ignoring: widget.show.turning,
            child: Opacity(
              key: const Key('book-show'),
              opacity: seen,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: end ? null : _c.turn,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: ClipRect(
                        child: CustomPaint(
                          painter: BookPainter(
                            t: _m.from + (_m.to - _m.from) * _play.value,
                            // the finished book is closed: it only fades
                            into: end ? 0 : out,
                            palette: AppPalette.active,
                            dark: dark,
                            bg: context.colors.bg,
                            title: _m == BookMoment.opening || _m == BookMoment.quran,
                            quran: _m == BookMoment.quran,
                          ),
                        ),
                      ),
                    ),
                    if (_m == BookMoment.book || end) Opacity(opacity: (1 - out * 2.5).clamp(0.0, 1.0), child: _words(context, dark)),
                  ],
                ),
              ),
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
                  alignment: const Alignment(0, -.82),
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
                        style: FilledButton.styleFrom(backgroundColor: context.colors.accent, foregroundColor: context.colors.bg),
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
