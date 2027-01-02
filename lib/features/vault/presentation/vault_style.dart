import 'package:flutter/material.dart';

import '../../../design_system/tokens.dart';
import '../domain/paper.dart';

/// Colours of the vault: a green header, a calm wooden cabinet with brass labels, and one meaning per status colour.
abstract final class VaultColors {
  static Color get cream => AppPalette.isCalm ? ink : const Color(0xFFF7F1E3);

  /// On [cream].
  static Color get onCream => AppPalette.isCalm ? const Color(0xFFFAF8F3) : ink;
  static Color get creamMuted => AppPalette.active.deep.creamMuted;
  static Color get pill => Color.alphaBlend(AppPalette.isCalm ? const Color(0x99FFFFFF) : const Color(0x1FFFFFFF), AppPalette.active.deep.top);
  static Color get pillEdge => Color.alphaBlend(AppPalette.isCalm ? const Color(0x22000000) : const Color(0x66FFFFFF), AppPalette.active.deep.top);
  static Color get wood => AppPalette.wood(blue: const Color(0xFF1C3252), brown: const Color(0xFF654529), paper: const Color(0xFFF1EEE7));
  static Color get woodDeep => AppPalette.wood(blue: const Color(0xFF0D182D), brown: const Color(0xFF3A2414), paper: const Color(0xFFE9E5DB));
  static Color get woodLip => AppPalette.wood(blue: const Color(0xFF29426A), brown: const Color(0xFF7A5533), paper: const Color(0xFFE2DED4));
  static Color get woodEdge => AppPalette.wood(blue: const Color(0xFF45638F), brown: const Color(0xFF9A7146), paper: const Color(0xFFD5CFC1));
  static const brass = Color(0xFFD9AC4F), brassOpen = Color(0xFFE3B95F), label = Color(0xFFFBF5E4), ink = Color(0xFF1F1B16), inkMuted = Color(0xFF5F574B);
  static Color header(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? AppPalette.active.deep.bottom : AppPalette.active.deep.top;
}

/// Background, strong text and icon of a status.
class StatusLook {
  const StatusLook(this.bg, this.fg, this.icon);
  final Color bg, fg;
  final IconData icon;

  static StatusLook of(BuildContext context, PaperStatus s) {
    final dark = Theme.of(context).brightness == Brightness.dark, c = context.colors;
    return switch (s) {
      PaperStatus.expired => StatusLook(dark ? const Color(0xFF4A1E17) : const Color(0xFFF5DCD6), dark ? const Color(0xFFF4BBAE) : const Color(0xFF8C2A1A), Icons.error_outline),
      PaperStatus.soon => StatusLook(dark ? const Color(0xFF46370F) : const Color(0xFFF9DF9F), dark ? const Color(0xFFF5D78F) : const Color(0xFF5E4300), Icons.schedule),
      PaperStatus.valid => StatusLook(c.surface, c.accent, Icons.check_circle_outline),
      PaperStatus.noExpiry => StatusLook(c.surface, c.textMuted, Icons.remove_circle_outline),
    };
  }
}

TextStyle vaultTitle(double size, Color color) => TextStyle(fontFamily: Faces.title, fontFamilyFallback: const ['Georgia', 'serif'], fontSize: size, height: 1.25, fontWeight: Faces.titleWeight, color: color);

/// Keeps pages readable on tablets and desktops.
class Narrow extends StatelessWidget {
  const Narrow({super.key, required this.child, this.max = 720, this.hug = false});
  final Widget child;
  final double max;

  /// As high as the child, for places that would otherwise be filled (a bottom bar).
  final bool hug;
  @override
  Widget build(BuildContext context) => Center(heightFactor: hug ? 1 : null, child: ConstrainedBox(constraints: BoxConstraints(maxWidth: max), child: child));
}

/// A page of the vault with a title, a back button and an optional big button that stays at the bottom.
class VaultScaffold extends StatelessWidget {
  const VaultScaffold({super.key, required this.title, required this.children, this.actions = const [], this.bottom, this.physics, this.controller});
  final String title;
  final List<Widget> children, actions;
  final Widget? bottom;
  final ScrollPhysics? physics;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, surfaceTintColor: Colors.transparent, title: Text(title, style: vaultTitle(20, c.text)), titleSpacing: 0, actions: actions),
      body: Narrow(child: ListView(controller: controller, physics: physics, padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: children)),
      bottomNavigationBar: bottom == null
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.border))),
              child: SafeArea(
                top: false,
                // stays above the keyboard
                child: Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.viewInsetsOf(context).bottom), child: Narrow(hug: true, child: bottom!)),
              ),
            ),
    );
  }
}

ButtonStyle bigButton(BuildContext c) => FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52), shape: const StadiumBorder(), textStyle: Theme.of(c).textTheme.titleMedium);
ButtonStyle outlineButton(BuildContext c) => OutlinedButton.styleFrom(
  minimumSize: const Size(double.infinity, 50),
  shape: const StadiumBorder(),
  side: BorderSide(color: c.colors.accent, width: 1.6),
  foregroundColor: c.colors.accent,
  textStyle: Theme.of(c).textTheme.titleMedium,
);

