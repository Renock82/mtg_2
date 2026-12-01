#!/usr/bin/env python3
"""Background facts for the Z zoom panel, for every card in data/cards_early.json:
every English printing (set, year, number, rarity), official rulings,
Reserved List status, current banned/restricted status in Vintage, Legacy and Premodern, and cards
that refer to it. All from the magic-search-engine index (mtgjson + WotC rulings and B&R history).
Nothing here is invented: a fact is only shown when the data has it.

Usage: python3 tools/build_card_extra.py /path/to/magic-search-engine/index
"""
import json, os, sys, collections

idx = sys.argv[1] if len(sys.argv) > 1 else '/home/claude/data/mse/index'
here = os.path.dirname(os.path.abspath(__file__))
names = {c['name'] for c in json.load(open(os.path.join(here, '..', 'data', 'cards_early.json')))}
sets = json.load(open(os.path.join(idx, 'sets.json')))
RAR = {0: 'basic', 1: 'common', 2: 'uncommon', 3: 'rare', 4: 'mythic', 5: 'special'}
LANG = {'de': 'German', 'fr': 'French', 'it': 'Italian', 'sp': 'Spanish', 'pt': 'Portuguese', 'jp': 'Japanese',
        'cs': 'Chinese (Simplified)', 'ct': 'Chinese (Traditional)', 'kr': 'Korean', 'ru': 'Russian'}

out = {}
for line in open(os.path.join(idx, 'cards.jsonl'), encoding='utf-8'):
    name, d = json.loads(line)
    if name not in names:
        continue
    prints = []
    seen = set()
    for code, p in d['*']:
        if 'l' in p or code not in sets:
            continue
        s = sets[code]
        key = (code,)
        art_key = (code, p.get('a', ''))
        prints.append({'set': code, 'name': s['name'], 'date': p.get('d') or s.get('release_date', ''), 'n': p['n'],
                       'r': RAR.get(p.get('r'), ''), 'a': p.get('a', ''), 'kind': [t for t in s.get('types', []) if t not in ('booster', 'standard')][:2]})
    prints.sort(key=lambda x: x['date'])
    e = {'printings': prints}
    if d.get('rs'):
        e['reserved'] = True
    if d.get('rl'):
        e['related'] = d['rl']
    out[name] = e

for line in open(os.path.join(idx, 'rulings.jsonl'), encoding='utf-8'):
    date, text, cards = json.loads(line)
    for n in cards:
        if n in out:
            out[n].setdefault('rulings', []).append([date, text])

bl = json.load(open(os.path.join(idx, 'banlist_history.json')))
for fmt in ['vintage', 'legacy', 'premodern']:
    status = {}
    since = {}
    for ch in bl[fmt]:
        for n, st in ch['changes'].items():
            status[n] = st
            since[n] = ch.get('date', '')
    for n, st in status.items():
        if n in out and st in ('banned', 'restricted'):
            out[n].setdefault('bans', []).append([fmt.capitalize(), st, since[n]])

p = os.path.join(here, '..', 'data', 'card_extra.json')
json.dump(out, open(p, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
c = collections.Counter()
for e in out.values():
    for k in e:
        c[k] += 1
print('wrote', p, os.path.getsize(p) // 1024, 'KB', len(out), 'cards', dict(c))
