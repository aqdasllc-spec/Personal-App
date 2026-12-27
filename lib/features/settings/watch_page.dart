import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design_system/tokens.dart';
import '../planner/application/planner_controller.dart';
import '../planner/domain/reminders.dart';
import '../quran/prayer/prayer_providers.dart';
import '../quran/prayer/prayer_ui.dart';
import 'watch.dart';

/// Auraaq's messages on any watch: finds the watch's app, opens it, says where the switch is, and tries it.
class WatchPage extends ConsumerStatefulWidget {
  const WatchPage({super.key});
  @override
  ConsumerState<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends ConsumerState<WatchPage> {
  WatchApp? _chosen;
  bool? _sent;

  Future<void> _test() async {
    final sched = ref.read(reminderSchedulerProvider);
    await sched.requestPermission();
    final ok = await sched.testPrayerAlarm(
      Reminder(id: prayerNotificationIds + 0xfff0, at: DateTime.now().add(const Duration(seconds: 10)), title: 'Auraaq is on your watch', body: 'Your prayer messages will come here too.', payload: 'test'),
    );
    if (!mounted) return;
    ref.invalidate(reminderDiagnosticsProvider);
    setState(() => _sent = ok);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors;
    final found = ref.watch(myWatchAppsProvider);
    final apps = found.value ?? const <WatchApp>[];
    final app = _chosen ?? apps.firstOrNull ?? otherWatch;
    final notes = ref.watch(reminderDiagnosticsProvider).value;
    final blocked = notes != null && notes.supported && !notes.permissionGranted;
    final s = ref.watch(prayerSettingsProvider);
    final small = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);

    Widget step(int n, Widget child) => Padding(
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 13, backgroundColor: c.accentSoft, foregroundColor: c.accent, child: Text('$n', textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
          const SizedBox(width: Space.s12),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: child)),
        ],
      ),
    );

    return PrayerScaffold(
      title: 'My watch',
      listKey: const Key('watch-page'),
      children: [
        Text('Auraaq sends its messages to your phone, and your watch’s own app passes them on to the watch.', style: small),
        const SizedBox(height: Space.s16),
        if (apps.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s16),
            child: Wrap(
              spacing: Space.s8,
              runSpacing: Space.s8,
              children: [
                for (final a in apps) ChoiceChip(key: Key('watch-${a.package}'), label: Text(a.name), selected: a == app, onSelected: (_) => setState(() => _chosen = a)),
              ],
            ),
          ),
        Group(
          title: app == otherWatch ? 'Your watch’s app' : app.name,
          children: [
            if (found.hasValue && apps.isEmpty)
              Padding(
                key: const Key('watch-none'),
                padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s12),
                child: Text('I did not find an app I know for a watch on this phone. With any other one it goes like this:', style: small),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: Space.s8),
                for (final (i, x) in app.steps.indexed) step(i + 1, Text(x)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (app != otherWatch) ...[
                    FilledButton(
                      key: const Key('watch-open'),
                      onPressed: () async {
                        final ok = await ref.read(watchPortProvider).open(app.package);
                        if (!ok && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('${app.name} could not be opened. Open it from your phone’s apps.')));
                      },
                      child: Text('Open ${app.name}'),
                    ),
                    const SizedBox(height: Space.s8),
                  ],
                  Text('Auraaq is not in the list? Send a test message below, then look again: some apps list only those that have sent one.', style: small),
                ],
              ),
            ),
          ],
        ),
        Group(
          title: 'Try it',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s16, Space.s12, Space.s16, Space.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Tap, then lock your phone at once. After about ten seconds your watch should tell you. Many watches stay quiet while you use the phone.'),
                  const SizedBox(height: Space.s12),
                  OutlinedButton.icon(key: const Key('watch-test'), onPressed: _test, icon: const Icon(Icons.watch_outlined), label: const Text('Send a test')),
                  if (_sent != null || blocked) ...[
                    const SizedBox(height: Space.s8),
                    Text(
                      blocked ? 'Your phone blocks Auraaq’s messages. Allow them in the phone’s settings, Apps, Auraaq, Notifications.' : (_sent! ? 'On its way. Lock your phone now.' : 'It could not be sent.'),
                      key: const Key('watch-said'),
                      style: small?.copyWith(color: blocked || _sent == false ? c.danger : c.ok),
                    ),
                  ],
                  if (app.note != null) ...[const SizedBox(height: Space.s8), Text(app.note!, style: small)],
                ],
              ),
            ),
          ],
        ),
        Group(
          children: [
            SwitchRow(
              switchKey: const Key('watch-adhan'),
              title: 'Adhan on the watch',
              subtitle: 'The adhan’s sound rings on the phone like an alarm, and many watches do not get alarms. This adds a silent message for the watch.',
              value: s.watch,
              onChanged: (v) => ref.read(prayerSettingsProvider.notifier).set(ref.read(prayerSettingsProvider).copyWith(watch: v)),
            ),
          ],
        ),
      ],
    );
  }
}
