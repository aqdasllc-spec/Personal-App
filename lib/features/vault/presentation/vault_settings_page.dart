import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../backup/backup_controller.dart' show backupPickerProvider;
import '../../library/application/export_notes.dart' show shareFileProvider;
import '../application/vault_controller.dart';
import '../data/vault_backup.dart';
import '../data/vault_crypto.dart';
import '../data/vault_service.dart';
import '../domain/paper.dart';
import 'vault_gate.dart';
import 'vault_page.dart';
import 'vault_style.dart';

class VaultSettingsPage extends StatelessWidget {
  const VaultSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => VaultGate(builder: (_, v) => _Settings(v));
}

class _Settings extends ConsumerStatefulWidget {
  const _Settings(this.v);
  final VaultState v;
  @override
  ConsumerState<_Settings> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<_Settings> {
  bool _busy = false;
  VaultController get _c => ref.read(vaultProvider.notifier);

  Future<void> _do(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } on VaultBackupException catch (e) {
      if (mounted) vaultSay(context, e.message);
    } catch (_) {
      if (mounted) vaultSay(context, 'That did not work. Nothing was changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks for the passphrase again. True when it was right.
  Future<bool> _confirm(String why) async => await showDialog<bool>(context: context, builder: (_) => _AskPass(why)) ?? false;

  Future<void> _change() => _do(() async {
    if (!await _confirm('Type your current passphrase first.') || !mounted) return;
    final next = await showDialog<String>(context: context, builder: (_) => const _NewPass());
    if (next == null) return;
    await _c.changePassphrase(next);
    if (mounted) vaultSay(context, 'Your passphrase is changed. Make a new vault backup too: older ones still open with the old one.');
  });

  Future<void> _newCode() => _do(() async {
    if (!await _confirm('Type your passphrase to make a new recovery code.') || !mounted) return;
    final (code, wrap) = await _c.newRecovery();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (d) => AlertDialog(
        title: const Text('Your new recovery code'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [RecoveryCodeBox(code: code), const SizedBox(height: 12), const Text('Write it on paper. The old code stops working when you tap “I wrote it down”.')]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(key: const Key('code-written'), onPressed: () => Navigator.pop(d, true), child: const Text('I wrote it down'))],
      ),
    );
    if (ok != true) return;
    await _c.saveRecovery(wrap);
    if (mounted) vaultSay(context, 'The new code works from now on.');
  });

  Future<void> _backup() => _do(() async {
    final f = await _c.backupFile();
    final sent = await _c.outside(() => ref.read(shareFileProvider)(f, 'Auraaq vault backup'));
    if (sent) await _c.noteBackup();
    if (mounted) vaultSay(context, sent ? 'Backup handed over. Keep it off this phone. It opens with your vault passphrase.' : 'No backup was saved.');
  });

  Future<void> _restore() => _do(() async {
    final path = await _c.outside(ref.read(backupPickerProvider));
    if (path == null) return;
    final n = await _c.restore(File(path));
    if (mounted) vaultSay(context, n == 0 ? 'Everything in that backup is already here.' : '$n ${n == 1 ? 'paper' : 'papers'} added.');
  });

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final v = widget.v, t = Theme.of(context).textTheme, c = context.colors, today = ref.watch(vaultClockProvider)();
    final archived = v.papers.where((p) => p.archivedAt != null && p.deletedAt == null).length, binned = v.papers.where((p) => p.deletedAt != null).length;
    final shares = v.papers.fold(0, (a, p) => a + p.shares.length);
    Widget row(Key key, String title, String sub, VoidCallback f, {IconData icon = Icons.chevron_right}) =>
        ListTile(key: key, contentPadding: EdgeInsets.zero, title: Text(title, style: t.titleMedium), subtitle: Text(sub), trailing: Icon(icon), enabled: !_busy, onTap: f);
    final days = v.lastBackup == null ? null : daysBetween(v.lastBackup!, today);
    return VaultScaffold(
      title: 'Vault settings',
      children: [
        VaultCard(
          title: 'Backup',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(days == null ? 'You have no vault backup yet' : (days == 0 ? 'Last backup today' : 'Last backup $days ${days == 1 ? 'day' : 'days'} ago'), style: t.titleMedium!.copyWith(color: days == null || days > 60 ? c.danger : c.text)),
                  const SizedBox(height: 2),
                  Text('Your papers are only on this phone. If it is lost, this file is the only way to get them back.', style: t.bodyMedium!.copyWith(color: c.textMuted)),
                  const SizedBox(height: 10),
                  FilledButton.icon(key: const Key('vault-backup'), style: bigButton(context), onPressed: _busy ? null : _backup, icon: const Icon(Icons.save_alt, size: 20), label: const Text('Save an encrypted backup')),
                ],
              ),
            ),
            row(const Key('vault-restore-more'), 'Add papers from a backup', 'Only adds what is missing here', _restore),
          ],
        ),
        VaultCard(
          title: 'Lock',
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: DropdownButtonFormField<int>(
                key: const Key('vault-lock-after'),
                initialValue: v.lockAfter,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'After I leave the vault, lock it'),
                items: const [DropdownMenuItem(value: 0, child: Text('At once')), DropdownMenuItem(value: 60, child: Text('After 1 minute')), DropdownMenuItem(value: 300, child: Text('After 5 minutes'))],
                onChanged: (x) => _c.setLockAfter(x!),
              ),
            ),
            SwitchListTile(
              key: const Key('vault-finger'),
              contentPadding: EdgeInsets.zero,
              title: Text('Open with fingerprint', style: t.titleMedium),
              subtitle: const Text('Your phone may accept its PIN or pattern instead. Switch this off if others know that PIN.'),
              value: v.fingerprint,
              onChanged: _busy
                  ? null
                  : (x) => _do(() async {
                      if (!await _c.setFingerprint(x) && mounted) vaultSay(this.context, 'The fingerprint check did not finish.');
                    }),
            ),
            row(const Key('vault-change-pass'), 'Change passphrase', 'You need the current one', _change),
            row(const Key('vault-new-code'), 'New recovery code', 'If you lost the paper, or someone saw it', _newCode),
          ],
        ),
        VaultCard(
          title: 'Privacy',
          children: [
            if (ref.watch(screenGuardProvider).supported)
              SwitchListTile(key: const Key('vault-shots'), contentPadding: EdgeInsets.zero, title: Text('Block screenshots', style: t.titleMedium), subtitle: const Text('Also hides the vault among recent apps'), value: v.blockScreenshots, onChanged: _c.setBlockScreenshots),
            SwitchListTile(
              key: const Key('vault-names'),
              contentPadding: EdgeInsets.zero,
              title: Text('Show paper names outside the vault', style: t.titleMedium),
              subtitle: const Text('On Home and in reminders: “Passport ends in 30 days” in place of “A paper in your vault”'),
              value: v.showNames,
              onChanged: _busy ? null : (x) => _do(() => _c.setShowNames(x)),
            ),
          ],
        ),
        VaultCard(
          title: 'Kept papers',
          children: [
            row(const Key('vault-history'), 'Sharing history', shares == 0 ? 'Nothing shared yet' : '$shares ${shares == 1 ? 'copy' : 'copies'} shared', () => _open(const _HistoryPage())),
            row(const Key('vault-archive'), 'Archive', archived == 0 ? 'Empty' : '$archived old ${archived == 1 ? 'paper' : 'papers'}', () => _open(const _KeptPage(bin: false))),
            row(const Key('vault-bin'), 'Bin', binned == 0 ? 'Empty' : '$binned ${binned == 1 ? 'paper' : 'papers'}, deleted after ${VaultService.binDays} days', () => _open(const _KeptPage(bin: true))),
          ],
        ),
        VaultCard(
          title: 'Reminders',
          children: [
            for (final (a, b) in const [('Passport and visa', PaperKind.passport), ('Insurance and health card', PaperKind.insurance), ('Everything else', PaperKind.licence)])
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a, style: t.titleMedium), Text(b.leadLabel, style: t.bodyMedium!.copyWith(color: c.textMuted))])),
          ],
        ),
      ],
    );
  }
}

