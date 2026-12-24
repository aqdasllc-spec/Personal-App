import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers.dart';
import '../../app/router.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import '../auth/auth_repository.dart';
import '../update/update.dart';
import '../update/update_ui.dart';
import '../security/app_password_page.dart';
import 'appearance_tiles.dart';
import 'backup_tiles.dart';
import 'notifications_tiles.dart';
import '../welcome/welcome_page.dart';
import 'storage_tiles.dart';
import 'rotation.dart';

/// One page of Settings.
enum SettingsPart {
  security('App password', Icons.lock_outline),
  appearance('Appearance', Icons.palette_outlined),
  notifications('Reminders', Icons.notifications_none),
  backup('Backup', Icons.save_alt),
  storage('Storage', Icons.sd_storage_outlined),
  account('Account and sync', Icons.sync),
  updates('App updates', Icons.system_update_alt),
  help('Help', Icons.help_outline);

  const SettingsPart(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Settings: a short list; every row opens its own page.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final cloud = ref.read(authRepositoryProvider).cloudAvailable;
    final updates = ref.watch(updateProvider.select((s) => s.app != null));
    final parts = [
      for (final p in SettingsPart.values)
        if ((p != SettingsPart.account || cloud) && (p != SettingsPart.updates || updates)) p,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.s16, Space.s24, Space.s16, Space.s24),
      children: [
        Text('Settings', style: t.displaySmall),
        const SizedBox(height: Space.s16),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, p) in parts.indexed) ...[
                if (i > 0) Divider(height: 1, indent: 56, color: c.border),
                ListTile(
                  key: Key('settings-${p.name}'),
                  leading: Icon(p.icon, color: c.accent),
                  title: Text(p.label),
                  trailing: Icon(Icons.chevron_right, color: c.textMuted),
                  onTap: () => context.push('${Routes.settings}/${p.name}'),
                ),
              ],
            ],
          ),
        ),
      ],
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
