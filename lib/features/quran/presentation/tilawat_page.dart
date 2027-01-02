import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../library/application/reader_prefs.dart' show ReaderOrientation, ReaderSystem, ScreenHold, readerSystemProvider, screenHoldProvider;
import '../../settings/rotation.dart' show OrientationLock, RotationMode, orientationLockProvider, rotationProvider;
import '../application/quran_audio.dart';
import '../application/quran_providers.dart';
import '../data/quran_data.dart';
import '../../../design_system/tokens.dart';
import 'quran_style.dart';

/// Tilawat mode settings: scroll speed (1-20), page colour, translation under the Arabic, rotation. Remembered.
class TilawatSettings {
  const TilawatSettings({this.speed = 5, this.night = true, this.translation = false, this.orientation = ReaderOrientation.auto});
  final int speed;
  final bool night, translation;
  final ReaderOrientation orientation;

  /// Pixels a second at text size 1 (bigger text scrolls a little faster, so the reading pace stays similar).
  double get pixelsPerSecond => 4.0 + speed * 3.0;

  TilawatSettings copyWith({int? speed, bool? night, bool? translation, ReaderOrientation? orientation}) => TilawatSettings(
    speed: speed ?? this.speed,
    night: night ?? this.night,
    translation: translation ?? this.translation,
    orientation: orientation ?? this.orientation,
  );

  String encode() => '$speed,${night ? 1 : 0},${translation ? 1 : 0},${orientation.name}';

  static TilawatSettings decode(String? raw) {
    final p = (raw ?? '').split(',');
    if (p.length != 4) return const TilawatSettings();
    return TilawatSettings(
      speed: (int.tryParse(p[0]) ?? 5).clamp(1, 20),
      night: p[1] == '1',
      translation: p[2] == '1',
      orientation: ReaderOrientation.values.where((o) => o.name == p[3]).firstOrNull ?? ReaderOrientation.auto,
    );
  }
}

class TilawatController extends Notifier<TilawatSettings> {
  static const key = 'quran_tilawat';
  @override
  TilawatSettings build() {
    Future.microtask(() async {
      try {
        final raw = await ref.read(syncedStoreProvider).state(key);
        if (raw != null) state = TilawatSettings.decode(raw);
      } catch (_) {}
    });
    return const TilawatSettings();
  }

  void set(TilawatSettings v) {
    state = v;
    try {
      ref.read(syncedStoreProvider).setState(key, v.encode());
    } catch (_) {}
  }
}

final tilawatProvider = NotifierProvider<TilawatController, TilawatSettings>(TilawatController.new);

/// Reading the Quran on its own, full screen: page after page of the Madinah Mushaf as flowing text, scrolling by
/// itself at the pace you set. Tap to show or hide the controls; drag to move (it pauses while you hold).
class TilawatPage extends ConsumerStatefulWidget {
  const TilawatPage({super.key, required this.surah, this.ayah = 1});
  final int surah, ayah;
  @override
  ConsumerState<TilawatPage> createState() => _TilawatPageState();
}

