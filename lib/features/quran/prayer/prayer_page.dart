import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../../planner/application/planner_controller.dart' show reminderSchedulerProvider;
import '../presentation/quran_style.dart';
import 'always_on.dart';
import 'battery.dart';
import 'countdown.dart';
import 'day_arc.dart';
import 'day_check_page.dart';
import 'islamic.dart';
import 'islamic_dates_page.dart';
import 'prayer.dart';
import 'masjid_quiet.dart';
import 'masjid_quiet_page.dart';
import 'namaz_texts_page.dart';
import 'prayer_place_page.dart';
import 'prayer_providers.dart';
import 'qaza_page.dart';
import 'prayer_reminders_page.dart';
import 'prayer_ringer.dart';
import 'quiet_adhan.dart';
import 'prayer_strip.dart';
import 'prayer_ui.dart';

export 'prayer_strip.dart' show PrayerStrip;
export 'prayer_ui.dart' show urduClock;

/// The day at a glance: both dates, the next prayer and the sun's way; today's prayers (or the other times of the day)
/// under it; everything else one tap away.
class PrayerPage extends ConsumerStatefulWidget {
  const PrayerPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<PrayerPage> createState() => _PrayerPageState();
}

class _PrayerPageState extends ConsumerState<PrayerPage> with PlaceFinder {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider);
    final now = (widget.now ?? DateTime.now)();
    final owed = ref.watch(prayerLogProvider).owedTotal;
    final problem = ref.watch(prayerRingProblemProvider) != null || (s.hasReminders && ref.watch(batteryUnrestrictedProvider).value == false);
    final today = DateTime(now.year, now.month, now.day);
    final quiet = ref.watch(masjidQuietProvider);
    final hush = ref.watch(quietAdhanProvider).value ?? const QuietAdhan();
    final always = ref.watch(alwaysOnProvider).value ?? const AlwaysOnState();
    final date = upcomingIslamicDates(today, s.hijriOffset).firstOrNull;
    final bells = s.alerts.length;
    final reminders = [
      if (bells > 0) 'At ${bells == 5 ? 'every' : bells} adhan${bells > 1 && bells < 5 ? 's' : ''}',
      if (s.iqamahOn) '${s.iqamahBefore} min before iqamah',
    ].join(' · ');
    return PrayerScaffold(
      title: 'Prayer times',
      listKey: const Key('prayer-page'),
      children: [
        _Hero(settings: s, now: now, clock: widget.now, onDone: () => setState(() {})),
        const SizedBox(height: Space.s16),
        if (!s.hasLocation)
          _WherePlease(locating: locating, problem: this.problem, onLocate: locate, onManual: enterPlace)
        else ...[
          TimesCard(settings: s, now: now),
          Row(
            children: [
              Expanded(child: _Tile(key: const Key('qibla-open'), icon: Icons.explore_outlined, label: 'Qibla', onTap: () => context.push(Routes.qibla))),
              const SizedBox(width: Space.s12),
              Expanded(child: _Tile(key: const Key('adhkar-open'), icon: Icons.wb_twilight, label: 'Adhkar', onTap: () => context.push(Routes.adhkar))),
              const SizedBox(width: Space.s12),
              Expanded(
                child: _Tile(
                  key: const Key('qaza-open'),
                  icon: Icons.replay,
                  label: owed == 0 ? 'Qaza' : 'Qaza $owed',
                  onTap: () => _open(QazaPage(now: widget.now)),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s16),
        ],
        Group(
          children: [
            if (s.hasLocation) LinkRow(
              key: const Key('day-open'),
              icon: Icons.checklist,
              title: 'Fill in my prayers',
              subtitle: () {
                final d = openPrayerDay(s, now), log = ref.watch(prayerLogProvider);
                final n = Prayer.values.where((p) => p.isPrayer && log.on(d, p) != null).length;
                return '$n of 5 answered${d == today ? ' today' : ' for yesterday'}';
              }(),
              onTap: () => _open(DayCheckPage(now: widget.now)),
            ),
            if (s.hasLocation)
              LinkRow(
                key: const Key('reminders-open'),
                icon: Icons.notifications_none,
                title: 'Reminders',
                subtitle: problem ? 'Needs a look: they may not come' : (reminders.isEmpty ? 'Off' : reminders),
                alert: problem,
                onTap: () => _open(PrayerRemindersPage(now: widget.now)),
              ),
            if (s.hasLocation && ref.watch(quietAdhanPortProvider).available)
              LinkRow(
                key: const Key('quiet-open'),
                icon: Icons.vibration,
                title: 'Quiet adhan',
                subtitle: hush.isOn(now) ? 'Only vibrates ${hush.untilWords(context)}' : 'For a meeting or a journey',
                onTap: () => _open(QuietAdhanPage(now: widget.now)),
              ),
            if (ref.watch(masjidPortProvider).available)
              LinkRow(
                key: const Key('masjid-open'),
                icon: Icons.mosque_outlined,
                title: 'Masjid',
                subtitle: !quiet.enabled ? 'Nearest masjid, quiet phone, your visits' : (quiet.allowed ? 'Phone goes ${quiet.silent ? 'silent' : 'on vibrate'} there' : 'Needs your permission'),
                alert: quiet.enabled && !quiet.allowed,
                onTap: () => _open(const MasjidQuietPage()),
              ),
            if (s.hasLocation && ref.watch(alwaysOnPortProvider).available)
              LinkRow(
                key: const Key('always-on-open'),
                icon: Icons.stay_current_portrait,
                title: 'Always-on screen',
                subtitle: !always.enabled ? 'Prayer times while the screen is off' : (always.allowed ? 'On' : 'Needs your permission'),
                alert: always.enabled && !always.allowed,
                onTap: () => _open(const AlwaysOnPage()),
              ),
            LinkRow(
              key: const Key('dates-open'),
              icon: Icons.calendar_month_outlined,
              title: 'Islamic dates',
              subtitle: date == null ? null : '${date.day.short} ${inDays(date.date.difference(today).inDays)}',
              onTap: () => _open(IslamicDatesPage(now: widget.now)),
            ),
            if (s.hasLocation)
              LinkRow(
                key: const Key('place-open'),
                icon: Icons.place_outlined,
                title: s.place.isEmpty ? 'Place and method' : s.place,
                subtitle: '${s.method.short} · Asr ${s.hanafi ? 'Hanafi' : 'other schools'}',
                onTap: () => _open(const PrayerPlacePage()),
              ),
          ],
        ),
        const SizedBox(height: Space.s16),
        NamazCard(now: now, prayer: s.hasLocation ? prayerNow(s, now).current ?? Prayer.dhuhr : Prayer.fajr, onOpen: () => _open(NamazTextsPage(now: widget.now))),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.settings, required this.now, this.clock, this.onDone});
  final PrayerSettings settings;
  final DateTime now;
  final DateTime Function()? clock;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final n = s.hasLocation ? prayerNow(s, now) : null;
    final muted = prayerText(15, QuranColors.creamMuted);
    final cur = n?.current;
    final top = Padding(
      padding: EdgeInsets.fromLTRB(24, 20, 24, n == null ? 20 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: Space.s12,
            children: [
              Text(hijriEnglish(now, s.hijriOffset), key: const Key('prayer-hijri'), style: prayerText(15, QuranColors.goldLight, weight: FontWeight.w600)),
              Text(MaterialLocalizations.of(context).formatMediumDate(now), style: muted),
            ],
          ),
          if (n != null) ...[
            const SizedBox(height: Space.s24),
            Text(cur == null ? 'Until ${n.next.shownOn(n.nextAt)}' : '${cur.shownOn(now)} ends in', key: const Key('prayer-next'), style: prayerText(20, QuranColors.cream, weight: FontWeight.w600)),
            const SizedBox(height: Space.s4),
            Countdown(until: n.nextAt, now: clock, onDone: onDone, builder: (_, left) => BigClock(left: left)),
            const SizedBox(height: Space.s4),
            Text('${n.next.shownOn(n.nextAt)} at ${hm(context, n.nextAt)}', key: const Key('prayer-then'), style: muted),
          ],
        ],
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [QuranColors.velvet, QuranColors.velvetDeep]),
      ),
      child: n == null ? top : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [top, DayArc(day: prayerDay(s, now), now: now, mark: cur ?? n.next)]),
    );
  }
}

