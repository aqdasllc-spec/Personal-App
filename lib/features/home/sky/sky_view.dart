import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../design_system/tokens.dart';
import '../../library/application/reader_prefs.dart' show screenHoldProvider;
import '../../quran/prayer/prayer_providers.dart' show prayerSettingsProvider;
import '../../quran/prayer/prayer_ui.dart';
import 'sky_birds.dart';
import 'sky_painter.dart';
import 'sky_scene.dart';
import 'sky_sound.dart';
import 'sky_tree.dart';

/// Whether the sky fills the screen: then Back closes it.
class SkyOpen extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool on) => state = on;
}

final skyOpenProvider = NotifierProvider<SkyOpen, bool>(SkyOpen.new);

/// Seconds since it was shown, while it is on the screen and something moves; still when the phone asks for less motion.
mixin _Moves<T extends StatefulWidget> on State<T>, TickerProviderStateMixin<T> {
  final time = ValueNotifier<double?>(null);
  late final Ticker _ticker = createTicker(_tick);
  double _base = 0;

  /// Pictures a second.
  double get rate;
  bool get moving;

  void _tick(Duration d) {
    final t = _base + d.inMicroseconds / 1e6;
    if (time.value == null || t - time.value! >= 1 / rate - .004) time.value = t;
  }

  void follow() {
    final go = moving && !MediaQuery.disableAnimationsOf(context);
    if (go == _ticker.isActive) return;
    if (go) {
      _ticker.start();
    } else {
      _ticker.stop();
      _base = time.value ?? 0;
      if (MediaQuery.disableAnimationsOf(context)) time.value = null;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    time.dispose();
    super.dispose();
  }
}

/// The top of the calm Home: the sky outside now, with the sun and the moon where they stand. Pulled down, or tapped, it
/// grows into a full page with a tree and becomes louder.
class SkyHeader extends ConsumerStatefulWidget {
  const SkyHeader({super.key, required this.head, required this.scroll});

  /// The greeting and the buttons, over the sky.
  final Widget head;

  /// Home's own scrolling: pushing the sky up scrolls it.
  final ScrollController scroll;

  @override
  ConsumerState<SkyHeader> createState() => _SkyHeaderState();
}

class _SkyHeaderState extends ConsumerState<SkyHeader> with TickerProviderStateMixin, _Moves {
  final _portal = OverlayPortalController(), _place = GlobalKey();
  final _open = ValueNotifier<double>(0), _birds = SkyBirds();
  Timer? _minute;
  late final _glide = AnimationController(vsync: this)..addListener(_glides);
  bool _hinted = true, _dragging = false, _said = false, _closing = false;
  double _top = 0, _from = 0, _to = 0;
  late SkyScene _scene = SkyScene.of(ref.read(prayerSettingsProvider), _now);
  late final AppLifecycleListener _life;

  static const _hintKey = 'sky_opened';
  DateTime get _now => ref.read(skyClockProvider)();

  @override
  double get rate => _scene.sun < -6 && !_birds.busy ? 12 : 30; // at night there is only the sleeping bird
  @override
  bool get moving => _open.value == 0 && TickerMode.valuesOf(context).enabled;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(seconds: 20), (_) => _look());
    _life = AppLifecycleListener(onHide: () => _set(0), onShow: _look);
    Future.microtask(() async {
      try {
        final seen = await ref.read(syncedStoreProvider).state(_hintKey) == '1';
        if (mounted && !seen) setState(() => _hinted = false);
      } catch (_) {}
    });
  }

  void _look() {
    if (!mounted) return;
    setState(() => _scene = SkyScene.of(ref.read(prayerSettingsProvider), _now));
    follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // another tab or page came over it
    if (!TickerMode.valuesOf(context).enabled && _open.value > 0) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _set(0) : null);
    follow();
  }

  @override
  void dispose() {
    _minute?.cancel();
    _glide.dispose();
    _life.dispose();
    _open.dispose();
    super.dispose();
  }

  /// A finger on a bird wakes or frightens it; anywhere else it opens the sky.
  bool _touched(Offset p, double width) {
    final met = _birds.touch(p, width);
    if (met) HapticFeedback.selectionClick();
    return met;
  }

  /// How far open, 0 to 1.
  void _set(double v) {
    if (!mounted) return;
    final was = _open.value, to = v.clamp(0.0, 1.0);
    if (to > 0 && !_portal.isShowing) {
      final box = _place.currentContext?.findRenderObject() as RenderBox?;
      _top = box?.localToGlobal(Offset.zero).dy ?? 0;
      _portal.show();
    }
    _open.value = to;
    if (to == 0 && _portal.isShowing) _portal.hide();
    if ((was == 0) != (to == 0)) follow();
    if (to == 0) _told(false);
  }

  void _told(bool on) {
    _glide.stop();
    if (_said == on) return;
    _said = on;
    ref.read(skyOpenProvider.notifier).set(on);
    ref.read(skySoundProvider.notifier).open(on);
    ref.read(screenHoldProvider)('sky', on);
  }

  void _go(bool on) {
    _glide.stop();
    _closing = !on;
    final from = on ? math.max(_open.value, .001) : _open.value, to = on ? 1.0 : 0.0; // never 0 on the way up: that is closed
    if (on) {
      HapticFeedback.lightImpact();
      _set(from);
      _told(true);
      unawaited(ref.read(skySoundProvider.notifier).start());
      if (!_hinted) {
        setState(() => _hinted = true);
        ref.read(syncedStoreProvider).setState(_hintKey, '1');
      }
    } else {
      ref.read(skySoundProvider.notifier).open(false);
    }
    if (MediaQuery.disableAnimationsOf(context)) return _set(to);
    _from = from;
    _to = to;
    _glide
      ..duration = Duration(milliseconds: (420 + 460 * (to - from).abs()).round())
      ..forward(from: 0);
  }

  void _glides() => _set(_from + (_to - _from) * Curves.easeOutCubic.transform(_glide.value));

  void _drag(double dy, double height) {
    final s = widget.scroll;
    if (_open.value == 0 && s.hasClients && (dy < 0 || s.offset > 0)) {
      s.jumpTo((s.offset - dy).clamp(0, s.position.maxScrollExtent));
      return;
    }
    _set(_open.value + dy / (height * .62));
  }

  void _dragged(double velocity) {
    _dragging = false;
    final v = _open.value;
    if (v == 0) return;
    final was = ref.read(skyOpenProvider);
    _go(velocity.abs() > 300 ? velocity > 0 : (was ? v > .85 : v > .12));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(skyOpenProvider, (_, on) {
      if (!on && _open.value > 0 && !_closing) _go(false); // Back
    });
    ref.listen(prayerSettingsProvider, (_, _) => _look());
    final c = context.colors, size = MediaQuery.sizeOf(context), pad = MediaQuery.paddingOf(context).top;
    final h = pad + (size.height * .36).clamp(236.0, 320.0), next = _scene.next;
    final drag = (
      start: (DragStartDetails _) {
        _dragging = true;
        _glide.stop();
      },
      update: (DragUpdateDetails d) => _drag(d.delta.dy, size.height),
      end: (DragEndDetails d) => _dragged(d.primaryVelocity ?? 0),
      cancel: () {
        if (_dragging) _dragged(0);
      },
    );
    return OverlayPortal(
      overlayLocation: OverlayChildLocation.rootOverlay,
      controller: _portal,
      overlayChildBuilder: (_) => _FullSky(
        open: _open,
        top: _top,
        small: h,
        head: pad + 84,
        scene: () => _scene,
        birds: _birds,
        onTouch: _touched,
        onClose: () => _go(false),
        onDragStart: drag.start,
        onDrag: drag.update,
        onDragEnd: drag.end,
      ),
      child: SizedBox(
        key: _place,
        height: h,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                button: true,
                label: 'The sky now. Opens the full page with its sounds',
                excludeSemantics: true,
                onTap: () => _go(true),
                child: GestureDetector(
                  key: const Key('sky'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) {
                    if (!_touched(d.localPosition, size.width)) _go(true);
                  },
                  onVerticalDragStart: drag.start,
                  onVerticalDragUpdate: drag.update,
                  onVerticalDragEnd: drag.end,
                  onVerticalDragCancel: drag.cancel,
                  child: RepaintBoundary(child: CustomPaint(painter: _SmallSky(_scene, time, pad + 84, _birds), size: Size.infinite)),
                ),
              ),
            ),
            Positioned(left: 24, right: 16, top: pad + Space.s16, child: widget.head),
            if (next != null)
              PositionedDirectional(
                // away from the sun, so they never cover each other
                start: next.rise || _scene.sunX > .25 ? 24 : null,
                end: next.rise || _scene.sunX > .25 ? null : 24,
                bottom: 42,
                child: IgnorePointer(
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Text('${next.rise ? 'Sunrise' : 'Sunset'} ${hm(context, next.at)}', key: const Key('sky-sun'), style: TextStyle(fontSize: 13, height: 1.2, color: c.text.withValues(alpha: .85), fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                ),
              ),
            Positioned(left: 0, right: 0, bottom: 20, child: IgnorePointer(child: _Grip(hint: !_hinted))),
          ],
        ),
      ),
    );
  }
}

