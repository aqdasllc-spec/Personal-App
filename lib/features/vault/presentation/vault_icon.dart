import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../application/vault_controller.dart';

/// The Vault in the bar. With a paper that has ended it is red, with a clock in the lock, and sways now and then until
/// the vault was opened; red it stays until the paper is replaced or put in the archive.
class VaultIcon extends ConsumerStatefulWidget {
  const VaultIcon({super.key, required this.icon, this.size, this.color});
  final IconData icon;
  final double? size;
  final Color? color;

  static const every = Duration(seconds: 7);
  @override
  ConsumerState<VaultIcon> createState() => _VaultIconState();
}

class _VaultIconState extends ConsumerState<VaultIcon> with SingleTickerProviderStateMixin {
  late final _sway = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
  Timer? _again;

  void _follow(bool on) {
    if (on == (_again != null)) return;
    _again?.cancel();
    _again = null;
    if (!on) return;
    _again = Timer.periodic(VaultIcon.every, (_) => _sway.forward(from: 0));
    _sway.forward(from: 0);
  }

  @override
  void dispose() {
    _again?.cancel();
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ended = ref.watch(vaultAlertsProvider).value?.expired ?? const [], seen = ref.watch(vaultSeenProvider);
    final fresh = seen != null && ended.any((p) => !seen.contains(endedKey(p)));
    final sway = fresh && TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(sway);
    });
    if (ended.isEmpty) return Icon(widget.icon, size: widget.size, color: widget.color);
    return AnimatedBuilder(
      animation: _sway,
      // it hangs from its top, and comes to rest
      builder: (_, child) => Transform.rotate(angle: math.sin(_sway.value * math.pi * 6) * (1 - _sway.value) * .3, alignment: Alignment.topCenter, child: child),
      child: Icon(Icons.lock_clock, key: const Key('vault-icon-ended'), size: widget.size, color: context.colors.danger, semanticLabel: ended.length == 1 ? '1 paper has expired' : '${ended.length} papers have expired'),
    );
  }
}
