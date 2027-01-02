import 'package:flutter/material.dart' show Color, IconData, Icons;

/// The drawers of the vault.
enum VaultSection {
  id('Government ID', Color(0xFF1F6B57)),
  education('Education', Color(0xFF2B5C8A)),
  career('Career and CV', Color(0xFFB4501E)),
  medical('Medical', Color(0xFFA8324A)),
  money('Money and tax', Color(0xFF6B7A1E)),
  home('Home and vehicle', Color(0xFF5B4A9C)),
  family('Family', Color(0xFF8A5A12)),
  photo('Photo and signature', Color(0xFF1F6B57));

  const VaultSection(this.label, this.color);
  final String label;
  final Color color;
  static VaultSection of(String? name) => values.asNameMap()[name] ?? VaultSection.id;
}

/// How a paper is drawn when it is small.
enum PaperLook { card, certificate, text }

/// What kind of paper this is: decides its picture, its drawer, when to remind, and which packs it belongs to.
enum PaperKind {
  passport('Passport', VaultSection.id, PaperLook.card, Icons.flight_takeoff, 'passport'),
  nationalId('National ID card', VaultSection.id, PaperLook.card, Icons.badge_outlined, r'national id|identity card|\bcnic\b|\bnicop\b|\biqama\b|aadhaar|emirates id|\bid card\b|residen(ce|t) (card|permit)'),
  licence('Driving licence', VaultSection.id, PaperLook.card, Icons.directions_car_outlined, r'driv\w* licen[cs]e|driver'),
  visa('Visa', VaultSection.id, PaperLook.card, Icons.public, r'\bvisa\b'),
  domicile('Domicile certificate', VaultSection.id, PaperLook.certificate, Icons.location_on_outlined, 'domicile'),
  degree('Degree certificate', VaultSection.education, PaperLook.certificate, Icons.school_outlined, r'degree|diploma|bachelor|master|\bbsc\b|\bmsc\b|\bphd\b'),
  transcript('Transcript', VaultSection.education, PaperLook.text, Icons.bar_chart, 'transcript|mark ?sheet|marks sheet|result card'),
  school('School certificate', VaultSection.education, PaperLook.certificate, Icons.account_balance_outlined, r'school|matric|\bssc\b|\bhssc\b|intermediate'),
  languageTest('Language test result', VaultSection.education, PaperLook.certificate, Icons.chat_outlined, r'ielts|toefl|\bpte\b|language test|english test'),
  training('Training certificate', VaultSection.education, PaperLook.certificate, Icons.workspace_premium_outlined, r'training|course|first aid|fire safety|osha|nebosh|iosh|certificate of'),
  registration('Professional registration', VaultSection.education, PaperLook.certificate, Icons.engineering_outlined, r'registration card|engineer\w* (council|registration)|professional licen|\bpec\b'),
  cv('CV', VaultSection.career, PaperLook.text, Icons.person_outline, r'\bcv\b|resume|résumé|curriculum'),
  coverLetter('Cover letter', VaultSection.career, PaperLook.text, Icons.mail_outline, 'cover letter'),
  experience('Experience letter', VaultSection.career, PaperLook.text, Icons.work_outline, 'experience'),
  offer('Offer letter', VaultSection.career, PaperLook.text, Icons.fact_check_outlined, 'offer letter|appointment letter|contract'),
  reference('Reference letter', VaultSection.career, PaperLook.text, Icons.star_outline, 'reference|recommendation'),
  healthCard('Health insurance card', VaultSection.medical, PaperLook.card, Icons.health_and_safety_outlined, 'health (card|insurance)|medical insurance'),
  vaccination('Vaccination record', VaultSection.medical, PaperLook.text, Icons.vaccines_outlined, 'vaccin|immuni[sz]ation'),
  medicalReport('Medical report', VaultSection.medical, PaperLook.text, Icons.water_drop_outlined, r'blood|lab report|medical|prescription|x-?ray|\bmri\b'),
  tax('Tax return', VaultSection.money, PaperLook.text, Icons.receipt_long_outlined, r'\btax\b|\bntn\b'),
  salary('Salary slip', VaultSection.money, PaperLook.text, Icons.payments_outlined, 'salary|pay ?slip'),
  bank('Bank statement', VaultSection.money, PaperLook.text, Icons.account_balance_wallet_outlined, 'bank|statement'),
  insurance('Vehicle insurance', VaultSection.home, PaperLook.text, Icons.car_crash_outlined, 'insurance|takaful'),
  vehicle('Vehicle registration', VaultSection.home, PaperLook.text, Icons.car_rental_outlined, 'vehicle|registration book|car registration'),
  property('Property or rent paper', VaultSection.home, PaperLook.text, Icons.house_outlined, 'property|rent|lease|tenancy|utility|electricity|gas bill'),
  birth('Birth certificate', VaultSection.family, PaperLook.certificate, Icons.child_care_outlined, 'birth|b-?form'),
  marriage('Marriage certificate', VaultSection.family, PaperLook.certificate, Icons.favorite_border, 'marriage|nikah'),
  family('Family registration', VaultSection.family, PaperLook.certificate, Icons.family_restroom, r'family|\bfrc\b'),
  photo('Passport-size photo', VaultSection.photo, PaperLook.card, Icons.portrait_outlined, r'passport[- ]size|\bphoto'),
  signature('Signature', VaultSection.photo, PaperLook.text, Icons.draw_outlined, 'signature'),
  other('Paper', VaultSection.id, PaperLook.text, Icons.description_outlined, r'$^');

