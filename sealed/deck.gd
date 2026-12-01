# Decks: format checks, statistics, draw odds, sample hands, and an automatic builder
# that turns a sealed pool into a 40-card deck (used for computer opponents and "Suggest").
#
# A deck is plain data: {name, format: "sealed"|"constructed"|"casual", main: {name: n}, side: {name: n}}
extends RefCounted

const Parser = preload("res://parser/oracle_parser.gd")
const Mana = preload("res://engine/mana.gd")
const Game = preload("res://engine/game.gd")
const BASICS := {"W": "Plains", "U": "Island", "B": "Swamp", "R": "Mountain", "G": "Forest"}
const BASIC_NAMES := ["Plains", "Island", "Swamp", "Mountain", "Forest"]

var cards = {}       # card name -> card data (cards_all.json; the engine tests use cards_early.json)
static var _parsed := {}


static func parsed(c: Dictionary) -> Dictionary:
	if not _parsed.has(c.name):
		_parsed[c.name] = Parser.parse(c)
	return _parsed[c.name]


# "" when the rules engine can play this card in full, otherwise why not. Same test as
# tools/coverage.gd: every line was read, and the engine carries out everything that was read.
static func engine_gap(c: Dictionary) -> String:
	var r = parsed(c)
	if not r.complete:
		var lines: Array = r.get("unparsed", [])
		if lines.is_empty():
			return "the text isn't fully read"
		var first = String(lines[0])
		var why = "not read: %s" % (first if first.length() <= 90 else first.substr(0, 87) + "…")
		if lines.size() > 1:
			why += " (+%d more)" % (lines.size() - 1)
		return why
	var sp = Game.support_problem(r)
	return "" if sp == "" else "the engine can't do this yet: %s" % sp


static func playable(c: Dictionary) -> bool:
	return engine_gap(c) == ""


func _init(db: Dictionary = {}) -> void:
	cards = db


static func new_deck(name: String, format: String = "sealed") -> Dictionary:
	return {"name": name, "format": format, "main": {}, "side": {}}


static func size(part: Dictionary) -> int:
	var t = 0
	for n in part:
		t += int(part[n])
	return t


static func add(deck: Dictionary, name: String, n: int = 1, part: String = "main") -> void:
	deck[part][name] = int(deck[part].get(name, 0)) + n
	if deck[part][name] <= 0:
		deck[part].erase(name)


static func move_card(deck: Dictionary, name: String, from: String, to: String) -> bool:
	if int(deck[from].get(name, 0)) <= 0:
		return false
	add(deck, name, -1, from)
	add(deck, name, 1, to)
	return true


static func to_list(part: Dictionary) -> Array:
	var out = []
	for n in part:
		for i in int(part[n]):
			out.append(n)
	return out


# ---------------------------------------------------------------- rules
# Problems with a deck. `pool` (name -> copies) limits what a sealed deck may use;
# `owned` (name -> copies) does the same for "use my collection" constructed decks.
func problems(deck: Dictionary, pool: Dictionary = {}, owned: Dictionary = {}) -> Array:
	var out = []
	var n = size(deck.main)
	match String(deck.format):
		"sealed":
			if n < 40:
				out.append("A sealed deck needs at least 40 cards (%d)." % n)
			for name in deck.main:
				if name in BASIC_NAMES:
					continue
				var have = int(pool.get(name, 0))
				var used = int(deck.main[name]) + int(deck.side.get(name, 0))
				if int(deck.main[name]) > have:
					out.append("%s: %d in the deck but %d in your pool." % [name, deck.main[name], have])
		"constructed":
			if n < 60:
				out.append("A constructed deck needs at least 60 cards (%d)." % n)
			if size(deck.side) > 15:
				out.append("A sideboard holds at most 15 cards (%d)." % size(deck.side))
			for name in deck.main:
				if name in BASIC_NAMES:
					continue
				var copies = int(deck.main[name]) + int(deck.side.get(name, 0))
				if copies > 4:
					out.append("%s: at most 4 copies (%d)." % [name, copies])
	if not owned.is_empty():
		for name in deck.main:
			if name in BASIC_NAMES:
				continue
			var need = int(deck.main[name]) + int(deck.side.get(name, 0))
			if need > int(owned.get(name, 0)):
				out.append("%s: you own %d of %d." % [name, owned.get(name, 0), need])
	for name in deck.main:
		if not cards.has(name):
			out.append("Unknown card: %s." % name)
	return out


