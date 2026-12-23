import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../design_system/tokens.dart';
import '../backup/backup_controller.dart';
import '../planner/application/planner_controller.dart';
import '../planner/domain/agenda.dart';
import '../planner/presentation/format.dart';
import '../vault/application/vault_controller.dart';
import '../vault/data/vault_service.dart' show LockedPaper;
import '../vault/domain/paper.dart' show PaperStatus, longDate;
import '../vault/domain/vault_reminders.dart' show VaultAlerts;
import '../vault/presentation/vault_style.dart';

/// Everything on Home that wants doing: late tasks and those due tomorrow, papers that ended or end soon, old backups.
/// (What is due today is not here: Home lists it in full.)
class Attention {
  const Attention({this.late = const [], this.tomorrow = const [], this.vault = const VaultAlerts(), this.backup, this.vaultBackup});
  final List<AgendaItem> late, tomorrow;
  final VaultAlerts vault;

  /// Set when a backup is due: what to say about it.
  final String? backup, vaultBackup;

  bool get isEmpty => late.isEmpty && tomorrow.isEmpty && vault.count == 0 && backup == null && vaultBackup == null;

  /// The most pressing thing first; Home shows the first in bold and the second under it.
  List<String> get lines => [
    if (late.length == 1) '${late.single.title} is overdue' else if (late.length > 1) '${late.length} tasks are overdue',
    if (vault.expired.length == 1) '1 vault paper has expired' else if (vault.expired.length > 1) '${vault.expired.length} vault papers have expired',
    if (tomorrow.length == 1) '${tomorrow.single.title} is due tomorrow' else if (tomorrow.length > 1) '${tomorrow.length} tasks are due tomorrow',
    if (vault.soon.length == 1) '1 vault paper ends soon' else if (vault.soon.length > 1) '${vault.soon.length} vault papers end soon',
    if (backup != null || vaultBackup != null) 'Time to make a backup',
  ];
}

const _backupDays = 14;

String? _backupDue(DateTime? last, bool something) {
  if (!something) return null;
  if (last == null) return 'No backup yet';
  final d = DateTime.now().difference(last).inDays;
  return d < _backupDays ? null : 'Last backup $d days ago';
}

final attentionProvider = Provider.autoDispose<Attention>((ref) {
  final s = ref.watch(plannerControllerProvider).value;
  final today = s?.today;
  final now = s == null ? null : dayAgenda(today!, s.tasks, s.events, today: today);
  final next = s == null ? null : dayAgenda(addDays(dateOnly(today!), 1), s.tasks, s.events, today: today);
  final sum = ref.watch(dataSummaryProvider).value;
  final last = ref.watch(lastBackupProvider);
  final vault = ref.watch(vaultProvider);
  final papers = ref.watch(vaultPaperCountProvider).value ?? 0;
  return Attention(
    late: now?.overdue ?? const [],
    tomorrow: [...?next?.tasks.where((t) => !t.done)],
    vault: ref.watch(vaultAlertsProvider).value ?? const VaultAlerts(),
    backup: sum == null || last.isLoading ? null : _backupDue(last.value, sum.tasks + sum.events + sum.books > 0),
    vaultBackup: _backupDue(vault.lastBackup, papers > 0),
  );
});

