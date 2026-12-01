# Opens booster packs, starter and theme decks, bundles, boxes and cases from every Magic set,
# with the real collation odds.
#
# Data (built by tools/build_sealed_all.py from the magic-sealed-data / magic-search-engine
# research): data/sets/index.json (the set list and products), data/sets/<code>.json (that set's
# boosters: layouts and sheets; its decklists), data/printings.json (every printing's name and
# rarity), data/printings/<set>.json (artist, flavour text, print-sheet code), read on demand.
#
# A card's weight on a sheet is how often it turns up in that slot (on the old sets, how many
# times it was printed on the 121-card sheet). Opened cards are "set:number", with "#f" for a
# foil and "#e" for an etched foil.
#
# Sheet kinds, matching how the packs were made:
#   plain       one draw per slot, weighted; a pack never repeats a card from the same sheet
#               (basic lands excepted)
#   balanced    commons: at least one of each colour, the rest weighted to keep the sheet's odds
#   duplicates  old starter decks, cut straight from the sheets, so repeats happen
#   fixed       every card on the sheet, every time (fixed slots such as a set's showcase land)
extends RefCounted

const RAR := {"b": "basic", "c": "common", "u": "uncommon", "r": "rare", "m": "mythic", "s": "special"}

var index = {}           # code -> set entry
var _order = []          # set entries by release date
var names = {}           # "set:number" -> [name, rarity letter]
var _setfiles = {}       # code -> {packs, decks}
var _details = {}        # printing set -> {key: details}
var _cum = {}
var _ev = {}


func load_file(_path: String = "") -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/sets/index.json"))
	_order = d.sets
	index = {}
	for s in _order:
		index[s.code] = s
	names = JSON.parse_string(FileAccess.get_file_as_string("res://data/printings.json"))


func sets() -> Array:
	return _order


func has_set(code: String) -> bool:
	return index.has(code)


func set_info(code: String) -> Dictionary:
	return index.get(code, {"code": code, "name": code.to_upper(), "released": "", "packs": {}, "products": [], "checklist": []})


func _setfile(code: String) -> Dictionary:
	if not _setfiles.has(code):
		var p = "res://data/sets/%s.json" % code
		_setfiles[code] = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else {"packs": {}, "decks": {}}
	return _setfiles[code]


func pack_def(pack_key: String) -> Dictionary:
	return _setfile(pack_key.get_slice("-", 0)).packs[pack_key]


static func base_key(key: String) -> String:
	return key.get_slice("#", 0)


static func is_foil(key: String) -> bool:
	return key.contains("#")


func has_printing(key: String) -> bool:
	return names.has(base_key(key))


func card_name(key: String) -> String:
	return names[base_key(key)][0]


func rarity(key: String) -> String:
	return RAR.get(names[base_key(key)][1], "special")


# Everything known about a printing: name, set, number, rarity, artist, flavour, print-sheet
# code, plus foil/etched for an opened card.
func printing(key: String) -> Dictionary:
	var b = base_key(key)
	var code = b.get_slice(":", 0)
	if not _details.has(code):
		var p = "res://data/printings/%s.json" % code
		_details[code] = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else {}
	var d: Dictionary = _details[code].get(b, {})
	if d.is_empty():
		var n = names.get(b, [b, "s"])
		d = {"name": n[0], "set": code, "number": b.get_slice(":", 1), "rarity": RAR.get(n[1], "special")}
	if key == b:
		return d
	var out = d.duplicate()
	out["foil"] = true
	out["etched"] = key.ends_with("#e")
	out["key"] = key
	return out


func products(code: String) -> Array:
	return set_info(code).products


func product(code: String, name: String) -> Dictionary:
	for p in set_info(code).products:
		if p.name == name:
			return p
	return {}


# ---------------------------------------------------------------- weighted draws
func _table(id: String, cards: Array) -> Dictionary:
	if not _cum.has(id):
		var keys = []
		var cum = []
		var total = 0
		for c in cards:
			total += int(c[1])
			keys.append(c[0])
			cum.append(total)
		_cum[id] = {"keys": keys, "cum": cum, "total": total}
	return _cum[id]