  const PaperKind(this.label, this.section, this.look, this.icon, this.pattern);
  final String label;
  final VaultSection section;
  final PaperLook look;
  final IconData icon;

  /// Words in the paper's name that give the kind away.
  final String pattern;

  static PaperKind of(String? name) => values.asNameMap()[name] ?? PaperKind.other;

  /// The kind a name suggests ("My IELTS result" -> language test).
  static PaperKind guess(String name) {
    final n = name.toLowerCase();
    // the photo and the visa are named with words that also appear in other names
    for (final k in [photo, signature, coverLetter, ...values]) {
      if (RegExp(k.pattern).hasMatch(n)) return k;
    }
    return other;
  }

  /// Days before the end that matter; at the first one "Renew soon" starts and the phone reminds once.
  List<int> get leadDays => switch (this) {
    passport || visa => const [183, 91, 30],
    insurance || healthCard => const [60, 14],
    _ => const [90, 30, 7],
  };

  String get leadLabel => switch (this) {
    passport || visa => 'Once 6 months before, and once on the last day',
    insurance || healthCard => 'Once 2 months before, and once on the last day',
    _ => 'Once 3 months before, and once on the last day',
  };

  bool get usuallyEnds => switch (this) {
    passport || nationalId || licence || visa || languageTest || training || registration || healthCard || insurance => true,
    _ => false,
  };
}

enum PaperStatus { expired, soon, valid, noExpiry }

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [from] to [to] (daylight saving does not matter).
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

PaperStatus statusFor(DateTime? expires, int soonDays, DateTime today) {
  if (expires == null) return PaperStatus.noExpiry;
  final d = daysBetween(today, expires);
  if (d < 0) return PaperStatus.expired;
  return d <= soonDays ? PaperStatus.soon : PaperStatus.valid;
}

