#!/usr/bin/env python3
"""Builds android/app/src/main/assets/masjids.bin: the masjids of the countries below, for "Quiet at the masjid".

  pip install duckdb
  python3 tool/masjids/build.py [folder for the downloads]

Sources: OpenStreetMap through Overpass (ODbL 1.0), and Overture Maps places (Meta and Microsoft: CDLA Permissive 2.0;
Foursquare: Apache 2.0). The result is a database derived from OpenStreetMap, so it is under the ODbL too.
Format: gzipped text sorted by place, one masjid a line: latitude and longitude times 100 000, then the name.
"""
import collections, gzip, json, math, os, re, subprocess, sys

COUNTRIES = ['SA', 'AE', 'QA', 'KW', 'BH', 'OM', 'PK']
SERVERS = ['maps.mail.ru/osm/tools/overpass', 'overpass.private.coffee', 'overpass-api.de']
BUCKET = 'https://overturemaps-us-west-2.s3.amazonaws.com/'
WORD = re.compile(r'mosque|masj[ei]d|mescid|musjid|masajid|jamia? |musall?a\b|مسجد|مساجد|جامع(?!ة|ه\b)|مصلى|مصلي|مصلا', re.I)
EID = re.compile(r'مصلى? ?(ال)?عيد|\beid\b|eidgah|eid gah|عید ?گاہ', re.I)  # open grounds, used twice a year
NOT = re.compile(r'church|temple|gurdwara|gurudwara|mandir|cathedral|chapel|كنيسة|shrine|imam ?bargah|darbar|mazar|graveyard|cemetery|مقبرة|جامعة|university|street|شارع|hotel|restaurant|mart\b|store|pharmacy|foundation|مؤسسة|شركة|مدرسة|مدارس|school|college|company|جمعية|association|academy|office|مكتب|restaurant|مطعم|kudu|cafe|clinic|jam[ai]?[’\']?at ?khan|حسينية|عمارة|استراحة', re.I)
BARE = re.compile(r'^(the |ال)?(mosque|masjid|jamia? masjid|jama masjid|prayer (room|hall)|مسجد|جامع|مسجد جامع|جامع مسجد|مصلى|مسجد صغير)$', re.I)  # says nothing


def curl(*a):
    return subprocess.run(['curl', '-sS', '-A', 'Auraaq masjid list', *a], capture_output=True, text=True).stdout


def osm(cc, folder):
    path = f'{folder}/osm_{cc}.json'
    q = f'''[out:json][timeout:170][maxsize:1000000000];area["ISO3166-1"="{cc}"][admin_level=2]->.a;(nwr["amenity"="place_of_worship"]["religion"="muslim"](area.a);nwr["amenity"="place_of_worship"][!"religion"](area.a);nwr["building"="mosque"](area.a);nwr["amenity"="prayer_room"](area.a);nwr["man_made"="minaret"](area.a);nwr["building"]["name"~"^(مسجد|جامع|مصلى)|[Mm]osque|[Mm]asjid"](area.a););out tags center qt;'''
    for s in SERVERS:
        try:
            d = json.load(open(path))
            if d['elements'] and not d.get('remark'):
                return d['elements']
        except (OSError, ValueError, KeyError):
            pass
        curl('-m', '178', '-o', path, '--data-urlencode', 'data=' + q, f'https://{s}/api/interpreter')
    sys.exit(f'OpenStreetMap gave nothing for {cc}')


def overture(folder):
    path = f'{folder}/overture.json'
    if not os.path.exists(path):
        import duckdb
        release = sorted(re.findall(r'<Prefix>(release/[\d.-]+/)</Prefix>', curl(BUCKET + '?list-type=2&prefix=release/&delimiter=/')))[-1]
        keys = re.findall(r'<Key>([^<]+\.parquet)</Key>', curl(f'{BUCKET}?list-type=2&prefix={release}theme=places/type=place/'))
        db = duckdb.connect()
        db.execute('install httpfs; load httpfs; set enable_progress_bar=false')
        rows = db.execute(
            r"""select addresses[1].country, bbox.ymin, bbox.xmin, names.primary, confidence, sources[1].dataset from read_parquet($u)
            where bbox.xmin between 34 and 78 and bbox.ymin between 12 and 38 and list_contains($c, addresses[1].country) and coalesce(operating_status, 'open') = 'open'
            and (taxonomy.primary = 'muslim_place_of_worship' or (taxonomy.primary in ('place_of_worship', 'religious_organization') and regexp_matches(names.primary, '(?i)mosque|masjid|musjid|مسجد|جامع |مصلى')))""",
            {'u': [BUCKET + k for k in keys], 'c': COUNTRIES},
        ).fetchall()
        json.dump(rows, open(path, 'w'), ensure_ascii=False)
    return json.load(open(path))


