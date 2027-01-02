import '../../reminders/reminders.dart' show Reminder, vaultNotificationIds;
import '../data/vault_service.dart' show LockedPaper;
import 'paper.dart';

const vaultReminderHour = 9;

/// What to notify, at 9 in the morning: once when it is time to renew a paper, and once on its last
/// day. Nothing repeats: after that the red Vault in the bar tells it.
/// Several papers on one day share a notification. Papers are only named when [LockedPaper.name] is set.
List<Reminder> vaultReminders(List<LockedPaper> papers, DateTime now, {int max = 20}) {
  final byDay = <DateTime, List<(LockedPaper, int)>>{};
  for (final p in papers) {
    final e = p.expires;
    if (e == null) continue;
    for (final before in {?p.leadDays.firstOrNull, 0}) {
      final at = DateTime(e.year, e.month, e.day - before, vaultReminderHour);
      if (at.isAfter(now)) byDay.putIfAbsent(at, () => []).add((p, before));
    }
  }
  final days = byDay.keys.toList()..sort();
  String when(int d) => d == 0 ? 'ends today' : 'ends in $d days';
  return [
    for (final (i, at) in days.take(max).indexed)
      () {
        final list = byDay[at]!;
        final (p, d) = list.first;
        final one = list.length == 1;
        return Reminder(
          id: vaultNotificationIds + i,
          at: at,
          title: one ? '${p.name ?? 'A paper in your vault'} ${when(d)}' : '${list.length} papers in your vault need a look',
          body: one ? 'Open the vault to see it and add the new one.' : 'Open the vault to see which.',
          payload: 'vault:',
        );
      }(),
  ];
}

/// What may be said while the vault is locked.
class VaultAlerts {
  const VaultAlerts({this.expired = const [], this.soon = const []});
  final List<LockedPaper> expired, soon;
  int get count => expired.length + soon.length;

  static VaultAlerts of(List<LockedPaper> papers, DateTime today) {
    final s = [...papers.where((p) => p.expires != null)]..sort((a, b) => a.expires!.compareTo(b.expires!));
    PaperStatus st(LockedPaper p) => statusFor(p.expires, p.leadDays.firstOrNull ?? 90, today);
    return VaultAlerts(expired: [...s.where((p) => st(p) == PaperStatus.expired)], soon: [...s.where((p) => st(p) == PaperStatus.soon)]);
  }
}