/// The line that says the sky can be pulled; until it was once, in words as well.
class _Grip extends StatelessWidget {
  const _Grip({required this.hint});
  final bool hint;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (hint) MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: Text('Pull down', style: TextStyle(fontSize: 13, height: 1.5, color: context.colors.text.withValues(alpha: .8)))),
      const SizedBox(height: 4),
      Container(width: 34, height: 4, decoration: BoxDecoration(color: context.colors.text.withValues(alpha: .45), borderRadius: BorderRadius.circular(4))),
    ],
  );
}

class _SmallSky extends CustomPainter {
  _SmallSky(this.s, this.time, this.head, this.birds) : super(repaint: time);
  final SkyBirds birds;
  final SkyScene s;
  final ValueNotifier<double?> time;
  final double head;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    paintSky(canvas, size, horizon: size.height - 2, s: s, time: time.value, head: head, birds: birds);
  }

  @override
  bool shouldRepaint(_SmallSky o) => o.s != s || o.head != head;
}

/// The sky on its way to the full screen, over everything.
class _FullSky extends ConsumerStatefulWidget {
  const _FullSky({required this.open, required this.top, required this.small, required this.head, required this.scene, required this.birds, required this.onTouch, required this.onClose, required this.onDragStart, required this.onDrag, required this.onDragEnd});
  final ValueNotifier<double> open;

