#!/usr/bin/env python3
"""Compile authentic pack data for mtg_2's early sets.

Source: the magic-search-engine collation research (github.com/taw/magic-search-engine):
  index/booster_index.json  booster and starter layouts per set (slots, sheet rules)
  index/cards.jsonl         every printing, with print-sheet codes such as "C4" or "C5 U3"
                            (from the original WotC checklists / lethe.xyz print-sheet scans)
  index/products.jsonl      boxes, cases and starter displays (36 / 45 / 60 packs per box …)
  index/sets.json           base set sizes and release dates

Output: data/sealed_early.json, read by sealed/packs.gd.

Usage: python3 tools/build_sealed.py /path/to/magic-search-engine/index
"""
import json, re, sys, os, collections
from fractions import Fraction
from math import lcm

SETS = ['lea', 'leb', '2ed', 'arn', 'atq', '3ed', 'leg', 'drk', 'fem', '4ed', 'ice', 'chr', 'hml',
        'all', 'mir', 'vis', '5ed']
RARITY = {0: 'basic', 1: 'common', 2: 'uncommon', 3: 'rare', 4: 'mythic', 5: 'special'}
RLETTER = {'c': 1, 'u': 2, 'r': 3, 'b': 0, 'm': 4, 's': 5}

idx = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/data/mse/index'
here = os.path.dirname(os.path.abspath(__file__))
out_path = os.path.join(here, '..', 'data', 'sealed_early.json')

sets = json.load(open(os.path.join(idx, 'sets.json')))
boosters = json.load(open(os.path.join(idx, 'booster_index.json')))
engine_cards = {c['name'] for c in json.load(open(os.path.join(here, '..', 'data', 'cards_early.json')))}

# ---------------------------------------------------------------- printings
printings = {}      # key "set:number" -> printing
by_set = collections.defaultdict(list)
for line in open(os.path.join(idx, 'cards.jsonl'), encoding='utf-8'):
    name, d = json.loads(line)
    types = [t.lower() for t in (d.get('t') or [])]
    ci = (d.get('ci') or '').lower()
    for code, p in d.get('*', []):
        if code not in SETS:
            continue
        if 'l' in p:                      # foreign-language misprint entries, never in English packs
            continue
        key = '%s:%s' % (code, p['n'])
        pr = {'key': key, 'name': name, 'set': code, 'number': p['n'], 'rarity': RARITY.get(p.get('r'), 'special'),
              'r': p.get('r'), 'artist': p.get('a', ''), 'ps': p.get('ps', ''), 'ci': ci,
              'flavor': p.get('fl', ''), 'land': 'land' in types, 'basic': 'basic' in [x.lower() for x in (d.get('tp') or [])]}
        printings[key] = pr
        by_set[code].append(pr)


def num_prefix(n):
    m = re.match(r'\d+', n)
    return int(m.group()) if m else 10 ** 9


def in_base(pr):
    """is:baseset — collector number within the set's base size, not a † variant or 's' suffix."""
    n = pr['number']
    if '†' in n or n.endswith('s'):
        return False
    return num_prefix(n) <= sets[pr['set']]['base_set_size']


# ---------------------------------------------------------------- sheets
def query_sheet(q):
    """Resolve the only query shape these sets use: (e:SET is:baseset) (r:X)."""
    m = re.fullmatch(r'\(e:(\w+) is:baseset\) \(r:(\w)\)', q)
    if not m:
        raise SystemExit('unsupported query ' + q)
    code, r = m.group(1), RLETTER[m.group(2)]
    cards = [pr for pr in by_set[code] if in_base(pr) and pr['r'] == r]
    return [(pr['key'], 1) for pr in sorted(cards, key=lambda p: (num_prefix(p['number']), p['number']))]


def code_sheet(spec):
    """Print-sheet codes: "lea/C" -> every printing whose ps has C<n>; weight = n copies on the sheet."""
    code, letter = spec.split('/')
    rx = re.compile(r'(?<![A-Z])%s(\d+)(?![A-Z])' % re.escape(letter))
    out = []
    for pr in sorted(by_set[code], key=lambda p: (num_prefix(p['number']), p['number'])):
        m = rx.search(pr['ps'])
        if m:
            out.append((pr['key'], int(m.group(1))))
    return out