class VaultCard extends StatelessWidget {
  const VaultCard({super.key, this.title, this.trailing, required this.children, this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 8)});
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: padding,
      decoration: BoxDecoration(color: c.surface, border: Border.all(color: c.border), borderRadius: BorderRadius.circular(16)),
      // rows need ink on this surface
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [Expanded(child: Text(title!, style: vaultTitle(18, c.text))), ?trailing]),
              ),
            for (final (i, w) in children.indexed) ...[if (i > 0 || title != null) Divider(color: c.border), w],
          ],
        ),
      ),
    );
  }
}

class VaultHeading extends StatelessWidget {
  const VaultHeading(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        // as wide as the page, so what follows sits at the right
        if (trailing == null) const SizedBox(width: double.infinity),
        Semantics(header: true, child: Text(text, style: vaultTitle(19, context.colors.text))),
        ?trailing,
      ],
    ),
  );
}

/// A small picture of a paper: its kind's sign, and the drawer's colour on the top edge.
class PaperThumb extends StatelessWidget {
  const PaperThumb({super.key, required this.paper, required this.today, this.big = false});
  final Paper paper;
  final DateTime today;

  /// In a drawer, with the "28 days" band; otherwise a small one for lists.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final color = paper.section.color, st = paper.status(today), look = StatusLook.of(context, st);
    final icon = Icon(paper.kind.icon, color: color, size: big ? 30 : 18);
    Widget line(double w) => FractionallySizedBox(widthFactor: w, alignment: Alignment.centerLeft, child: Container(height: big ? 3 : 2, margin: const EdgeInsets.only(top: 4), color: const Color(0xFFCFC6B6)));
    final body = paper.kind.look == PaperLook.text
        ? Padding(
            padding: EdgeInsets.all(big ? 9 : 5),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [icon, line(.95), line(.8), if (big) line(.9)]),
          )
        : Container(
            margin: EdgeInsets.all(big ? 7 : 4),
            decoration: BoxDecoration(border: Border.all(color: const Color(0xFFD9C38F))),
            alignment: Alignment.center,
            child: icon,
          );
    final days = paper.expires == null ? 0 : daysBetween(today, paper.expires!);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(big ? 6 : 5), border: big ? null : Border.all(color: const Color(0xFFD9D0C0))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: big ? 5 : 4, color: color),
          Expanded(child: body),
          if (big && (st == PaperStatus.expired || st == PaperStatus.soon))
            Container(
              color: look.bg,
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
              alignment: Alignment.center,
              child: Text(
                st == PaperStatus.expired ? 'Expired' : (days == 0 ? 'Today' : '$days ${days == 1 ? 'day' : 'days'}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w700, color: look.fg),
              ),
            ),
        ],
      ),
    );
  }
}

/// [text] with the part that matches [query] marked.
class Marked extends StatelessWidget {
  const Marked(this.text, this.query, {super.key, required this.style});
  final String text, query;
  final TextStyle style;
  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase(), at = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    if (at < 0) return Text(text, style: style);
    final look = StatusLook.of(context, PaperStatus.soon);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text.substring(0, at)),
          TextSpan(text: text.substring(at, at + q.length), style: TextStyle(backgroundColor: look.bg, color: look.fg)),
          TextSpan(text: text.substring(at + q.length)),
        ],
      ),
      style: style,
    );
  }
}

/// A paper in a list: picture or status sign, name, days left, share.
class PaperRow extends StatelessWidget {
  const PaperRow({super.key, required this.paper, required this.today, required this.onOpen, required this.onShare, this.query = '', this.inside, this.thumb = true});
  final Paper paper;
  final DateTime today;
  final VoidCallback onOpen, onShare;
  final String query;
  final String? inside;
  final bool thumb;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, t = Theme.of(context).textTheme, st = paper.status(today), look = StatusLook.of(context, st);
    final urgent = st == PaperStatus.expired || st == PaperStatus.soon;
    return InkWell(
      key: Key('paper-${paper.id}'),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            if (thumb) SizedBox(width: 48, height: 48, child: PaperThumb(paper: paper, today: today)) else Icon(look.icon, color: look.fg, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Marked(paper.name, query, style: t.titleMedium!.copyWith(fontSize: 15.5, height: 1.35)),
                  if (urgent && thumb)
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: look.bg, borderRadius: BorderRadius.circular(5)),
                      child: Text(paper.left(today), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: look.fg)),
                    )
                  else
                    Text(paper.detail(today), style: t.bodyMedium!.copyWith(fontSize: 13.5, color: c.textMuted)),
                  if (inside != null) Marked('Inside: “$inside”', query, style: t.bodyMedium!.copyWith(fontSize: 13.5, color: c.textMuted)),
                ],
              ),
            ),
            IconButton(tooltip: 'Share ${paper.name}', onPressed: onShare, icon: Icon(Icons.ios_share, size: 20, color: c.accent)),
          ],
        ),
      ),
    );
  }
}

void vaultSay(BuildContext context, String m) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));
}

/// "Government ID" as a brass label.
class BrassLabel extends StatelessWidget {
  const BrassLabel({super.key, required this.child, this.open = false, this.onTap});
  final Widget child;
  final bool open;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: open ? VaultColors.brassOpen : VaultColors.label,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: VaultColors.brass, width: 2)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: child),
  );
}