String _n(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';

/// "Expired 50 days ago", "Ends today", "142 days left", "4 years 7 months left", "No expiry".
String leftLabel(DateTime? expires, DateTime today) {
  if (expires == null) return 'No expiry';
  final d = daysBetween(today, expires);
  if (d == 0) return 'Ends today';
  final a = d.abs();
  final String span;
  if (a >= 730) {
    final months = (a / 30.4375).floor();
    final y = months ~/ 12, m = months % 12;
    span = m == 0 ? _n(y, 'year') : '${_n(y, 'year')} ${_n(m, 'month')}';
  } else {
    span = _n(a, 'day');
  }
  return d < 0 ? 'Expired $span ago' : '$span left';
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
String longDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// One stored page file (a picture, or a whole PDF).
class PaperFile {
  const PaperFile({required this.id, required this.isPdf, required this.pages, required this.bytes});
  final String id;
  final bool isPdf;
  final int pages;
  final int bytes;
  Map<String, Object?> toJson() => {'id': id, 'pdf': isPdf, 'pages': pages, 'bytes': bytes};
  static PaperFile fromJson(Map<String, dynamic> j) =>
      PaperFile(id: j['id'] as String, isPdf: j['pdf'] == true, pages: (j['pages'] as int?) ?? 1, bytes: (j['bytes'] as int?) ?? 0);
}

/// A line of text read from a page, and where it is (fractions of the page).
class PaperLine {
  const PaperLine(this.page, this.text, this.box);

  /// Page number over the whole paper, from 0.
  final int page;
  final String text;

  /// left, top, right, bottom.
  final List<double> box;
  Map<String, Object?> toJson() => {'p': page, 't': text, 'b': box};
  static PaperLine fromJson(Map<String, dynamic> j) =>
      PaperLine((j['p'] as int?) ?? 0, (j['t'] as String?) ?? '', [for (final v in (j['b'] as List? ?? const [])) (v as num).toDouble()]);
}

class ShareNote {
  const ShareNote(this.at, this.purpose);
  final DateTime at;
  final String purpose;
}

class Paper {
  const Paper({
    required this.id,
    required this.name,
    required this.kind,
    required this.section,
    required this.addedAt,
    this.number = '',
    this.expires,
    this.files = const [],
    this.lines = const [],
    this.shares = const [],
    this.archivedAt,
    this.deletedAt,
  });
  final String id, name, number;
  final PaperKind kind;
  final VaultSection section;

  /// The last valid day; null = this paper never runs out.
  final DateTime? expires;
  final List<PaperFile> files;
  final List<PaperLine> lines;
  final List<ShareNote> shares;
  final DateTime addedAt;
  final DateTime? archivedAt, deletedAt;

  bool get active => archivedAt == null && deletedAt == null;
  int get pageCount => files.fold(0, (a, f) => a + f.pages);
  int get soonDays => kind.leadDays.first;
  PaperStatus status(DateTime today) => statusFor(expires, soonDays, today);
  String left(DateTime today) => leftLabel(expires, today);

  /// The line under the name: "142 days left, ends 14 May 2027" or "2 pages".
  String detail(DateTime today) {
    final e = expires;
    if (e == null) return _n(pageCount, 'page');
    final past = daysBetween(today, e) < 0;
    return '${left(today)}, ${past ? 'ended' : 'ends'} ${longDate(e)}';
  }

  Paper copyWith({
    String? name,
    String? number,
    PaperKind? kind,
    VaultSection? section,
    DateTime? Function()? expires,
    List<PaperFile>? files,
    List<PaperLine>? lines,
    List<ShareNote>? shares,
    DateTime? Function()? archivedAt,
    DateTime? Function()? deletedAt,
  }) => Paper(
    id: id,
    name: name ?? this.name,
    number: number ?? this.number,
    kind: kind ?? this.kind,
    section: section ?? this.section,
    expires: expires == null ? this.expires : expires(),
    files: files ?? this.files,
    lines: lines ?? this.lines,
    shares: shares ?? this.shares,
    addedAt: addedAt,
    archivedAt: archivedAt == null ? this.archivedAt : archivedAt(),
    deletedAt: deletedAt == null ? this.deletedAt : deletedAt(),
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'number': number,
    'kind': kind.name,
    'section': section.name,
    'expires': expires == null ? null : dayKeyOf(expires!),
    'files': [for (final f in files) f.toJson()],
    'lines': [for (final l in lines) l.toJson()],
    'shares': [for (final s in shares) {'at': s.at.millisecondsSinceEpoch, 'for': s.purpose}],
    'added': addedAt.millisecondsSinceEpoch,
    'archived': archivedAt?.millisecondsSinceEpoch,
    'deleted': deletedAt?.millisecondsSinceEpoch,
  };

  static Paper fromJson(String id, Map<String, dynamic> j) {
    DateTime? ms(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
    return Paper(
      id: id,
      name: (j['name'] as String?) ?? 'Paper',
      number: (j['number'] as String?) ?? '',
      kind: PaperKind.of(j['kind'] as String?),
      section: VaultSection.of(j['section'] as String?),
      expires: dayFromKey(j['expires'] as int?),
      files: [for (final f in (j['files'] as List? ?? const [])) PaperFile.fromJson(f as Map<String, dynamic>)],
      lines: [for (final l in (j['lines'] as List? ?? const [])) PaperLine.fromJson(l as Map<String, dynamic>)],
      shares: [for (final s in (j['shares'] as List? ?? const [])) ShareNote(ms((s as Map)['at']) ?? DateTime(2000), (s['for'] as String?) ?? '')],
      addedAt: ms(j['added']) ?? DateTime(2000),
      archivedAt: ms(j['archived']),
      deletedAt: ms(j['deleted']),
    );
  }
}

/// Days as 20270514: a calendar day, free of time zones.
int dayKeyOf(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
DateTime? dayFromKey(int? k) => k == null ? null : DateTime(k ~/ 10000, k ~/ 100 % 100, k % 100);

/// Most urgent first: expired, then what ends soonest, then papers without an end, by name.
int byUrgency(Paper a, Paper b, DateTime today) {
  final s = a.status(today).index.compareTo(b.status(today).index);
  if (s != 0) return s;
  final x = a.expires, y = b.expires;
  if (x != null && y != null && x != y) return x.compareTo(y);
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// A paper found by a search, and the words inside it that matched (when the name did not).
class PaperHit {
  const PaperHit(this.paper, {this.inside});
  final Paper paper;
  final String? inside;
}

/// Searches names, drawers and the words read from inside the papers. Best match first.
List<PaperHit> searchPapers(List<Paper> papers, String query, DateTime today) {
  final q = query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final sorted = [...papers]..sort((a, b) => byUrgency(a, b, today));
  if (q.isEmpty) return [for (final p in sorted) PaperHit(p)];
  final ranked = <(int, PaperHit)>[];
  for (final p in sorted) {
    final n = p.name.toLowerCase();
    if (n.startsWith(q)) {
      ranked.add((0, PaperHit(p)));
    } else if (n.contains(q)) {
      ranked.add((1, PaperHit(p)));
    } else if (p.section.label.toLowerCase().contains(q) || p.kind.label.toLowerCase().contains(q)) {
      ranked.add((2, PaperHit(p)));
    } else {
      final compact = q.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (compact.length >= 3 && p.number.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '').contains(compact)) {
        ranked.add((2, PaperHit(p)));
        continue;
      }
      final line = p.lines.where((l) => l.text.toLowerCase().contains(q)).firstOrNull;
      if (line != null) ranked.add((3, PaperHit(p, inside: snippet(line.text, q))));
    }
  }
  // stable: urgency order is kept within a rank
  final out = <PaperHit>[];
  for (var r = 0; r < 4; r++) {
    out.addAll([for (final (k, h) in ranked) if (k == r) h]);
  }
  return out;
}

/// About 40 characters of [text] around the first [q].
String snippet(String text, String q) {
  final t = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (t.length <= 44) return t;
  final at = t.toLowerCase().indexOf(q.toLowerCase());
  if (at < 0) return '${t.substring(0, 40)}…';
  var from = (at - 14).clamp(0, t.length), to = (from + 40).clamp(0, t.length);
  if (to < at + q.length) to = (at + q.length).clamp(0, t.length);
  return '${from > 0 ? '…' : ''}${t.substring(from, to).trim()}${to < t.length ? '…' : ''}';
}

/// Papers usually asked for together.
enum PaperPack {
  job('Job application', Icons.work_outline, [PaperKind.cv, PaperKind.coverLetter, PaperKind.experience, PaperKind.degree, PaperKind.nationalId]),
  visa('Visa', Icons.flight_takeoff, [PaperKind.passport, PaperKind.nationalId, PaperKind.bank, PaperKind.salary, PaperKind.family, PaperKind.photo]),
  university('University', Icons.school_outlined, [PaperKind.degree, PaperKind.transcript, PaperKind.school, PaperKind.languageTest, PaperKind.passport, PaperKind.photo]);

  const PaperPack(this.label, this.icon, this.kinds);
  final String label;
  final IconData icon;
  final List<PaperKind> kinds;
}

class PackState {
  const PackState(this.papers, this.missing, this.expired);
  final List<Paper> papers;
  final List<PaperKind> missing;
  final List<Paper> expired;
  bool get ready => missing.isEmpty && expired.isEmpty;

  String get line {
    final total = papers.length + missing.length + expired.length;
    if (ready) return 'All $total papers ready';
    final parts = [
      if (missing.isNotEmpty) 'needs ${missing.map((k) => k == PaperKind.cv ? 'CV' : k.label.toLowerCase()).join(', ')}',
      if (expired.isNotEmpty) '${expired.map((p) => p.name).join(', ')} expired',
    ];
    return '${papers.length} of $total, ${parts.join('; ')}';
  }
}

PackState packState(PaperPack pack, List<Paper> papers, DateTime today) {
  final have = <Paper>[], missing = <PaperKind>[], expired = <Paper>[];
  for (final k in pack.kinds) {
    final of = papers.where((p) => p.active && p.kind == k).toList()..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    final good = of.where((p) => p.status(today) != PaperStatus.expired).firstOrNull;
    if (good != null) {
      have.add(good);
    } else if (of.isNotEmpty) {
      expired.add(of.first);
    } else {
      missing.add(k);
    }
  }
  return PackState(have, missing, expired);
}

/// Why a copy is being sent; sets sensible protection to start from.
enum SharePurpose {
  visa('Visa or travel', 'Only for visa application', hide: false, mark: true, password: false, why: 'Number shown: visa offices need it.'),
  job('Job', 'Only for job application', hide: true, mark: true, password: false, why: 'Number hidden: an employer rarely needs it at first.'),
  bank('Bank or SIM', 'Only for account opening', hide: false, mark: true, password: false, why: 'Number shown: they check it against records.'),
  university('University', 'Only for admission', hide: false, mark: true, password: false, why: 'Number shown: it goes on your file.'),
  person('Someone I know', 'Shared privately', hide: true, mark: false, password: true, why: 'Number hidden, and the copy asks for a password.');

  const SharePurpose(this.label, this.words, {required this.hide, required this.mark, required this.password, required this.why});
  final String label, words, why;
  final bool hide, mark, password;

  /// For the sharing history: "2 December 2026, for a visa or travel".
  String get note => switch (this) {
    visa => 'for a visa or travel',
    job => 'for a job',
    bank => 'for a bank or SIM',
    university => 'for a university',
    person => 'for someone you know',
  };
}
