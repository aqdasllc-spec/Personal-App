import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/appearance.dart';
import '../../app/providers.dart';
import '../../app/router.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../auth/auth_repository.dart';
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
import 'notifications_tiles.dart';
import '../welcome/welcome_page.dart';
import 'storage_tiles.dart';
import '../quran/prayer/my_home.dart';
import '../quran/prayer/occasion.dart';
import 'rotation.dart';

/// One page of Settings.
enum SettingsPart {
  security('App password', Icons.lock_outline),
  appearance('Appearance and language', Icons.palette_outlined),
  notifications('Notifications', Icons.notifications_none),
  backup('Backup', Icons.save_alt),
  storage('Storage', Icons.sd_storage_outlined),
  account('Account and sync', Icons.sync),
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
    final bells = p.alerts.length;

    Widget row(SettingsPart x, String? now, {bool alert = false}) => _part(context, x, now, alert: alert);
    void open(Widget page) => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => page));

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.s16, Space.s24, Space.s16, Space.s24),
          children: [
            Text('Settings', style: t.displaySmall),
            const SizedBox(height: Space.s16),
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
                row(SettingsPart.backup, backup.hasValue ? backupAge(backup.value, DateTime.now()) : null, alert: never),
                if (blocked) row(SettingsPart.notifications, 'Blocked: nothing can remind you', alert: true),
              ],
            ),
            Group(
              children: [
                if (update.update != null) row(SettingsPart.updates, 'Version ${update.update!.version} is ready'),
                LinkRow(
                  key: const Key('settings-more'),
                  icon: Icons.more_horiz,
                  title: 'More',
                  subtitle: 'Storage, updates, help',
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
    final session = ref.watch(sessionProvider).value ?? ref.watch(authRepositoryProvider).current;
    return PrayerScaffold(
      title: 'More',
      children: [
        Group(
          children: [
            _part(context, SettingsPart.storage, store == null ? null : '${store.bookCount} ${store.bookCount == 1 ? 'book' : 'books'} · ${formatBytes(store.bookBytes)}'),
            _part(context, SettingsPart.notifications, notes == null || !notes.supported ? null : (blocked ? 'Blocked: nothing can remind you' : 'Allowed'), alert: blocked),
            if (ref.read(authRepositoryProvider).cloudAvailable) _part(context, SettingsPart.account, session is SignedInSession ? session.email : 'Not signed in'),
            if (update.app != null) _part(context, SettingsPart.updates, update.update != null ? 'Version ${update.update!.version} is ready' : 'Version ${update.app!.version}'),
            _part(context, SettingsPart.help, 'The tour, tips and licences'),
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

/// The four colour schemes as dots: one tap changes the whole app.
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
          for (final p in AppPalette.values)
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
              SettingsPart.account => [_account(context, ref), _sync(context, ref)],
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

  List<Widget> _account(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value ?? ref.watch(authRepositoryProvider).current;
    return [
          ListTile(
            title: Text(switch (session) {
              SignedInSession s => s.email,
              LocalOnlySession _ => 'On this phone only (no account)',
              SignedOutSession _ => 'Signed out',
            }),
            // the button sits under the text so it never squeezes it (large text sizes)
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session is LocalOnlySession
                      ? 'Data stays on this device.'
                      : 'Cloud sync enabled.',
                ),
                if (session is SignedInSession)
                  TextButton(
                    onPressed: () => ref.read(authRepositoryProvider).signOut(),
                    child: const Text('Sign out'),
                  )
                else if (session is LocalOnlySession &&
                    ref.read(authRepositoryProvider).cloudAvailable)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s8),
                    child: FilledButton(
                      key: const Key('settings-sign-in'),
                      onPressed: () =>
                          ref.read(authRepositoryProvider).leaveLocalOnly(),
                      child: const Text('Sign in to sync'),
                    ),
                  ),
              ],
            ),
          ),
        ];
  }

  List<Widget> _sync(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider);
    String when(DateTime? d) => d == null ? 'never' : '${d.toLocal()}'.split('.').first;
    return [
          ListTile(
            title: const Text('Status'),
            // below the title, so a long status (or very large text) never squeezes the row
            subtitle: Align(alignment: AlignmentDirectional.centerStart, child: SyncChip(phase: sync.phase, pending: sync.pending)),
          ),
          ListTile(
            title: const Text('Last successful sync'),
            subtitle: Text(when(sync.lastSync)),
          ),
          if (sync.error != null)
            ListTile(
              title: const Text('Last problem'),
              subtitle: Text(sync.error!),
            ),
          ListTile(
            title: const Text('Sync now'),
            enabled: sync.phase != SyncPhase.localOnly,
            trailing: const Icon(Icons.sync),
            onTap: sync.phase == SyncPhase.localOnly
                ? null
                : () => ref.read(syncControllerProvider.notifier).syncNow(),
          ),
        ];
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