def clean(name):
    n = re.sub(r'\s+', ' ', (name or '').replace('"', '').replace('\u200f', '').replace('\u200e', '')).strip(' -.,،')[:60].strip()
    return '' if BARE.match(n) else n


def key(name):
    """The name without what is written in many ways, to see that two are the same."""
    n = re.sub(r'[\u064b-\u0652\u0640]', '', name.lower())
    n = n.translate(str.maketrans('أإآٱىةؤئ', 'اااايهوي'))
    n = re.sub(r'\b(mosque|masjid|al|the|jamia?|jame|grand)\b|مسجد|جامع|الشيخ|رحمه الله|رضي الله عنه|رحمها الله', ' ', n)
    return re.sub(r'[\W_]+', '', re.sub(r'\bال', '', n))


def same(a, b):
    a, b = key(a), key(b)
    return bool(a and b) and (a == b or (min(len(a), len(b)) >= 6 and (a in b or b in a)))


class Near:
    """What is close to a place, by squares of about 550 m."""

    def __init__(self):
        self.g = collections.defaultdict(list)

    def add(self, m):
        self.g[int(m[0] * 200), int(m[1] * 200)].append(m)

    def find(self, la, lo, metres):
        a, b = int(la * 200), int(lo * 200)
        out = [(math.hypot((m[0] - la) * 111320, (m[1] - lo) * 111320 * math.cos(math.radians(la))), m) for x in (-1, 0, 1) for y in (-1, 0, 1) for m in self.g[a + x, b + y]]
        return sorted((o for o in out if o[0] <= metres), key=lambda o: o[0])


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else '/tmp/masjids'
    os.makedirs(folder, exist_ok=True)
    places = overture(folder)
    every = []
    for cc in COUNTRIES:
        near, mine, minarets = Near(), [], []
        rank = lambda e: ({'way': 0, 'relation': 0}.get(e['type'], 1), 'name' not in e.get('tags', {}))
        for e in sorted(osm(cc, folder), key=rank):  # the building first: its middle is the best place
            t, c = e.get('tags', {}), e.get('center') or e
            if any(k in t for k in ('abandoned', 'ruins', 'disused', 'demolished')) or t.get('historic') == 'ruins' or 'lat' not in c:
                continue
            name = clean(t.get('name:ar') or t.get('name')) if cc != 'PK' else clean(t.get('name') or t.get('name:en'))
            if EID.search(name) or (NOT.search(name) and not WORD.search(name)):
                continue
            if t.get('man_made') == 'minaret' and 'religion' not in t and t.get('building') != 'mosque':
                minarets.append((c['lat'], c['lon']))
                continue
            if t.get('religion', 'muslim') != 'muslim' or ('religion' not in t and t.get('building') != 'mosque' and not WORD.search(name) and (name or cc != 'SA')):
                continue
            twin = next((m for d, m in near.find(c['lat'], c['lon'], 60) if d < 25 or not name or not m[2] or same(name, m[2])), None)
            if twin:
                twin[2] = twin[2] or name
                continue
            m = [c['lat'], c['lon'], name, 'osm']
            if name and any(same(name, o[2]) for _, o in near.find(m[0], m[1], 120)):
                continue
            near.add(m), mine.append(m)
        for la, lo in minarets:  # a minaret has a masjid, also where nobody drew it
            if not near.find(la, lo, 70):
                m = [la, lo, '', 'minaret']
                near.add(m), mine.append(m)
        seen = collections.Counter(m[3] for m in mine)
        for _, la, lo, name, sure, _ in sorted((p for p in places if p[0] == cc), key=lambda p: -p[4]):
            name = clean(name)
            if sure < .5 or EID.search(name) or (name and not WORD.search(name)):  # squares, gates and shops are filed as masjids too
                continue
            around = near.find(la, lo, 450)
            if any(same(name, m[2]) for _, m in around):
                seen['known'] += 1
                continue
            bare = next((m for d, m in around if d <= 90 and not m[2]), None)
            if bare:  # drawn on the map without a name: here it is
                bare[2] = name
                seen['named'] += 1
            elif around and around[0][0] < 45:
                seen['known'] += 1
            else:
                m = [la, lo, name, 'overture']
                near.add(m), mine.append(m)
                seen['overture'] += 1
        print(cc, len(mine), dict(seen), 'without a name', sum(not m[2] for m in mine))
        every += mine
    every.sort(key=lambda m: (round(m[0], 2), m[1]))
    text = '\n'.join(f'{round(m[0] * 1e5)}\t{round(m[1] * 1e5)}\t{m[2]}' for m in every) + '\n'
    out = os.path.join(os.path.dirname(__file__), '../../android/app/src/main/assets/masjids.bin')
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, 'wb') as f:
        f.write(gzip.compress(text.encode(), 9, mtime=0))
    print(len(every), 'masjids,', os.path.getsize(out), 'bytes')


if __name__ == '__main__':
    main()
