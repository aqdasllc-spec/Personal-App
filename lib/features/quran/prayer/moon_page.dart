import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../presentation/quran_style.dart';
import 'islamic.dart' show inDays;
import 'moon.dart';
import 'moon_view.dart';
import 'night.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

/// The way to [MoonPage], with the moon as it stands now.
class MoonRow extends ConsumerWidget {
  const MoonRow({super.key, this.now});
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final age = moonAge((now ?? DateTime.now)()), south = (ref.watch(prayerSettingsProvider).lat ?? 1) < 0;
    return LinkRow(
      key: const Key('moon-open'),
      icon: Icons.nightlight_outlined,
      leading: MoonView(age: age, size: 26, south: south),
      title: 'Moon',
      subtitle: '${moonName(age)}. Every month and its new crescent',
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoonPage(now: now))),
    );
  }
}

/// The moon tonight, on every evening of every Hijri month, and when the coming crescents can be seen.
class MoonPage extends ConsumerStatefulWidget {
  const MoonPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<MoonPage> createState() => _MoonPageState();
}

class _MoonPageState extends ConsumerState<MoonPage> {
  late final DateTime _now = (widget.now ?? DateTime.now)();
  late final DateTime _today = DateTime(_now.year, _now.month, _now.day);
  late MoonMonth _month = MoonMonth.of(_today, _offset);
  DateTime? _picked;
  (int, double, double)? _for;
  List<_Coming> _coming = const [];

  int get _offset => ref.read(prayerSettingsProvider).hijriOffset;
  static DateTime _evening(DateTime d) => DateTime(d.year, d.month, d.day, 20);

