import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/tokens.dart';
import '../presentation/quran_style.dart';
import '../presentation/share_picture.dart';
import 'fasts.dart';
import 'night.dart';
import 'prayer.dart';
import 'prayer_providers.dart';
import 'prayer_ui.dart';

const _monthsUrdu = ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'];
const _daysUrdu = ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'];

/// The whole of Ramadan on one page, the end of sehri and iftar for every day, to look at or to send as a picture.
class RamadanTimetablePage extends ConsumerStatefulWidget {
  const RamadanTimetablePage({super.key, this.now});
  final DateTime Function()? now;
  @override
  ConsumerState<RamadanTimetablePage> createState() => _RamadanTimetablePageState();
}

class _RamadanTimetablePageState extends ConsumerState<RamadanTimetablePage> {
  final _picture = GlobalKey();
  bool _urdu = false, _place = true, _busy = false;

  Future<void> _share(int year) async {
    setState(() => _busy = true);
    try {
      await sharePicture(ref, _picture, name: 'ramadan-$year', subject: 'Ramadan $year: sehri and iftar');
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not share the picture. Please try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(prayerSettingsProvider), now = (widget.now ?? DateTime.now)();
    final days = ramadanDays(now, s.hijriOffset), year = hijriDate(days.first, s.hijriOffset).year;
    final t = Theme.of(context).textTheme, c = context.colors;
    if (!s.hasLocation) return const PrayerScaffold(title: 'Ramadan timetable', children: [Text('Set your place in Prayer times first.')]);
    return PrayerScaffold(
      title: 'Ramadan timetable',
      listKey: const Key('ramadan-timetable'),
      children: [
        CellRow<bool>(
          cells: const [('timetable-english', false, 'English'), ('timetable-urdu', true, 'اردو')],
          chosen: {_urdu},
          onTap: (v) => setState(() => _urdu = v),
        ),
        const SizedBox(height: Space.s12),
        FittedBox(
          child: RepaintBoundary(
            key: _picture,
            // always the same picture, whatever the phone's letter size: it is meant to be sent
            child: MediaQuery.withNoTextScaling(
              child: TimetableCard(days: days, year: year, today: DateTime(now.year, now.month, now.day), settings: s, urdu: _urdu, place: _place),
            ),
          ),
        ),
        const SizedBox(height: Space.s16),
        FilledButton.icon(
          key: const Key('timetable-share'),
          onPressed: _busy ? null : () => _share(year),
          icon: const Icon(Icons.share_outlined),
          label: const Text('Share as a picture'),
        ),
        const SizedBox(height: Space.s8),
        if (s.place.isNotEmpty)
          Group(
            children: [
              SwitchRow(switchKey: const Key('timetable-place'), title: 'Show the place', subtitle: 'The times are for ${s.place}. They do not fit another city.', value: _place, onChanged: (v) => setState(() => _place = v)),
            ],
          ),
        Text('Worked out with your own prayer time settings. If Ramadan begins on another day where you are, change it under Moon sighting and share again.', style: t.bodySmall?.copyWith(fontSize: 13, color: c.textMuted)),
      ],
    );
  }
}

/// The picture: 420 wide.
class TimetableCard extends StatelessWidget {
  const TimetableCard({super.key, required this.days, required this.year, required this.today, required this.settings, required this.urdu, required this.place});
  final List<DateTime> days;
  final int year;
  final DateTime today;
  final PrayerSettings settings;
  final bool urdu, place;

