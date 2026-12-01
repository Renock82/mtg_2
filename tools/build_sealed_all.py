#!/usr/bin/env python3
"""Pack and product data for every Magic set, Alpha to today.

Sources (both by Tomasz "taw" Wegrzanowski, built from WotC checklists, print-sheet scans,
openings on video and mtgjson):
  magic-sealed-data/sealed_extended_data.json   every booster: layouts and fully resolved sheets
                                                (set, number, weight, foil/etched) — 1,000+ boosters
  magic-search-engine/index/                     cards.jsonl (printings: name, rarity, artist, flavour,
                                                print-sheet codes), sets.json, products.jsonl (boxes,
                                                cases, bundles, starter and theme decks), deck_index.json
                                                (decklists), rulings.jsonl, banlist_history.json

Writes (all under data/):
  sets/index.json        the set list: name, date, products, checklist for completion
  sets/<code>.json       one set: its boosters (layouts + sheets), the printings they use, its decklists
  printings.json         every printing used anywhere: "set:number" -> [name, rarity letter]
  cards_all.json         every card (36,000+): cost, type, rules text, P/T, colours, first printing
  extra/<letter>.json    background for the zoom panel: printings, rulings, Reserved List, B&R

English only: non-English printings, foreign-language-only sets (Renaissance, Rinascimento …) and
language-specific products (Japanese draft boosters …) are left out.

Usage: python3 -I tools/build_sealed_all.py <magic-sealed-data dir> <magic-search-engine index dir>
"""
import json, os, re, sys, collections

SEALED = sys.argv[1] if len(sys.argv) > 1 else '/tmp/msd/repo'
IDX = sys.argv[2] if len(sys.argv) > 2 else '/tmp/mse/repo/index'
HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, '..', 'data')
RL = {0: 'b', 1: 'c', 2: 'u', 3: 'r', 4: 'm', 5: 's'}
RNAME = {'b': 'basic', 'c': 'common', 'u': 'uncommon', 'r': 'rare', 'm': 'mythic', 's': 'special'}
LANG_WORDS = re.compile(r'\b(Japanese|Chinese|Korean|Russian|German|French|Italian|Spanish|Portuguese)\b')

os.makedirs(os.path.join(DATA, 'sets'), exist_ok=True)
os.makedirs(os.path.join(DATA, 'extra'), exist_ok=True)
sets = json.load(open(os.path.join(IDX, 'sets.json')))

# ---------------------------------------------------------------- cards and printings
cards = {}            # name -> card
prints = {}           # "set:number" -> printing details
card_raw = {}
for line in open(os.path.join(IDX, 'cards.jsonl'), encoding='utf-8'):
    name, d = json.loads(line)
    card_raw[name] = d
    tp = ' '.join(d.get('tp') or [])
    t = ' '.join(d.get('t') or [])
    tb = ' '.join(d.get('tb') or [])
    tl = (tp + ' ' + t).strip() + ((' — ' + tb) if tb else '')
    cards[name] = {'name': name, 'cost': (d.get('m') or '').upper(), 'mv': d.get('v', 0), 'type': tl,
                   'text': d.get('o', ''), 'power': '' if d.get('p') is None else str(d['p']),
                   'toughness': '' if d.get('to') is None else str(d['to']),
                   'colors': [c.upper() for c in (d.get('c') or '')], 'ci': (d.get('ci') or '').upper()}
    for code, p in d['*']:
        key = '%s:%s' % (code, p['n'])
        if 'l' in p:
            continue                  # a non-English printing
        prints[key] = {'name': name, 'set': code, 'number': p['n'], 'rarity': RNAME[RL.get(p.get('r'), 's')],
                       'artist': p.get('a', ''), 'ps': p.get('ps', ''), 'flavor': p.get('fl', ''),
                       'date': p.get('d') or sets.get(code, {}).get('release_date', '')}
print('cards', len(cards), 'printings', len(prints))


def is_land(name):
    return 'Land' in cards.get(name, {}).get('type', '')


