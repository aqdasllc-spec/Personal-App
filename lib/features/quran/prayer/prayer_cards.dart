import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../design_system/tokens.dart';
import 'prayer.dart';

/// How many missed days (or years) from before the log.
class AddPastDialog extends StatefulWidget {
  const AddPastDialog({super.key});
  @override
  State<AddPastDialog> createState() => _AddPastState();
}

class _AddPastState extends State<AddPastDialog> {
  final _n = TextEditingController();
  bool _years = false;

  @override
  void dispose() {
    _n.dispose();
    super.dispose();
  }

  int? get _days {
    final n = int.tryParse(_n.text.trim());
    if (n == null || n <= 0) return null;
    return _years ? n * 354 : n; // a Hijri year has about 354 days
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Missed days from the past'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Each day adds one of each of the five prayers. An estimate is fine; you can correct it later.'),
        const SizedBox(height: Space.s12),
        TextField(
          key: const Key('qaza-past-n'),
          controller: _n,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'How many'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: Space.s8),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: false, label: Text('Days')), ButtonSegment(value: true, label: Text('Years'))],
          selected: {_years},
          onSelectionChanged: (v) => setState(() => _years = v.first),
        ),
        if (_days != null) Padding(padding: const EdgeInsets.only(top: Space.s8), child: Text('Adds ${_days!} of each prayer.')),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(key: const Key('qaza-past-add'), onPressed: _days == null ? null : () => Navigator.pop(context, _days), child: const Text('Add')),
    ],
  );
}

/// Minutes to add or take away per prayer, to match the local mosque.
class MosqueTimesDialog extends StatefulWidget {
  const MosqueTimesDialog({super.key, required this.offsets});
  final Map<Prayer, int> offsets;
  @override
  State<MosqueTimesDialog> createState() => _MosqueTimesDialogState();
}

class _MosqueTimesDialogState extends State<MosqueTimesDialog> {
  late final Map<Prayer, int> _o = {...widget.offsets};

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Mosque times'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Add or take away minutes so the times (and reminders) match your mosque.', style: t.bodySmall),
            const SizedBox(height: Space.s8),
            for (final p in Prayer.values)
              Row(
                children: [
                  Expanded(child: Text(p.english)),
                  IconButton(
                    key: Key('offset-minus-${p.name}'),
                    tooltip: 'A minute earlier',
                    onPressed: (_o[p] ?? 0) > -60 ? () => setState(() => _o[p] = (_o[p] ?? 0) - 1) : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  SizedBox(
                    width: 44,
                    child: Text(
                      () {
                        final v = _o[p] ?? 0;
                        return v == 0 ? '0' : (v > 0 ? '+$v' : '$v');
                      }(),
                      key: Key('offset-${p.name}'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  IconButton(
                    key: Key('offset-plus-${p.name}'),
                    tooltip: 'A minute later',
                    onPressed: (_o[p] ?? 0) < 60 ? () => setState(() => _o[p] = (_o[p] ?? 0) + 1) : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => setState(_o.clear), child: const Text('Reset')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('offset-save'),
          onPressed: () => Navigator.pop(context, {for (final e in _o.entries) if (e.value != 0) e.key: e.value}),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