  @override
  Widget build(BuildContext context) {
    TextStyle style(double size, Color color, [FontWeight w = FontWeight.w500]) => urdu ? urduText(size - 1.5, color: color, weight: w).copyWith(height: 1.9) : prayerText(size, color, weight: w);
    // figures stay in one shape and in columns, in both languages
    TextStyle figures(double size, Color color, [FontWeight w = FontWeight.w600]) => prayerText(size, color, weight: w);
    final ml = MaterialLocalizations.of(context);
    // the moon may give a day more than the calendar
    final maybe = days.length == 29 ? DateTime(days.last.year, days.last.month, days.last.day + 1) : null;

    Widget line(List<Widget> cells, {Color? back, double height = 25}) => Container(
      height: height,
      color: back,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          SizedBox(width: 44, child: Center(child: cells[0])),
          Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: Padding(padding: const EdgeInsetsDirectional.only(start: 10), child: cells[1]))),
          SizedBox(width: 108, child: Center(child: cells[2])),
          SizedBox(width: 96, child: Center(child: cells[3])),
        ],
      ),
    );

    return Directionality(
      textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        key: const Key('timetable-card'),
        width: 420,
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Night.top, Night.bottom])),
        padding: const EdgeInsets.fromLTRB(0, 20, 0, 16),
        child: Column(
          children: [
            Text('رَمَضَان مُبَارَك', textDirection: TextDirection.rtl, style: arabicText(34, color: Night.goldLight).copyWith(height: 1.5)),
            Text(urdu ? 'سحر و افطار ${urduDigits(year)} ھ' : 'Sehri and iftar · $year AH', style: style(17, Night.text, FontWeight.w600)),
            if (place && settings.place.isNotEmpty) Text(settings.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: figures(14, Night.muted, FontWeight.w500)),
            const SizedBox(height: 12),
            line(
              [
                Text(urdu ? 'روزہ' : 'Fast', style: style(13, Night.muted)),
                Text(urdu ? 'تاریخ' : 'Date', style: style(13, Night.muted)),
                Text(urdu ? 'ختمِ سحر' : 'Sehri ends', style: style(13, Night.muted)),
                Text(urdu ? 'افطار' : 'Iftar', style: style(13, Night.muted)),
              ],
              height: 32,
            ),
            for (final (i, d) in [...days, ?maybe].indexed)
              Builder(
                builder: (_) {
                  final at = prayerDay(settings, d).times, friday = d.weekday == DateTime.friday, isToday = d == today;
                  final dim = d == maybe, color = dim ? Night.muted : (friday ? Night.goldLight : Night.soft), white = dim ? Night.muted : Night.text;
                  return line(
                    [
                      Text(urdu ? urduDigits(i + 1) : '${i + 1}', style: figures(14.5, dim ? Night.muted : Night.gold, FontWeight.w700)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(width: urdu ? 58 : 40, child: Text(urdu ? _daysUrdu[d.weekday - 1] : ml.formatMediumDate(d).split(',').first, maxLines: 1, softWrap: false, style: urdu ? urduText(11.5, color: color, weight: FontWeight.w600).copyWith(height: 1.7) : figures(14.5, color))),
                          Text(
                            urdu ? '${urduDigits(d.day)} ${_monthsUrdu[d.month - 1]}' : ml.formatMediumDate(d).split(',').last.trim(),
                            maxLines: 1,
                            softWrap: false,
                            style: urdu ? urduText(11.5, color: color, weight: FontWeight.w600).copyWith(height: 1.7) : figures(14.5, color, FontWeight.w500),
                          ),
                        ],
                      ),
                      ),
                      Text(hm(context, at[Prayer.fajr]!), textDirection: TextDirection.ltr, style: figures(14.5, white)),
                      Text(hm(context, at[Prayer.maghrib]!), textDirection: TextDirection.ltr, style: figures(14.5, white)),
                    ],
                    back: isToday ? Night.gold.withValues(alpha: .22) : (i.isOdd ? null : const Color(0x0DFFFFFF)),
                  );
                },
              ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                urdu
                    ? 'اوقات حساب سے ہیں۔ چاند کے مطابق تاریخ ایک دن بدل سکتی ہے؛ اپنی مسجد کے اعلان پر عمل کریں۔${maybe == null ? '' : ' تیسواں روزہ چاند نظر نہ آنے پر۔'}'
                    : 'Calculated times. The dates may move by a day with the moon: follow your masjid.${maybe == null ? '' : ' A 30th fast only if the moon is not seen.'}',
                textAlign: TextAlign.center,
                style: style(12.5, Night.muted),
              ),
            ),
            const SizedBox(height: 4),
            Text('Auraaq', textDirection: TextDirection.ltr, style: figures(12.5, Night.gold)),
          ],
        ),
      ),
    );
  }
}
