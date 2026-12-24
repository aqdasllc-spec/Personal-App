import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:auraaq/features/vault/domain/paper.dart';
import 'package:auraaq/features/vault/domain/paper_reading.dart';

Paper paper(String name, PaperKind kind, {DateTime? expires, List<PaperLine> lines = const [], String number = '', DateTime? added}) =>
    Paper(id: name, name: name, kind: kind, section: kind.section, addedAt: added ?? DateTime(2026), expires: expires, lines: lines, number: number);

void main() {
  final today = DateTime(2026, 12, 23, 15);

  group('status and days left', () {
    test('the last day still counts as valid; the day after is expired', () {
      expect(statusFor(DateTime(2026, 12, 23), 90, today), PaperStatus.soon);
      expect(statusFor(DateTime(2026, 12, 22), 90, today), PaperStatus.expired);
      expect(statusFor(null, 90, today), PaperStatus.noExpiry);
    });
    test('a passport warns 6 months ahead, insurance 2 months, others 3 months', () {
      final d = DateTime(2027, 4, 22); // 120 days
      expect(paper('p', PaperKind.passport, expires: d).status(today), PaperStatus.soon);
      expect(paper('i', PaperKind.insurance, expires: d).status(today), PaperStatus.valid);
      expect(paper('t', PaperKind.training, expires: DateTime(2027, 3, 23)).status(today), PaperStatus.soon);
      expect(paper('t', PaperKind.training, expires: DateTime(2027, 3, 24)).status(today), PaperStatus.valid);
    });
    test('labels', () {
      expect(leftLabel(DateTime(2026, 12, 23), today), 'Ends today');
      expect(leftLabel(DateTime(2026, 12, 24), today), '1 day left');
      expect(leftLabel(DateTime(2026, 11, 3), today), 'Expired 50 days ago');
      expect(leftLabel(DateTime(2031, 7, 25), today), '4 years 7 months left');
      expect(leftLabel(null, today), 'No expiry');
    });
  });

  test('the kind is guessed from the name', () {
    const cases = {
      'Passport': PaperKind.passport,
      'Passport-size photo': PaperKind.photo,
      'My IELTS result': PaperKind.languageTest,
      'CNIC': PaperKind.nationalId,
      'BSc Engineering degree': PaperKind.degree,
      'CV 2026': PaperKind.cv,
      'Cover letter for Aramco': PaperKind.coverLetter,
      'Car insurance': PaperKind.insurance,
      'Birth certificate': PaperKind.birth,
      'Fire safety training': PaperKind.training,
      'something': PaperKind.other,
    };
    cases.forEach((name, kind) => expect(PaperKind.guess(name), kind, reason: name));
  });

  test('a paper survives being saved and read back', () {
    final p = paper('Passport', PaperKind.passport, expires: DateTime(2027, 5, 14), number: 'AB1234567', lines: const [PaperLine(0, 'hello', [0, .1, 1, .2])])
        .copyWith(shares: [ShareNote(DateTime(2026, 5), 'Job')], files: const [PaperFile(id: 'f', isPdf: true, pages: 3, bytes: 9)], archivedAt: () => DateTime(2026, 6));
    final q = Paper.fromJson('Passport', p.toJson().cast<String, dynamic>());
    expect(jsonEncode(q.toJson()), jsonEncode(p.toJson()));
    expect((q.pageCount, q.active), (3, false));
    expect(q.lines.single.box, [0, .1, 1, .2]);
  });

  group('search', () {
    final all = [
      paper('Degree certificate', PaperKind.degree, lines: const [PaperLine(0, 'University of Engineering and Technology, Lahore, Bachelor of Civil Engineering', [])]),
      paper('Engineering council card', PaperKind.registration),
      paper('Passport', PaperKind.passport, number: 'AB-123 4567', expires: DateTime(2027)),
    ];
    test('name matches come first, then words inside, with the words shown', () {
      final hits = searchPapers(all, 'engineering', today);
      expect(hits.map((h) => h.paper.name), ['Engineering council card', 'Degree certificate']);
      expect(hits.first.inside, isNull);
      expect(hits.last.inside, contains('Engineering'));
    });
    test('drawer names and numbers are found too; nothing for nonsense', () {
      expect(searchPapers(all, 'education', today), hasLength(2));
      expect(searchPapers(all, '1234567', today).single.paper.name, 'Passport');
      expect(searchPapers(all, '---', today), isEmpty);
      expect(searchPapers(all, 'zebra', today), isEmpty);
    });
    test('an empty search lists everything, most urgent first', () => expect(searchPapers(all, ' ', today).first.paper.name, 'Passport'));
  });

  test('packs: ready, missing and expired papers', () {
    final have = [for (final k in PaperPack.job.kinds) paper(k.label, k)];
    expect(packState(PaperPack.job, have, today).ready, isTrue);
    final s = packState(PaperPack.job, [...have.skip(1).take(3), paper('ID', PaperKind.nationalId, expires: DateTime(2025))], today);
    expect((s.papers.length, s.missing.single, s.expired.single.name), (3, PaperKind.cv, 'ID'));
    expect(s.line, '3 of 5, needs CV; ID expired');
  });

  group('reading the end date', () {
    test('passport machine lines, with their check digits', () {
      // the specimen passport of ICAO 9303
      final f = readFacts(['P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<', 'L898902C36UTO7408122F1204159ZE184226B<<<<<10'], today);
      expect((f.expires, f.number, f.sure), (DateTime(2012, 4, 15), 'L898902C3', true));
      expect(readMrz(['L898902C36UTO7408122F1204158ZE184226B<<<<<10'], today), isNull, reason: 'a misread date fails its check digit');
    });
    test('next to words such as "valid until"', () {
      expect(readFacts(['Date of issue 01/02/2020', 'Valid until: 14 May 2027'], today).expires, DateTime(2027, 5, 14));
      expect(readFacts(['Date of Expiry', '03.11.2028'], today).expires, DateTime(2028, 11, 3));
      expect(readFacts(['Expires May 3rd, 2027'], today).expires, DateTime(2027, 5, 3));
      expect(readFacts(['Expiry 2027-05-14'], today).expires, DateTime(2027, 5, 14));
    });
    test('never takes a birth date, nor a day that does not exist', () {
      expect(readFacts(['Date of birth 31/12/2030'], today).expires, isNull);
      expect(datesIn('31/02/2027'), isEmpty);
    });
    test('otherwise the latest day to come, marked as not sure', () {
      final f = readFacts(['01/01/2020', '05/06/2028'], today);
      expect((f.expires, f.sure), (DateTime(2028, 6, 5), false));
    });
    test('numbers', () {
      expect(findNumber(['x', 'Identity Number 12345-1234567-1']), '12345-1234567-1');
      expect(findNumber(['Passport No: AB1234567']), 'AB1234567');
      expect(findNumber(['Registration office']), '');
    });
    test('lines that show the number, however it is spaced', () {
      expect(lineShowsNumber('L898902C3<6UTO', 'L898902C3'), isTrue);
      expect(lineShowsNumber('No. 12345 1234567 1', '12345-1234567-1'), isTrue);
      expect(lineShowsNumber('Lahore', 'L89'), isFalse);
    });
  });
}