class _WherePlease extends StatelessWidget {
  const _WherePlease({required this.locating, this.problem, required this.onLocate, required this.onManual});
  final bool locating;
  final String? problem;
  final VoidCallback onLocate, onManual;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Group(
      children: [
        Padding(
          padding: const EdgeInsets.all(Space.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Where are you?', style: t.titleMedium),
              const SizedBox(height: Space.s4),
              Text('The times depend on your place. They are worked out on your phone.', style: t.bodyMedium),
              const SizedBox(height: Space.s16),
              FilledButton.icon(
                key: const Key('prayer-locate'),
                onPressed: locating ? null : onLocate,
                icon: locating ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location),
                label: const Text('Use my location'),
              ),
              TextButton(key: const Key('prayer-manual'), onPressed: onManual, child: const Text('Enter the place')),
              if (problem != null) Text(problem!, key: const Key('prayer-problem'), style: t.bodySmall?.copyWith(color: context.colors.danger)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.accentSoft,
      borderRadius: BorderRadius.circular(Radii.sheet),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.sheet),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s12, horizontal: Space.s4),
          child: Column(
            children: [
              Icon(icon, color: c.accent),
              const SizedBox(height: Space.s4),
              FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: Theme.of(context).textTheme.titleSmall)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two tabs: today's prayers (tick them, ring them), and the other times of the day.
class TimesCard extends ConsumerStatefulWidget {
  const TimesCard({super.key, required this.settings, required this.now});
  final PrayerSettings settings;
  final DateTime now;
  @override
  ConsumerState<TimesCard> createState() => _TimesCardState();
}

class _TimesCardState extends ConsumerState<TimesCard> {
  bool _more = false;

  Future<void> _toggleAlert(Prayer p, bool on) async {
    if (on) {
      final sched = ref.read(reminderSchedulerProvider);
      if (!await sched.hasPermission()) await sched.requestPermission();
    }
    if (!mounted) return;
    final cur = ref.read(prayerSettingsProvider); // fresh: the permission question may have taken a while
    final a = {...cur.alerts};
    on ? a.add(p) : a.remove(p);
    ref.read(prayerSettingsProvider.notifier).set(cur.copyWith(alerts: a));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget tab(String key, String label, bool more) => Expanded(
      child: Semantics(
        button: true,
        selected: _more == more,
        child: InkWell(
          key: Key(key),
          onTap: () => setState(() => _more = more),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: Space.s8, horizontal: Space.s4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _more == more ? c.accent : c.border, width: _more == more ? 2 : 1))),
            child: Text(label, textAlign: TextAlign.center, style: prayerText(15, _more == more ? c.accent : c.textMuted, weight: FontWeight.w600)),
          ),
        ),
      ),
    );
    return Group(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [tab('tab-prayers', 'Prayers', false), tab('tab-more', 'More times', true)]),
            if (_more) ..._others(context) else ..._prayers(context),
          ],
        ),
      ],
    );
  }

  List<Widget> _prayers(BuildContext context) {
    final s = widget.settings, now = widget.now;
    final log = ref.watch(prayerLogProvider);
    final day = prayerDay(s, now), n = prayerNow(s, now);
    final c = context.colors;
    final streak = log.streak(now);
    return [
      const SizedBox(height: Space.s8),
      for (final p in Prayer.values)
        if (!p.isPrayer)
          Padding(
            key: Key('prayer-row-${p.name}'),
            padding: const EdgeInsets.symmetric(horizontal: Space.s8, vertical: Space.s8),
            child: Row(
              children: [
                SizedBox(width: 56, child: Icon(Icons.wb_twilight, size: 20, color: c.brass)),
                Expanded(child: _nameAndTime(context, p, p.english, day.times[p]!, prayerText(15, c.textMuted))),
                const SizedBox(width: 48),
              ],
            ),
          )
        else
          _row(context, p, day.times[p]!, log, lit: p == (n.current ?? n.next), current: p == n.current, until: n.nextAt),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s16),
        child: Text(
          streak > 0 ? '$streak ${streak == 1 ? 'day' : 'days'} in a row' : 'Tap a circle: once for prayed, twice for missed',
          key: Key(streak > 0 ? 'prayer-streak' : 'prayer-hint'),
          textAlign: TextAlign.center,
          style: prayerText(14, streak > 0 ? c.accent : c.textMuted, weight: streak > 0 ? FontWeight.w600 : FontWeight.w500),
        ),
      ),
    ];
  }

  Widget _row(BuildContext context, Prayer p, DateTime at, PrayerLog log, {required bool lit, required bool current, required DateTime until}) {
    final now = widget.now, c = context.colors;
    final v = log.on(now, p), begun = !at.isAfter(now), bell = widget.settings.alerts.contains(p);
    final strong = prayerText(17, lit ? c.accent : c.text, weight: lit ? FontWeight.w700 : FontWeight.w600);
    return Container(
      key: Key('prayer-row-${p.name}'),
      margin: const EdgeInsets.symmetric(horizontal: Space.s8),
      decoration: BoxDecoration(color: lit ? c.accentSoft : null, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [Row(
        children: [
          Semantics(
            button: true,
            enabled: begun,
            label: '${p.shownOn(now)}: ${v == true ? 'prayed' : (v == false ? 'missed' : (begun ? 'not marked' : 'its time has not come yet'))}',
            excludeSemantics: true,
            onTap: begun ? () => _mark(p, v) : null,
            child: InkResponse(
              key: Key('log-${p.name}'),
              radius: 26,
              onTap: begun ? () => _mark(p, v) : null,
              child: SizedBox(width: 56, height: 56, child: Center(child: PrayerMark(value: v, begun: begun, next: lit))),
            ),
          ),
          Expanded(child: _nameAndTime(context, p, p.shownOn(now), at, strong)),
          IconButton(
            key: Key('prayer-alert-${p.name}'),
            tooltip: bell ? 'Reminder on' : 'Remind me',
            onPressed: () => _toggleAlert(p, !bell),
            icon: Icon(bell ? Icons.notifications_active : Icons.notifications_none, size: 20, color: bell ? c.accent : c.textMuted),
          ),
        ],
      ),
        if (current) _spent(context, p, at, until),
      ]),
    );
  }

  /// Side by side; with big letters the time goes under the name, so both stay whole.
  Widget _nameAndTime(BuildContext context, Prayer p, String name, DateTime at, TextStyle style) {
    final label = Text(name, style: style), time = _time(context, p, at, style);
    if (MediaQuery.textScalerOf(context).scale(10) <= 13) return Row(children: [Expanded(child: label), const SizedBox(width: Space.s8), time]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [label, FittedBox(fit: BoxFit.scaleDown, child: time)]),
    );
  }

  /// The time in two columns: the hours end at one line, AM and PM start at one.
  Widget _time(BuildContext context, Prayer p, DateTime at, TextStyle style) {
    final (clock, half) = hmParts(context, at);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(clock, key: Key('prayer-time-${p.name}'), style: style),
        if (half.isNotEmpty) ...[
          const SizedBox(width: Space.s4),
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: MediaQuery.textScalerOf(context).scale(22)),
            child: Text(half, style: prayerText(13, context.colors.textMuted)),
          ),
        ],
      ],
    );
  }

  /// How much of the prayer's time has gone.
  Widget _spent(BuildContext context, Prayer p, DateTime at, DateTime until) {
    final c = context.colors, now = widget.now;
    // after midnight it is still last night's Isha
    final from = at.isAfter(now) ? at.subtract(const Duration(days: 1)) : at;
    final part = now.difference(from).inSeconds / math.max(1, until.difference(from).inSeconds);
    return Padding(
      key: const Key('prayer-spent'),
      padding: const EdgeInsets.fromLTRB(56, 0, Space.s16, Space.s12),
      child: Semantics(
        label: 'Until ${hm(context, until)}',
        excludeSemantics: true,
        child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: part.clamp(0, 1), minHeight: 4, color: c.accent, backgroundColor: c.accent.withValues(alpha: .16))),
      ),
    );
  }

  void _mark(Prayer p, bool? v) {
    final log = ref.read(prayerLogProvider);
    ref.read(prayerLogProvider.notifier).set(log.mark(widget.now, p, v == null ? true : (v ? false : null)));
  }

  List<Widget> _others(BuildContext context) {
    final x = extraTimes(widget.settings, widget.now);
    final c = context.colors;
    String span(DateTime a, DateTime b) => '${hm(context, a)} – ${hm(context, b)}';
    Widget row(String key, IconData icon, String name, String value, {Color? color}) => Padding(
      key: Key('extra-$key'),
      padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? c.accent),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: Space.s12,
              children: [Text(name, style: prayerText(16, c.text, weight: FontWeight.w600)), Text(value, style: prayerText(16, c.textMuted))],
            ),
          ),
        ],
      ),
    );
    return [
      const SizedBox(height: Space.s8),
      if (x.ramadan) ...[
        row('sehri', Icons.free_breakfast_outlined, 'Sehri ends', hm(context, x.sehriEnds)),
        row('iftar', Icons.dinner_dining_outlined, 'Iftar', hm(context, x.iftar)),
      ],
      row('tahajjud', Icons.nights_stay_outlined, 'Tahajjud', span(x.lastThird, x.nextFajr)),
      row('ishraq', Icons.wb_sunny_outlined, 'Ishraq and Chasht', span(x.ishraq, x.zawalFrom)),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s4),
        child: Text('Better not to pray', style: prayerText(14, c.textMuted, weight: FontWeight.w600)),
      ),
      row('sunrise', Icons.do_not_disturb_on_outlined, 'Sunrise', span(x.sunriseFrom, x.sunriseTo), color: c.danger),
      row('zawal', Icons.do_not_disturb_on_outlined, 'Midday (zawal)', span(x.zawalFrom, x.zawalTo), color: c.danger),
      row('sunset', Icons.do_not_disturb_on_outlined, 'Sunset', span(x.sunsetFrom, x.sunsetTo), color: c.danger),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s12),
        child: Text("Approximate. That day's Asr may still be prayed at sunset if you missed it.", style: prayerText(14, c.textMuted)),
      ),
    ];
  }
}
