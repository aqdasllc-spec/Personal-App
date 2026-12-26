#!/usr/bin/env python3
"""Builds android/app/src/main/assets/masjids.bin: the masjids of the countries below, for "Quiet at the masjid".

  pip install duckdb osmium
  python3 tool/masjids/build.py [folder for the downloads]

Each month .github/workflows/masjids.yml runs it, compares the result (check.py) and puts it where phones fetch it.

Sources: OpenStreetMap through Overpass and, for Pakistan, Geofabrik's file of the whole country (ODbL 1.0), and Overture Maps places (Meta and Microsoft: CDLA Permissive 2.0;
Foursquare: Apache 2.0), and all of Foursquare's open places (Apache 2.0, the copy kept by Fused at Source Cooperative:
Overture has only a small part of its masjids), and for Saudi Arabia the "Database of the Kingdom's mosques" by KACST and
the Ministry of Islamic Affairs (2024), as published in Wikidata (CC0). The result is a database derived from OpenStreetMap, so it is under the ODbL too.
Format: gzipped text sorted by place, one masjid a line: latitude and longitude times 100 000, then the name.
"""
import collections, csv, gzip, json, math, os, re, subprocess, sys

COUNTRIES = ['SA', 'AE', 'QA', 'KW', 'BH', 'OM', 'PK']
SERVERS = ['maps.mail.ru/osm/tools/overpass', 'overpass.private.coffee', 'overpass-api.de']
BUCKET = 'https://overturemaps-us-west-2.s3.amazonaws.com/'
FOURSQUARE = 'https://data.source.coop/fused'
WORD = re.compile(r'mosque|masj[ei]d|mescid|musjid|masajid|jamia? |musall?a\b|مسجد|مساجد|جامع(?!ة|ه\b)|مصلى|مصلي|مصلا', re.I)
EID = re.compile(r'مصلى? ?(ال)?عيد|\beid\b|eidgah|eid gah|عید ?گاہ', re.I)  # open grounds, used twice a year
NOT = re.compile(r'church|temple|gurdwara|gurudwara|mandir|cathedral|chapel|كنيسة|shrine|imam ?bargah|darbar|mazar|graveyard|cemetery|مقبرة|جامعة|university|street|شارع|hotel|restaurant|mart\b|store|pharmacy|foundation|مؤسسة|شركة|مدرسة|مدارس|school|college|company|جمعية|association|academy|office|مكتب|restaurant|مطعم|kudu|cafe|clinic|jam[ai]?[’\']?at ?khan|حسينية|عمارة|استراحة', re.I)
BARE = re.compile(r'^(the |ال)?(mosque|masjid|jamia? masjid|jama masjid|prayer (room|hall)|مسجد|جامع|مسجد جامع|جامع مسجد|مصلى|مسجد صغير)$', re.I)  # says nothing


def curl(*a):
    return subprocess.run(['curl', '-sS', '-A', 'Auraaq masjid list', *a], capture_output=True, text=True).stdout


EXTRACT = 'https://download.geofabrik.de/asia/pakistan-latest.osm.pbf'
NAMES = ('name', 'name:en', 'name:ur', 'alt_name', 'old_name', 'loc_name', 'name:sd', 'name:ps', 'name:pnb', 'name:ar')


def whole(pbf):
    """Everything on the map of a country that is a masjid or calls itself one in any language, as Overpass would give it."""
    import osmium
    out = {}
    for filters in ([osmium.filter.KeyFilter('religion', 'place_of_worship', 'denomination', 'amenity', 'man_made', *NAMES)], [osmium.filter.TagFilter(('building', 'mosque'), ('building', 'masjid'))]):
        fp = osmium.FileProcessor(pbf).with_areas()
        for f in filters:
            fp = fp.with_filter(f)
        for o in fp:
            if o.is_way() or o.is_relation():
                continue  # closed ones come as areas
            t = dict(o.tags)
            if not (t.get('amenity') in ('place_of_worship', 'prayer_room') or t.get('building') in ('mosque', 'masjid') or t.get('man_made') == 'minaret' or 'place_of_worship' in t or any(PAKISTANI.search(t.get(n, '')) for n in NAMES)):
                continue
            if o.is_node():
                out['node', o.id] = {'type': 'node', 'id': o.id, 'lat': o.location.lat, 'lon': o.location.lon, 'tags': t}
            else:
                at = [(n.lat, n.lon) for ring in o.outer_rings() for n in ring]
                if at:
                    kind = 'way' if o.from_way() else 'relation'
                    la, lo = ([p[k] for p in at] for k in (0, 1))
                    out[kind, o.orig_id()] = {'type': kind, 'id': o.orig_id(), 'center': {'lat': (min(la) + max(la)) / 2, 'lon': (min(lo) + max(lo)) / 2}, 'tags': t}
    return list(out.values())


