import 'package:flutter/material.dart';

import '../../../design_system/tokens.dart';
import '../presentation/quran_style.dart';

/// "3:24 PM", or 15:24 when the phone is set to 24 hours.
String hm(BuildContext context, DateTime t) => MaterialLocalizations.of(context).formatTimeOfDay(
  TimeOfDay.fromDateTime(t),
  alwaysUse24HourFormat: MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false,
);

/// "۶:۴۷ صبح": 12-hour time with the part of the day in Urdu (Latin AM/PM would break a right-to-left line).
String urduClock(DateTime t) {
  final h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final part = t.hour < 12 ? 'صبح' : (t.hour < 15 ? 'دوپہر' : (t.hour < 19 ? 'شام' : 'رات'));
  return '${urduDigits(h12)}:${urduDigits(t.minute).padLeft(2, '۰')} $part';
}

/// "1 h 12 min" / "۱ گھنٹے ۱۲ منٹ", rounded up to the minute.
String leftText(Duration left, bool urdu) {
  final d = left + const Duration(seconds: 59), h = d.inHours, m = d.inMinutes % 60;
  if (urdu) return [if (h > 0) '${urduDigits(h)} گھنٹے', '${urduDigits(m)} منٹ'].join(' ');
  return [if (h > 0) '$h h', if (m > 0 || h == 0) '$m min'].join(' ');
}

/// The one typeface of the prayer times: round, open, with digits of equal width for the clock.
String get prayerFont => Faces.prayer;
const _tabular = [FontFeature.tabularFigures()];

TextStyle prayerText(double size, Color color, {FontWeight weight = FontWeight.w500}) => TextStyle(fontFamily: prayerFont, fontSize: size, color: color, fontWeight: weight, height: 1.3, letterSpacing: 0, fontFeatures: _tabular);

/// [hm] in two parts, "5:19" and "AM" (empty on a 24-hour clock), so the hours line up under each other.
(String, String) hmParts(BuildContext context, DateTime t) {
  final s = hm(context, t), m = RegExp(r'^([\d:.]+)[\s\u00A0\u202F]+(\D+)$').firstMatch(s);
  return m == null ? (s, '') : (m[1]!, m[2]!);
}

/// A page of the prayer corner: plain, one column, never wider than reads well.
class PrayerScaffold extends StatelessWidget {
  const PrayerScaffold({super.key, required this.title, required this.children, this.actions, this.listKey});
  final String title;
  final List<Widget> children;
  final List<Widget>? actions;
  final Key? listKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(backgroundColor: c.bg, surfaceTintColor: Colors.transparent, title: Text(title, style: Theme.of(context).textTheme.titleLarge), titleSpacing: 0, actions: actions),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(key: listKey, padding: const EdgeInsets.fromLTRB(Space.s16, Space.s4, Space.s16, Space.s32), children: children),
        ),
      ),
    );
  }
}

/// A titled group of rows on one card, with hairlines between them.
class Group extends StatelessWidget {
  const Group({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.s4, Space.s4, Space.s4, Space.s8),
              child: Semantics(header: true, child: Text(title!, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: c.textMuted))),
            ),
          Material(
            color: c.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sheet), side: BorderSide(color: c.border)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, w) in children.indexed) ...[if (i > 0) Divider(height: 1, indent: Space.s16, endIndent: Space.s16, color: c.border), w],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A row that leads somewhere: an icon, a title, one line of what is set now.
class LinkRow extends StatelessWidget {
  const LinkRow({super.key, required this.icon, this.leading, required this.title, this.subtitle, this.subtitleKey, this.alert = false, required this.onTap});
  final IconData icon;

  /// Instead of the icon.
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Key? subtitleKey;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.s16),
      leading: leading ?? Icon(icon, color: c.accent),
      title: Text(title, style: t.titleSmall?.copyWith(fontSize: 15)),
      subtitle: subtitle == null ? null : Text(subtitle!, key: subtitleKey, style: t.bodySmall?.copyWith(fontSize: 13, color: alert ? c.danger : c.textMuted)),
      trailing: Icon(Icons.chevron_right, color: c.textMuted),
      onTap: onTap,
    );
  }
}

/// A switch with, while it is on, its details under it.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, this.switchKey, required this.title, this.subtitle, required this.value, required this.onChanged, this.details});
  final Key? switchKey;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: switchKey,
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.s16),
          title: Text(title, style: t.titleSmall?.copyWith(fontSize: 15)),
          subtitle: subtitle == null ? null : Text(subtitle!, style: t.bodySmall?.copyWith(fontSize: 13)),
          value: value,
          onChanged: onChanged,
        ),
        if (value && details != null) Padding(padding: const EdgeInsets.fromLTRB(Space.s16, 0, Space.s16, Space.s12), child: details),
      ],
    );
  }
}

/// "−  5 min  +"
class MinuteStepper extends StatelessWidget {
  const MinuteStepper({super.key, required this.name, required this.value, required this.label, required this.min, required this.max, required this.onChanged, this.width = 72});

  /// Keys: "[name]-minus", "[name]-value", "[name]-plus".
  final String name, label;
  final int value, min, max;
  final double width;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(key: Key('$name-minus'), tooltip: 'Less', onPressed: value > min ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove_circle_outline)),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: width),
          child: Text(label, key: Key('$name-value'), textAlign: TextAlign.center, style: t.titleSmall?.copyWith(fontSize: 15, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        IconButton(key: Key('$name-plus'), tooltip: 'More', onPressed: value < max ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add_circle_outline)),
      ],
    );
  }
}

/// Choices side by side in equal cells, on one row whatever their words; one row each when the letters are large.
class CellRow<T> extends StatelessWidget {
  const CellRow({super.key, required this.cells, required this.chosen, required this.onTap});

  /// Key, what it stands for, its word.
  final List<(String, T, String)> cells;
  final Set<T> chosen;
  final ValueChanged<T> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme;
    final stacked = MediaQuery.textScalerOf(context).scale(13) > 18;
    Widget cell((String, T, String) x) {
      final on = chosen.contains(x.$2);
      return Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? c.accentSoft : c.surface2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? c.accent : Colors.transparent, width: 1.2)),
          child: InkWell(
            key: Key(x.$1),
            borderRadius: BorderRadius.circular(12),
            onTap: () => onTap(x.$2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(x.$3, maxLines: 1, style: t.labelLarge?.copyWith(fontSize: 13, fontWeight: on ? FontWeight.w600 : FontWeight.w400, color: on ? c.text : c.textMuted)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final (i, x) in cells.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 6), child: cell(x))],
      );
    }
    return Row(children: [for (final (i, x) in cells.indexed) Expanded(child: Padding(padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 6), child: cell(x)))]);
  }
}

/// What is set, on the left, and its control at the right end; below it when the letters are large.
class SetRow extends StatelessWidget {
  const SetRow({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Text(label, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15));
    if (MediaQuery.textScalerOf(context).scale(13) > 18) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [text, child]);
    return ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Row(children: [Expanded(child: text), child]));
  }
}