# ---------------------------------------------------------------- boosters
boosters = json.load(open(os.path.join(SEALED, 'sealed_extended_data.json')))
by_set = collections.defaultdict(dict)
used_keys = collections.defaultdict(set)     # set file -> printing keys it needs
missing = set()
for b in boosters:
    # digital boosters (MTG Arena, Magic Online) are kept: real products with real collation,
    # and their names say where they were sold
    if LANG_WORDS.search(b['name']) or b['code'].split('-', 1)[-1] in ('jp', 'japanese'):
        continue
    sheets = {}
    for sname, sh in b['sheets'].items():
        kind = 'fixed' if sh.get('fixed') else ('duplicates' if sh.get('allow_duplicates') else
                                                 ('balanced' if sh.get('balance_colors') else 'plain'))
        cl = []
        for c in sh['cards']:
            k = '%s:%s' % (c['set'], c['number'])
            if k not in prints:
                missing.add(k)
                continue
            used_keys[b['set_code']].add(k)
            cl.append([k + ('#e' if c.get('etched') else ('#f' if c['foil'] else '')), c['weight']])
        out = {'kind': kind, 'cards': cl, 'size': sum(w for _, w in cl)}
        if kind == 'balanced':
            groups = {g: [] for g in 'wubrgc'}
            for k, w in cl:
                pr = prints[k.split('#')[0]]
                ci = '' if is_land(pr['name']) else cards[pr['name']]['ci'].lower()
                groups[ci if len(ci) == 1 else 'c'].append([k, w])
            out['colors'] = groups
        sheets[sname] = out
    # slots whose sheet is left empty (only non-English or unknown printings) are dropped from the layout
    layouts = []
    for x in b['boosters']:
        slots = {k: v for k, v in x['sheets'].items() if sheets.get(k, {}).get('size', 0) > 0}
        if slots:
            layouts.append([slots, x['weight']])
    sheets = {k: v for k, v in sheets.items() if v['size'] > 0}
    if not layouts:
        continue
    by_set[b['set_code']][b['code']] = {'name': b['name'], 'layouts': layouts, 'sheets': sheets}
print('boosters kept', sum(len(v) for v in by_set.values()), 'missing printings', len(missing))

# ---------------------------------------------------------------- decks and products
decks = collections.defaultdict(dict)
for d in json.load(open(os.path.join(IDX, 'deck_index.json'))):
    cl = []
    for part in d['cards'].values():
        for e in part:
            k = '%s:%s' % (e[1], e[2])
            if k in prints:
                cl.append([e[0], k + ('#f' if len(e) > 3 and e[3] == 'foil' else '')])
    decks[d['set_code']][d['name']] = cl

KIND = {'booster_pack': 'Booster pack', 'booster_box': 'Booster box', 'booster_case': 'Booster case',
        'limited_aid_tool': 'Starter deck', 'limited_aid_case': 'Starter deck display', 'bundle': 'Bundle',
        'bundle_case': 'Bundle case', 'deck': 'Deck', 'deck_box': 'Deck display', 'multiple_decks': 'Gift box',
        'box_set': 'Box set', 'subset': 'Box set', 'kit': 'Kit'}
products = collections.defaultdict(list)
for line in open(os.path.join(IDX, 'products.jsonl'), encoding='utf-8'):
    p = json.loads(line)
    if p.get('language') or LANG_WORDS.search(p['name']) or 'MTGO' in p['name'] or 'Redemption' in p['name']:
        continue
    products[p['set_code']].append(p)