# A uniform whole number in [0, n). randi_range only covers 32 bits, and modern sheets have weights
# in the hundreds of trillions (Final Fantasy's wildcard sheet totals 1.8e14): past 2^31 it overflowed
# and kept picking the first cards on the sheet. Two 32-bit draws make a 63-bit one instead.
static func below(rng: RandomNumberGenerator, n: int) -> int:
	if n <= 1:
		return 0
	if n < 2147483647:
		return rng.randi_range(0, n - 1)
	var v: int = ((int(rng.randi()) & 0x7FFFFFFF) << 32) | int(rng.randi())
	return v % n


func _draw(t: Dictionary, rng: RandomNumberGenerator) -> String:
	var r = below(rng, int(t.total))
	var lo = 0
	var hi: int = t.cum.size() - 1
	while lo < hi:
		var mid = (lo + hi) / 2
		if r < int(t.cum[mid]):
			hi = mid
		else:
			lo = mid + 1
	return t.keys[lo]


func _is_basic(key: String) -> bool:
	return names[base_key(key)][1] == "b"


func draw_sheet(pack_key: String, sheet_name: String, n: int, rng: RandomNumberGenerator) -> Array:
	var sh: Dictionary = pack_def(pack_key).sheets[sheet_name]
	var id = pack_key + "/" + sheet_name
	var out = []
	if sh.cards.is_empty():
		return out
	match String(sh.kind):
		"fixed":
			for c in sh.cards:
				for i in int(c[1]):
					out.append(c[0])
			return out
		"duplicates":
			var t = _table(id, sh.cards)
			for i in n:
				out.append(_draw(t, rng))
		"plain":
			var t = _table(id, sh.cards)
			var seen = {}
			var tries = 0
			while out.size() < n:
				var k = _draw(t, rng)
				var nm: String = card_name(k)
				tries += 1
				if seen.has(nm) and tries < 500:
					continue
				# Basic lands filled many slots on the old sheets (Alpha's Plains: 9 of 121
				# commons), and real packs often had two of the same basic, so they may repeat.
				if not _is_basic(k):
					seen[nm] = true
				out.append(k)
		"balanced":
			out = _draw_balanced(id, sh, n, rng)
	return out


# The colour-balanced common run (same method as magic-search-engine's ColorBalancedCardSheet):
# one card of each colour first, then the rest from colour groups whose odds are adjusted so that
# every card still turns up exactly as often as its sheet share. A repeat is redrawn from the same
# colour (the research model re-rolls the colour too, which tilts packs toward small groups).
func _draw_balanced(id: String, sh: Dictionary, n: int, rng: RandomNumberGenerator) -> Array:
	var groups = ["w", "u", "b", "r", "g", "c"]
	var tables = []
	var weights = []
	var total = 0
	for g in groups:
		var cards: Array = sh.colors[g]
		tables.append(_table(id + "/" + g, cards) if not cards.is_empty() else {})
		var w = 0
		for c in cards:
			w += int(c[1])
		weights.append(w)
		total += w
	var out = []
	var seen = {}
	if n <= 5:
		# too few slots to balance: plain weighted draws
		var t = _table(id, sh.cards)
		while out.size() < n:
			var k = _draw(t, rng)
			if not seen.has(card_name(k)):
				seen[card_name(k)] = true
				out.append(k)
		return out
	for i in 5:
		if tables[i].is_empty():
			continue
		var k = _draw(tables[i], rng)
		out.append(k)
		seen[card_name(k)] = true
	var adj = []
	for i in 6:
		adj.append(max(0, weights[i] * n - (total if i < 5 else 0)))
	var denom = 0
	for a in adj:
		denom += a
	while out.size() < n:
		var r = below(rng, max(1, denom))
		var pick = -1
		for i in 6:
			r -= adj[i]
			if r < 0:
				pick = i
				break
		if pick < 0 or tables[pick].is_empty():
			continue
		var k = ""
		for attempt in 50:
			var c = _draw(tables[pick], rng)
			if not seen.has(card_name(c)):
				k = c
				break
		if k == "":
			continue
		seen[card_name(k)] = true
		out.append(k)
	return out


# ---------------------------------------------------------------- packs and products
const SHEET_RANK := ["basic", "land", "common", "uncommon", "rare", "mythic"]


static func _sheet_rank(s: String) -> int:
	var low = s.to_lower()
	if low.contains("foil") or low.contains("fun") or low.contains("special") or low.contains("list"):
		return 8
	for i in SHEET_RANK.size():
		if low.begins_with(SHEET_RANK[i]):
			return i
	return 7


