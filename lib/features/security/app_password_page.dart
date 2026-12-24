import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../design_system/tokens.dart';
import 'app_lock.dart';

/// Choose or change the app password. Whoever opens this page has already shown it is them.
class AppPasswordPage extends ConsumerStatefulWidget {
  const AppPasswordPage({super.key, this.firstRun = false});

  /// Shown once after the welcome tour, with "Not now".
  final bool firstRun;
  @override
  ConsumerState<AppPasswordPage> createState() => _AppPasswordPageState();
}

class _AppPasswordPageState extends ConsumerState<AppPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _a = TextEditingController(), _b = TextEditingController();
  bool _busy = false, _show = false;
  String? _error;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(appLockProvider.notifier).setPassword(_a.text);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'The password could not be saved. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = context.colors;
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !widget.firstRun, title: const Text('App password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.s24),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Auraaq asks for it when you open the app. No account is needed.', style: t.bodyLarge),
                const SizedBox(height: Space.s24),
                TextFormField(
                  key: const Key('app-password-new'),
                  controller: _a,
                  obscureText: !_show,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: 'New password',
                    suffixIcon: IconButton(
                      tooltip: _show ? 'Hide password' : 'Show password',
                      onPressed: () => setState(() => _show = !_show),
                      icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    ),
                  ),
                  validator: (v) => (v ?? '').length < appPasswordMinLength ? 'Use at least $appPasswordMinLength letters or numbers.' : null,
                ),
                const SizedBox(height: Space.s16),
                TextFormField(
                  key: const Key('app-password-again'),
                  controller: _b,
                  obscureText: !_show,
                  decoration: const InputDecoration(labelText: 'Type it again'),
                  validator: (v) => v == _a.text ? null : 'The two are not the same.',
                  onFieldSubmitted: (_) => _save(),
                ),
                if (_error != null) ...[const SizedBox(height: Space.s12), Text(_error!, style: t.bodyMedium?.copyWith(color: c.danger))],
                const SizedBox(height: Space.s24),
                FilledButton(key: const Key('app-password-save'), onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
                if (widget.firstRun)
                  TextButton(key: const Key('app-password-later'), onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Not now')),
                const SizedBox(height: Space.s16),
                Text('If you forget it, your phone\'s fingerprint or screen lock lets you choose a new one. The vault keeps its own passphrase.', style: t.bodySmall?.copyWith(color: c.textMuted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings -> Security.
class AppPasswordTiles extends ConsumerWidget {
  const AppPasswordTiles({super.key});

  /// Asks for the current password. [act] returns false when it is wrong.
  Future<bool> _ask(BuildContext context, String title, String button, Future<bool> Function(String) act, Duration Function() wait) async =>
      await showDialog<bool>(context: context, builder: (_) => _AskPassword(title: title, button: button, act: act, wait: wait)) ?? false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(appLockProvider);
    final n = ref.read(appLockProvider.notifier);
    void open() => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const AppPasswordPage()));
    if (!lock.hasPassword) {
      return Column(
        children: [
          ListTile(
            key: const Key('app-password-set'),
            leading: const Icon(Icons.password),
            title: const Text('Set an app password'),
            subtitle: const Text('Asked when you open Auraaq'),
            onTap: () async {
              // a lock is already on: only its owner may replace it
              if (lock.enabled && !await n.authenticator.authenticate('Confirm it is you')) return;
              if (context.mounted) open();
            },
          ),
          if (lock.enabled)
            SwitchListTile(
              title: const Text('App lock'),
              subtitle: const Text('Opens with your fingerprint or the phone\'s screen lock'),
              value: true,
              onChanged: (v) => n.setEnabled(v),
            ),
        ],
      );
    }
    return Column(
      children: [
        ListTile(
          key: const Key('app-password-change'),
          leading: const Icon(Icons.password),
          title: const Text('Change app password'),
          onTap: () async {
            if (await _ask(context, 'Your current password', 'Next', n.isPassword, () => n.wait) && context.mounted) open();
          },
        ),
        ListTile(
          key: const Key('app-password-off'),
          leading: const Icon(Icons.lock_open_outlined),
          title: const Text('Turn off app password'),
          onTap: () => _ask(context, 'Turn off app password?', 'Turn off', n.removePassword, () => n.wait),
        ),
      ],
    );
  }
}

class _AskPassword extends StatefulWidget {
  const _AskPassword({required this.title, required this.button, required this.act, required this.wait});
  final String title, button;
  final Future<bool> Function(String) act;
  final Duration Function() wait;
  @override
  State<_AskPassword> createState() => _AskPasswordState();
}

class _AskPasswordState extends State<_AskPassword> {
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await widget.act(_text.text);
    if (!mounted) return;
    if (ok) return Navigator.pop(context, true);
    final w = widget.wait().inSeconds;
    setState(() {
      _busy = false;
      _error = w > 0 ? 'Too many wrong tries. Wait $w seconds.' : 'That is not the password.';
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: const Key('app-password-current'),
      controller: _text,
      autofocus: true,
      obscureText: true,
      decoration: InputDecoration(labelText: 'App password', errorText: _error, errorMaxLines: 3),
      onSubmitted: (_) => _go(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(key: const Key('app-password-ok'), onPressed: _busy ? null : _go, child: Text(widget.button)),
    ],
  );
}
