import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/appearance.dart';
import '../../app/calm.dart';
import '../../app/providers.dart';
import '../../app/router.dart';
import '../../design_system/tokens.dart';
import '../backup/auto_backup.dart' show autoBackupProvider;
import '../backup/backup_controller.dart' show lastBackupProvider;
import '../library/domain_format.dart' show formatBytes;
import '../planner/application/planner_controller.dart' show reminderDiagnosticsProvider;
import '../quran/prayer/masjid_quiet.dart';
import '../quran/prayer/masjid_quiet_page.dart';
import '../quran/prayer/prayer_place_page.dart';
import '../quran/prayer/prayer_providers.dart';
import '../quran/prayer/prayer_reminders_page.dart';
import '../quran/prayer/prayer_ui.dart';
import '../update/update.dart';
import '../update/update_ui.dart';
import '../security/app_password_page.dart';
import 'appearance_tiles.dart';
import 'backup_tiles.dart';
import 'calm_settings.dart';
import 'notifications_tiles.dart';
import '../welcome/welcome_page.dart';
import 'storage_tiles.dart';
import '../quran/prayer/my_home.dart';
import '../quran/prayer/occasion.dart';
import 'rotation.dart';
import 'privacy_page.dart';
import 'watch.dart';
import 'watch_page.dart';

/// One page of Settings.
enum SettingsPart {
  security('App password', Icons.lock_outline),
  appearance('Appearance and language', Icons.palette_outlined),
  notifications('Notifications', Icons.notifications_none),
  backup('Backup', Icons.save_alt),
  storage('Storage', Icons.sd_storage_outlined),
  updates('App updates', Icons.system_update_alt),
  help('Help', Icons.help_outline);

