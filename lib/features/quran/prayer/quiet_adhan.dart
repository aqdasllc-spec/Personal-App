import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../planner/domain/reminders.dart';
import 'prayer_place_page.dart';
import 'prayer_ui.dart';

/// When the adhan only vibrates (android AdhanQuiet.kt).
@immutable
class QuietAdhan {
  const QuietAdhan({this.until = 0, this.follow = true, this.calendar = false, this.mayCalendar = false, this.fajr = true});

  /// Milliseconds since 1970; 0 = not chosen, [always] = until it is turned off.
  final int until;

  /// [follow]: also while the phone is on vibrate, silent or Do Not Disturb. [calendar]: during its events.
  /// [fajr]: Fajr sounds all the same.
  final bool follow, calendar, mayCalendar, fajr;
  static const always = 0x7fffffffffffffff;

  factory QuietAdhan.of(Map<String, dynamic> m) =>
      QuietAdhan(until: m['until'] as int? ?? 0, follow: m['follow'] != false, calendar: m['calendar'] == true, mayCalendar: m['mayCalendar'] == true, fajr: m['fajr'] != false);

  bool isOn(DateTime now) => until > now.millisecondsSinceEpoch;

  QuietAdhan copyWith({int? until, bool? follow, bool? calendar, bool? mayCalendar, bool? fajr}) => QuietAdhan(
    until: until ?? this.until,
    follow: follow ?? this.follow,
    calendar: calendar ?? this.calendar,
    mayCalendar: mayCalendar ?? this.mayCalendar,
    fajr: fajr ?? this.fajr,
  );

  /// "until 4:10 PM", or for a journey "until you turn it off".
  String untilWords(BuildContext context) => until == always ? 'until you turn it off' : 'until ${hm(context, DateTime.fromMillisecondsSinceEpoch(until))}';
}

/// The reminders that will sound, as the phone wants them: [id, time, whether it is Fajr].
String quietAdhanPlan(List<Reminder> ringing) => jsonEncode([
  for (final r in ringing)
    if (!r.payload.endsWith(':test')) [r.id, r.at.millisecondsSinceEpoch, r.payload.endsWith(':fajr')],
]);

abstract class QuietAdhanPort {
  bool get available;
  Future<QuietAdhan> state();
  Future<QuietAdhan> configure(QuietAdhan s);
  Future<void> plan(String reminders);

  /// Asks for the calendar.
  Future<void> askCalendar();

  /// Offers the button for the phone's quick settings. False: this phone cannot be asked.
  Future<bool> addTile();
}

class AndroidQuietAdhan implements QuietAdhanPort {
  static const _ch = MethodChannel('auraaq/quiet');
  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  @override
  Future<QuietAdhan> state() async => QuietAdhan.of(await _ch.invokeMapMethod<String, dynamic>('state') ?? const {});
  @override
  Future<QuietAdhan> configure(QuietAdhan s) async =>
      QuietAdhan.of(await _ch.invokeMapMethod<String, dynamic>('configure', {'until': s.until, 'follow': s.follow, 'calendar': s.calendar, 'fajr': s.fajr}) ?? const {});
  @override
  Future<void> plan(String reminders) => _ch.invokeMethod<void>('plan', reminders);
  @override
  Future<void> askCalendar() => _ch.invokeMethod<void>('askCalendar');
  @override
  Future<bool> addTile() async => await _ch.invokeMethod<bool>('addTile') ?? false;
}

final quietAdhanPortProvider = Provider<QuietAdhanPort>((_) => AndroidQuietAdhan());

final quietAdhanProvider = FutureProvider.autoDispose<QuietAdhan>((ref) async {
  final port = ref.watch(quietAdhanPortProvider);
  return port.available ? port.state() : const QuietAdhan();
});

class QuietAdhanPage extends ConsumerStatefulWidget {
  const QuietAdhanPage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<QuietAdhanPage> createState() => _QuietAdhanPageState();
}