  /// The next twelve months: the evening of the 29th before each, and the first evening the crescent is seen.
  void _work(PrayerSettings s) {
    final key = (s.hijriOffset, s.lat ?? 0, s.lng ?? 0);
    if (_for == key) return;
    if (_for != null && _for!.$1 != s.hijriOffset) _month = MoonMonth.of(_today, s.hijriOffset);
    _for = key;
    var m = MoonMonth.of(_today, s.hijriOffset);
    final list = <_Coming>[];
    for (var i = 0; i < 12; i++) {
      final evenings = [for (var n = 29; n < 33; n++) crescentOn(m.day(n), s.lat!, s.lng!)];
      m = m.next(s.hijriOffset);
      list.add((month: m, on29: evenings.first, seen: evenings.where((e) => e?.seen == Crescent.easy || e?.seen == Crescent.maybe).firstOrNull));
    }
    _coming = list;
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider), c = context.colors, t = Theme.of(context).textTheme;
    if (s.hasLocation) _work(s);
    final south = (s.lat ?? 1) < 0;
    return PrayerScaffold(
      title: 'Moon',
      listKey: const Key('moon-page'),
      children: [
        _hero(s, south),
        const SizedBox(height: Space.s16),
        _calendar(s, south),
        const SizedBox(height: Space.s16),
        if (s.hasLocation) ...[
          Group(
            title: s.place.isEmpty ? 'The new crescent' : 'The new crescent, from ${s.place}',
            children: [for (final (i, e) in _coming.indexed) _crescent(e, first: i == 0, south: south)],
          ),
          Text(
            'A crescent seen in the evening begins the month the next day. The calendar goes by calculation, so it can be a day earlier. All this is worked out for a clear sky: follow your country\'s announcement.',
            style: t.bodySmall?.copyWith(color: c.textMuted),
          ),
        ] else
          Text('Set your place in Prayer times to see when each new crescent can be seen.', style: t.bodyMedium?.copyWith(color: c.textMuted)),
      ],
    );
  }

  Widget _hero(PrayerSettings s, bool south) {
    final ml = MaterialLocalizations.of(context), d = _picked ?? _today, at = _picked == null ? _now : _evening(d);
    final age = moonAge(at), full = nextMoon(at, 180), young = nextMoon(at, 0), h = hijriDate(d, s.hijriOffset);
    String when(DateTime x) {
      final l = x.toLocal(), n = DateTime.utc(l.year, l.month, l.day).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
      return '${ml.formatShortMonthDay(l)}${_picked == null ? ', ${inDays(n)}' : ''}';
    }

    Widget line(String a, String b) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text.rich(
        TextSpan(
          text: '$a  ',
          style: prayerText(13.5, Night.muted),
          children: [
            TextSpan(
              text: b,
              style: prayerText(13.5, Night.text, weight: FontWeight.w600),
            ),
          ],
        ),
        textAlign: TextAlign.center,
      ),
    );
    return Container(
      key: const Key('moon-tonight'),
      decoration: Night.box,
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s24, Space.s16, 20),
      child: Column(
        children: [
          MoonView(age: age, size: 168, south: south, glow: true),
          const SizedBox(height: 20),
          Text(
            moonName(age),
            key: const Key('moon-name'),
            textAlign: TextAlign.center,
            style: prayerText(26, Night.text, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text('${(moonLit(age) * 100).round()}% lit', style: prayerText(15, Night.goldLight, weight: FontWeight.w600)),
          const SizedBox(height: Space.s8),
          Text(
            '${h.day} ${hijriMonthsEnglish[h.month - 1]} ${h.year} · ${_picked == null ? 'now' : 'evening of ${ml.formatShortMonthDay(d)}'}',
            textAlign: TextAlign.center,
            style: prayerText(14, Night.soft),
          ),
          const SizedBox(height: Space.s8),
          if (full.isBefore(young)) ...[line('Full moon', when(full)), line('New moon', when(young))] else ...[line('New moon', when(young)), line('Full moon', when(full))],
          if (_picked != null)
            TextButton(
              key: const Key('moon-now'),
              onPressed: () => setState(() {
                _picked = null;
                _month = MoonMonth.of(_today, _offset);
              }),
              child: const Text('Back to tonight'),
            ),
        ],
      ),
    );
  }

  Widget _calendar(PrayerSettings s, bool south) {
    final ml = MaterialLocalizations.of(context), first = ml.firstDayOfWeekIndex;
    final lead = (_month.first.weekday % 7 - first + 7) % 7, days = _month.length;
    Widget cell(int n) {
      final d = _month.day(n), age = moonAge(_evening(d)), white = n >= 13 && n <= 15, on = d == (_picked ?? _today);
      return Semantics(
        button: true,
        selected: on,
        label: '$n ${hijriMonthsEnglish[_month.month - 1]}, ${ml.formatShortMonthDay(d)}, ${moonName(age)}',
        excludeSemantics: true,
        onTap: () => setState(() => _picked = d == _today ? null : d),
        child: InkWell(
          key: Key('moon-day-$n'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _picked = d == _today ? null : d),
          child: Container(
            decoration: on ? Night.lit(12) : null,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: [
                  MoonView(age: age, size: 30, south: south),
                  const SizedBox(height: 4),
                  Text('$n', style: prayerText(14, white ? Night.gold : Night.text, weight: FontWeight.w700)),
                  Text(d.day == 1 || n == 1 ? ml.formatShortMonthDay(d) : '${d.day}', style: prayerText(11, Night.muted)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: Night.box,
      padding: const EdgeInsets.fromLTRB(Space.s8, Space.s8, Space.s8, Space.s16),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                key: const Key('moon-before'),
                tooltip: 'Month before',
                color: Night.soft,
                onPressed: () => setState(() => _month = _month.before(s.hijriOffset)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${hijriMonthsEnglish[_month.month - 1]} ${_month.year}',
                      key: const Key('moon-month'),
                      textAlign: TextAlign.center,
                      style: prayerText(17, Night.text, weight: FontWeight.w700),
                    ),
                    Text(
                      hijriMonthsUrdu[_month.month - 1],
                      textDirection: TextDirection.rtl,
                      style: urduText(13, color: Night.goldLight).copyWith(height: 1.9),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('moon-next'),
                tooltip: 'Next month',
                color: Night.soft,
                onPressed: () => setState(() => _month = _month.next(s.hijriOffset)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: Space.s8),
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Text(ml.narrowWeekdays[(first + i) % 7], textAlign: TextAlign.center, style: prayerText(12, Night.muted)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (var row = 0; row * 7 < lead + days; row++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (var i = 0; i < 7; i++) Expanded(child: row * 7 + i < lead || row * 7 + i >= lead + days ? const SizedBox() : cell(row * 7 + i - lead + 1))],
            ),
          const SizedBox(height: Space.s8),
          Text('The moon at 8 in the evening. Gold: the white days, 13 to 15.', textAlign: TextAlign.center, style: prayerText(12.5, Night.muted)),
        ],
      ),
    );
  }

  Widget _crescent(_Coming e, {required bool first, required bool south}) {
    final ml = MaterialLocalizations.of(context), c = context.colors, t = Theme.of(context).textTheme;
    final small = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted), seen = e.seen, on29 = e.on29;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MoonView(age: moonAge(seen?.sunset ?? _evening(e.month.first)), size: 38, south: south),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${hijriMonthsEnglish[e.month.month - 1]} ${e.month.year}', style: t.titleSmall?.copyWith(fontSize: 15)),
                const SizedBox(height: 2),
                if (seen == null)
                  Text('Cannot be worked out for this place', style: small)
                else
                  Text.rich(
                    TextSpan(
                      text: 'First seen ${ml.formatMediumDate(seen.sunset)}, ',
                      children: [
                        TextSpan(
                          text: seen.seen.title.toLowerCase(),
                          style: TextStyle(color: seen.seen == Crescent.easy ? c.ok : c.accent, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    style: small,
                  ),
                Text('Calendar begins ${ml.formatMediumDate(e.month.first)}', style: small),
                if (first && on29 != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'On the 29th, ${ml.formatShortMonthDay(on29.sunset)}: ${on29.moonset == null ? 'the moon sets before the sun, so it cannot be seen' : 'sunset ${hm(context, on29.sunset)}, the moon sets ${on29.minutes} min later. ${on29.seen.title}, ${on29.seen.why}'}.',
                      key: const Key('crescent-first'),
                      style: small,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A coming month: how the crescent stands on the 29th before it, and the first evening it can be seen.
typedef _Coming = ({MoonMonth month, CrescentEvening? on29, CrescentEvening? seen});