def build_sheet(sheet):
    if 'code' in sheet:
        cards = code_sheet(sheet['code'])
        source = 'print sheet ' + sheet['code']
    elif 'query' in sheet:
        cards = query_sheet(sheet['query'])
        source = 'rarity ' + sheet['query']
    else:
        raise SystemExit('unsupported sheet ' + json.dumps(sheet))
    kind = 'balanced' if sheet.get('balanced') else ('duplicates' if sheet.get('duplicates') else 'plain')
    if 'count' in sheet and len(cards) != sheet['count']:
        print('WARNING: %s has %d cards, research says %d' % (source, len(cards), sheet['count']))
    out = {'kind': kind, 'source': source, 'cards': [[k, w] for k, w in cards],
           'size': sum(w for _, w in cards)}
    if kind == 'balanced':
        # Colour subsheets, exactly as ColorBalancedCardSheet builds them: lands count as colourless.
        groups = {c: [] for c in 'wubrgc'}
        for k, w in cards:
            pr = printings[k]
            ci = '' if pr['land'] else pr['ci']
            groups[ci if ci in 'wubrg' and len(ci) == 1 else 'c'].append([k, w])
        out['colors'] = groups
    return out


# ---------------------------------------------------------------- products
products = collections.defaultdict(list)
for line in open(os.path.join(idx, 'products.jsonl'), encoding='utf-8'):
    p = json.loads(line)
    if p.get('set_code') in SETS and not p.get('language') and 'Italian' not in p['name']:
        products[p['set_code']].append(p)

KIND_LABEL = {'booster_pack': 'Booster pack', 'booster_box': 'Booster box', 'booster_case': 'Booster case',
              'limited_aid_tool': 'Starter deck', 'limited_aid_case': 'Starter deck display',
              'multiple_decks': 'Gift box', 'bundle': 'Bundle', 'deck_box': 'Display'}

result = {'source': 'magic-search-engine collation research (github.com/taw/magic-search-engine), print-sheet '
                    'codes from WotC checklists and lethe.xyz', 'sets': {}, 'printings': {}}
used = set()
for code in SETS:
    s = sets[code]
    entry = {'code': code, 'name': s['name'], 'released': s['release_date'], 'base_size': s['base_set_size'],
             'packs': {}, 'products': []}
    for bkey, b in boosters.items():
        if bkey.split('-')[0] != code or bkey.endswith('-preview'):
            continue
        variant = bkey.split('-', 1)[1] if '-' in bkey else 'default'
        sheets = {name: build_sheet(sh) for name, sh in b['sheets'].items()}
        for sh in sheets.values():
            for k, _ in sh['cards']:
                used.add(k)
        pk = {'name': b['name'].replace('{set_name}', s['name']), 'layouts': b['pack'], 'sheets': sheets}
        # Booster comments carry the research notes (assumptions); keep the first lines.
        entry['packs'][bkey] = pk
    for p in products[code]:
        contents = []
        ok = True
        for c in p.get('contents', []):
            if c[1] == 'pack':
                if c[2] not in entry['packs']:
                    ok = False
                contents.append({'n': c[0], 'pack': c[2]})
            elif c[1] == 'product':
                contents.append({'n': c[0], 'product': c[3]})
            elif c[1] == 'other':
                contents.append({'n': c[0], 'other': c[2]})
            else:
                ok = False          # fixed decklists and unknown contents aren't simulated yet
        if ok and contents:
            entry['products'].append({'name': p['name'], 'kind': KIND_LABEL.get(p['category'], p['category']),
                                      'category': p['category'], 'contents': contents})
    # drop products whose contents refer to something we don't simulate (fixed decklists)
    while True:
        names = {p['name'] for p in entry['products']}
        keep = [p for p in entry['products'] if all('product' not in c or c['product'] in names for c in p['contents'])]
        if len(keep) == len(entry['products']):
            break
        entry['products'] = keep
    result['sets'][code] = entry

missing = set()
for k in sorted(used):
    pr = printings[k]
    result['printings'][k] = {x: pr[x] for x in ('name', 'set', 'number', 'rarity', 'artist', 'ps', 'flavor')}
    if pr['name'] not in engine_cards:
        missing.add(pr['name'])

json.dump(result, open(out_path, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

# ---------------------------------------------------------------- report
print('wrote', out_path, os.path.getsize(out_path) // 1024, 'KB')
for code in SETS:
    e = result['sets'][code]
    parts = []
    for bk, pk in e['packs'].items():
        sh = ', '.join('%s %d cards/%d slots%s' % (n, len(x['cards']), x['size'], ' bal' if x['kind'] == 'balanced' else '')
                       for n, x in pk['sheets'].items())
        parts.append('%s [%s]' % (bk, sh))
    print('%-4s %s | products: %s' % (code, ' ; '.join(parts), ', '.join(p['name'] for p in e['products'])))
print('printings:', len(result['printings']), ' names missing from cards_early.json:', sorted(missing)[:20], len(missing))
