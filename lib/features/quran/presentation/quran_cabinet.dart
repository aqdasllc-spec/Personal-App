import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../design_system/tokens.dart';
import '../application/quran_audio.dart';
import '../application/quran_providers.dart';
import '../data/quran_data.dart';
import '../domain/daily.dart';
import '../domain/khatm.dart';
import 'cabinet_painters.dart';
import 'daily_share.dart';
import 'daily_sheet.dart';
import 'quran_style.dart';

/// Home's Quran card: the ayah or hadith of the day set large in the middle, its controls, and the Quran in its lit
/// niche (tap it: the lamp comes on and it opens).
class QuranCabinet extends ConsumerStatefulWidget {
  const QuranCabinet({super.key, this.now});

  /// Today (tests pass a fixed date).
  final DateTime? now;

  @override
  ConsumerState<QuranCabinet> createState() => _QuranCabinetState();
}

class _QuranCabinetState extends ConsumerState<QuranCabinet> with SingleTickerProviderStateMixin {
  late final AnimationController _light = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));
  bool _hadith = false;
  bool _opening = false;

  @override
  void dispose() {
    _light.dispose();
    super.dispose();
  }

  Future<void> _openQuran() async {
    if (_opening) return;
    _opening = true;
    HapticFeedback.lightImpact();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _light.value = 1;
    } else {
      await _light.animateTo(1, curve: Curves.easeOutCubic);
    }
    if (!mounted) return;
    await context.push(Routes.quran);
    if (!mounted) return;
    _opening = false;
    if (reduce) {
      _light.value = 0;
    } else {
      await _light.animateTo(0, duration: const Duration(milliseconds: 900), curve: Curves.easeIn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(dailyLangProvider);
    final urdu = lang == DailyLang.urdu;
    final quran = ref.watch(quranDataProvider).value;
    final hadiths = ref.watch(hadithDataProvider).value;
    final last = ref.watch(quranLastReadProvider);
    final now = widget.now ?? DateTime.now();

    final c = context.colors;
    return Semantics(
      container: true,
      label: urdu ? 'قرآن مجید' : 'The Holy Quran',
      child: Material(
        key: const Key('quran-cabinet'),
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _controls(urdu, quran, now),
              _daily(urdu, quran, hadiths, now),
              const SizedBox(height: 8),
              Divider(height: 1, color: c.border),
              _niche(urdu, quran, last),
            ],
          ),
        ),
      ),
    );
  }

  /// Ayah or Hadith on the left; the other language, Listen and Share on the right.
  Widget _controls(bool urdu, QuranData? q, DateTime now) {
    final d = q == null || _hadith ? null : dailyAyah(q, now);
    final c = context.colors;
    final audio = ref.watch(quranAudioProvider);
    final mine = d != null && audio.active && audio.surah == d.surah.number && (audio.ayah ?? 0) >= d.from && (audio.ayah ?? 0) <= d.to;
    final playing = mine && audio.playing;
    return Padding(
      padding: EdgeInsets.zero,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            children: [
              _Pill(
                key: const Key('daily-tab-ayah'),
                label: urdu ? 'آیت' : 'Ayah',
                semantics: urdu ? 'آج کی آیت' : 'Ayah of the day',
                selected: !_hadith,
                onTap: () => setState(() => _hadith = false),
              ),
              _Pill(
                key: const Key('daily-tab-hadith'),
                label: urdu ? 'حدیث' : 'Hadith',
                semantics: urdu ? 'آج کی حدیث' : 'Hadith of the day',
                selected: _hadith,
                onTap: () => setState(() => _hadith = true),
              ),
            ],
          ),
          Wrap(
            children: [
              // one button that names the language it changes to
              _Pill(
                key: Key(urdu ? 'daily-lang-english' : 'daily-lang-urdu'),
                label: urdu ? 'English' : 'اردو',
                semantics: urdu ? 'Show in English' : 'Show in Urdu',
                selected: false,
                onTap: () => ref.read(dailyLangProvider.notifier).set(urdu ? DailyLang.english : DailyLang.urdu),
              ),
              if (d != null)
                IconButton(
                  key: const Key('daily-listen'),
                  tooltip: playing ? (urdu ? 'روکیں' : 'Pause') : (urdu ? 'سنیں' : 'Listen'),
                  color: c.textMuted,
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow_outlined),
                  onPressed: () {
                    final a = ref.read(quranAudioProvider.notifier);
                    mine ? a.toggle() : a.playFrom(q!, d.surah.number, d.from, to: d.to);
                  },
                ),
              IconButton(
                key: const Key('daily-share'),
                tooltip: urdu ? 'تصویر بھیجیں' : 'Share as a picture',
                color: c.textMuted,
                icon: const Icon(Icons.ios_share, size: 21),
                onPressed: q == null ? null : () => showDailyShare(context, hadith: _hadith, now: now),
              ),
            ],
          ),
          if (mine && audio.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(audio.error!, style: TextStyle(color: c.danger, fontSize: 13)),
            ),
        ],
      ),
    );
  }

  static String _khatmLine(KhatmPlan p, bool urdu) {
    final t = khatmToday(p, DateTime.now());
    if (t.status == KhatmStatus.finished) return urdu ? 'ختم مکمل، ماشاء اللہ' : 'Khatm complete';
    if (t.status == KhatmStatus.doneToday) return urdu ? 'آج کا حصہ مکمل ✓' : "Today's portion done ✓";
    return urdu ? 'آج: صفحہ ${urduDigits(t.from)}–${urduDigits(t.to)}' : 'Today: p. ${t.from}–${t.to}';
  }

  Widget _niche(bool urdu, QuranData? q, (int, int)? last) {
    final khatm = ref.watch(khatmProvider);
    final lastName = q != null && last != null && q.valid(last.$1, last.$2) ? q.surah(last.$1) : null;
    final c = context.colors;
    final small = urdu
        ? urduText(12, color: c.textMuted).copyWith(height: 1.6)
        : TextStyle(color: c.textMuted, fontSize: 13, height: 1.3);
    return Semantics(
      button: true,
      label: urdu ? 'قرآن کھولیں' : 'Open the Quran',
      child: InkWell(
        key: const Key('quran-open'),
        onTap: _openQuran,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Directionality(
            textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  height: 52,
                  child: FittedBox(
                    child: AnimatedBuilder(
                      animation: _light,
                      builder: (_, _) => CustomPaint(
                        size: const Size(100, 114),
                        painter: NichePainter(light: _light.value, lift: _light.value),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        urdu ? 'قرآن پڑھیں' : 'Read the Quran',
                        style: urdu
                            ? urduText(14, color: c.text, weight: FontWeight.w600).copyWith(height: 1.6)
                            : TextStyle(color: c.text, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      if (khatm != null)
                        Text(_khatmLine(khatm, urdu), key: const Key('khatm-label'), style: small)
                      else if (lastName != null)
                        Text(
                          urdu
                              ? 'جاری: ${lastName.arabic.replaceAll('سُوْرَةُ ', '')} ${urduDigits(last!.$2)}'
                              : 'Continue ${lastName.name} ${last!.$1}:${last.$2}',
                          key: const Key('quran-continue-label'),
                          style: small,
                        ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: c.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _daily(bool urdu, QuranData? q, HadithData? h, DateTime now) {
    Widget body;
    if (!_hadith) {
      if (q == null) {
        body = _loading(urdu);
      } else {
        final d = dailyAyah(q, now);
        final translation = (urdu ? d.urdu : d.english).join(' ');
        body = _DailyText(
          key: ValueKey('ayah-${d.ref}-$urdu'),
          arabic: d.arabic.join(' '),
          arabicIsQuran: true,
          translation: translation,
          urdu: urdu,
          translationRtl: !urdu || q.urduRtl,
          reference: urdu ? '${d.surah.arabic} · ${_urduRef(d)}' : '${d.surah.name} ${d.ref}',
        );
      }
    } else {
      if (h == null) {
        body = _loading(urdu);
      } else {
        final d = dailyHadith(h, now);
        body = _DailyText(
          key: ValueKey('hadith-${d.number}-$urdu'),
          translation: urdu ? d.urduSaying : d.english,
          urdu: urdu,
          reference: urdu ? d.referenceUrdu : d.reference,
        );
      }
    }
    return Semantics(
      button: true,
      label: urdu ? 'مکمل پڑھیں' : 'Read in full',
      child: GestureDetector(
        key: const Key('daily-open'),
        behavior: HitTestBehavior.opaque,
        onTap: q == null || h == null ? null : () => showDailySheet(context, hadith: _hadith, now: widget.now ?? DateTime.now()),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
          child: _FadeIn(key: body.key, child: body),
        ),
      ),
    );
  }

  static String _urduRef(DailyAyah d) =>
      d.from == d.to ? 'آیت ${urduDigits(d.from)}' : 'آیات ${urduDigits(d.from)}–${urduDigits(d.to)}';

  Widget _loading(bool urdu) => Center(
    heightFactor: 4,
    child: Text(
      urdu ? 'لوڈ ہو رہا ہے…' : 'Loading…',
      style: urdu ? urduText(12, color: context.colors.textMuted) : TextStyle(color: context.colors.textMuted, fontSize: 13),
    ),
  );
}

/// A slim pill with a full 48-pixel-high tap area.
class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.semantics,
    required this.selected,
    required this.onTap,
  });
  final String label, semantics;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isUrdu = RegExp(r'[\u0600-\u06FF]').hasMatch(label);
    final c = context.colors;
    final fg = selected ? c.accent : c.textMuted;
    return Semantics(
      button: true,
      selected: selected,
      label: semantics,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Center(
              widthFactor: 1,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.symmetric(horizontal: 11, vertical: isUrdu ? 0 : 6),
                decoration: BoxDecoration(color: selected ? c.accentSoft : null, borderRadius: BorderRadius.circular(999)),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isUrdu
                      ? urduText(13, color: fg, weight: FontWeight.w700).copyWith(height: 1.7)
                      : TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg, height: 1.2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The day's text in the card: Arabic (ayah only), then the translation, then the reference. Long texts are cut
/// with "…"; tapping opens everything.
class _DailyText extends StatelessWidget {
  const _DailyText({
    super.key,
    this.arabic,
    this.arabicIsQuran = false,
    required this.translation,
    required this.urdu,
    required this.reference,
    this.translationRtl = true,
  });
  final String? arabic;
  final bool arabicIsQuran, urdu;

  /// False when the Urdu translation is Roman Urdu (English letters).
  final bool translationRtl;
  final String translation, reference;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final nastaliq = urdu && translationRtl;
    // a long ayah is set a little smaller, so most are shown in full
    final n = arabic?.length ?? 0;
    final size = n < 130 ? 28.0 : (n < 260 ? 24.0 : 21.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (arabic != null)
          Text(
            arabic!,
            key: const Key('daily-arabic'),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: quranArabic(size, color: c.text).copyWith(height: 1.85),
          ),
        if (arabic != null) const SizedBox(height: 6),
        Text.rich(
          nastaliq
              ? urduSpan(translation, urduText(14.5, color: c.text).copyWith(height: 2.1))
              : TextSpan(
                  text: translation,
                  style: TextStyle(fontFamily: 'Newsreader', color: c.text, fontSize: 17, height: 1.45),
                ),
          key: const Key('daily-translation'),
          textDirection: nastaliq ? TextDirection.rtl : TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        Text(
          reference,
          key: const Key('daily-reference'),
          textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
          textAlign: TextAlign.center,
          style: urdu
              ? urduText(12, color: c.brass).copyWith(height: 1.7)
              : TextStyle(color: c.brass, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// Fades its child in when it first appears (a new key = a new fade); nothing of the previous content stays behind.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
      builder: (_, v, c) => Opacity(opacity: v, child: c),
      child: child,
    );
  }
}