  /// Where the small sky begins and how high it is.
  final double top, small, head;
  final SkyScene Function() scene;
  final SkyBirds birds;
  final bool Function(Offset at, double width) onTouch;
  final VoidCallback onClose;
  final GestureDragStartCallback onDragStart;
  final GestureDragUpdateCallback onDrag;
  final GestureDragEndCallback onDragEnd;
  @override
  ConsumerState<_FullSky> createState() => _FullSkyState();
}

class _FullSkyState extends ConsumerState<_FullSky> with TickerProviderStateMixin, _Moves {
  SkyTree? _tree;
  Timer? _rest;
  bool _controls = true;

  @override
  double get rate => 60;
  @override
  bool get moving => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tree ??= SkyTree(ratio: math.min(2, MediaQuery.devicePixelRatioOf(context)));
    follow();
  }

  @override
  void initState() {
    super.initState();
    _wake();
  }

  /// The buttons show for a while after each touch. With a screen reader they stay.
  void _wake() {
    _rest?.cancel();
    if (!_controls) setState(() => _controls = true);
    _rest = Timer(const Duration(seconds: 5), () {
      if (mounted && !MediaQuery.accessibleNavigationOf(context)) setState(() => _controls = false);
    });
  }

  @override
  void dispose() {
    _rest?.cancel();
    _tree?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(skySoundProvider), sound = ref.read(skySoundProvider.notifier), dark = skyDark(widget.scene(), 1) > .5, over = dark ? Colors.white : context.colors.text, pad = MediaQuery.paddingOf(Navigator.of(context, rootNavigator: true).context);
    Widget pill(String key, String text, String label, VoidCallback tap) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: over.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          key: Key(key),
          borderRadius: BorderRadius.circular(24),
          onTap: () {
            tap();
            _wake();
          },
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: 14), child: Text(text, style: TextStyle(fontSize: 14, height: 1.43, color: over))),
        ),
      ),
    );
    return AnimatedBuilder(
      animation: widget.open,
      builder: (context, _) {
        final e = widget.open.value, full = e > .98;
        final bars = skyDark(widget.scene(), e) > .5 ? Brightness.light : Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: bars, statusBarBrightness: bars == Brightness.light ? Brightness.dark : Brightness.light, systemNavigationBarColor: Colors.transparent, systemNavigationBarIconBrightness: bars, systemNavigationBarContrastEnforced: false),
          child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                key: const Key('sky-full'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) {
                  if (!full || !widget.onTouch(d.localPosition, MediaQuery.sizeOf(context).width)) _wake();
                },
                onVerticalDragStart: widget.onDragStart,
                onVerticalDragUpdate: widget.onDrag,
                onVerticalDragEnd: widget.onDragEnd,
                child: RepaintBoundary(child: CustomPaint(painter: _BigSky(widget, e, time, _tree!), size: Size.infinite)),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !full || !_controls,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 500),
                  opacity: full && _controls ? 1 : 0,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(Space.s16, pad.top + Space.s12, Space.s16, pad.bottom + Space.s24),
                      child: Column(
                        children: [
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: IconButton(key: const Key('sky-close'), tooltip: 'Close', style: IconButton.styleFrom(backgroundColor: over.withValues(alpha: .1), minimumSize: const Size(48, 48)), color: over, icon: const Icon(Icons.keyboard_arrow_up), onPressed: widget.onClose),
                          ),
                          const Spacer(),
                          if (s.offline) Padding(padding: const EdgeInsets.only(bottom: Space.s12), child: Text('The recitation needs the internet once.', key: const Key('sky-offline'), textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: over))),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              pill('sky-sound', s.on ? 'Stop' : 'Listen', s.on ? 'Stop the sounds' : 'Play the sounds', sound.toggle),
                              pill('sky-voice', s.voice.label, 'Reciter: ${s.voice.label}. Tap for the next', () => sound.voice(SkyVoice.values[(s.voice.index + 1) % SkyVoice.values.length])),
                              pill('sky-minutes', s.minutes == 0 ? 'No stop time' : 'Stops in ${s.minutes} min', 'Stops by itself: ${s.minutes == 0 ? 'never' : 'after ${s.minutes} minutes'}. Tap to change', () => sound.minutes(const {30: 60, 60: 0, 0: 15, 15: 30}[s.minutes] ?? 30)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          ),
        );
      },
    );
  }
}

class _BigSky extends CustomPainter {
  _BigSky(this.w, this.e, this.time, this.tree) : super(repaint: time);
  final _FullSky w;
  final double e;
  final ValueNotifier<double?> time;
  final SkyTree tree;

  @override
  void paint(Canvas canvas, Size size) {
    final y = w.top * (1 - e), full = size.height, h = w.small + (full - w.small) * e, from = w.small - 2;
    canvas.translate(0, y);
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, h));
    paintSky(canvas, Size(size.width, h), horizon: from + (full * .83 - from) * e, s: w.scene(), open: e, time: time.value, head: w.head, tree: tree, birds: w.birds);
  }

  @override
  bool shouldRepaint(_BigSky o) => o.e != e || o.w != w;
}
