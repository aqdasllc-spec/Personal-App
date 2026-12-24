import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../design_system/brand.dart';
import '../../design_system/components.dart';
import '../../design_system/tokens.dart';
import 'app_password_page.dart';

class LockScreen extends ConsumerWidget {
  const LockScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    if (lock.hasPassword) return const _PasswordLock();
    return Scaffold(
      body: EmptyState(
        icon: Icons.lock_outline,
        title: 'Auraaq is locked',
        message: lock.failed ? 'Couldn\'t verify it\'s you. Try again.' : 'Unlock to continue. Your data stays on this device.',
        actionLabel: 'Unlock',
        onAction: () => ref.read(appLockProvider.notifier).unlock(),
      ),
    );
  }
}

class _PasswordLock extends ConsumerStatefulWidget {
  const _PasswordLock();
  @override
  ConsumerState<_PasswordLock> createState() => _PasswordLockState();
}

class _PasswordLockState extends ConsumerState<_PasswordLock> {
  final _text = TextEditingController();
  bool _busy = false, _finger = false;
  String? _error;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ref.read(appLockProvider.notifier).authenticator.isAvailable().then((v) {
      if (mounted) setState(() => _finger = v);
    });
    if (ref.read(appLockProvider.notifier).wait > Duration.zero) _countDown();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _countDown() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (ref.read(appLockProvider.notifier).wait == Duration.zero) t.cancel();
      setState(() => _error = null);
    });
  }

  Future<void> _open() async {
    if (_busy || _text.text.isEmpty) return;
    setState(() => _busy = true);
    final lock = ref.read(appLockProvider.notifier);
    final ok = await lock.unlockWithPassword(_text.text);
    if (!mounted || ok) return;
    _text.clear();
    setState(() {
      _busy = false;
      _error = 'That is not the password.';
    });
    if (lock.wait > Duration.zero) _countDown();
  }

  Future<void> _forgot() async {
    if (!_finger) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Forgot your password?'),
          content: const Text(
            'This phone has no fingerprint or screen lock, so Auraaq cannot check that it is you.\n\n'
            'Add a screen lock in the phone\'s settings, then come back here to choose a new password.',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      return;
    }
    // the phone's own check shows it is the owner; then a new password
    final lock = ref.read(appLockProvider.notifier);
    if (!await lock.authenticator.authenticate('Confirm it is you to choose a new app password') || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const AppPasswordPage()));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors;
    final wait = ref.read(appLockProvider.notifier).wait;
    final waiting = wait > Duration.zero;
    final message = waiting ? 'Too many wrong tries. Try again in ${wait.inMinutes}:${(wait.inSeconds % 60).toString().padLeft(2, '0')}.' : _error;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.s24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandLogo(size: 72)),
                  const SizedBox(height: Space.s24),
                  TextField(
                    key: const Key('lock-password'),
                    controller: _text,
                    obscureText: true,
                    enabled: !waiting,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(labelText: 'App password'),
                    onSubmitted: (_) => _open(),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: Space.s8),
                    Semantics(liveRegion: true, child: Text(message, style: t.bodyMedium?.copyWith(color: c.danger))),
                  ],
                  const SizedBox(height: Space.s16),
                  FilledButton(key: const Key('lock-open'), onPressed: _busy || waiting ? null : _open, child: const Text('Open')),
                  if (_finger)
                    TextButton.icon(
                      key: const Key('lock-finger'),
                      onPressed: _busy ? null : () => ref.read(appLockProvider.notifier).unlock(),
                      icon: const Icon(Icons.fingerprint),
                      label: const Text('Use fingerprint'),
                    ),
                  TextButton(key: const Key('lock-forgot'), onPressed: _busy ? null : _forgot, child: const Text('Forgot password?')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
