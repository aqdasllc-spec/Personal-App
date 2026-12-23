/// Finds the end date and the number in the text read from a paper. Always a suggestion: the person confirms it.
class PaperFacts {
  const PaperFacts({this.expires, this.number = '', this.sure = false});
  final DateTime? expires;
  final String number;

  /// The date came from the passport's machine-readable lines, or stood next to words such as "valid until".
  final bool sure;
}

const _monthNames = {'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12};
final _numeric = RegExp(r'(?<!\d)(\d{1,4})\s?[./\-]\s?(\d{1,2})\s?[./\-]\s?(\d{2,4})(?!\d)');
final _dayMonth = RegExp(r'(?<!\d)(\d{1,2})(?:st|nd|rd|th)?[\s\-./]*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s\-.,/]*(\d{4})', caseSensitive: false);
final _monthDay = RegExp(r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*[\s.]*(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})', caseSensitive: false);
final _endWords = RegExp(r'expir|valid\s*(un)?til|valid\s*(up\s*)?to|valid\s*thru|validity|date of exp|ends? on|renew(al)? (by|date)', caseSensitive: false);
final _notEndWords = RegExp(r'birth|\bdob\b|issue|issued', caseSensitive: false);

DateTime? _date(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 1900 || y > 2150 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final x = DateTime(y, m, d);
  return x.month == m && x.day == d ? x : null; // 31 February is not a day
}

List<DateTime> datesIn(String line) {
  final out = <(int, DateTime)>[];
  void add(int at, DateTime? d) {
    if (d != null) out.add((at, d));
  }

  for (final m in _dayMonth.allMatches(line)) {
    add(m.start, _date(int.parse(m[3]!), _monthNames[m[2]!.toLowerCase()]!, int.parse(m[1]!)));
  }
  for (final m in _monthDay.allMatches(line)) {
    add(m.start, _date(int.parse(m[3]!), _monthNames[m[1]!.toLowerCase()]!, int.parse(m[2]!)));
  }
  for (final m in _numeric.allMatches(line)) {
    final a = int.parse(m[1]!), b = int.parse(m[2]!), c = int.parse(m[3]!);
    if (m[1]!.length == 4) {
      add(m.start, _date(a, b, c));
    } else if (m[1]!.length <= 2 && m[3]!.length != 3) {
      // day first, unless that cannot be
      add(m.start, _date(c, b, a) ?? _date(c, a, b));
    }
  }
  out.sort((x, y) => x.$1.compareTo(y.$1));
  return [for (final (_, d) in out) d];
}

int _mrzValue(int c) {
  if (c >= 48 && c <= 57) return c - 48;
  if (c >= 65 && c <= 90) return c - 55;
  return 0; // <
}

bool mrzCheck(String field, String digit) {
  const w = [7, 3, 1];
  var sum = 0;
  for (var i = 0; i < field.length; i++) {
    sum += _mrzValue(field.codeUnitAt(i)) * w[i % 3];
  }
  return '${sum % 10}' == digit;
}

/// The second machine-readable line of a passport: number and last valid day, both with a check digit.
PaperFacts? readMrz(List<String> lines, DateTime today) {
  for (final raw in lines) {
    final l = raw.toUpperCase().replaceAll(RegExp(r'[\s«]'), (raw.contains('«')) ? '<' : '');
    for (final m in RegExp(r'([A-Z0-9<]{9})(\d)([A-Z<]{3})(\d{6})(\d)([MFX<])(\d{6})(\d)').allMatches(l)) {
      if (!mrzCheck(m[1]!, m[2]!) || !mrzCheck(m[7]!, m[8]!)) continue;
      final e = m[7]!;
      final d = _date(2000 + int.parse(e.substring(0, 2)), int.parse(e.substring(2, 4)), int.parse(e.substring(4, 6)));
      if (d != null) return PaperFacts(expires: d, number: m[1]!.replaceAll('<', ''), sure: true);
    }
  }
  return null;
}

String findNumber(List<String> lines) {
  for (final l in lines) {
    final cnic = RegExp(r'(?<!\d)\d{5}-\d{7}-\d(?!\d)').firstMatch(l);
    if (cnic != null) return cnic[0]!;
  }
  final label = RegExp(r'(?:passport|licen[cs]e|card|registration|certificate|document|policy|id)\s*(?:no|number|num|#)\b\.?\s*[:#]?\s*([A-Z0-9][A-Z0-9\-/]{4,19})', caseSensitive: false);
  for (final l in lines) {
    final m = label.firstMatch(l);
    if (m != null && RegExp(r'\d').hasMatch(m[1]!)) return m[1]!;
  }
  return '';
}

PaperFacts readFacts(List<String> lines, DateTime today) {
  final mrz = readMrz(lines, today);
  if (mrz != null) return mrz;
  final number = findNumber(lines);
  // next to "valid until", "date of expiry"...: on that line after the words, or on one of the next two lines
  for (var i = 0; i < lines.length; i++) {
    final w = _endWords.firstMatch(lines[i]);
    if (w == null) continue;
    final after = datesIn(lines[i].substring(w.start));
    if (after.isNotEmpty) return PaperFacts(expires: after.last, number: number, sure: true);
    for (final n in [i + 1, i + 2]) {
      if (n >= lines.length || _notEndWords.hasMatch(lines[n])) break;
      final d = datesIn(lines[n]);
      // "issue date / expiry date" printed above two dates: the later one is the end
      if (d.isNotEmpty) return PaperFacts(expires: (d..sort()).last, number: number, sure: true);
    }
  }
  // otherwise the latest date still to come is a fair guess
  final future = [for (final l in lines) if (!_notEndWords.hasMatch(l)) ...datesIn(l)].where((d) => d.isAfter(today)).toList()..sort();
  return PaperFacts(expires: future.lastOrNull, number: number);
}

/// The boxes to black out on each page so [number] cannot be read (printed, and in a passport's machine lines).
bool lineShowsNumber(String line, String number) {
  String bare(String s) => s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final n = bare(number);
  return n.length >= 4 && bare(line).contains(n);
}
