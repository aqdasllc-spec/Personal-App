import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/calm.dart';
import '../../app/router.dart';
import '../../design_system/tokens.dart';
import '../library/application/library_controller.dart';
import '../planner/presentation/format.dart';
import '../quran/application/quran_providers.dart' show DailyLang, homeLangProvider;
import '../quran/prayer/masjid_quiet.dart' show masjidQuietProvider;
import '../quran/prayer/night.dart';
import '../quran/prayer/prayer.dart';
import '../quran/prayer/prayer_providers.dart';
import '../quran/prayer/prayer_strip.dart';
import '../quran/prayer/prayer_ui.dart';
import '../quran/prayer/qibla_beam.dart';
import '../quran/prayer/water_prayers.dart';
import '../quran/prayer/ramadan_page.dart' show RamadanLine;
import '../quran/presentation/quran_cabinet.dart';
import '../quran/presentation/quran_style.dart' show urduDigits, urduText;
import '../update/update_ui.dart';
import '../welcome/welcome_page.dart';
import 'attention.dart';
import 'home_page.dart' show greeting;
import 'sky/sky_sound.dart';
import 'sky/sky_view.dart';

/// Home in the calm look: the sky outside, how long the prayer's time lasts, the five prayers, an ayah, and the book you
/// were reading.
class CalmHome extends ConsumerStatefulWidget {
  const CalmHome({super.key});
  @override
  ConsumerState<CalmHome> createState() => _CalmHomeState();
}

class _CalmHomeState extends ConsumerState<CalmHome> {
  final _scroll = ScrollController();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => mounted ? setState(() {}) : null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) keepReminders(ref);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, line = Divider(height: Space.s32, thickness: 1, color: c.border);
    final urdu = ref.watch(homeLangProvider) == DailyLang.urdu;
    final reading = readingBooks(ref.watch(booksProvider).value ?? const [], mine: false, limit: 1).firstOrNull;
    return Scaffold(
      backgroundColor: c.bg,
      body: SingleChildScrollView(
        key: const Key('home-scroll'),
        controller: _scroll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SkyHeader(scroll: _scroll, head: _Head(urdu: urdu)),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.s24, Space.s4, Space.s24, Space.s24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const WelcomeGate(),
                      const UpdateLine(),
                      _Prayer(urdu: urdu, now: ref.watch(skyClockProvider)),
                      const Padding(padding: EdgeInsets.only(top: Space.s12), child: AttentionLine(plain: true)),
                      line,
                      const QuranCabinet(plain: true),
                      if (reading != null) ...[
                        line,
                        Semantics(
                          button: true,
                          child: InkWell(
                            key: Key('home-book-${reading.id}'),
                            onTap: () => context.push('${Routes.library}/read/${reading.id}'),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Row(
                                children: [
                                  Expanded(child: Text(reading.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.35, color: c.text))),
                                  const SizedBox(width: Space.s16),
                                  Text('${(readingProgress(reading) * 100).round()}%', style: TextStyle(fontSize: 14, height: 1.35, color: c.textMuted)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The greeting and the date, the sound of the sky, and the way back to the other look.
class _Head extends ConsumerStatefulWidget {
  const _Head({required this.urdu});
  final bool urdu;
  @override
  ConsumerState<_Head> createState() => _HeadState();
}

class _HeadState extends ConsumerState<_Head> {
  /// The evening and the next day come while Home stays open.
  Timer? _minute;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on == (_minute != null)) return;
    _minute?.cancel();
    _minute = on ? Timer.periodic(const Duration(minutes: 1), (_) => setState(() {})) : null;
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urdu = widget.urdu;
    final c = context.colors, now = ref.watch(skyClockProvider)(), offset = ref.watch(prayerSettingsProvider.select((s) => s.hijri));
    final soft = TextStyle(fontSize: 14, height: 1.4, color: c.text.withValues(alpha: .8));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: IgnorePointer(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    urdu ? 'السلام علیکم' : greeting(now),
                    key: const Key('home-greeting'),
                    textDirection: urdu ? TextDirection.rtl : null,
                    style: urdu ? urduText(18, color: c.text).copyWith(height: 1.9) : TextStyle(fontSize: 24, height: 1.2, letterSpacing: -.4, fontWeight: FontWeight.w600, color: c.text),
                  ),
                  const SizedBox(height: 2),
                  Text('${weekdayLong(now.weekday)} ${now.day} ${monthLong(now.month)}', style: soft),
                  Text(
                    urdu ? hijriUrdu(now, offset, urduDigits) : hijriEnglish(now, offset),
                    key: const Key('prayer-strip-hijri'),
                    textDirection: urdu ? TextDirection.rtl : null,
                    style: urdu ? urduText(12, color: soft.color).copyWith(height: 1.7) : soft,
                  ),
                ],
              ),
            ),
          ),
        ),
        const _SoundButton(),
        const SizedBox(width: Space.s8),
        IconButton(key: const Key('home-calm'), tooltip: 'Back to the other look', style: _round(c), icon: const Icon(Icons.undo, size: 20), onPressed: () => ref.read(calmProvider.notifier).set(false)),
      ],
    );
  }
}

