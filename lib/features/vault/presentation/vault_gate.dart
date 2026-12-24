import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../../backup/backup_controller.dart' show backupPickerProvider;
import '../application/vault_controller.dart';
import '../data/vault_backup.dart';
import '../data/vault_crypto.dart';
import '../data/vault_service.dart';
import 'vault_style.dart';

/// Every vault page is built inside this: while the vault is locked there is only the lock screen, wherever you came from.
class VaultGate extends ConsumerWidget {
  const VaultGate({super.key, required this.builder});
  final Widget Function(BuildContext context, VaultState vault) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(vaultProvider);
    ref.listen(vaultProvider.select((s) => s.phase), (was, now) {
      // a question or menu that is open over a paper must not stay above the lock
      if (was == VaultPhase.open && now != VaultPhase.open) {
        Navigator.of(context, rootNavigator: true).popUntil((r) => r is! PopupRoute);
        FocusManager.instance.primaryFocus?.unfocus();
      }
    });
    return switch (v.phase) {
      VaultPhase.loading => const Scaffold(body: SizedBox()),
      VaultPhase.none => const VaultSetup(),
      VaultPhase.locked => const VaultLockScreen(),
      VaultPhase.open when v.renewSecrets => const VaultSetup(renew: true),
      VaultPhase.open => builder(context, v),
    };
  }
}

class _Pane extends StatelessWidget {
  const _Pane({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final back = Navigator.of(context).canPop();
    return Scaffold(
      appBar: back ? AppBar(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent) : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 84,
      height: 84,
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(color: VaultColors.header(context), shape: BoxShape.circle, border: Border.all(color: VaultColors.brass, width: 3)),
      child: Icon(icon, color: VaultColors.brass, size: 38),
    ),
  );
}

class _PassField extends StatefulWidget {
  const _PassField({super.key, required this.fieldKey, required this.label, required this.controller, this.onDone, this.onChanged, this.code = false});
  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final VoidCallback? onDone;
  final ValueChanged<String>? onChanged;
  final bool code;
  @override
  State<_PassField> createState() => _PassFieldState();
}

class _PassFieldState extends State<_PassField> {
  bool _show = false;
  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: widget.controller,
    obscureText: !widget.code && !_show,
    // the keyboard must not learn these words
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    textCapitalization: widget.code ? TextCapitalization.characters : TextCapitalization.none,
    keyboardType: TextInputType.visiblePassword,
    maxLines: widget.code ? null : 1,
    onChanged: widget.onChanged,
    onSubmitted: (_) => widget.onDone?.call(),
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: widget.code ? null : IconButton(tooltip: _show ? 'Hide' : 'Show', icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _show = !_show)),
    ),
  );
}

/// First time: what the vault is, a passphrase, then the recovery code. After the recovery code was used
/// ([renew]): a new passphrase and a new code.
class VaultSetup extends ConsumerStatefulWidget {
  const VaultSetup({super.key, this.renew = false});
  final bool renew;
  @override
  ConsumerState<VaultSetup> createState() => _VaultSetupState();
}