class _TilawatPageState extends ConsumerState<TilawatPage> with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _center = GlobalKey();
  final _pageKeys = <int, GlobalKey>{};
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _carry = 0; // sub-pixel progress, so slow speeds still move smoothly
  bool _playing = false, _controls = true, _holding = false;
  Timer? _hide, _where;
  int? _startPage;
  int _visiblePage = 1;
  (Offset, DateTime)? _down;

  /// Listen and follow: the reciter recites from here and the page keeps the ayah being recited in view.
  bool _following = false;
  int? _followedPos;

  /// Goes back to the ayah being recited, and goes on following it.
  void _rejoin(QuranData q) {
    final pos = ref.read(quranAudioProvider.notifier).position;
    if (_playing) _setPlaying(false); // the recitation sets the pace now
    setState(() => _following = true);
    if (pos == null) return;
    _followedPos = pos;
    _follow(q, pos);
    _hideSoon();
  }

  /// Starts (or pauses / resumes) the recitation from the page on screen to the end of its para.
  Future<void> _listen(QuranData q) async {
    final audio = ref.read(quranAudioProvider);
    final ctl = ref.read(quranAudioProvider.notifier);
    if (audio.active) {
      if (!_following) return _rejoin(q);
      await ctl.toggle();
      return;
    }
    final from = q.firstOnPage(_visiblePage);
    final (s, a) = q.refOf(from);
    final (_, to) = q.paraRange(q.juzOf(s, a));
    if (_playing) _setPlaying(false); // the recitation sets the pace now
    setState(() => _following = true);
    _hideSoon();
    await ctl.playRange(q, from, to);
  }

  /// Keeps the ayah being recited in view: its page, and roughly where on the page it is.
  void _follow(QuranData q, int pos, [int tries = 0]) {
    if (!mounted || !_following || !_scroll.hasClients) return;
    final page = q.pageOf(pos);
    final box = _pageKeys[page]?.currentContext?.findRenderObject() as RenderBox?;
    final view = _scroll.position.viewportDimension;
    if (box == null || !box.attached) {
      // not built yet (further on): move a screen towards it and look again
      if (tries < 6) {
        _scroll.jumpTo((_scroll.offset + (page > _visiblePage ? view * .9 : -view * .9)).clamp(_scroll.position.minScrollExtent, _scroll.position.maxScrollExtent));
        WidgetsBinding.instance.addPostFrameCallback((_) => _follow(q, pos, tries + 1));
      }
      return;
    }
    final first = q.firstOnPage(page);
    final last = page == QuranData.pageCount ? q.ayahCount - 1 : q.firstOnPage(page + 1) - 1;
    var before = 0.0;
    var all = 0;
    for (var i = first; i <= last; i++) {
      if (i < pos) before += q.arabic[i].length;
      // within a long ayah the page moves on with the reciter
      if (i == pos) before += q.arabic[i].length * ref.read(quranAudioProvider.notifier).progress;
      all += q.arabic[i].length;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final y = top + box.size.height * (all == 0 ? 0 : before / all); // where the reciter is, about
    final want = view * .3;
    if ((y - want).abs() < view * .2) return; // already well placed
    _scroll.animateTo(
      (_scroll.offset + y - want).clamp(_scroll.position.minScrollExtent, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOut,
    );
  }

  // read while the page is alive: providers may not be read in dispose()
  late final ReaderSystem _sys;
  late final ScreenHold _hold;
  late final OrientationLock _lock;
  late final RotationMode _appRotation;
  late final void Function((int, int)?) _setLastRead;
  late final void Function(int, {DateTime? now}) _sawPage;
  QuranData? _quran;

  @override
  void initState() {
    super.initState();
    _sys = ref.read(readerSystemProvider);
    _hold = ref.read(screenHoldProvider);
    _lock = ref.read(orientationLockProvider);
    _appRotation = ref.read(rotationProvider);
    _setLastRead = ref.read(quranLastReadProvider.notifier).set;
    _sawPage = ref.read(quranTodayProvider.notifier).saw;
    _sys.setImmersive(true);
    _sys.setOrientation(ref.read(tilawatProvider).orientation);
    // opened while this surah is being recited: go on from there
    final audio = ref.read(quranAudioProvider);
    _following = audio.active && audio.surah == widget.surah;
    if (_following) {
      _hideSoon();
      WidgetsBinding.instance.addPostFrameCallback((_) => _keepUp());
    }
    _where = Timer.periodic(const Duration(milliseconds: 700), (_) {
      _findVisiblePage();
      _keepUp();
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    _hide?.cancel();
    _where?.cancel();
    _saveLastRead();
    _sys.setImmersive(false);
    _hold('tilawat', false);
    unawaited(_lock.apply(_appRotation)); // back to the app's own rotation choice
    _scroll.dispose();
    super.dispose();
  }

  /// While following: the page keeps up with the reciter, also inside a long ayah.
  void _keepUp() {
    final q = _quran;
    if (!mounted || !_following || _holding || q == null) return;
    final pos = ref.read(quranAudioProvider.notifier).position;
    if (pos == null || (pos == _followedPos && !ref.read(quranAudioProvider).playing)) return;
    _followedPos = pos;
    _follow(q, pos);
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (!_playing || _holding || !_scroll.hasClients || dt <= 0 || dt > .25) return;
    final p = _scroll.position;
    _carry += ref.read(tilawatProvider).pixelsPerSecond * ref.read(quranTextScaleProvider) * dt;
    if (_carry < .5) return;
    final step = _carry.floorToDouble();
    _carry -= step;
    if (p.pixels >= p.maxScrollExtent) {
      _setPlaying(false); // the end of the Quran
      return;
    }
    _scroll.jumpTo((p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent));
  }

  /// Scrolling at one's own speed. The screen stays on while it scrolls; reading by hand, the phone may switch it off.
  void _setPlaying(bool on) {
    _hold('tilawat', on);
    setState(() {
      _playing = on;
      if (on) _following = false; // one's own pace: a recitation goes on, but does not move the page
    });
    if (on) {
      _last = Duration.zero;
      if (!_ticker.isActive) _ticker.start();
      _hideSoon();
    } else {
      _ticker.stop();
      _hide?.cancel();
      setState(() => _controls = true);
    }
  }

  /// The page moves by itself: at its own speed, or with the reciter.
  bool get _moving => _playing || (_following && ref.read(quranAudioProvider).playing);

  void _hideSoon() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted && _moving) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls && _moving) _hideSoon();
  }

  /// The Mushaf page at the top of the screen.
  void _findVisiblePage() {
    if (!mounted) return;
    int? best;
    for (final e in _pageKeys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero).dy, bottom = top + box.size.height;
      if (top <= 80 && bottom > 80) best = e.key;
    }
    if (best != null && best != _visiblePage) setState(() => _visiblePage = best!);
    if (best != null) {
      try {
        _sawPage(best);
      } catch (_) {}
    }
  }

  void _saveLastRead() {
    final q = _quran;
    if (q == null || _startPage == null) return;
    final (s, a) = q.refOf(q.firstOnPage(_visiblePage));
    // only when the reading moved on from where it began (or the start is not the first ayah on its page)
    if (_visiblePage != _startPage || widget.ayah > 1) {
      try {
        _setLastRead(_visiblePage == _startPage ? (widget.surah, widget.ayah) : (s, a));
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(quranDataProvider);
    final set = ref.watch(tilawatProvider);
    final scale = ref.watch(quranTextScaleProvider);
    final night = set.night;
    final audio = ref.watch(quranAudioProvider);
    final reciting = audio.active && !audio.translationTurn ? ref.read(quranAudioProvider.notifier).position : null;
    ref.listen(quranAudioProvider, (was, a) {
      if (_following && (was?.playing ?? false) && !a.playing && !_controls) setState(() => _controls = true);
      final q = ref.read(quranDataProvider).value;
      final pos = ref.read(quranAudioProvider.notifier).position;
      if (!_following || q == null || pos == null || pos == _followedPos) return;
      _followedPos = pos;
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(q, pos));
    });
    _Q.dark = night && AppPalette.isCalm;
    final bg = night ? AppPalette.wood(blue: const Color(0xFF0A1122), brown: const Color(0xFF0A1F18), paper: const Color(0xFF14130F)) : const Color(0xFFFBF5E4);
    final ink = night ? _Q.cream : const Color(0xFF14261F);
    final soft = night ? _Q.creamMuted : const Color(0xFF4A5E55);
    return Scaffold(
      key: const Key('tilawat-page'),
      backgroundColor: bg,
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not open the Quran: $e')),
        data: (q) {
          _quran = q;
          final start = _startPage ??= q.pageOf(q.indexOf(widget.surah, widget.ayah.clamp(1, q.surah(widget.surah).ayahCount)));
          if (_visiblePage == 1 && start != 1 && _pageKeys.isEmpty) _visiblePage = start;
          Widget page(int n) => _MushafPage(
            key: _pageKeys.putIfAbsent(n, GlobalKey.new),
            quran: q,
            page: n,
            scale: scale,
            ink: ink,
            soft: soft,
            translation: set.translation,
            urdu: ref.watch(translationModeProvider) != TranslationMode.english,
            reciting: reciting,
          );
          return Stack(
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  _holding = true;
                  _down = (e.position, DateTime.now());
                },
                onPointerMove: (e) {
                  final d = _down;
                  // dragged away to read elsewhere: the recitation goes on, the page stays with the reader
                  if (_following && d != null && (e.position - d.$1).distance > 24) {
                    setState(() {
                      _following = false;
                      _controls = true;
                    });
                  }
                },
                onPointerUp: (e) {
                  _holding = false;
                  final d = _down;
                  // a quick touch that did not move is a tap: show or hide the controls at once
                  if (d != null && (e.position - d.$1).distance < 14 && DateTime.now().difference(d.$2) < const Duration(milliseconds: 350)) {
                    _toggleControls();
                  }
                  _down = null;
                },
                onPointerCancel: (_) {
                  _holding = false;
                  _down = null;
                },
                child: SafeArea(
                  child: CustomScrollView(
                    key: const Key('tilawat-scroll'),
                    controller: _scroll,
                    center: _center,
                    slivers: [
                      // pages before the start, growing upwards
                      SliverList(delegate: SliverChildBuilderDelegate((_, i) => page(start - 1 - i), childCount: start - 1)),
                      SliverList(
                        key: _center,
                        delegate: SliverChildBuilderDelegate((_, i) => page(start + i), childCount: QuranData.pageCount - start + 1),
                      ),
                    ],
                  ),
                ),
              ),
              // top bar
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                top: _controls ? 0 : -120,
                left: 0,
                right: 0,
                child: _bar(
                  context,
                  top: true,
                  child: Row(
                    children: [
                      IconButton(
                        key: const Key('tilawat-close'),
                        color: _Q.goldLight,
                        tooltip: 'Close',
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tilawat · تلاوت',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _Q.goldLight, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              _whereText(q),
                              key: const Key('tilawat-where'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _Q.creamMuted, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<ReaderOrientation>(
                        key: const Key('tilawat-rotate'),
                        tooltip: 'Rotation',
                        iconColor: _Q.goldLight,
                        icon: Icon(switch (set.orientation) {
                          ReaderOrientation.auto => Icons.screen_rotation,
                          ReaderOrientation.portrait => Icons.stay_current_portrait,
                          ReaderOrientation.landscape => Icons.stay_current_landscape,
                        }),
                        initialValue: set.orientation,
                        onSelected: (o) {
                          ref.read(tilawatProvider.notifier).set(set.copyWith(orientation: o));
                          ref.read(readerSystemProvider).setOrientation(o);
                        },
                        itemBuilder: (_) => [
                          for (final (o, label) in [
                            (ReaderOrientation.auto, 'Turn with the phone'),
                            (ReaderOrientation.portrait, 'Stay upright'),
                            (ReaderOrientation.landscape, 'Stay sideways (landscape)'),
                          ])
                            CheckedPopupMenuItem(key: Key('tilawat-rotate-${o.name}'), value: o, checked: o == set.orientation, child: Text(label)),
                        ],
                      ),
                      IconButton(
                        key: const Key('tilawat-night'),
                        color: _Q.goldLight,
                        tooltip: night ? 'Light page' : 'Night page',
                        icon: Icon(night ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                        onPressed: () => ref.read(tilawatProvider.notifier).set(set.copyWith(night: !night)),
                      ),
                      IconButton(
                        key: const Key('tilawat-translation'),
                        color: set.translation ? _Q.gold : _Q.goldLight,
                        tooltip: set.translation ? 'Arabic only' : 'Show the translation',
                        icon: const Icon(Icons.translate),
                        onPressed: () => ref.read(tilawatProvider.notifier).set(set.copyWith(translation: !set.translation)),
                      ),
                    ],
                  ),
                ),
              ),
              if (audio.active && !_following)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  bottom: MediaQuery.paddingOf(context).bottom + (_controls ? 76 : 16),
                  left: 0,
                  right: 0,
                  child: Center(
                    child: FilledButton.icon(
                      key: const Key('tilawat-rejoin'),
                      style: FilledButton.styleFrom(backgroundColor: _Q.gold, foregroundColor: _Q.velvetDeep),
                      icon: const Icon(Icons.my_location, size: 18),
                      label: Text('Back to ${audio.surah}:${audio.ayah}'),
                      onPressed: () => _rejoin(q),
                    ),
                  ),
                ),
              // bottom bar: play / pause and speed
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                bottom: _controls ? 0 : -160,
                left: 0,
                right: 0,
                child: _bar(
                  context,
                  top: false,
                  child: Row(
                    children: [
                      IconButton(
                        key: const Key('tilawat-listen'),
                        color: _following && audio.active ? _Q.gold : _Q.goldLight,
                        tooltip: _following && audio.playing ? 'Pause the recitation' : 'Listen and follow',
                        icon: Icon(_following && audio.playing ? Icons.pause_circle_outline : Icons.headphones),
                        onPressed: () => _listen(q),
                      ),
                      IconButton.filled(
                        key: const Key('tilawat-play'),
                        style: IconButton.styleFrom(backgroundColor: _Q.gold, foregroundColor: _Q.velvetDeep),
                        tooltip: _playing ? 'Pause' : (_following && audio.active ? 'Scroll at my own speed' : 'Scroll by itself'),
                        iconSize: 30,
                        icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                        onPressed: () => _setPlaying(!_playing),
                      ),
                      if (_following && audio.active) ...[
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'With the reciter',
                                  key: const Key('tilawat-with-reciter'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: _Q.goldLight, fontWeight: FontWeight.w600),
                                ),
                                Text('${q.surah(audio.surah!).name} ${audio.surah}:${audio.ayah}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _Q.creamMuted, fontSize: 12)),
                              ],
                            ),
                          ),
                        ),
                        IconButton(color: _Q.goldLight, tooltip: 'Previous ayah', icon: const Icon(Icons.skip_previous), onPressed: ref.read(quranAudioProvider.notifier).previous),
                        IconButton(color: _Q.goldLight, tooltip: 'Next ayah', icon: const Icon(Icons.skip_next), onPressed: ref.read(quranAudioProvider.notifier).next),
                        IconButton(key: const Key('tilawat-stop'), color: _Q.goldLight, tooltip: 'Stop the recitation', icon: const Icon(Icons.stop), onPressed: ref.read(quranAudioProvider.notifier).stop),
                      ] else ...[
                      IconButton(
                        key: const Key('tilawat-slower'),
                        color: _Q.goldLight,
                        tooltip: 'Slower',
                        icon: const Icon(Icons.remove),
                        onPressed: set.speed > 1 ? () => ref.read(tilawatProvider.notifier).set(set.copyWith(speed: set.speed - 1)) : null,
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: _Q.gold,
                            thumbColor: _Q.gold,
                            inactiveTrackColor: _Q.gold.withValues(alpha: .25),
                          ),
                          child: Slider(
                            key: const Key('tilawat-speed'),
                            min: 1,
                            max: 20,
                            divisions: 19,
                            value: set.speed.toDouble(),
                            label: 'Speed ${set.speed}',
                            onChanged: (v) => ref.read(tilawatProvider.notifier).set(set.copyWith(speed: v.round())),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('tilawat-faster'),
                        color: _Q.goldLight,
                        tooltip: 'Faster',
                        icon: const Icon(Icons.add),
                        onPressed: set.speed < 20 ? () => ref.read(tilawatProvider.notifier).set(set.copyWith(speed: set.speed + 1)) : null,
                      ),
                      SizedBox(
                        width: 64,
                        child: Text(
                          'Speed ${set.speed}',
                          key: const Key('tilawat-speed-label'),
                          style: TextStyle(color: _Q.goldLight, fontSize: 12),
                        ),
                      ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Where the reading is: para and ruku in the Indo-Pak script (as South Asian readers count), page and juz of the
  /// Madinah mushaf otherwise.
  String _whereText(QuranData q) {
    final i = q.firstOnPage(_visiblePage);
    final (s, a) = q.refOf(i);
    final para = q.juzOf(s, a);
    if (q.script == QuranScript.indopak) {
      final r = q.rukuInSurah(i);
      return 'Para $para · ${q.surah(s).name}${r == null ? '' : ' · Ruku $r'}';
    }
    return 'Page $_visiblePage of ${QuranData.pageCount} · Juz $para';
  }

  Widget _bar(BuildContext context, {required bool top, required Widget child}) => Container(
    decoration: BoxDecoration(
      color: _Q.velvetDeep.withValues(alpha: AppPalette.isCalm ? 1 : .94),
      border: Border(
        top: top ? BorderSide.none : BorderSide(color: _Q.gold, width: 1),
        bottom: top ? BorderSide(color: _Q.gold, width: 1) : BorderSide.none,
      ),
    ),
    child: SafeArea(
      top: top,
      bottom: !top,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: child),
    ),
  );
}

/// One page of the Madinah Mushaf as flowing text (ayah markers inline), with surah headings where a surah starts.
class _MushafPage extends StatelessWidget {
  const _MushafPage({
    super.key,
    required this.quran,
    required this.page,
    required this.scale,
    required this.ink,
    required this.soft,
    required this.translation,
    required this.urdu,
    this.reciting,
  });
  final QuranData quran;
  final int page;
  final double scale;
  final Color ink, soft;
  final bool translation, urdu;

  /// Position of the ayah being recited (highlighted), or null.
  final int? reciting;

  @override
  Widget build(BuildContext context) {
    final q = quran;
    final from = q.firstOnPage(page);
    final to = page == QuranData.pageCount ? q.ayahCount - 1 : q.firstOnPage(page + 1) - 1;
    final blocks = <Widget>[];
    var run = <InlineSpan>[];
    void flush() {
      if (run.isEmpty) return;
      blocks.add(
        Text.rich(
          TextSpan(children: run),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.justify,
          style: quranArabic(25 * scale, color: ink).copyWith(height: 2.1),
        ),
      );
      run = <InlineSpan>[];
    }

    for (var i = from; i <= to; i++) {
      final (s, a) = q.refOf(i);
      if (a == 1) {
        flush();
        final su = q.surah(s);
        blocks.add(_SurahBanner(arabic: su.arabic, name: '${su.number}. ${su.name}', ink: ink, soft: soft));
        if (s != 1 && s != 9) {
          blocks.add(
            Text(
              q.bismillah,
              textAlign: TextAlign.center,
              textDirection: TextDirection.rtl,
              style: quranArabic(22 * scale, color: ink).copyWith(height: 2),
            ),
          );
        }
      }
      final lit = i == reciting ? _Q.gold.withValues(alpha: .28) : null;
      if (translation) {
        blocks.add(
          Text(
            '${ayahWithEnd(q.arabic[i], a)}${q.isRukuEnd(i) ? '\u00A0ع' : ''}',
            key: i == reciting ? const Key('tilawat-reciting') : null,
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.justify,
            style: quranArabic(25 * scale, color: ink).copyWith(height: 2.1, backgroundColor: lit),
          ),
        );
        blocks.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: QuranTranslation(urdu ? q.urdu[i] : q.english[i], urdu: urdu, rtl: !urdu || q.urduRtl, size: 15 * scale, color: soft),
          ),
        );
      } else {
        run.add(TextSpan(text: q.arabic[i], style: lit == null ? null : TextStyle(backgroundColor: lit)));
        run.add(
          TextSpan(
            text: '\u00A0${ayahEnd(a)}${q.isRukuEnd(i) ? '\u00A0ع' : ''} ',
            style: TextStyle(color: (_Q.dark ? _Q.gold : context.colors.brass).withValues(alpha: .95), backgroundColor: lit),
          ),
        );
      }
    }
    flush();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...blocks,
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: Container(height: 1, color: _Q.gold.withValues(alpha: .35))),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  arabicDigits(page),
                  key: Key('tilawat-page-$page'),
                  style: arabicText(14, color: _Q.dark ? _Q.gold : context.colors.brass),
                ),
              ),
              Expanded(child: Container(height: 1, color: _Q.gold.withValues(alpha: .35))),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SurahBanner extends StatelessWidget {
  const _SurahBanner({required this.arabic, required this.name, required this.ink, required this.soft});
  final String arabic, name;
  final Color ink, soft;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(vertical: 12),
    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
    decoration: BoxDecoration(
      border: Border.all(color: _Q.gold, width: 1.5),
      borderRadius: BorderRadius.circular(10),
      color: _Q.gold.withValues(alpha: .08),
    ),
    child: Column(
      children: [
        Text(
          arabic,
          textDirection: TextDirection.rtl,
          style: quranArabic(22, color: ink).copyWith(height: 1.5),
        ),
        Text(name, style: TextStyle(color: soft, fontSize: 12)),
      ],
    ),
  );
}

/// The colours of this page. At night it stays dark in the calm look too, though that look is paper: gold and cream on
/// black then. [dark] is set as the page is built.
abstract final class _Q {
  static bool dark = false;
  static Color get gold => dark ? const Color(0xFFE6B04A) : QuranColors.gold;
  static Color get goldLight => dark ? const Color(0xFFF1CF8C) : QuranColors.goldLight;
  static Color get cream => dark ? const Color(0xFFF4F1E8) : QuranColors.cream;
  static Color get creamMuted => dark ? const Color(0xFFB5AFA2) : QuranColors.creamMuted;
  static Color get velvetDeep => dark ? const Color(0xFF1E1C17) : QuranColors.velvetDeep;
}