  const SettingsPart(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Settings: what is set now, at a glance; every row opens its own page.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final update = ref.watch(updateProvider);
    final a = ref.watch(appearanceProvider), lock = ref.watch(appLockProvider);
    final p = ref.watch(prayerSettingsProvider), quiet = ref.watch(masjidQuietProvider);
    final notes = ref.watch(reminderDiagnosticsProvider).value;
    final blocked = notes != null && notes.supported && !notes.permissionGranted;
    final backup = ref.watch(lastBackupProvider), never = backup.hasValue && backup.value == null;
    final bells = p.alerts.length, calm = ref.watch(calmProvider);

    if (calm) {
      return CalmSettings(
        rows: [
          CalmRow(key: const Key('settings-prayer'), title: 'Prayer reminders', value: !p.hasLocation ? 'Set your place' : (bells == 0 ? 'Off' : (bells == 5 ? 'Every adhan' : '$bells of 5')), onTap: () => _push(context, p.hasLocation ? const PrayerRemindersPage() : const PrayerPlacePage())),
          if (ref.watch(masjidPortProvider).available)
            CalmRow(key: const Key('settings-masjid'), title: 'Quiet at the masjid', value: !quiet.enabled ? 'Off' : (quiet.allowed ? 'On' : 'Needs permission'), alert: quiet.enabled && !quiet.allowed, onTap: () => _push(context, const MasjidQuietPage())),
          CalmRow(key: const Key('settings-place'), title: 'Place', value: p.place.isEmpty ? (p.hasLocation ? 'Set' : 'Not set') : p.place, onTap: () => _push(context, const PrayerPlacePage())),
          CalmRow(key: const Key('settings-appearance'), title: 'Look and language', onTap: () => context.push('${Routes.settings}/${SettingsPart.appearance.name}')),
          CalmRow(key: const Key('settings-safety'), title: 'Lock and backup', value: never ? 'No backup yet' : (lock.enabled ? 'Locked' : ''), alert: never || ref.watch(autoBackupProvider).problem != null, onTap: () => _push(context, const SettingsSafetyPage())),
          if (blocked) CalmRow(key: const Key('settings-notifications'), title: 'Notifications', value: 'Blocked', alert: true, onTap: () => context.push('${Routes.settings}/${SettingsPart.notifications.name}')),
          if (update.update != null) CalmRow(key: const Key('settings-updates'), title: 'Update', value: 'Version ${update.update!.version}', onTap: () => context.push('${Routes.settings}/${SettingsPart.updates.name}')),
          CalmRow(key: const Key('settings-more'), title: 'More', onTap: () => _push(context, const SettingsMorePage())),
        ],
      );
    }

    Widget row(SettingsPart x, String? now, {bool alert = false}) => _part(context, x, now, alert: alert);
    void open(Widget page) => _push(context, page);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.s16, Space.s24, Space.s16, Space.s24),
          children: [
            Text('Settings', style: t.displaySmall),
            const SizedBox(height: Space.s16),
            const Group(children: [CalmSwitch()]),
            Group(
              children: [
                const _Colours(),
                row(SettingsPart.appearance, '${a.palette.label} · ${switch (a.mode) { ThemeMode.system => 'light or dark as the phone', ThemeMode.light => 'light', ThemeMode.dark => 'dark' }}'),
              ],
            ),
            Group(
              title: 'Prayer',
              children: [
                LinkRow(
                  key: const Key('settings-prayer'),
                  icon: Icons.mosque_outlined,
                  title: 'Prayer reminders',
                  subtitle: !p.hasLocation
                      ? 'Set your place first'
                      : (bells == 0 && !p.iqamahOn
                            ? 'Off'
                            : [if (bells > 0) bells == 5 ? 'At every adhan' : 'At $bells of 5 adhans', if (p.iqamahOn) '${p.iqamahBefore} min before iqamah'].join(' · ')),
                  onTap: () => open(p.hasLocation ? const PrayerRemindersPage() : const PrayerPlacePage()),
                ),
                if (p.hasLocation) ...[
                  const _ShortAlerts(),
                ],
                if (ref.watch(masjidPortProvider).available)
                  LinkRow(
                    key: const Key('settings-masjid'),
                    icon: Icons.volume_off_outlined,
                    title: 'Quiet at the masjid',
                    subtitle: !quiet.enabled ? 'Off' : (quiet.allowed ? 'On · ${quiet.silent ? 'silent' : 'vibrate'}' : 'Needs your permission'),
                    alert: quiet.enabled && !quiet.allowed,
                    onTap: () => open(const MasjidQuietPage()),
                  ),
                if (p.hasLocation)
                  LinkRow(
                    key: const Key('settings-place'),
                    icon: Icons.place_outlined,
                    title: 'Place and method',
                    subtitle: [if (p.place.isNotEmpty) p.place, p.method.short, 'Asr ${p.hanafi ? 'Hanafi' : 'other schools'}'].join(' · '),
                    onTap: () => open(const PrayerPlacePage()),
                  ),
                LinkRow(
                  key: const Key('settings-home'),
                  icon: Icons.home_outlined,
                  title: 'My home',
                  subtitle: ref.watch(homePlaceProvider) == null ? 'Not marked yet' : 'Marked · tap to change',
                  onTap: () => open(const MyHomePage()),
                ),
              ],
            ),
            Group(
              title: 'Safety',
              children: [
                row(SettingsPart.security, lock.hasPassword ? (lock.enabled ? 'On' : 'Set, but turned off') : (lock.enabled ? 'Opens with your phone’s lock' : 'Off')),
                row(SettingsPart.backup, backup.hasValue ? backupAge(backup.value, DateTime.now()) : null, alert: never || ref.watch(autoBackupProvider).problem != null),
                if (blocked) row(SettingsPart.notifications, 'Blocked: nothing can remind you', alert: true),
              ],
            ),
            Group(
              children: [
                if (update.update != null) row(SettingsPart.updates, 'Version ${update.update!.version} is ready'),
                LinkRow(
                  key: const Key('settings-watch'),
                  icon: Icons.watch_outlined,
                  title: 'My watch',
                  subtitle: switch (ref.watch(myWatchAppsProvider).value?.firstOrNull) { final a? => 'Messages on it, with ${a.name}', _ => 'Get the messages on it' },
                  onTap: () => open(const WatchPage()),
                ),
                LinkRow(
                  key: const Key('settings-more'),
                  icon: Icons.more_horiz,
                  title: 'More',
                  subtitle: 'Planner, storage, updates, help',
                  onTap: () => open(const SettingsMorePage()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void _push(BuildContext context, Widget page) => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => page));

Widget _part(BuildContext context, SettingsPart x, String? now, {bool alert = false}) => LinkRow(
  key: Key('settings-${x.name}'),
  icon: x.icon,
  title: x.label,
  subtitle: now,
  alert: alert,
  onTap: () => context.push('${Routes.settings}/${x.name}'),
);

/// What is seldom needed.
class SettingsMorePage extends ConsumerWidget {
  const SettingsMorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storageReportProvider).value, update = ref.watch(updateProvider);
    final notes = ref.watch(reminderDiagnosticsProvider).value;
    final blocked = notes != null && notes.supported && !notes.permissionGranted;
    return PrayerScaffold(
      title: 'More',
      children: [
        if (ref.watch(calmProvider))
          Group(
            children: [
              if (ref.watch(prayerSettingsProvider).hasLocation) const _ShortAlerts(),
              LinkRow(key: const Key('settings-home'), icon: Icons.home_outlined, title: 'My home', subtitle: ref.watch(homePlaceProvider) == null ? 'Not marked yet' : 'Marked', onTap: () => _push(context, const MyHomePage())),
              LinkRow(key: const Key('settings-watch'), icon: Icons.watch_outlined, title: 'My watch', subtitle: ref.watch(myWatchAppsProvider).value?.firstOrNull?.name, onTap: () => _push(context, const WatchPage())),
            ],
          ),
        Group(
          children: [
            LinkRow(
              key: const Key('settings-planner'),
              icon: Icons.checklist,
              title: 'Planner',
              subtitle: 'Tasks, events and their reminders',
              onTap: () {
                final router = GoRouter.of(context);
                Navigator.of(context).pop();
                router.go(Routes.planner);
              },
            ),
            _part(context, SettingsPart.storage, store == null ? null : '${store.bookCount} ${store.bookCount == 1 ? 'book' : 'books'} · ${formatBytes(store.bookBytes)}'),
            _part(context, SettingsPart.notifications, notes == null || !notes.supported ? null : (blocked ? 'Blocked: nothing can remind you' : 'Allowed'), alert: blocked),
            if (update.app != null) _part(context, SettingsPart.updates, update.update != null ? 'Version ${update.update!.version} is ready' : 'Version ${update.app!.version}'),
            _part(context, SettingsPart.help, 'The tour, tips and licences'),
            LinkRow(
              key: const Key('settings-privacy'),
              icon: Icons.shield_outlined,
              title: 'Privacy',
              subtitle: 'What stays on your phone, and what does not',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrivacyPage())),
            ),
          ],
        ),
      ],
    );
  }
}

