import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design_system/theme.dart';
import '../design_system/tokens.dart';

/// Waits until a screen is there. Android may run the app without one: a button on a notification ("Prayed") starts a
/// background task, whose audio plugin starts the whole app. What needs a screen would then wait for ever, and opening
/// Auraaq later would show only its logo. [atMost]: rather start unseen than never.
Future<void> untilSeen({Duration atMost = const Duration(seconds: 20)}) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  bool seen(AppLifecycleState? s) => s != null && s != AppLifecycleState.detached;
  if (seen(WidgetsBinding.instance.lifecycleState)) return;
  final there = Completer<void>();
  final watch = AppLifecycleListener(
    onStateChange: (s) {
      if (seen(s) && !there.isCompleted) there.complete();
    },
  );
  await there.future.timeout(atMost, onTimeout: () {});
  watch.dispose();
}

/// Runs [start], which ends by showing the app. If it fails, or takes long, a page says so instead of the bare logo.
Future<void> startWithCare(Future<void> Function(void Function(String step) at) start, {void Function(Widget) show = runApp, Duration slow = const Duration(seconds: 12)}) async {
  var step = 'start';
  final late = Timer(slow, () => show(StartupPage(step: step)));
  try {
    await start((s) => step = s);
  } catch (e, st) {
    debugPrint('Starting failed at "$step": $e\n$st');
    late.cancel();
    show(StartupPage(step: step, error: e, onRetry: () => startWithCare(start, show: show, slow: slow)));
  } finally {
    late.cancel();
  }
}

/// Shown when the app cannot start, or takes long. Never offers to delete anything.
class StartupPage extends StatefulWidget {
  const StartupPage({super.key, required this.step, this.error, this.onRetry});
  final String step;
  final Object? error;
  final VoidCallback? onRetry;
  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  bool _again = false;

  @override
  void didUpdateWidget(StartupPage old) {
    super.didUpdateWidget(old);
    _again = false;
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light, AppPalette.active),
    darkTheme: buildTheme(Brightness.dark, AppPalette.active),
    home: Builder(
      builder: (context) {
        final c = context.colors, t = Theme.of(context).textTheme, failed = widget.error != null;
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(Space.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!failed || _again) const CircularProgressIndicator(),
                    const SizedBox(height: Space.s16),
                    Text(failed ? 'Auraaq could not start' : 'Still opening…', textAlign: TextAlign.center, style: t.titleLarge),
                    const SizedBox(height: Space.s8),
                    Text(
                      'Your books and papers are still on this phone. ${failed ? 'Try again, or restart the phone.' : 'If this stays, restart the phone.'}\n\nDo not uninstall Auraaq or clear its data: that would delete them.',
                      textAlign: TextAlign.center,
                      style: t.bodyMedium,
                    ),
                    if (widget.onRetry != null) ...[
                      const SizedBox(height: Space.s16),
                      FilledButton(
                        key: const Key('startup-retry'),
                        onPressed: _again
                            ? null
                            : () {
                                setState(() => _again = true);
                                widget.onRetry!();
                              },
                        child: const Text('Try again'),
                      ),
                    ],
                    const SizedBox(height: Space.s16),
                    SelectableText('Step: ${widget.step}${failed ? '\n${widget.error}' : ''}', textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: c.textMuted)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