class _AskPass extends ConsumerStatefulWidget {
  const _AskPass(this.why);
  final String why;
  @override
  ConsumerState<_AskPass> createState() => _AskPassState();
}

class _AskPassState extends ConsumerState<_AskPass> {
  final _t = TextEditingController();
  String? _error;
  bool _busy = false;
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    String? err;
    try {
      if (await ref.read(vaultProvider.notifier).checkPassphrase(_t.text)) {
        if (mounted) Navigator.pop(context, true);
        return;
      }
      err = 'That is not the passphrase.';
    } on VaultWaitException {
      err = 'Too many wrong tries. Wait 30 minutes.';
    }
    if (mounted) setState(() => (_busy = false, _error = err));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Is it you?'),
    content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(widget.why), const SizedBox(height: 12), TextField(key: const Key('ask-pass'), controller: _t, obscureText: true, autofocus: true, onSubmitted: (_) => _go(), decoration: InputDecoration(labelText: 'Passphrase', errorText: _error, errorMaxLines: 3))]),
    actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(key: const Key('ask-pass-ok'), onPressed: _busy ? null : _go, child: const Text('Continue'))],
  );
}

class _NewPass extends StatefulWidget {
  const _NewPass();
  @override
  State<_NewPass> createState() => _NewPassState();
}