# ---------------------------------------------------------------- statistics
func is_land(name: String) -> bool:
	return String(cards[name].type).contains("Land")


func stats(deck: Dictionary) -> Dictionary:
	var curve = [0, 0, 0, 0, 0, 0, 0]      # 0,1,2,3,4,5,6+ (nonland)
	var pips = {"W": 0, "U": 0, "B": 0, "R": 0, "G": 0}
	var types = {"Creature": 0, "Instant": 0, "Sorcery": 0, "Enchantment": 0, "Artifact": 0, "Land": 0}
	var lands = 0
	var sources = {"W": 0, "U": 0, "B": 0, "R": 0, "G": 0}
	var spells = 0
	var mv_total = 0
	var auto = 0
	for name in deck.main:
		var n = int(deck.main[name])
		var c: Dictionary = cards[name]
		for t in types:
			if String(c.type).contains(t):
				types[t] += n
		if playable(c):
			auto += n
		if is_land(name):
			lands += n
			for col in _land_colors(c):
				sources[col] += n
			continue
		spells += n
		mv_total += int(c.mv) * n
		curve[min(6, int(c.mv))] += n
		var mc = Mana.parse(c.cost)
		for col in pips:
			pips[col] += int(mc[col]) * n
	return {"cards": size(deck.main), "lands": lands, "spells": spells, "curve": curve, "pips": pips,
		"sources": sources, "types": types, "avg_mv": float(mv_total) / max(1, spells),
		"automated": auto, "colors": colors_of(deck)}


static func _land_colors(c: Dictionary) -> Array:
	var out = []
	for t in {"Plains": "W", "Island": "U", "Swamp": "B", "Mountain": "R", "Forest": "G"}:
		if String(c.type).contains(t):
			out.append({"Plains": "W", "Island": "U", "Swamp": "B", "Mountain": "R", "Forest": "G"}[t])
	var tx = String(c.text)
	for col in ["W", "U", "B", "R", "G"]:
		if tx.contains("Add {%s}" % col) or tx.contains("or {%s}" % col):
			if not col in out:
				out.append(col)
	return out


func colors_of(deck: Dictionary) -> Array:
	var seen = {}
	for name in deck.main:
		if not is_land(name):
			for col in cards[name].colors:
				seen[col] = true
	var out = []
	for col in ["W", "U", "B", "R", "G"]:
		if seen.has(col):
			out.append(col)
	return out


# Basic lands to reach `total` lands, split by coloured mana symbols (at least 1 of each colour used).
func suggest_lands(deck: Dictionary, total: int = -1) -> Dictionary:
	var st = stats(deck)
	if total < 0:
		total = 17 if st.spells + st.lands <= 45 else 24
	var need: int = max(0, total - int(st.lands))
	var pip_sum = 0
	for col in st.pips:
		pip_sum += st.pips[col]
	var out = {}
	if need == 0 or pip_sum == 0:
		return out
	var given = 0
	var order: Array = st.pips.keys()
	order.sort_custom(func(a, b): return st.pips[a] > st.pips[b])
	for col in order:
		if st.pips[col] > 0:
			var k: int = max(1, int(round(float(need) * st.pips[col] / pip_sum)))
			out[BASICS[col]] = k
			given += k
	# fix rounding on the main colour
	var main: String = BASICS[order[0]]
	out[main] += need - given
	if out[main] <= 0:
		out.erase(main)
	return out