/// The one amber line under the greeting. Nothing at all when there is nothing to do.
class AttentionLine extends ConsumerWidget {
  const AttentionLine({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(attentionProvider);
    if (a.isEmpty) return const SizedBox.shrink();
    final look = StatusLook.of(context, PaperStatus.soon), t = Theme.of(context).textTheme, l = a.lines;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: Material(
        color: look.bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: const Key('home-attention'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => context.push(Routes.attention),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.notifications_none, color: look.fg),
                const SizedBox(width: Space.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.first, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall?.copyWith(color: look.fg, fontWeight: FontWeight.w700)),
                      if (l.length > 1) Text(l.length == 2 ? l[1] : '${l[1]}, and ${l.length - 2} more', style: t.bodySmall?.copyWith(color: look.fg)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: look.fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The list behind the amber line.
class AttentionPage extends ConsumerWidget {
  const AttentionPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(attentionProvider);
    final t = Theme.of(context).textTheme, c = context.colors;
    final today = ref.watch(vaultClockProvider)();
    final named = ref.watch(vaultProvider).showNames;

    Widget task(AgendaItem i, String when, {bool late = false}) => ListTile(
      key: Key('attention-task-${i.id}'),
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.event_outlined, color: late ? c.danger : c.accent),
      title: Text(i.title),
      subtitle: Text(when, style: TextStyle(color: late ? c.danger : null)),
      trailing: FilledButton.tonal(
        key: Key('attention-done-${i.id}'),
        onPressed: () => ref.read(plannerControllerProvider.notifier).toggleDone(i.id),
        child: const Text('Done'),
      ),
    );

    String days(int n) => n.abs() == 1 ? '1 day' : '${n.abs()} days';
    int left(LockedPaper p) => DateTime.utc(p.expires!.year, p.expires!.month, p.expires!.day).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    Widget paper(LockedPaper p, PaperStatus s) {
      final look = StatusLook.of(context, s), n = left(p);
      final when = s == PaperStatus.expired ? 'expired ${days(n)} ago' : (n == 0 ? 'ends today' : 'ends in ${days(n)}');
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(backgroundColor: look.bg, foregroundColor: look.fg, child: Icon(look.icon, size: 20)),
        title: Text(p.name != null && named ? '${p.name} $when' : 'A paper $when'),
        subtitle: Text(longDate(p.expires!)),
      );
    }

    return VaultScaffold(
      title: 'Needs attention',
      children: [
        if (a.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 80),
            child: Column(
              children: [
                Icon(Icons.check_circle_outline, size: 48, color: c.ok),
                const SizedBox(height: 12),
                Text('All done', style: vaultTitle(20, c.text)),
              ],
            ),
          ),
        if (a.late.isNotEmpty || a.tomorrow.isNotEmpty)
          VaultCard(
            title: 'Planner',
            children: [
              for (final i in a.late) task(i, i.start == null ? 'Overdue' : 'Was due ${i.start!.day} ${monthLong(i.start!.month)}', late: true),
              for (final i in a.tomorrow) task(i, 'Due tomorrow'),
            ],
          ),
        if (a.vault.count > 0)
          VaultCard(
            title: 'Vault',
            children: [
              for (final p in a.vault.expired) paper(p, PaperStatus.expired),
              for (final p in a.vault.soon) paper(p, PaperStatus.soon),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      key: const Key('attention-unlock'),
                      style: bigButton(context),
                      onPressed: () => context.go(Routes.vault),
                      icon: const Icon(Icons.lock_open),
                      label: Text(named ? 'Open the vault' : 'Unlock to see which'),
                    ),
                    if (!named) ...[
                      const SizedBox(height: 8),
                      Text('Names stay hidden here because Home is not locked. You can change this in Vault settings.', style: t.bodySmall),
                    ],
                  ],
                ),
              ),
            ],
          ),
        if (a.backup != null || a.vaultBackup != null)
          VaultCard(
            title: 'Backup',
            children: [
              if (a.backup != null)
                ListTile(
                  key: const Key('attention-backup'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.shield_outlined),
                  title: Text(a.backup!),
                  subtitle: const Text('Books, planner and notes'),
                  trailing: TextButton(onPressed: () => context.go(Routes.settings), child: const Text('Back up')),
                ),
              if (a.vaultBackup != null)
                ListTile(
                  key: const Key('attention-vault-backup'),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.lock_outline),
                  title: Text(a.vaultBackup!),
                  subtitle: const Text('Vault papers are only on this phone'),
                  trailing: TextButton(onPressed: () => context.go('${Routes.vault}/settings'), child: const Text('Back up')),
                ),
            ],
          ),
      ],
    );
  }
}
