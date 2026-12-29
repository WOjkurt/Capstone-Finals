#!/usr/bin/env python3
"""Builds assets/data/ph_addresses.json, the Province > City > Barangay lists of the enrollment forms.

    python3 tool/build_addresses.py <psgc folder> <PH.txt> assets/data/ph_addresses.json

<psgc folder> holds provinces.json, muncities.json and barangays.json from the npm package
@jobuntux/psgc (data/2025-2Q). PH.txt is the GeoNames postal code list. See ADDRESS_DATA.md.

Output: {"Cebu": {"Cebu City": ["6000", "Adlaon", "Agsungot", ...], ...}, ...}
The first entry of a city is its ZIP code, or "" when there is no single one.
"""
import collections
import json
import re
import sys
import unicodedata

# The PSGC lists the highly urbanized cities beside the provinces, not inside them. People write
# "Cebu City, Cebu", so each one goes back under the province it stands in.
CITY_IN_PROVINCE = {
    'City of Angeles': 'Pampanga', 'City of Bacolod': 'Negros Occidental', 'City of Baguio': 'Benguet',
    'City of Butuan': 'Agusan del Norte', 'City of Cagayan De Oro': 'Misamis Oriental', 'City of Cebu': 'Cebu',
    'City of Davao': 'Davao del Sur', 'City of General Santos': 'South Cotabato', 'City of Iligan': 'Lanao del Norte',
    'City of Iloilo': 'Iloilo', 'City of Lapu-Lapu': 'Cebu', 'City of Lucena': 'Quezon', 'City of Mandaue': 'Cebu',
    'City of Olongapo': 'Zambales', 'City of Puerto Princesa': 'Palawan', 'City of Tacloban': 'Leyte',
    'City of Zamboanga': 'Zamboanga del Sur',
}
METRO_MANILA = 'Metro Manila'
NCR = '13'
# Cities and towns whose code points at no province in the list.
LOOSE = {'901': 'Basilan', '999': 'Cotabato', '817': METRO_MANILA}

# Towns the postal list spells differently.
POSTAL_SPELLING = {
    ('Antique', 'San Remigio'): 'San Remegio', ('Cebu', 'San Remigio'): 'San Remegio',
    ('Bohol', 'Getafe'): 'Jetafe', ('Bulacan', 'Baliwag City'): 'Baliuag',
    ('Cavite', 'Trece Martires City'): 'Trece Martirez City', ('Cavite', 'General Emilio Aguinaldo'): 'Gen. Aguinaldo',
    ('Negros Occidental', 'Enrique B. Magalona'): 'Enrique Magalona',
    ('Negros Occidental', 'Salvador Benedicto'): 'Don Salvador Benedicto',
    ('Nueva Ecija', 'Science City of Muñoz'): 'Muñoz',
}


def tidy(name):
    return re.sub(r'\s+', ' ', name).strip()


def city_name(name):
    """"City of Mandaue" is written "Mandaue City" on every address."""
    name = tidy(name)
    if name == 'City of Manila':
        return 'Manila'
    return f'{name[8:]} City' if name.startswith('City of ') else name


def key(name):
    """For matching two spellings of one place: "Sto. Niño" and "Santo Nino"."""
    text = unicodedata.normalize('NFD', name.lower())
    text = ''.join(c for c in text if unicodedata.category(c) != 'Mn')
    text = re.sub(r'\(.*?\)', ' ', text)
    text = re.sub(r'\b(province|city|municipality|of)\b', ' ', text)
    text = re.sub(r'\bsto\b\.?', 'santo', text)
    text = re.sub(r'\bsta\b\.?', 'santa', text)
    text = re.sub(r'\bgen\b\.?', 'general', text)
    return re.sub(r'[^a-z0-9]', '', text)


def main(folder, postal, out):
    read = lambda f: json.load(open(f'{folder}/{f}.json', encoding='utf-8'))
    provinces, towns, barangays = read('provinces'), read('muncities'), read('barangays')

    home = dict(LOOSE)
    for p in provinces:
        name = tidy(p['provName'])
        if p['regCode'] == NCR:
            home[p['provCode']] = METRO_MANILA
        elif p['cityClass']:
            home[p['provCode']] = CITY_IN_PROVINCE[name]
        else:
            home[p['provCode']] = name
    manila = next(p['provCode'] for p in provinces if tidy(p['provName']) == 'City of Manila')

    town_of, tree = {}, collections.defaultdict(lambda: collections.defaultdict(list))
    for t in towns:
        # Manila's districts are listed as towns. An address there says "Manila".
        name = 'Manila' if t['provCode'] == manila else city_name(t['munCityName'])
        town_of[t['munCityCode']] = (home[t['provCode']], name)
        tree[home[t['provCode']]][name]
    for b in barangays:
        province, town = town_of[b['munCityCode']]
        tree[province][town].append(tidy(b['brgyName']))

    # ZIP codes: used only where a town has exactly one under its own name.
    zips = collections.defaultdict(set)
    for line in open(postal, encoding='utf-8'):
        f = line.rstrip('\n').split('\t')
        # Metro Manila has a ZIP code per barangay, so none is filled in there. Its rows, and the
        # ones with no province, would only match a town by accident.
        if f[5] and 'Manila' not in f[3]:
            zips[key(f[5]), key(f[2])].add(f[1])

    natural = lambda s: [int(x) if x.isdigit() else x for x in re.split(r'(\d+)', unicodedata.normalize('NFD', s.lower()))]
    result, missing = {}, []
    for province in sorted(tree):
        result[province] = {}
        for town in sorted(tree[province], key=natural):
            found = zips.get((key(province), key(POSTAL_SPELLING.get((province, town), town))), set())
            if len(found) != 1:
                missing.append((province, town, sorted(found)))
            names = sorted(set(tree[province][town]), key=natural)
            assert names, f'{town}, {province} has no barangay'
            result[province][town] = [next(iter(found)) if len(found) == 1 else '', *names]

    with open(out, 'w', encoding='utf-8') as f:
        json.dump(result, f, ensure_ascii=False, separators=(',', ':'))
    count = sum(len(t) for t in result.values())
    print(f'{len(result)} provinces, {count} cities and towns, '
          f'{sum(len(b) - 1 for t in result.values() for b in t.values())} barangays, '
          f'{count - len(missing)} with a ZIP code')
    return missing


if __name__ == '__main__':
    missing = main(*sys.argv[1:4])
    if '-v' in sys.argv:
        for m in missing:
            print(m)