ButtonStyle _round(AuraaqColors c) => IconButton.styleFrom(foregroundColor: c.text, minimumSize: const Size(48, 48), side: BorderSide(color: c.text.withValues(alpha: .28)));

class _SoundButton extends ConsumerWidget {
  const _SoundButton();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(skySoundProvider.select((s) => s.on));
    final quiet = ref.watch(masjidQuietProvider.select((m) => m.quietAt != null));
    return IconButton(
      key: const Key('sky-listen'),
      tooltip: quiet ? 'Silent at the masjid' : (on ? 'Stop the sounds' : 'Birds and recitation, softly'),
      isSelected: on,
      style: _round(context.colors),
      icon: const Icon(Icons.graphic_eq, size: 20),
      selectedIcon: Icon(Icons.graphic_eq, size: 20, color: Night.gold),
      onPressed: quiet ? null : ref.read(skySoundProvider.notifier).toggle,
    );
  }
}

class _Prayer extends ConsumerStatefulWidget {
  const _Prayer({required this.urdu, required this.now});
  final bool urdu;
  final DateTime Function() now;
  @override
  ConsumerState<_Prayer> createState() => _PrayerState();
}

class _PrayerState extends ConsumerState<_Prayer> {
  Timer? _second, _back;

  /// The clock was tapped: the iqamah of all five for a moment.
  bool _iqamah = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on == (_second != null)) return;
    _second?.cancel();
    _second = on ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {})) : null;
  }

  @override
  void dispose() {
    _second?.cancel();
    _back?.cancel();
    super.dispose();
  }

  void _times() {
    _back?.cancel();
    setState(() => _iqamah = !_iqamah);
    if (_iqamah) {
      _back = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _iqamah = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final urdu = widget.urdu, s = ref.watch(prayerSettingsProvider), at = widget.now(), masjid = ref.watch(masjidQuietProvider);
    TextStyle style(double size, Color color, [FontWeight w = FontWeight.w500]) => urdu ? urduText(size - 2, color: color, weight: w).copyWith(height: 1.9) : prayerText(size, color, weight: w);
    if (!s.hasLocation) {
      return InkWell(
        key: const Key('prayer-strip'),
        onTap: () => context.push(Routes.prayer),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Row(children: [Expanded(child: Text(urdu ? 'نماز کے اوقات: مقام منتخب کریں' : 'Set your place to see prayer times', key: const Key('prayer-strip-setup'), style: style(18, Night.text, FontWeight.w600))), Icon(Icons.chevron_right, color: Night.muted)]),
        ),
      );
    }
    final tide = prayerTide(s, ref.watch(prayerLogProvider), at), p = tide.prayer, name = urdu ? p.urduOn(tide.to) : p.shownOn(tide.to), ms = tide.to.difference(at).inMilliseconds;
    final left = Duration(seconds: (ms / 1000).ceil());
    final label = _iqamah
        ? (urdu ? 'اقامت کے اوقات' : 'Iqamah times')
        : switch (tide.tide) {
            Tide.waits => urdu ? '$name کی اقامت میں' : '$name iqamah in',
            Tide.sinks => urdu ? '$name کا وقت باقی' : '$name ends in',
            Tide.rises => urdu ? '$name میں باقی' : 'Until $name',
          };
    return Directionality(
      textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: urdu ? 'نماز کے اوقات' : 'Prayer times',
                  child: InkWell(
                    key: const Key('prayer-strip'),
                    onTap: () => context.push(Routes.prayer),
                    borderRadius: BorderRadius.circular(8),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Row(
                        children: [
                          Flexible(child: Text(label, key: const Key('prayer-strip-now'), style: style(16, Night.muted))),
                          Icon(Icons.chevron_right, size: 20, color: Night.muted.withValues(alpha: .8)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              QiblaBeam(lat: s.lat!, lng: s.lng!, urdu: urdu),
            ],
          ),
          Semantics(
            button: true,
            hint: 'Shows the iqamah times',
            child: GestureDetector(
              key: const Key('prayer-clock'),
              behavior: HitTestBehavior.opaque,
              onTap: _times,
              child: CalmClock(key: const Key('prayer-strip-left'), left: left, urdu: urdu),
            ),
          ),
          if (masjid.enabled && masjid.quietAt != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.s12),
              child: Row(
                key: const Key('prayer-strip-masjid'),
                children: [
                  Icon(masjid.silent ? Icons.notifications_off_outlined : Icons.vibration, size: 18, color: Night.gold),
                  const SizedBox(width: Space.s8),
                  Expanded(child: Text('${masjid.quietAt} · ${urdu ? (masjid.silent ? 'خاموش' : 'وائبریٹ') : (masjid.silent ? 'silent' : 'on vibrate')}', style: style(14, Night.gold))),
                ],
              ),
            ),
          const SizedBox(height: Space.s8),
          WaterPrayers(now: at, tide: tide, urdu: urdu, iqamahTimes: _iqamah),
          RamadanLine(now: at, clock: widget.now, urdu: urdu),
          OccasionLine(now: at, urdu: urdu),
        ],
      ),
    );
  }
}