def osm(cc, folder):
    path = f'{folder}/osm_{cc}.json'
    # in Pakistan many are only a point with a name
    more = 'nwr["name"~"mosque|masjid|مسجد",i][!"highway"][!"shop"][!"office"][!"place"][!"public_transport"][!"boundary"][!"leisure"](area.a);' if cc == 'PK' else ''
    q = f'''[out:json][timeout:170][maxsize:1000000000];area["ISO3166-1"="{cc}"][admin_level=2]->.a;(nwr["amenity"="place_of_worship"]["religion"="muslim"](area.a);nwr["amenity"="place_of_worship"][!"religion"](area.a);nwr["building"="mosque"](area.a);nwr["amenity"="prayer_room"](area.a);nwr["man_made"="minaret"](area.a);nwr["building"]["name"~"^(مسجد|جامع|مصلى)|[Mm]osque|[Mm]asjid"](area.a);{more});out tags center qt;'''
    if cc == 'PK' and not os.path.exists(path):
        pbf = f'{folder}/pakistan.osm.pbf'
        if not os.path.exists(pbf):
            curl('-L', '--fail', '-m', '600', '-o', pbf + '.part', EXTRACT)
            if os.path.exists(pbf + '.part'):
                os.rename(pbf + '.part', pbf)
        if os.path.exists(pbf):
            json.dump({'elements': whole(pbf)}, open(path, 'w'), ensure_ascii=False)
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
            r"""select addresses[1].country, bbox.ymin, bbox.xmin, names.primary, confidence, sources[1].dataset, taxonomy.primary from read_parquet($u)
            where bbox.xmin between 34 and 78 and bbox.ymin between 12 and 38 and list_contains($c, addresses[1].country) and coalesce(operating_status, 'open') = 'open'
            and (taxonomy.primary = 'muslim_place_of_worship' or regexp_matches(names.primary, '(?i)mosq|mas[jz][eia]*d|musjid|fa[iy]z[ae]+n|tabl[ie]+gh|مسجد|جامع |مصلى|فیضان'))""",
            {'u': [BUCKET + k for k in keys], 'c': COUNTRIES},
        ).fetchall()
        json.dump(rows, open(path, 'w'), ensure_ascii=False)
    return json.load(open(path))


VAGUE = re.compile(r'اعرف|مدري|حارتنا|^مسجدنا$|بيتنا|^مسجد الحي$|جنب|my home|near my|our mosque', re.I)  # what people call it for themselves
HARAM = re.compile(r'kaaba|ka.ba|mecca|makkah|(masj[ei]d|mosque).{0,8}har[ao]+m|المسجد الحرام|الكعبة', re.I)
SURE = {'muslim_place_of_worship', 'place_of_worship', 'religious_organization'}
# filed as a shop or a park by mistake: only a name that can be nothing else counts
CALLED = re.compile(r'^(the )?(masj[ei]d|musjid)\b|\bmosque$|^(ال)?مسجد |^جامع ', re.I)
OTHER = re.compile(r'park|garden|station|metro|gate|حديقة|محطة|مواقف|بوابة|مجمع|حلقات|سوق|حي |har[ao]+m|نبوي|الحرام|official|مسجد العيد$', re.I)


def foursquare(folder):
    """The masjids people checked in at; the same columns as Overture's."""
    path = f'{folder}/foursquare.json'
    if not os.path.exists(path):
        import duckdb
        keys = re.findall(r'<Key>([^<]+/places/[^<]+\.parquet)</Key>', curl(FOURSQUARE + '?list-type=2&prefix=fsq-os-places/2025-02-06/&max-keys=1000'))
        db = duckdb.connect()
        db.execute('install httpfs; load httpfs; set enable_progress_bar=false; set threads=16')
        rows = db.execute(
            r"""select country, latitude, longitude, name, list_contains(fsq_category_ids, '4bf58dd8d48988d138941735') from read_parquet($u)
            where country in (select unnest($c)) and latitude is not null and date_closed is null
            and (list_contains(fsq_category_ids, '4bf58dd8d48988d138941735') or regexp_matches(name, '(?i)mosq|mas[jz][eia]*d|musjid|fa[iy]z[ae]+n|tabl[ie]+gh|مسجد|جامع |مصلى|فیضان'))""",
            {'u': [FOURSQUARE + '/' + k for k in keys], 'c': COUNTRIES},
        ).fetchall()
        json.dump([[c, la, lo, n, .7, 'fsq', 'muslim_place_of_worship' if m else None] for c, la, lo, n, m in rows], open(path, 'w'), ensure_ascii=False)
    return json.load(open(path))


