#!/usr/bin/env python3
"""Builds lib/features/quran/data/namaz_texts.dart: ayat and hadith about prayer, its worth and leaving it.

No religious text is typed here: ayat come from assets/quran/quran.json.gz; hadith from the fawazahmed0/hadith-api
editions (English, Urdu, Arabic), of which only the Prophet's words are cut out (the marks below say from where to
where, and the build fails if they are not found). Outside Bukhari and Muslim only hadith graded sahih (by at least two of the graders
the source lists first) are taken.

Run: python3 -I tool/quran/build_namaz.py DIR   (DIR holds eng-, urd-, ara-<book>.json from that repository)"""
import gzip, json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
AYAT = [  # kind, surah, from, to
    ('worth', 4, 103, 103), ('worth', 29, 45, 45), ('worth', 23, 9, 11), ('worth', 70, 34, 35), ('worth', 20, 14, 14), ('worth', 2, 238, 238),
    ('worth', 20, 132, 132), ('worth', 62, 9, 9), ('worth', 87, 14, 15),
    ('leaving', 74, 42, 43), ('leaving', 107, 4, 5), ('leaving', 19, 59, 59), ('leaving', 4, 142, 142), ('leaving', 68, 42, 43),
    ('back', 19, 60, 60), ('back', 11, 114, 114), ('back', 2, 45, 45), ('back', 14, 40, 40),
]
# kind, book, number in the source, reference shown, then (from, to) for English and Urdu; Arabic: which quoted part
HADITH = [
    ('worth', 'bukhari', 528, 'Sahih al-Bukhari 528', ('If there was a river', 'blots out (annuls) evil deeds'), ('اگر کسی شخص کے دروازے', 'مٹا دیتا ہے۔'), None),
    ('worth', 'bukhari', 574, 'Sahih al-Bukhari 574', ('Whoever prays the two', 'will go to Paradise'), ('جس نے ٹھنڈے وقت', 'داخل ہو گا۔'), 0),
    ('worth', 'bukhari', 645, 'Sahih al-Bukhari 645', ('The prayer in congregation', 'by a person alone'), ('جماعت کے ساتھ نماز', 'رکھتی ہے۔'), 0),
    ('worth', 'muslim', 552, 'Sahih Muslim 233', ('The five (daily) prayers', 'shuns the major sins'), ('جب ( انسان )', 'مٹانے کا سبب ہیں ۔'), 0),
    ('leaving', 'muslim', 247, 'Sahih Muslim 82', ('Between man and', 'abandonment of salat'), ('آدمی اور شرک', 'چھوڑنا ہے ۔'), 0),
    ('leaving', 'tirmidhi', 413, 'Jami at-Tirmidhi 413', ('Indeed the first deed', 'he has failed and lost'), ('قیامت کے روز', 'ناکام اور نامراد رہا'), 'فَقَدْ خَابَ وَخَسِرَ'),
    ('leaving', 'bukhari', 553, 'Sahih al-Bukhari 553', ('Whoever leaves the', 'will be annulled'), ('جس نے عصر کی نماز', 'ضائع ہو گیا۔'), 0),
    ('leaving', 'bukhari', 552, 'Sahih al-Bukhari 552', ('Whoever misses the', 'his family and property'), ('جس کی نماز عصر', 'لٹ گیا۔'), 0),
    ('leaving', 'tirmidhi', 2621, 'Jami at-Tirmidhi 2621', ('The covenant between', 'committed disbelief'), ('ہمارے اور منافقین', 'کفر کیا'), 0),
    ('leaving', 'bukhari', 657, 'Sahih al-Bukhari 657', ('No prayer is heavier', '(it was) crawling'), ('منافقوں پر فجر', 'گھسیٹ کر آتے'), 'وَلَوْ حَبْوًا'),
    ('leaving', 'bukhari', 1143, 'Sahih al-Bukhari 1143', ('He whose head', 'the compulsory prayers'), ('جس کا سر پتھر', 'سو جایا کرتا تھا۔'), 0),
    ('leaving', 'muslim', 2002, 'Sahih Muslim 865', ('People must cease', 'among the negligent'), ('لو گوں کے گروہ', 'ہو جا ئیں گے ۔'), 0),
    ('back', 'nasai', 615, "Sunan an-Nasa'i 615", ('There is no negligence', 'when he remembers it'), ('نیند کی حالت میں', 'اسے پڑھ لے ۔'), 0),
]