class _VaultSetupState extends ConsumerState<VaultSetup> {
  late int _step = widget.renew ? 1 : 0;
  final _a = TextEditingController(), _b = TextEditingController();
  VaultDraft? _draft;
  String? _code, _error;
  Map<String, Object>? _wrap;
  bool _busy = false, _written = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => _error = 'That did not work: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toCode() {
    if (!strengthOf(_a.text).ok) return setState(() => _error = strengthOf(_a.text).label);
    if (_a.text != _b.text) return setState(() => _error = 'The two are not the same. Type it again.');
    _run(() async {
      final v = ref.read(vaultProvider.notifier);
      if (widget.renew) {
        await v.changePassphrase(_a.text);
        final (code, wrap) = await v.newRecovery();
        _code = code;
        _wrap = wrap;
      } else {
        _draft = await v.prepare(_a.text);
        _code = _draft!.recoveryCode;
      }
      if (!mounted) return;
      setState(() {
        _step = 2;
        _a.clear();
        _b.clear();
      });
    });
  }

  void _finish() => _run(() async {
    final v = ref.read(vaultProvider.notifier);
    widget.renew ? await v.saveRecovery(_wrap!) : await v.create(_draft!);
  });

  Future<void> _restore() => _run(() async {
    final v = ref.read(vaultProvider.notifier);
    final path = await v.outside(ref.read(backupPickerProvider));
    if (path == null) return;
    try {
      final n = await v.restore(File(path));
      if (mounted) vaultSay(context, '$n ${n == 1 ? 'paper is' : 'papers are'} back. Open the vault with the passphrase it had.');
    } on VaultBackupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  });

  Widget _errorText() => _error == null
      ? const SizedBox(height: 16)
      : Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_error!, key: const Key('vault-setup-error'), style: TextStyle(color: context.colors.danger, fontWeight: FontWeight.w600)));

  Widget _wait(String label) => _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(label);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors;
    Widget point(IconData i, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(i, color: c.accent, size: 22), const SizedBox(width: 12), Expanded(child: Text(text, style: t.bodyLarge))]),
    );
    switch (_step) {
      case 0:
        return _Pane(children: [
          const _Badge(Icons.lock_outline),
          Text('A safe place for your papers', textAlign: TextAlign.center, style: vaultTitle(25, c.text)),
          const SizedBox(height: 14),
          point(Icons.badge_outlined, 'IDs, certificates, CV and the rest, sorted into drawers.'),
          point(Icons.enhanced_encryption_outlined, 'Encrypted, and kept only on this phone. They are never sent to the cloud.'),
          point(Icons.schedule, 'You are told before a passport or licence runs out.'),
          point(Icons.ios_share, 'Share a copy with its purpose written across it.'),
          _errorText(),
          FilledButton(key: const Key('vault-start'), style: bigButton(context), onPressed: () => setState(() => _step = 1), child: const Text('Make my vault')),
          const SizedBox(height: 8),
          TextButton(key: const Key('vault-restore'), onPressed: _busy ? null : _restore, child: _wait('I have a vault backup file')),
        ]);
      case 1:
        final s = strengthOf(_a.text);
        return _Pane(children: [
          if (!widget.renew) Text('Step 1 of 2', style: t.bodyMedium!.copyWith(color: c.textMuted)),
          Text(widget.renew ? 'Choose a new passphrase' : 'Choose a passphrase', style: vaultTitle(25, c.text)),
          const SizedBox(height: 8),
          Text('Four or more words that do not belong together are strong and easy to remember. Do not use your phone PIN.', style: t.bodyLarge),
          const SizedBox(height: 20),
          _PassField(fieldKey: const Key('vault-pass'), label: 'Passphrase', controller: _a, onChanged: (_) => setState(() => _error = null)),
          if (_a.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(s.label, style: t.bodyMedium!.copyWith(color: s.ok ? c.accent : c.danger, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 14),
          _PassField(fieldKey: const Key('vault-pass-again'), label: 'The same again', controller: _b, onDone: _toCode),
          _errorText(),
          FilledButton(key: const Key('vault-next'), style: bigButton(context), onPressed: _busy ? null : _toCode, child: _wait('Next')),
        ]);
      default:
        return _Pane(children: [
          if (!widget.renew) Text('Step 2 of 2', style: t.bodyMedium!.copyWith(color: c.textMuted)),
          Text(widget.renew ? 'Your new recovery code' : 'Write down this code', style: vaultTitle(25, c.text)),
          const SizedBox(height: 8),
          Text(
            widget.renew ? 'This one replaces the old code. Write it on paper and keep it at home.' : 'It opens the vault if you forget the passphrase. Write it on paper and keep it at home, not on this phone.',
            style: t.bodyLarge,
          ),
          const SizedBox(height: 18),
          RecoveryCodeBox(code: _code!),
          const SizedBox(height: 14),
          Text('If you lose both the passphrase and this code, nobody can open the vault. Not even us.', style: t.bodyMedium!.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          CheckboxListTile(
            key: const Key('vault-written'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _written,
            onChanged: (v) => setState(() => _written = v ?? false),
            title: const Text('I have written it down'),
          ),
          _errorText(),
          FilledButton(key: const Key('vault-finish'), style: bigButton(context), onPressed: _written && !_busy ? _finish : null, child: _wait('Open my vault')),
        ]);
    }
  }
}

/// The code in numbered groups of four, easy to copy by hand.
class RecoveryCodeBox extends StatelessWidget {
  const RecoveryCodeBox({super.key, required this.code});
  final String code;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Recovery code: ${RecoveryCode.groups(code).map((g) => g.split('').join(' ')).join(', ')}',
    excludeSemantics: true,
    child: Container(
      key: const Key('vault-code'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: VaultColors.label, borderRadius: BorderRadius.circular(12), border: Border.all(color: VaultColors.brass, width: 2)),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 18,
        runSpacing: 10,
        children: [
          for (final (i, g) in RecoveryCode.groups(code).indexed)
            Text.rich(
              TextSpan(children: [TextSpan(text: '${i + 1}  ', style: const TextStyle(fontSize: 12, color: VaultColors.inkMuted, letterSpacing: 0)), TextSpan(text: g)]),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 21, letterSpacing: 3, fontWeight: FontWeight.w700, color: VaultColors.ink),
            ),
        ],
      ),
    ),
  );
}