class _QuietAdhanPageState extends ConsumerState<QuietAdhanPage> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // the tile, the message's button and the calendar permission all change it outside the app
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(quietAdhanProvider);
  }

  QuietAdhanPort get _port => ref.read(quietAdhanPortProvider);

  Future<void> _set(QuietAdhan s) async {
    await _port.configure(s);
    if (mounted) ref.invalidate(quietAdhanProvider);
  }

  Future<void> _tile() async {
    final ok = await _port.addTile();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pull down your quick settings, tap edit, and drag in "Quiet adhan".')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(quietAdhanProvider).value ?? const QuietAdhan();
    final now = (widget.now ?? DateTime.now)(), on = s.isOn(now);
    final c = context.colors, t = Theme.of(context).textTheme;
    int after(int hours) => now.add(Duration(hours: hours)).millisecondsSinceEpoch;
    return PrayerScaffold(
      title: 'Quiet adhan',
      listKey: const Key('quiet-page'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.s4, 0, Space.s4, Space.s16),
          child: Text('In a meeting or on a journey, your phone vibrates and shows the prayer instead of sounding.', style: t.bodyMedium?.copyWith(color: c.textMuted)),
        ),
        Group(
          title: 'Now',
          children: [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: on
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Only vibrates ${s.untilWords(context)}', key: const Key('quiet-until'), style: t.titleSmall?.copyWith(fontSize: 15)),
                        const SizedBox(height: Space.s12),
                        FilledButton.tonal(key: const Key('quiet-sound'), onPressed: () => _set(s.copyWith(until: 0)), child: const Text('Sound again')),
                      ],
                    )
                  : Wrap(
                      spacing: Space.s8,
                      runSpacing: Space.s8,
                      children: [
                        for (final h in const [1, 2, 4])
                          ActionChip(key: Key('quiet-$h'), label: Text(h == 1 ? '1 hour' : '$h hours'), onPressed: () => _set(s.copyWith(until: after(h)))),
                        ActionChip(key: const Key('quiet-travel'), label: const Text('Travelling, until I turn it off'), onPressed: () => _set(s.copyWith(until: QuietAdhan.always))),
                      ],
                    ),
            ),
            if (on && s.until == QuietAdhan.always)
              LinkRow(
                key: const Key('quiet-place'),
                icon: Icons.place_outlined,
                title: 'Far from home?',
                subtitle: 'Set your place, so the prayer times are right',
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrayerPlacePage())),
              ),
          ],
        ),
        Group(
          title: 'By itself',
          children: [
            SwitchRow(switchKey: const Key('quiet-follow'), title: 'When my phone is quiet', subtitle: 'On vibrate, silent or Do Not Disturb', value: s.follow, onChanged: (v) => _set(s.copyWith(follow: v))),
            SwitchRow(
              switchKey: const Key('quiet-calendar'),
              title: 'During calendar events',
              subtitle: 'Read on your phone only',
              value: s.calendar,
              onChanged: (v) async {
                await _set(s.copyWith(calendar: v));
                if (v && !s.mayCalendar) await _port.askCalendar();
              },
              details: s.calendar && !s.mayCalendar
                  ? Column(
                      key: const Key('quiet-calendar-refused'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your phone must let Auraaq read your calendar for this.', style: t.bodyMedium?.copyWith(color: c.danger)),
                        const SizedBox(height: Space.s8),
                        FilledButton.tonal(key: const Key('quiet-calendar-allow'), onPressed: _port.askCalendar, child: const Text('Allow it')),
                      ],
                    )
                  : null,
            ),
            SwitchRow(switchKey: const Key('quiet-fajr'), title: 'Fajr still sounds', subtitle: 'So a quiet phone at night does not cost you Fajr', value: s.fajr, onChanged: (v) => _set(s.copyWith(fajr: v))),
          ],
        ),
        Text('During calls and online meetings it always only vibrates.', style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted)),
        const SizedBox(height: Space.s8),
        Center(child: TextButton(key: const Key('quiet-tile'), onPressed: _tile, child: const Text('Add a button to quick settings'))),
      ],
    );
  }
}