def tidy(t):
    t = re.sub('[\u200e\u200f]', '', t).replace(' ۱؎', '')  # the source's footnote mark
    for a, b in (('لو گوں', 'لوگوں'), ('جا ئیں', 'جائیں'), ('تعا لیٰ', 'تعالیٰ'), ('غا فلوں', 'غافلوں')):  # words the source broke in two
        t = t.replace(a, b)
    t = re.sub(r'\s+', ' ', t).strip()
    return re.sub(r'\s+([۔،؟])', r'\1', t).replace('( ', '(').replace(' )', ')')


def cut(t, a, b, what):
    i = t.find(a)
    j = t.find(b, i)
    assert i >= 0 and j >= 0, (what, a, b, t[:200])
    return t[i:j + len(b)]


def main(src):
    q = json.load(gzip.open(os.path.join(ROOT, 'assets/quran/quran.json.gz')))
    start, n = {}, 0
    for s in q['surahs']:
        start[s[0]] = n
        n += s[5]
    out = []
    for kind, s, a, b in AYAT:
        at = [start[s] + i - 1 for i in range(a, b + 1)]
        get = lambda k: '\n'.join(q[k][i] for i in at)
        out.append((kind, f"Quran {s}:{a}{'' if a == b else f'-{b}'}", '\n'.join(q['ip'][i] for i in at), get('en'), get('ur'), s, a, b))
    books = {}
    for kind, book, num, ref, en, ur, ar in HADITH:
        if book not in books:
            books[book] = [{h['hadithnumber']: h for h in json.load(open(os.path.join(src, f'{l}-{book}.json')))['hadiths']} for l in ('eng', 'urd', 'ara')]
        e, u, r = (b[num] for b in books[book])
        if book not in ('bukhari', 'muslim'):
            grades = [g['grade'] for g in e['grades']]
            assert sum(g.startswith(('Sahih', 'Isnaad Sahih')) for g in grades[:3]) >= 2, (ref, grades)
        text = tidy(r['text'])
        parts = [p.strip(' .') for p in re.findall(r'"([^"]*)"', text)]
        if ar is None:  # question and answer: the whole exchange
            arabic = cut(text, parts[0], parts[-1], ref).replace('"', '').replace(' .', '').strip()
        else:
            arabic = parts[0] if ar == 0 else cut(parts[0], parts[0][:10], ar, ref)
        english = cut(e['text'], *en, ref).replace('`', "'")
        if '"' in english:  # several people speak: close the quotes at both ends
            english = f'"{english}"'
        out.append((kind, ref, re.sub(r'\s+', ' ', arabic), english, tidy(cut(u['text'], *ur, ref)), 0, 0, 0))
    lit = lambda t: json.dumps(t, ensure_ascii=False).replace('$', r'\$')
    lines = [
        "// Made by tool/quran/build_namaz.py from the app's Quran data and the hadith-api editions. Do not edit by hand.",
        '',
        '/// What a text is about: the worth of prayer, leaving it, and coming back to it.',
        "enum NamazTopic { worth('Its worth'), leaving('Leaving it'), back('Coming back'); const NamazTopic(this.label); final String label; }",
        '',
        '/// An ayah ([surah] > 0) or a hadith about prayer, word for word from its source.',
        'class NamazText {',
        '  const NamazText(this.topic, this.source, this.arabic, this.english, this.urdu, [this.surah = 0, this.from = 0, this.to = 0]);',
        '  final NamazTopic topic;',
        '  final String source, arabic, english, urdu;',
        '  final int surah, from, to;',
        '  bool get isAyah => surah > 0;',
        '}',
        '',
        'const namazTexts = <NamazText>[',
        *[f"  NamazText(NamazTopic.{k}, {lit(ref)}, {lit(a)}, {lit(e)}, {lit(u)}{f', {s}, {x}, {y}' if s else ''})," for k, ref, a, e, u, s, x, y in out],
        '];',
    ]
    p = os.path.join(ROOT, 'lib/features/quran/data/namaz_texts.dart')
    open(p, 'w').write('\n'.join(lines) + '\n')
    for x in out:
        print(x[1], '|', x[2][:90] if x[5] else x[2], '|', x[3], '|', x[4], '\n')


main(sys.argv[1])