class _NewPassState extends State<_NewPass> {
  final _a = TextEditingController(), _b = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _go() {
    final s = strengthOf(_a.text);
    if (!s.ok) return setState(() => _error = s.label);
    if (_a.text != _b.text) return setState(() => _error = 'The two are not the same.');
    Navigator.pop(context, _a.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New passphrase'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(key: const Key('new-pass'), controller: _a, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'New passphrase', helperText: 'Four or more words', helperMaxLines: 2)),
          const SizedBox(height: 12),
          TextField(key: const Key('new-pass-again'), controller: _b, obscureText: true, onSubmitted: (_) => _go(), decoration: InputDecoration(labelText: 'The same again', errorText: _error, errorMaxLines: 3)),
        ],
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton(key: const Key('new-pass-ok'), onPressed: _go, child: const Text('Change'))],
  );
}

class _HistoryPage extends StatelessWidget {
  const _HistoryPage();
  @override
  Widget build(BuildContext context) => VaultGate(
    builder: (context, v) {
      final all = [for (final p in v.papers) for (final s in p.shares) (p, s)]..sort((a, b) => b.$2.at.compareTo(a.$2.at));
      return VaultScaffold(
        title: 'Sharing history',
        children: [
          Text('Auraaq knows when and why a copy left, but not who received it.', style: TextStyle(color: context.colors.textMuted)),
          if (all.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Text('Nothing shared yet.', textAlign: TextAlign.center)) else VaultCard(children: [for (final (p, s) in all) ListTile(contentPadding: EdgeInsets.zero, title: Text(p.name), subtitle: Text('${longDate(s.at)}, ${s.purpose}'))]),
        ],
      );
    },
  );
}

class _KeptPage extends ConsumerWidget {
  const _KeptPage({required this.bin});
  final bool bin;
  @override
  Widget build(BuildContext context, WidgetRef ref) => VaultGate(
    builder: (context, v) {
      final today = ref.watch(vaultClockProvider)();
      final list = [for (final p in v.papers) if (bin ? p.deletedAt != null : p.archivedAt != null && p.deletedAt == null) p];
      return VaultScaffold(
        title: bin ? 'Vault bin' : 'Archive',
        children: [
          Text(bin ? 'Deleted for good ${VaultService.binDays} days after you delete them.' : 'Old papers you replaced. They do not remind you.', style: TextStyle(color: context.colors.textMuted)),
          if (list.isEmpty)
            const Padding(padding: EdgeInsets.all(40), child: Text('Empty.', textAlign: TextAlign.center))
          else
            VaultCard(
              children: [
                for (final p in list)
                  ListTile(
                    key: Key('kept-${p.id}'),
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(width: 44, height: 44, child: PaperThumb(paper: p, today: today)),
                    title: Text(p.name),
                    subtitle: Text(bin ? '${(VaultService.binDays - daysBetween(p.deletedAt!, today)).clamp(0, VaultService.binDays)} days left' : p.left(today)),
                    trailing: TextButton(onPressed: () => ref.read(vaultProvider.notifier).bringBack(p), child: const Text('Put back')),
                    onTap: () => openPaper(context, p),
                  ),
              ],
            ),
        ],
      );
    },
  );
}