def wikidata(folder):
    """The Saudi list by KACST and the ministry; the same columns as Overture's."""
    this = '?m wdt:P31 wd:Q32815; wdt:P17 wd:Q851'
    asks = {'sa': f'SELECT ?m ?p WHERE {{{this}; wdt:P625 ?p}}'} | {g: f'SELECT ?m ?l WHERE {{{this}; rdfs:label ?l. FILTER(LANG(?l)="{g}")}}' for g in ('ar', 'en')}
    got = {}
    for k, q in asks.items():
        path = f'{folder}/wikidata_{k}.csv'
        if not os.path.exists(path):
            curl('-m', '60', '--fail', '-H', 'Accept: text/csv', '-o', path, '--data-urlencode', 'query=' + q, 'https://query.wikidata.org/sparql')
        got[k] = {row['m']: row.get('p') or row.get('l') for row in csv.DictReader(open(path))}
    if len(got['sa']) < 70000:
        sys.exit('Wikidata gave too little')
    points = {m: tuple(float(x) for x in re.findall(r'-?[\d.]+', p))[::-1] for m, p in got['sa'].items()}
    shared = collections.Counter(points.values())
    out = []
    for m, (la, lo) in points.items():
        name = got['ar'].get(m) or got['en'].get(m) or ''
        name = re.sub(r'(?<=\D\D\D) ?\d+$', '', name).strip()  # numbered there to tell equal names apart
        if shared[la, lo] < 3 and 16 < la < 32.5 and 34.4 < lo < 55.8:  # more at one point: the middle of a town, not a masjid
            out.append(['SA', la, lo, name, .9, 'official', 'muslim_place_of_worship'])
    return out


def famous(folder):
    """The few of Pakistan that Wikidata knows."""
    path = f'{folder}/wikidata_pk.csv'
    if not os.path.exists(path):
        curl('-m', '60', '--fail', '-H', 'Accept: text/csv', '-o', path, '--data-urlencode', 'query=SELECT ?m ?p ?l WHERE {?m wdt:P31/wdt:P279* wd:Q32815; wdt:P17 wd:Q843; wdt:P625 ?p; rdfs:label ?l. FILTER(LANG(?l)="en") FILTER NOT EXISTS {?m wdt:P576 ?gone}}', 'https://query.wikidata.org/sparql')
    if not os.path.exists(path):
        return []
    return [['PK', *[float(x) for x in re.findall(r'-?[\d.]+', row['p'])][::-1], row['l'], .9, 'wikidata', 'muslim_place_of_worship'] for row in csv.DictReader(open(path))]


# In Pakistan there is no official list, so also those filed as a school, an office or a church that call themselves a masjid
PAKISTANI = re.compile(r'\bmosqu?e|\bmas[jz][eia]*d\b|\bmas[jz]d\b|\bmusjid\b|\bjam[ia]+[ _]ma[dsz]?ji?d|مسجد|مسیت|مسيت|\bfa[iy]z[ae]+n[ -]?(e[ -]?)?madi+na|\btabl[ie]+ghi? (markaz|center)|فیضان ?مدینہ', re.I)
# madrasas, imambargahs, shrines, janazgahs and other faiths, filed as masjids there; one that is also called a masjid stays
NO_MASJID = re.compile(r'imam ?-?ba+[rg]|امام ?بار|حسینیہ|azakhan|عزا ?خان|mad+a?r[aei]?s|madrs|madarr|مدرس|مدارس|dar ?-?[ue]l ?-? ?u?lo+m|uloom|دار ?العلوم|العلوم|^(al )?jamia\b|\bjamiat|^jamia ?tu?l|جامعہ|جامعۃ|الجامع[ةہ]|shrine|darbar|دربار|mazar|مزار|مقبرہ|ziarat|زیارت|khanqa|خانقاہ|jama.?at ?khan|جماعت ?خان|eid ?ga|عید ?گاہ|academy|اکیڈمی|darga|درگاہ|astana|aastana|آستانہ|jan+a+z+a?h? ?ga|jina+z|جناز|grave|qabrist|قبرست|مندر|mandir|temple|church|چرچ|gurd?u?wara|گوردوارہ|\bbaba\b|^بابا|^پیر |^pir |\broad$|\bschool|\bpark$|پارک$', re.I)
MASJID = re.compile(r'mosque|mouque|\bmas+[jz]?[aeiu]*[dt]?\b|\bmasj|\bmsjid|\bmusj?id|\bmajid\b|مسجد|مسیت|tabli|tableeg|تبلیغ', re.I)
BESIDE = re.compile(r'\bnear\b|opposite|behind|build a|haram|nabw?[ai]|aqsa.*(palest|quds)|academy|school|college|\broad$|street$|chowk$|market|shop|traders|center$|centre$|committee|foundation|trust|welfare|channel|roundabout|\bexit$|entrance|\bpark$|garden$|ground$|kitchen|canteen|grill|sajji|foods?\b|cooler|hostel|yard$|way to|route|pump$|hakeem|چوک|branch|explore|masjid road|آٹوز|سٹور|پارڪ|نزد|روڈ$|گلی|الحرام|نبوی|کمیٹی', re.I)


