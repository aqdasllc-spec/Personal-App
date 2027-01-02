import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/calm.dart';
import '../../design_system/tokens.dart';

/// Goes to the calm look and back.
class CalmSwitch extends ConsumerWidget {
  const CalmSwitch({super.key, this.margin = Space.s16});
  final double margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme, on = ref.watch(calmProvider);
    return SwitchListTile(
      key: const Key('calm-switch'),
      contentPadding: EdgeInsets.symmetric(horizontal: margin),
      title: Text('Simple and calm', style: t.titleSmall?.copyWith(fontSize: on ? 17 : 15)),
      subtitle: Text(on ? 'Switch off for the look you had' : 'Try the new look; switch back any time', style: t.bodySmall?.copyWith(fontSize: 13)),
      value: on,
      onChanged: ref.read(calmProvider.notifier).set,
    );
  }
}

/// Settings in the calm look: a few lines of words.
class CalmSettings extends StatelessWidget {
  const CalmSettings({super.key, required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final line = Divider(height: 1, thickness: 1, color: context.colors.border);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.s24, Space.s32, Space.s24, Space.s24),
          children: [
            Text('Settings', style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: Space.s24),
            for (final r in rows) ...[line, r],
            line,
            const SizedBox(height: Space.s24),
            const CalmSwitch(margin: 0),
          ],
        ),
      ),
    );
  }
}

/// A name, and what is set now.
class CalmRow extends StatelessWidget {
  const CalmRow({super.key, required this.title, this.value = '', this.alert = false, required this.onTap});
  final String title, value;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final now = Text(value, textAlign: TextAlign.end, style: TextStyle(fontSize: 15, height: 1.35, color: alert ? c.danger : c.textMuted));
    final name = Text(title, style: TextStyle(fontSize: 17, height: 1.35, fontWeight: FontWeight.w500, color: c.text));
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s12),
          child: value.isEmpty
              ? Align(alignment: AlignmentDirectional.centerStart, heightFactor: 1, child: name)
              : (MediaQuery.textScalerOf(context).scale(10) > 13
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, now])
                    : Row(children: [name, const SizedBox(width: Space.s16), Expanded(child: now)])),
        ),
      ),
    );
  }
}
