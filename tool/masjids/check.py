#!/usr/bin/env python3
"""Is a new list of masjids fit for phones? check.py old.bin new.bin: ends with an error when a source went missing.

The app itself checks the form of the file once more (MasjidList.kt)."""
import gzip, sys

BOXES = {'all': (-90, 90, -180, 180), 'Riyadh': (24.3, 25.1, 46.3, 47.1), 'Jeddah and Makkah': (21.2, 21.9, 39.0, 40.0), 'Karachi': (24.7, 25.2, 66.8, 67.4), 'Lahore': (31.3, 31.7, 74.1, 74.6), 'Gulf': (22, 30.2, 47, 56.5)}


def read(path):
    out = []
    for line in gzip.open(path, 'rt', encoding='utf-8'):
        a, b, name = line.rstrip('\n').split('\t')
        assert len(name) <= 80, name
        out.append((int(a) / 1e5, int(b) / 1e5))
    return out


old, new = read(sys.argv[1]), read(sys.argv[2])
bad = False
for name, (s, n, w, e) in BOXES.items():
    a, b = (sum(s <= la <= n and w <= lo <= e for la, lo in l) for l in (old, new))
    wrong = b < a * .95 or b > a * 1.5
    bad |= wrong
    print(f'{name}: {a} -> {b}{"  <- not right" if wrong else ""}')
sys.exit('The new list is not published.' if bad else 0)