SHOP = re.compile(r'jewel|\bcng\b|builder|housing|scheme|frame|store|traders|colony$|چندہ', re.I)  # named after Faizan-e-Madina, not one


def trusted(name, sure, kind, cc=''):
    if cc == 'PK' and sure >= .1 and PAKISTANI.search(name) and not BESIDE.search(name) and not NOT.search(name):
        return True
    if kind in SURE:
        return sure >= (.3 if CALLED.search(name) else .5)
    return sure >= .5 and bool(CALLED.search(name)) and not OTHER.search(name) and not NOT.search(name)


def clean(name):
    n = re.sub(r'\s+', ' ', (name or '').replace('"', '').replace('\u200f', '').replace('\u200e', '')).strip(' -.,،')[:60].strip()
    return '' if BARE.match(n) or VAGUE.search(n) else n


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
    places = overture(folder) + foursquare(folder) + wikidata(folder) + famous(folder)  # Overture first: checked against more
    every = []
    for cc in COUNTRIES:
        near, mine, minarets = Near(), [], []
        rank = lambda e: ({'way': 0, 'relation': 0}.get(e['type'], 1), 'name' not in e.get('tags', {}))
        for e in sorted(osm(cc, folder), key=rank):  # the building first: its middle is the best place
            t, c = e.get('tags', {}), e.get('center') or e
            if any(k in t for k in ('abandoned', 'ruins', 'disused', 'demolished')) or t.get('historic') == 'ruins' or 'lat' not in c:
                continue
            name = clean(t.get('name:ar') or t.get('name')) if cc != 'PK' else clean(next((t[n] for n in NAMES if PAKISTANI.search(t.get(n, ''))), None) or t.get('name') or t.get('name:en') or t.get('name:ur'))
            if EID.search(name) or (NOT.search(name) and not WORD.search(name)) or (cc == 'PK' and NO_MASJID.search(name) and not MASJID.search(name)):
                continue
            if t.get('man_made') == 'minaret' and 'religion' not in t and t.get('building') != 'mosque':
                minarets.append((c['lat'], c['lon']))
                continue
            worship = t.get('amenity') in ('place_of_worship', 'prayer_room') or t.get('building') in ('mosque', 'masjid') or 'place_of_worship' in t
            if cc == 'PK' and not worship and ({'highway', 'shop', 'office', 'place', 'public_transport', 'boundary', 'leisure', 'railway', 'waterway', 'natural', 'craft', 'healthcare', 'route'} & set(t) or (t.get('landuse', 'religious') not in ('religious', 'yes') and not CALLED.search(name)) or t.get('amenity') in ('parking', 'bank', 'pharmacy', 'toilets', 'drinking_water', 'grave_yard') or not any(PAKISTANI.search(t.get(n, '')) for n in NAMES) or BESIDE.search(name) or NOT.search(name)):
                continue
            if t.get('religion', 'muslim') != 'muslim' or ('religion' not in t and t.get('building') != 'mosque' and not WORD.search(name) and (name or cc != 'SA') and not (cc == 'PK' and worship and (not (t.get('name') or name) or PAKISTANI.search(name)))):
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
        for _, la, lo, name, sure, source, kind in sorted((p for p in places if p[0] == cc), key=lambda p: (not trusted(p[3] or '', p[4], p[6]), {'official': 0, 'fsq': 2}.get(p[5], 1), -p[4])):
            raw, name = name or '', clean(name)
            if cc != 'PK' and HARAM.search(name) and not (20.5 < la < 22.5 and 39 < lo < 41):  # people check in at the Haram from everywhere
                continue
            if EID.search(name) or (source != 'official' and (not trusted(raw if cc == 'PK' else name, sure, kind, cc) or (name and not WORD.search(name) and not (cc == 'PK' and PAKISTANI.search(name))))) or (NOT.search(name) and not WORD.search(name)):  # squares, gates and shops are filed as masjids too
                continue
            if cc == 'PK' and ((NO_MASJID.search(name) and not MASJID.search(name)) or (SHOP.search(name) and ('چندہ' in name or not re.search(r'mas|mos|مسجد', name, re.I)))):
                continue
            around = near.find(la, lo, 200 if source == 'official' else 450)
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
                m = [la, lo, name, source]
                near.add(m), mine.append(m)
                seen[source if source in ('fsq', 'official') else 'overture'] += 1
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