/// Hours and minutes large, the seconds small and gold; each digit that changes rolls down, and a line runs out with every
/// minute.
class CalmClock extends StatelessWidget {
  const CalmClock({super.key, required this.left, this.urdu = false});
  final Duration left;
  final bool urdu;

  @override
  Widget build(BuildContext context) {
    String two(int n) => '$n'.padLeft(2, '0');
    final big = prayerText(72, Night.text, weight: FontWeight.w300).copyWith(height: 1.1);
    final small = big.copyWith(fontSize: 32, color: Night.gold), colon = Text(':', style: big.copyWith(color: Night.text.withValues(alpha: .42)));
    final h = '${left.inHours}', m = two(left.inMinutes % 60), s = two(left.inSeconds % 60), still = MediaQuery.disableAnimationsOf(context);
    Iterable<Widget> roll(String n, TextStyle st) => [for (final ch in n.split('')) _Digit(ch, st, still)];
    return Semantics(
      label: leftText(left, urdu) + (urdu ? '' : ' left'),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [...roll(h, big), colon, ...roll(m, big), const SizedBox(width: Space.s12), ...roll(s, small)],
              ),
            ),
          ),
          const SizedBox(height: Space.s8),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Container(
              height: 2,
              color: Night.line,
              alignment: AlignmentDirectional.centerStart,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: math.max(0, left.inSeconds % 60) / 59),
                duration: still ? Duration.zero : const Duration(milliseconds: 500),
                builder: (_, v, _) => FractionallySizedBox(widthFactor: v.clamp(0, 1), heightFactor: 1, child: ColoredBox(color: Night.gold)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Digit extends StatelessWidget {
  const _Digit(this.ch, this.style, this.still);
  final String ch;
  final TextStyle style;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final text = SizedBox(key: ValueKey(ch), width: MediaQuery.textScalerOf(context).scale(style.fontSize!) * .625, child: Text(ch, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.visible, softWrap: false, style: style));
    if (still) return text;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 420),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        // the new one comes from above, the old one leaves below
        transitionBuilder: (child, a) => SlideTransition(
          position: Tween(begin: Offset(0, child.key == ValueKey(ch) ? -.9 : .9), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: child),
        ),
        child: text,
      ),
    );
  }
}
