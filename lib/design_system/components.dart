import 'package:flutter/material.dart';

import 'tokens.dart';

/// Empty state: one sentence and one primary action (docs/02 §6).
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = Theme.of(context).textTheme;
    // Scrolls when there is not enough height (landscape phones) instead of overflowing.
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: box.maxHeight.isFinite ? box.maxHeight : 0,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.all(Space.s24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 40, color: c.textMuted),
                    const SizedBox(height: Space.s16),
                    Text(
                      title,
                      style: t.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: Space.s8),
                    Text(
                      message,
                      style: t.bodyMedium?.copyWith(color: c.textMuted),
                      textAlign: TextAlign.center,
                    ),
                    if (actionLabel != null) ...[
                      const SizedBox(height: Space.s24),
                      FilledButton(
                        onPressed: onAction,
                        child: Text(actionLabel!),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
