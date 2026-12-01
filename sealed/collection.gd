# Your collection: every printing you own (set + collector number), how many, and where
# it came from. Saved as JSON in the app's user folder.
extends RefCounted

const VERSION := 1

var owned = {}       # printing key ("ice:120") -> count
var history = []     # [{when, what, set, cards: [keys]}] newest last
var path = "user://collection.json"
var packs                # sealed/packs.gd, for printing details and set checklists


func _init(p = null) -> void:
	packs = p


func load_file(p: String = "") -> bool:
	if p != "":
		path = p
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if d == null or not (d is Dictionary):
		return false
	owned = {}
	for k in d.get("owned", {}):
		owned[k] = int(d.owned[k])
	history = d.get("history", [])
	return true


func save() -> void:
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"app": "mtg_2", "version": VERSION, "owned": owned, "history": history}))
	f.close()


# ---------------------------------------------------------------- changes
func add(keys: Array, what: String = "", when: String = "") -> void:
	for k in keys:
		owned[k] = int(owned.get(k, 0)) + 1
	if what != "":
		history.append({"when": when if when != "" else Time.get_datetime_string_from_system(), "what": what,
			"cards": keys.duplicate()})


func add_opened(opened: Dictionary) -> void:
	var all = []
	for p in opened.packs:
		all.append_array(p.cards)
	add(all, opened.name)


# Empty the collection (cards and history).
func clear() -> void:
	owned = {}
	history = []


func remove(key: String, n: int = 1) -> bool:
	if int(owned.get(key, 0)) < n:
		return false
	owned[key] = int(owned[key]) - n
	if owned[key] == 0:
		owned.erase(key)
	return true


# ---------------------------------------------------------------- questions
func count(key: String) -> int:
	return int(owned.get(key, 0))


func total() -> int:
	var t = 0
	for k in owned:
		t += int(owned[k])
	return t


# card name -> copies across all printings
func by_name() -> Dictionary:
	var out = {}
	for k in owned:
		var nm: String = packs.card_name(k)
		out[nm] = int(out.get(nm, 0)) + int(owned[k])
	return out


func copies_of(name: String) -> int:
	return int(by_name().get(name, 0))


# Cards in a set that came in its packs or decks (one entry per card name): [{name, rarity}].
func checklist(code: String) -> Array:
	var out = []
	for c in packs.set_info(code).get("checklist", []):
		out.append({"name": c[0], "rarity": c[1]})
	return out


# {have, total, percent, missing: [names], by_rarity: {rarity: [have, total]}}
func completion(code: String, mine_by_set = null) -> Dictionary:
	var mine = {}
	if mine_by_set != null:
		mine = mine_by_set.get(code, {})
	else:
		for k in owned:
			if k.get_slice(":", 0) == code:
				mine[packs.card_name(k)] = true
	var have = 0
	var missing = []
	var by_r = {}
	var list = checklist(code)
	for c in list:
		if not by_r.has(c.rarity):
			by_r[c.rarity] = [0, 0]
		by_r[c.rarity][1] += 1
		if mine.has(c.name):
			have += 1
			by_r[c.rarity][0] += 1
		else:
			missing.append(c.name)
	return {"have": have, "total": list.size(), "percent": 100.0 * have / max(1, list.size()), "missing": missing, "by_rarity": by_r}


# set code -> {card name: true} for everything owned (one pass, for completion of every set).
func names_by_set() -> Dictionary:
	var out = {}
	for k in owned:
		var sc = k.get_slice(":", 0)
		if not out.has(sc):
			out[sc] = {}
		out[sc][packs.card_name(k)] = true
	return out


# Names you have more than `keep` of (playsets are 4), for trading or selling.
func extras(keep: int = 4) -> Dictionary:
	var out = {}
	var bn = by_name()
	for n in bn:
		if bn[n] > keep and not n in ["Plains", "Island", "Swamp", "Mountain", "Forest"]:
			out[n] = bn[n] - keep
	return out