/// The calm look's "Lock and backup".
class SettingsSafetyPage extends ConsumerWidget {
  const SettingsSafetyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider), backup = ref.watch(lastBackupProvider);
    return PrayerScaffold(
      title: 'Lock and backup',
      children: [
        Group(
          children: [
            _part(context, SettingsPart.security, lock.enabled ? 'On' : 'Off'),
            _part(context, SettingsPart.backup, backup.hasValue ? backupAge(backup.value, DateTime.now()) : null, alert: (backup.hasValue && backup.value == null) || ref.watch(autoBackupProvider).problem != null),
          ],
        ),
      ],
    );
  }
}

/// In safar and In meeting side by side; what is on is said below.
class _ShortAlerts extends ConsumerWidget {
  const _ShortAlerts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = ref.watch(occasionProvider), n = ref.read(occasionProvider.notifier), meeting = o.meeting(DateTime.now());
    final c = context.colors, t = Theme.of(context).textTheme, small = t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s8, Space.s16, Space.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CellRow<String>(
            cells: const [('settings-safar', 'safar', 'In safar'), ('settings-meeting', 'meeting', 'In meeting')],
            chosen: {if (o.safar) 'safar', if (meeting) 'meeting'},
            onTap: (x) => x == 'safar' ? n.safar(!o.safar) : n.meeting(!meeting),
          ),
          const SizedBox(height: Space.s8),
          Text(
            [
              if (o.safar) 'Until you are back home; it asks you then.',
              if (meeting) 'Only short alerts until ${hm(context, o.meetingUntil!)}.',
              if (!o.safar && !meeting) 'For a while: only a short sound at each adhan.',
            ].join('\n'),
            style: small,
          ),
          if (o.safar && ref.watch(safarAllowedProvider) == false) ...[
            const SizedBox(height: Space.s8),
            Text('So the prayer times follow you and it knows when you are home, set Location to "Allow all the time".', key: const Key('safar-refused'), style: small?.copyWith(color: c.danger)),
            Align(alignment: AlignmentDirectional.centerStart, child: TextButton(key: const Key('safar-allow'), onPressed: () => ref.read(safarPortProvider).allow(), child: const Text('Allow it'))),
          ],
        ],
      ),
    );
  }
}