# Hypergeometric: chance of at least `k` of `hits` cards in `draws` draws from `deck_size`.
static func odds_at_least(deck_size: int, hits: int, draws: int, k: int = 1) -> float:
	var p = 0.0
	for i in range(k, min(hits, draws) + 1):
		p += _choose(hits, i) * _choose(deck_size - hits, draws - i) / _choose(deck_size, draws)
	return p


static func _choose(n: int, r: int) -> float:
	if r < 0 or r > n:
		return 0.0
	var x = 1.0
	for i in r:
		x = x * (n - i) / (i + 1)
	return x


# Odds table for the deck: lands in the opening hand, each colour by turn 3, a named card by turn 4.
func odds(deck: Dictionary, on_play: bool = true) -> Dictionary:
	var st = stats(deck)
	var n: int = st.cards
	var lands: int = st.lands
	if n < 11:
		return {"lands_in_hand": {}, "keepable": 0.0, "color_by_turn3": {}, "land_drops_4": 0.0}
	var hand = {}
	for k in 8:
		hand[k] = _exact(n, lands, 7, k)
	var by_turn3: int = 7 + (2 if on_play else 3)
	var colors = {}
	for col in st.sources:
		if st.sources[col] > 0:
			colors[col] = odds_at_least(n, st.sources[col], by_turn3, 1)
	return {"lands_in_hand": hand, "keepable": _range(n, lands, 7, 2, 5), "color_by_turn3": colors,
		"land_drops_4": odds_at_least(n, lands, 7 + (3 if on_play else 4), 4)}


static func _exact(n: int, hits: int, draws: int, k: int) -> float:
	return _choose(hits, k) * _choose(n - hits, draws - k) / _choose(n, draws)


static func _range(n: int, hits: int, draws: int, lo: int, hi: int) -> float:
	var p = 0.0
	for k in range(lo, hi + 1):
		p += _exact(n, hits, draws, k)
	return p