func open_pack(pack_key: String, rng: RandomNumberGenerator) -> Array:
	var pk = pack_def(pack_key)
	var layouts: Array = pk.layouts
	var layout: Dictionary = layouts[0][0]
	if layouts.size() > 1:
		var tot = 0
		for l in layouts:
			tot += int(l[1])
		var r = below(rng, tot)
		for l in layouts:
			r -= int(l[1])
			if r < 0:
				layout = l[0]
				break
	var out = []
	var sheet_names: Array = layout.keys()
	sheet_names.sort_custom(func(a, b): return _sheet_rank(a) < _sheet_rank(b))
	for sheet in sheet_names:
		out.append_array(draw_sheet(pack_key, sheet, int(layout[sheet]), rng))
	return out


# A whole product. Returns {name, set, packs: [{pack, name, product, cards, kind}], extras: [..]}
func open_product(code: String, name: String, rng: RandomNumberGenerator) -> Dictionary:
	var out = {"name": name, "set": code, "packs": [], "extras": []}
	var p = product(code, name)
	assert(not p.is_empty(), "unknown product " + name)
	_open_into(code, p.contents, p.name, rng, out)
	return out


func _open_into(code: String, contents: Array, pname: String, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var loose = []
	for c in contents:
		var n = int(c.get("n", 1))
		if c.has("pack"):
			for i in n:
				out.packs.append({"pack": c.pack, "name": pack_def(c.pack).name, "product": pname, "cards": open_pack(c.pack, rng), "kind": "pack"})
		elif c.has("product"):
			var sub = product(c.get("product_set", code), c.product)
			for i in n:
				if not sub.is_empty():
					_open_into(c.get("product_set", code), sub.contents, sub.name, rng, out)
		elif c.has("deck"):
			var dl: Array = _setfile(code).decks.get("%s|%s" % [c.deck_set, c.deck], [])
			for i in n:
				var cards = []
				for e in dl:
					for j in int(e[0]):
						cards.append(e[1])
				out.packs.append({"pack": "", "name": c.deck, "product": pname, "cards": cards, "kind": "deck"})
		elif c.has("card"):
			for i in n:
				loose.append(c.card)
		elif c.has("variable"):
			for i in n:
				var tot = 0
				for o in c.variable:
					tot += int(o.chance)
				var r = below(rng, max(1, tot))
				for o in c.variable:
					r -= int(o.chance)
					if r < 0:
						_open_into(code, o.contents, pname, rng, out)
						break
		elif c.has("other"):
			out.extras.append(("%d× " % n if n > 1 else "") + String(c.other))
	if not loose.is_empty():
		out.packs.append({"pack": "", "name": "Promo card%s" % ("s" if loose.size() > 1 else ""), "product": pname, "cards": loose, "kind": "promo"})


# Exact odds: expected copies of each opened key ("set:number", "#f" foil) per pack.
func expected_per_pack(pack_key: String) -> Dictionary:
	if _ev.has(pack_key):
		return _ev[pack_key]
	var pk = pack_def(pack_key)
	var ev = {}
	var ltot = 0
	for l in pk.layouts:
		ltot += int(l[1])
	for l in pk.layouts:
		var lw = float(l[1]) / ltot
		for sheet in l[0]:
			var sh: Dictionary = pk.sheets[sheet]
			var n = int(l[0][sheet])
			var total = 0
			for c in sh.cards:
				total += int(c[1])
			for c in sh.cards:
				var per = float(c[1]) if sh.kind == "fixed" else n * float(c[1]) / max(1, total)
				ev[c[0]] = ev.get(c[0], 0.0) + lw * per
	_ev[pack_key] = ev
	return ev


func name_odds(pack_key: String) -> Dictionary:
	var by = {}
	var ev = expected_per_pack(pack_key)
	for k in ev:
		var nm: String = card_name(k)
		by[nm] = by.get(nm, 0.0) + ev[k]
	return by


# Every printing key of a set (from the global list), built once.
var _by_set = {}
func keys_of_set(code: String) -> Array:
	if _by_set.is_empty():
		for k in names:
			var sc = k.get_slice(":", 0)
			if not _by_set.has(sc):
				_by_set[sc] = []
			_by_set[sc].append(k)
	return _by_set.get(code, [])