/// The two colour schemes as dots: one tap changes the whole app.
class _Colours extends ConsumerWidget {
  const _Colours();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, a = ref.watch(appearanceProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s12, horizontal: Space.s8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final p in AppPalette.choices)
            Semantics(
              button: true,
              selected: p == a.palette,
              label: '${p.label} colours',
              excludeSemantics: true,
              child: InkResponse(
                key: Key('colour-${p.name}'),
                radius: 30,
                onTap: () => ref.read(appearanceProvider.notifier).set(palette: p),
                child: Container(
                  width: 52,
                  height: 52,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p == a.palette ? c.accent : Colors.transparent, width: 2.5)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [p.deep.top, p.deep.top, p.deep.gold], stops: const [0, .62, .62]),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SettingsPartPage extends ConsumerWidget {
  const SettingsPartPage(this.part, {super.key});
  final SettingsPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mobile = defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
    return Scaffold(
      appBar: AppBar(title: Text(part.label)),
      body: SafeArea(
        child: ListView(
          key: const Key('settings-part'),
          padding: const EdgeInsets.all(Space.s16),
          children: [
            for (final group in switch (part) {
              SettingsPart.security => const [[AppPasswordTiles()]],
              SettingsPart.appearance => [
                const [AppearanceTiles()],
                if (mobile) _display(context, ref),
              ],
              SettingsPart.notifications => const [[NotificationsTiles()]],
              SettingsPart.backup => const [[BackupTiles()]],
              SettingsPart.storage => const [[StorageTiles()]],
              SettingsPart.updates => const [[UpdateTiles()]],
              SettingsPart.help => const [[HelpTiles()]],
            })
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s16),
                child: Card(child: Column(children: group)),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _display(BuildContext context, WidgetRef ref) {
    final rotation = ref.watch(rotationProvider);
    return [
            Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Screen rotation',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: Space.s4),
                  Text(
                    'Portrait only keeps the app upright even when you turn the phone.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: Space.s12),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<RotationMode>(
                      key: const Key('rotation'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: RotationMode.auto,
                          label: Text('Auto'),
                        ),
                        ButtonSegment(
                          value: RotationMode.portrait,
                          label: Text('Portrait'),
                        ),
                      ],
                      selected: {rotation},
                      onSelectionChanged: (s) =>
                          ref.read(rotationProvider.notifier).set(s.first),
                    ),
                  ),
                ],
              ),
            ),
];
  }
}