def conv_contents(code, contents, deck_use):
    out = []
    for c in contents:
        t = c[1]
        if t == 'pack':
            sc = c[2].split('-')[0]
            if c[2] in by_set.get(sc, {}):
                out.append({'n': c[0], 'pack': c[2], 'pack_set': sc})
            else:
                out.append({'n': c[0], 'other': 'a %s pack (not simulated)' % c[2]})
        elif t == 'product':
            out.append({'n': c[0], 'product': c[3], 'product_set': c[2]})
        elif t == 'deck':
            dl = decks.get(c[2], {}).get(c[3])
            if dl:
                deck_use[(c[2], c[3])] = dl
                out.append({'n': c[0], 'deck': c[3], 'deck_set': c[2]})
            else:
                out.append({'n': c[0], 'other': c[3]})
        elif t == 'card':
            k = '%s:%s' % (c[2], c[3])
            if k in prints:
                out.append({'n': c[0], 'card': k + ('#f' if len(c) > 5 and c[5] == 'foil' else ''), 'card_set': c[2]})
            else:
                out.append({'n': c[0], 'other': c[4] if len(c) > 4 else 'a promo card'})
        elif t == 'variable':
            opts = []
            for o in c[2]:
                opts.append({'chance': o['chance'], 'total': o['total'], 'contents': conv_contents(code, o['subproduct'], deck_use)})
            out.append({'n': c[0], 'variable': opts})
        elif t == 'other':
            out.append({'n': c[0], 'other': c[2]})
        elif t == 'token':
            out.append({'n': c[0], 'other': '%s token' % (c[4] if len(c) > 4 else '')})
    return out


def opens_something(contents, names):
    for c in contents:
        if 'pack' in c or 'deck' in c or 'card' in c:
            return True
        if 'product' in c and c['product'] in names:
            return True
        if 'variable' in c and any(opens_something(o['contents'], names) for o in c['variable']):
            return True
    return False


index = []
all_codes = sorted(set(by_set) | {c for c in products if c in sets})
global_print = {}
FOREIGN_SETS = {'ren', 'rin', 'q03', 'psal', 'ps11', 'jp1', 'pjjt', 'pjsc'}   # printed only in other languages
for code in all_codes:
    s = sets.get(code)
    if not s or code in FOREIGN_SETS:
        continue
    deck_use = {}
    plist = []
    for p in products.get(code, []):
        plist.append({'name': p['name'], 'kind': KIND.get(p['category'], p['category']), 'category': p['category'],
                      'contents': conv_contents(code, p.get('contents', []), deck_use)})
    # boosters no product mentions (and not digital) get a plain "pack" product of their own
    named = {c['pack'] for p in plist for c in p['contents'] if 'pack' in c}
    for bc, b in by_set.get(code, {}).items():
        if bc not in named and not any(bc.endswith(x) for x in ('sample', 'box-topper')):
            plist.append({'name': b['name'], 'kind': 'Booster pack', 'category': 'booster_pack',
                          'contents': [{'n': 1, 'pack': bc, 'pack_set': code}]})
    # keep products that open into something (iterate: products can contain products)
    while True:
        names = {p['name'] for p in plist}
        keep = [p for p in plist if opens_something(p['contents'], names)]
        if len(keep) == len(plist):
            break
        plist = keep
    if not plist:
        continue
    keys = set(used_keys.get(code, set()))
    for (dc, dn), dl in deck_use.items():
        for n, k in dl:
            keys.add(k.split('#')[0])
    for p in plist:
        for c in p['contents']:
            if 'card' in c:
                keys.add(c['card'].split('#')[0])
    # checklist for completion: this set's own cards that come in its boosters (or decks)
    own = {}
    for k in keys:
        pr = prints[k]
        if pr['set'] == code and pr['rarity'] != 'basic':
            own.setdefault(pr['name'], pr['rarity'])
    setfile = {'packs': by_set.get(code, {}),
               'decks': {('%s|%s' % k): v for k, v in deck_use.items()}}
    with open(os.path.join(DATA, 'sets', code + '.json'), 'w', encoding='utf-8') as f:
        json.dump(setfile, f, ensure_ascii=False, separators=(',', ':'))
    for k in keys:
        global_print[k] = [prints[k]['name'], prints[k]['rarity'][0] if prints[k]['rarity'] != 'mythic' else 'm']
    index.append({'code': code, 'name': s['name'], 'released': s.get('release_date', ''),
                  'types': s.get('types', []), 'block': s.get('block_name', ''),
                  'packs': {bc: b['name'] for bc, b in by_set.get(code, {}).items()},
                  'products': plist, 'checklist': sorted([[n, r] for n, r in own.items()])})
