import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import 'battery.dart';
import 'prayer_ui.dart';

/// The always-on screen as the phone has it (android AlwaysOn.kt).
@immutable
class AlwaysOnState {
  const AlwaysOnState({this.enabled = false, this.allowed = true, this.charging = false, this.night = true, this.weather = true, this.last, this.lastAt});

  /// [allowed]: "Appear on top" is given. [charging]: only then. [night]: off from 11 PM until near Fajr.
  final bool enabled, allowed, charging, night, weather;

  /// What became of it the last time the screen went off ("shown", or why it did not come), and when.
  final String? last;
  final DateTime? lastAt;

  /// [last] in words.
  String? get lastWords => switch (last) {
    'shown' => 'It came.',
    'night' => 'It did not come: "Off at night" is on.',
    'battery' => 'It did not come: the battery was at 15% or less.',
    'unplugged' => 'It did not come: "Only while charging" is on, and the phone was not charging.',
    'call' => 'It did not come: there was a call.',
    'used' => 'It did not come: you took the phone up again.',
    'waiting' => 'It did not come: the phone was in use again, or stopped Auraaq.',
    'unlocked' => 'It did not come: the phone had not locked after 40 seconds. In the phone’s settings, Lock screen, Secure lock settings, choose to lock at once.',
    'refused' => 'It did not come: the phone did not let the page open. Turn "Appear on top" off and on again for Auraaq.',
    _ => null,
  };

  factory AlwaysOnState.of(Map<String, dynamic> m) => AlwaysOnState(
    enabled: m['enabled'] == true,
    allowed: m['allowed'] != false,
    charging: m['charging'] == true,
    night: m['night'] != false,
    weather: m['weather'] != false,
    last: m['last'] as String?,
    lastAt: (m['lastAt'] as int? ?? 0) == 0 ? null : DateTime.fromMillisecondsSinceEpoch(m['lastAt'] as int),
  );

  AlwaysOnState copyWith({bool? enabled, bool? charging, bool? night, bool? weather}) =>
      AlwaysOnState(enabled: enabled ?? this.enabled, allowed: allowed, charging: charging ?? this.charging, night: night ?? this.night, weather: weather ?? this.weather, last: last, lastAt: lastAt);
}

abstract class AlwaysOnPort {
  bool get available;
  Future<AlwaysOnState> state();
  Future<AlwaysOnState> configure(AlwaysOnState s);

  /// Opens the phone's "Appear on top" setting for Auraaq.
  Future<bool> allow();

  /// Shows it now.
  Future<void> tryIt();
}

class AndroidAlwaysOn implements AlwaysOnPort {
  static const _ch = MethodChannel('auraaq/always');
  @override
  bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  @override
  Future<AlwaysOnState> state() async => AlwaysOnState.of(await _ch.invokeMapMethod<String, dynamic>('state') ?? const {});
  @override
  Future<AlwaysOnState> configure(AlwaysOnState s) async =>
      AlwaysOnState.of(await _ch.invokeMapMethod<String, dynamic>('configure', {'enabled': s.enabled, 'charging': s.charging, 'night': s.night, 'weather': s.weather}) ?? const {});
  @override
  Future<bool> allow() async => await _ch.invokeMethod<bool>('allow') ?? false;
  @override
  Future<void> tryIt() => _ch.invokeMethod<void>('try');
}

final alwaysOnPortProvider = Provider<AlwaysOnPort>((_) => AndroidAlwaysOn());

/// Read again whenever it is looked at: the permission is given and taken in the phone's settings.
final alwaysOnProvider = FutureProvider.autoDispose<AlwaysOnState>((ref) async {
  final port = ref.watch(alwaysOnPortProvider);
  return port.available ? port.state() : const AlwaysOnState();
});

class AlwaysOnPage extends ConsumerStatefulWidget {
  const AlwaysOnPage({super.key});
  @override
  ConsumerState<AlwaysOnPage> createState() => _AlwaysOnPageState();
}