class VaultLockScreen extends ConsumerStatefulWidget {
  const VaultLockScreen({super.key});
  @override
  ConsumerState<VaultLockScreen> createState() => _VaultLockScreenState();
}

class _VaultLockScreenState extends ConsumerState<VaultLockScreen> {
  final _text = TextEditingController();
  bool _busy = false, _useCode = false, _asked = false;
  String? _error;
  DateTime? _wait;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ref.read(vaultProvider.notifier).waitingUntil().then((w) {
      if (mounted && w != null) _waitFor(w);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // tabs that are not on screen have their tickers off: ask for the fingerprint only when this is really shown
    final shown = TickerMode.valuesOf(context).enabled;
    if (!shown) {
      _asked = false;
    } else if (!_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final s = WidgetsBinding.instance.lifecycleState;
        if (mounted && ref.read(vaultProvider).fingerprint && (s == null || s == AppLifecycleState.resumed)) _finger();
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _waitFor(DateTime until) {
    setState(() {
      _wait = until;
      _error = null;
    });
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() {
        if (!until.isAfter(ref.read(vaultClockProvider)())) {
          _wait = null;
          _tick?.cancel();
        }
      });
    });
  }

  Future<void> _finger() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await ref.read(vaultProvider.notifier).openWithFingerprint();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = 'The fingerprint check did not finish. Try again, or type your passphrase.';
    });
  }

  Future<void> _open() async {
    if (_busy || _text.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final v = ref.read(vaultProvider.notifier);
    try {
      _useCode ? await v.openWithCode(_text.text) : await v.openWithPassphrase(_text.text);
      _text.clear();
      TextInput.finishAutofillContext(shouldSave: false);
    } on WrongSecretException {
      final w = await v.waitingUntil();
      if (!mounted) return;
      if (w != null) {
        _waitFor(w);
      } else {
        setState(() => _error = _useCode ? 'That is not the code. Check each group against your paper.' : 'That is not the passphrase. Check capital letters and spaces.');
      }
    } on VaultWaitException catch (e) {
      if (mounted) _waitFor(e.until);
    } catch (_) {
      if (mounted) setState(() => _error = 'The vault could not be opened. Your papers are still here; close Auraaq and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors, v = ref.watch(vaultProvider);
    final left = _wait?.difference(ref.read(vaultClockProvider)());
    final waiting = left != null && !left.isNegative;
    return _Pane(children: [
      const _Badge(Icons.lock_outline),
      Text('The vault is locked', textAlign: TextAlign.center, style: vaultTitle(25, c.text)),
      const SizedBox(height: 20),
      if (v.fingerprint && !_useCode) ...[
        FilledButton.icon(key: const Key('vault-fingerprint'), style: bigButton(context), onPressed: _busy ? null : _finger, icon: const Icon(Icons.fingerprint), label: const Text('Use fingerprint')),
        Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Text('or', textAlign: TextAlign.center, style: t.bodyMedium!.copyWith(color: c.textMuted))),
      ],
      if (waiting)
        Container(
          key: const Key('vault-wait'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(12)),
          child: Text('Too many wrong tries. Wait ${left.inMinutes + 1} ${left.inMinutes == 0 ? 'minute' : 'minutes'}, then try again. Your papers are safe and nothing is deleted.', style: t.bodyLarge),
        )
      else ...[
        if (_useCode) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Type the 24 characters you wrote down. Spaces and small letters are fine.', style: t.bodyLarge)),
        _PassField(
          key: ValueKey(_useCode),
          fieldKey: Key(_useCode ? 'vault-code-field' : 'vault-pass-field'),
          label: _useCode ? 'Recovery code' : 'Passphrase',
          controller: _text,
          code: _useCode,
          onDone: _open,
        ),
        const SizedBox(height: 14),
        OutlinedButton(key: const Key('vault-open'), style: outlineButton(context), onPressed: _busy ? null : _open, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Text('Open')),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, key: const Key('vault-lock-error'), style: TextStyle(color: c.danger, fontWeight: FontWeight.w600))),
      const SizedBox(height: 8),
      TextButton(
        key: const Key('vault-forgot'),
        onPressed: () => setState(() {
          _useCode = !_useCode;
          _error = null;
          _text.clear();
        }),
        child: Text(_useCode ? 'Use the passphrase instead' : 'I forgot it, use my recovery code'),
      ),
    ]);
  }
}