index.sort(key=lambda e: (e['released'], e['code']))
json.dump({'source': 'magic-sealed-data and magic-search-engine (github.com/taw)', 'sets': index},
          open(os.path.join(DATA, 'sets', 'index.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
json.dump(global_print, open(os.path.join(DATA, 'printings.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
# printing details, grouped by the printing's own set (read on demand)
os.makedirs(os.path.join(DATA, 'printings'), exist_ok=True)
by_pset = collections.defaultdict(dict)
for k in global_print:
    pr = dict(prints[k])
    del pr['date']
    for f in ('ps', 'flavor', 'lang', 'artist'):
        if not pr.get(f):
            pr.pop(f, None)
    by_pset[prints[k]['set']][k] = pr
for sc, m in by_pset.items():
    json.dump(m, open(os.path.join(DATA, 'printings', sc + '.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

# ---------------------------------------------------------------- every card, with its first printing
order = {e['code']: i for i, e in enumerate(index)}
first = {}
for k, v in global_print.items():
    pr = prints[k]
    cur = first.get(pr['name'])
    if cur is None or (pr['date'], k) < (prints[cur]['date'], cur):
        first[pr['name']] = k
for name, c in cards.items():
    if name in first:
        c['pp'] = first[name]
json.dump(sorted(cards.values(), key=lambda c: c['name']), open(os.path.join(DATA, 'cards_all.json'), 'w', encoding='utf-8'),
          ensure_ascii=False, separators=(',', ':'))

# ---------------------------------------------------------------- background for the zoom panel
extra = collections.defaultdict(dict)
for name, d in card_raw.items():
    pl = []
    for code, p in d['*']:
        if 'l' in p or code not in sets:
            continue
        pl.append({'set': code, 'name': sets[code]['name'], 'date': p.get('d') or sets[code].get('release_date', ''),
                   'n': p['n'], 'r': RNAME[RL.get(p.get('r'), 's')], 'a': p.get('a', '')})
    pl.sort(key=lambda x: x['date'])
    e = {'printings': pl[:60], 'printing_count': len(pl)}
    if len(pl) > 60:
        e['last_printing'] = pl[-1]
    if d.get('rs'):
        e['reserved'] = True
    if d.get('rl'):
        e['related'] = d['rl']
    extra[name] = e
for line in open(os.path.join(IDX, 'rulings.jsonl'), encoding='utf-8'):
    date, text, cl = json.loads(line)
    for n in cl:
        if n in extra:
            extra[n].setdefault('rulings', []).append([date, text])
bl = json.load(open(os.path.join(IDX, 'banlist_history.json')))
for fmt in ['vintage', 'legacy', 'modern', 'pioneer', 'standard', 'pauper', 'commander', 'premodern']:
    status, since = {}, {}
    for ch in bl.get(fmt, []):
        for n, st in ch['changes'].items():
            status[n] = st
            since[n] = ch.get('date', '')
    for n, st in status.items():
        if n in extra and st in ('banned', 'restricted'):
            extra[n].setdefault('bans', []).append([fmt.capitalize(), st, since[n]])


def bucket(name):
    ch = name[:1].lower()
    return ch if 'a' <= ch <= 'z' else '_'


files = collections.defaultdict(dict)
for n, e in extra.items():
    files[bucket(n)][n] = e
for b, m in files.items():
    json.dump(m, open(os.path.join(DATA, 'extra', b + '.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

# ---------------------------------------------------------------- report
tot = 0
for root, _, fs in os.walk(DATA):
    for f in fs:
        tot += os.path.getsize(os.path.join(root, f))
print('sets with something to open:', len(index), ' first:', index[0]['name'], ' last:', index[-1]['name'], index[-1]['released'])
print('products:', sum(len(e['products']) for e in index), ' printings used:', len(global_print), ' data total %.1f MB' % (tot / 1e6))