class _AlwaysOnPageState extends ConsumerState<AlwaysOnPage> with WidgetsBindingObserver {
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(alwaysOnProvider);
      ref.invalidate(batteryUnrestrictedProvider);
    }
  }

  Future<void> _set(AlwaysOnState s) async {
    final got = await ref.read(alwaysOnPortProvider).configure(s);
    if (!mounted) return;
    ref.invalidate(alwaysOnProvider);
    if (got.enabled && !got.allowed) await _allow();
  }

  Future<void> _allow() async {
    final ok = await ref.read(alwaysOnPortProvider).allow();
    if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Open the phone’s settings, Apps, Auraaq, and turn on "Appear on top".')));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(alwaysOnProvider).value ?? const AlwaysOnState();
    final c = context.colors, t = Theme.of(context).textTheme;
    final held = ref.watch(batteryUnrestrictedProvider).value == false;
    final last = s.lastWords, at = s.lastAt;
    return PrayerScaffold(
      title: 'Always-on screen',
      listKey: const Key('always-on-page'),
      children: [
        Group(
          children: [
            SwitchRow(
              switchKey: const Key('always-on'),
              title: 'Show when the screen is off',
              subtitle: 'Time, date, weather and your prayer',
              value: s.enabled,
              onChanged: (v) => _set(s.copyWith(enabled: v)),
              details: s.allowed
                  ? null
                  : Column(
                      key: const Key('always-on-refused'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Your phone must let Auraaq "Appear on top" for this.', style: t.bodyMedium?.copyWith(color: c.danger)),
                        const SizedBox(height: Space.s8),
                        FilledButton.tonal(key: const Key('always-on-allow'), onPressed: _allow, child: const Text('Allow it')),
                      ],
                    ),
            ),
            if (s.enabled) ...[
              SwitchRow(switchKey: const Key('always-on-night'), title: 'Off at night', subtitle: 'From 11 PM until half an hour before Fajr', value: s.night, onChanged: (v) => _set(s.copyWith(night: v))),
              SwitchRow(switchKey: const Key('always-on-charging'), title: 'Only while charging', value: s.charging, onChanged: (v) => _set(s.copyWith(charging: v))),
              SwitchRow(switchKey: const Key('always-on-weather'), title: 'Weather', subtitle: 'From MET Norway, which is told your place only to about 10 km', value: s.weather, onChanged: (v) => _set(s.copyWith(weather: v))),
            ],
          ],
        ),
        if (s.enabled && s.allowed)
          Group(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(last == null || at == null ? 'Now lock your phone' : 'Last time you locked your phone, ${hm(context, at)}', style: t.titleSmall),
                    const SizedBox(height: Space.s4),
                    Text(last ?? 'Afterwards this page says if it came, or why not.', key: const Key('always-on-last'), style: t.bodyMedium?.copyWith(color: last == null || s.last == 'shown' ? c.textMuted : c.danger)),
                    if (held) ...[
                      const SizedBox(height: Space.s12),
                      Text('Your phone may stop Auraaq to save battery. Then this screen does not come.', style: t.bodyMedium?.copyWith(color: c.danger)),
                      const SizedBox(height: Space.s8),
                      FilledButton.tonal(key: const Key('always-on-battery'), onPressed: () => ref.read(batteryPortProvider).askUnrestricted(), child: const Text('Let it run')),
                    ],
                  ],
                ),
              ),
            ],
          ),
        Center(child: TextButton(key: const Key('always-on-try'), onPressed: () => ref.read(alwaysOnPortProvider).tryIt(), child: const Text('See it now'))),
        const SizedBox(height: Space.s8),
        Text(
          'It comes a moment after the phone locks. Touch the fingerprint sign to open the phone, or tap twice. It uses some battery, and stops at 15%.\n\nTurn off the phone’s own Always On Display, so the two do not mix.',
          style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted),
        ),
      ],
    );
  }
}