static func sample_hand(deck: Dictionary, rng: RandomNumberGenerator, n: int = 7) -> Array:
	var lib = to_list(deck.main)
	for i in range(lib.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var t = lib[i]
		lib[i] = lib[j]
		lib[j] = t
	return lib.slice(0, n)


# ---------------------------------------------------------------- automatic builder
# How good a card is for a limited deck, roughly. Cards the engine can't play yet count
# for less, so computer decks stay playable.
func rating(name: String) -> float:
	var c: Dictionary = cards[name]
	var p = parsed(c)
	var r = 1.0
	var tl = String(c.type)
	if tl.contains("Creature"):
		var pw = _num(c.power)
		var tg = _num(c.toughness)
		r = 2.5 + (pw + tg) * 0.6 - int(c.mv) * 0.8
		for k in p.keywords:
			r += 0.8 if k in ["flying", "first strike", "trample"] else (-1.5 if k == "defender" else 0.3)
	for e in p.spell:
		if e.op in ["destroy", "damage"]:
			r += 2.5
		elif e.op in ["counter", "bounce", "tap", "draw"]:
			r += 1.0
	for ab in p.abilities:
		if ab.kind == "activated":
			for e in ab.effects:
				if e.op in ["damage", "destroy"]:
					r += 2.0
				elif e.op != "add_mana":
					r += 0.4
	for st in p.statics:
		if st.kind in ["aura_pacify", "anthem"]:
			r += 1.5
	if not playable(c):
		r *= 0.35
	if String(c.cost).contains("{X}") and p.spell.is_empty():
		r *= 0.5
	return r


static func _num(v) -> float:
	var t = String(v)
	return float(t) if t.is_valid_float() else 1.0


# pool: name -> copies. Picks the best two colours (or one) and builds 23 spells + 17 lands.
func auto_build(pool: Dictionary, name: String = "Auto deck", spells_wanted: int = 23, max_copies: int = 99, fill_side: bool = true) -> Dictionary:
	var by_color = {"W": 0.0, "U": 0.0, "B": 0.0, "R": 0.0, "G": 0.0}
	var rated = []
	for n in pool:
		if not cards.has(n) or is_land(n):
			continue
		var r = rating(n)
		for i in min(int(pool[n]), max_copies):
			rated.append([n, r])
		if cards[n].colors.size() == 1:
			by_color[cards[n].colors[0]] += r * int(pool[n])
	rated.sort_custom(func(a, b): return a[1] > b[1])
	var cols: Array = by_color.keys()
	cols.sort_custom(func(a, b): return by_color[a] > by_color[b])
	var best = []
	var best_score = -1.0
	for pair in [[cols[0], cols[1]], [cols[0], cols[2]], [cols[1], cols[2]], [cols[0]]]:
		var picked = _pick(rated, pair, spells_wanted)
		var score = 0.0
		for x in picked:
			score += x[1]
		if picked.size() < spells_wanted:
			score -= (spells_wanted - picked.size()) * 3.0
		if score > best_score:
			best_score = score
			best = [pair, picked]
	var deck = new_deck(name, "sealed")
	for x in best[1]:
		add(deck, x[0])
	# nonbasic lands that make the deck's colours
	for n in pool:
		if cards.has(n) and is_land(n) and not n in BASIC_NAMES:
			var lc = _land_colors(cards[n])
			if not lc.is_empty() and lc.all(func(col): return col in best[0]) and playable(cards[n]):
				add(deck, n, int(pool[n]))
	var lands = suggest_lands(deck, 17)
	for l in lands:
		add(deck, l, lands[l])
	if fill_side:
		for n in pool:
			var side_n = int(pool[n]) - int(deck.main.get(n, 0))
			if side_n > 0:
				add(deck, n, side_n, "side")
	return deck


# Best cards in these colours, keeping a sensible mana curve: first pass respects a target
# number of cards per mana value, the second fills any gaps with the best of the rest.
const CURVE_CAP := {0: 2, 1: 3, 2: 6, 3: 6, 4: 5, 5: 3, 6: 2}

func _pick(rated: Array, colors: Array, want: int) -> Array:
	var out = []
	var used = {}
	var curve = {}
	# Passes 0-1 take only cards the engine plays in full; 2-3 fill what's left from the rest,
	# so a thin pool still makes a full deck.
	for pass_no in 4:
		var curve_pass = pass_no % 2
		for i in rated.size():
			if out.size() >= want:
				break
			if used.has(i):
				continue
			var x: Array = rated[i]
			var c: Dictionary = cards[x[0]]
			if not c.colors.all(func(col): return col in colors):
				continue
			if pass_no < 2 and not playable(c):
				continue
			var mv = min(int(c.mv), 6)
			if curve_pass == 0 and int(curve.get(mv, 0)) >= CURVE_CAP[mv]:
				continue
			if curve_pass == 1 and mv == 6 and int(curve.get(6, 0)) >= 3:
				continue
			used[i] = true
			out.append(x)
			curve[mv] = int(curve.get(mv, 0)) + 1
	return out


# ---------------------------------------------------------------- text import / export
static func to_text(deck: Dictionary) -> String:
	var lines = []
	for n in deck.main:
		lines.append("%d %s" % [deck.main[n], n])
	if not deck.side.is_empty():
		lines.append("")
		lines.append("Sideboard")
		for n in deck.side:
			lines.append("%d %s" % [deck.side[n], n])
	return "\n".join(lines)


static func from_text(text: String, name: String = "Imported", format: String = "constructed") -> Dictionary:
	var deck = new_deck(name, format)
	var part = "main"
	for raw in text.split("\n"):
		var line = raw.strip_edges()
		if line == "":
			continue
		if line.to_lower().begins_with("sideboard") or line.to_lower() == "sb:":
			part = "side"
			continue
		var m = RegEx.create_from_string("^(?:SB:\\s*)?(\\d+)x?\\s+(.+)$").search(line)
		if m:
			add(deck, m.get_string(2).strip_edges(), int(m.get_string(1)), "side" if line.begins_with("SB:") else part)
	return deck
