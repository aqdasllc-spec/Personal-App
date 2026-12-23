import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design_system/tokens.dart';
import '../planner/presentation/format.dart' show monthLong;
import '../quran/application/quran_downloads.dart' show onMobileDataProvider;
import 'update.dart';

/// On Home, only when a newer version is out.
class UpdateLine extends ConsumerWidget {
  const UpdateLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(updateProvider);
    if (!s.onHome) return const SizedBox.shrink();
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final u = s.update!;
    final (title, sub) = switch (s.phase) {
      UpdatePhase.downloading => ('Downloading the update', '${(s.fraction * 100).round()}% of ${u.sizeLabel}'),
      UpdatePhase.ready => ('Update ready to install', 'Version ${u.version}'),
      _ => ('Update available', 'Version ${u.version} · ${u.sizeLabel}'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: Material(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('home-update'),
          onTap: () => showUpdateSheet(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.s16, vertical: Space.s12),
                child: Row(
                  children: [
                    Icon(Icons.system_update_outlined, color: c.accent),
                    const SizedBox(width: Space.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: t.titleSmall),
                          Text(sub, style: t.bodySmall?.copyWith(color: c.textMuted)),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: c.accent),
                  ],
                ),
              ),
              if (s.phase == UpdatePhase.downloading) LinearProgressIndicator(value: s.fraction),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showUpdateSheet(BuildContext context) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, builder: (_) => const _UpdateSheet());

class _UpdateSheet extends ConsumerWidget {
  const _UpdateSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(updateProvider);
    final ctl = ref.read(updateProvider.notifier);
    final u = s.update;
    if (u == null) return const SizedBox(height: 80);
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    final muted = t.bodyMedium?.copyWith(color: c.textMuted);
    return SingleChildScrollView(
      key: const Key('update-sheet'),
      padding: const EdgeInsets.fromLTRB(Space.s24, 0, Space.s24, Space.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Version ${u.version}', style: t.headlineSmall),
          Text('You have ${s.app?.version} · Download ${u.sizeLabel}', style: muted),
          const SizedBox(height: Space.s16),
          Text('What’s new', style: t.titleSmall),
          const SizedBox(height: Space.s4),
          Text(u.notes.isEmpty ? 'Improvements and fixes.' : plainNotes(u.notes), style: t.bodyMedium),
          const SizedBox(height: Space.s16),
          Text('Your books, papers and settings stay on the phone.', style: muted),
          if (s.phase == UpdatePhase.idle) const _MobileDataNote(),
          if (s.message != null) ...[
            const SizedBox(height: Space.s12),
            Text(s.message!, key: const Key('update-message'), style: t.bodyMedium?.copyWith(color: c.danger)),
          ],
          const SizedBox(height: Space.s16),
          if (s.phase == UpdatePhase.downloading) ...[
            LinearProgressIndicator(value: s.fraction, semanticsLabel: 'Download'),
            const SizedBox(height: Space.s8),
            Text('${(s.fraction * 100).round()}%', style: muted),
            OutlinedButton(key: const Key('update-cancel'), onPressed: ctl.cancel, child: const Text('Stop download')),
          ] else if (s.phase == UpdatePhase.ready)
            FilledButton(key: const Key('update-install'), onPressed: ctl.install, child: const Text('Install'))
          else ...[
            FilledButton(key: const Key('update-download'), onPressed: ctl.download, child: const Text('Download and install')),
            const SizedBox(height: Space.s8),
            TextButton(
              key: const Key('update-later'),
              onPressed: () {
                ctl.later();
                Navigator.pop(context);
              },
              child: const Text('Later'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Release notes are written in Markdown: show bullets and drop the marks.
String plainNotes(String s) => s
    .replaceAll('\r', '')
    .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
    .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '•  ')
    .replaceAll('**', '');

class _MobileDataNote extends ConsumerWidget {
  const _MobileDataNote();
  @override
  Widget build(BuildContext context, WidgetRef ref) => FutureBuilder<bool>(
    future: ref.read(onMobileDataProvider)(),
    builder: (context, s) => s.data == true
        ? Padding(
            padding: const EdgeInsets.only(top: Space.s8),
            child: Text('You are on mobile data.', style: Theme.of(context).textTheme.titleSmall),
          )
        : const SizedBox.shrink(),
  );
}

/// Settings → App updates.
class UpdateTiles extends ConsumerWidget {
  const UpdateTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(updateProvider);
    final ctl = ref.read(updateProvider.notifier);
    final d = s.lastCheck;
    final u = s.update;
    return Column(
      children: [
        ListTile(
          key: const Key('update-check'),
          title: Text(u == null ? 'Check for updates' : 'Update available: version ${u.version}'),
          subtitle: Text(
            s.phase == UpdatePhase.checking
                ? 'Checking…'
                : s.message ?? 'You have version ${s.app?.version}${d == null ? '' : ' · Checked ${d.day} ${monthLong(d.month)}'}',
          ),
          trailing: Icon(u == null ? Icons.refresh : Icons.chevron_right),
          onTap: s.phase == UpdatePhase.checking ? null : () => u == null ? ctl.check() : showUpdateSheet(context),
        ),
        SwitchListTile(
          key: const Key('update-auto'),
          title: const Text('Look for updates once a day'),
          subtitle: const Text('Asks GitHub whether there is a new version. Nothing downloads until you tap.'),
          value: s.auto,
          onChanged: ctl.setAuto,
        ),
      ],
    );
  }
}
