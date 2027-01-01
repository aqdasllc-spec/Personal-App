import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design_system/tokens.dart';
import '../quran/prayer/prayer_ui.dart';

/// The privacy policy, the same text as the public one (docs/PRIVACY.md).
class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});
  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  late final _text = rootBundle.loadString('docs/PRIVACY.md');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _text,
    builder: (context, x) {
      final t = Theme.of(context).textTheme;
      return PrayerScaffold(
        title: 'Privacy',
        listKey: const Key('privacy-page'),
        children: [
          for (final l in const LineSplitter().convert(x.data ?? '').skip(1))
            if (l.startsWith('## '))
              Padding(padding: const EdgeInsets.only(top: Space.s16, bottom: Space.s4), child: Semantics(header: true, child: Text(l.substring(3), style: t.titleMedium)))
            else if (l.startsWith('- '))
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(l.substring(2), style: t.bodyMedium))]),
              )
            else if (l.isNotEmpty)
              Padding(padding: const EdgeInsets.only(bottom: Space.s8), child: Text(l, style: t.bodyMedium)),
        ],
      );
    },
  );
}
