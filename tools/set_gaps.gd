# What blocks one set's cards, weighted by how often you'd open them (common 1, uncommon 1/3,
# rare 1/8): the cards to teach next for that set's sealed games.
#   godot --headless --path . --script res://tools/set_gaps.gd -- set=ice [top=40] [lines=40]
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")

const WEIGHT := {"c": 1.0, "u": 1.0 / 3.0, "r": 1.0 / 8.0, "m": 1.0 / 8.0, "l": 0.0}

func _init():
	var args = {}
	for a in OS.get_cmdline_user_args():
		var kv = a.split("=")
		if kv.size() == 2: args[kv[0]] = kv[1]
	var code = String(args.get("set", "ice")).to_lower()
	var top = int(args.get("top", "40"))
	var nlines = int(args.get("lines", "40"))
	var cards = {}
	for c in JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json")):
		cards[c.name] = c
	var prints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/printings.json"))
	var rar = {}   # name -> best (most common) rarity in this set
	for k in prints:
		if k.split(":")[0] != code: continue
		var nm = prints[k][0]
		var w = WEIGHT.get(prints[k][1], 0.0)
		rar[nm] = max(rar.get(nm, 0.0), w)
	var rows = []
	var line_w = {}
	var line_n = {}
	var line_ex = {}
	var total = 0.0
	var ok_w = 0.0
	var ok_n = 0
	var num = RegEx.create_from_string("\\d+")
	for nm in rar:
		if not cards.has(nm) or rar[nm] <= 0.0: continue
		var w: float = rar[nm]
		total += w
		var r = Parser.parse(cards[nm])
		var un: Array = r.unparsed.duplicate()
		var prob = Game.support_problem(r) if r.complete else ""
		if r.complete and prob == "":
			ok_w += w
			ok_n += 1
			continue
		if prob != "": un.append("(engine) " + prob)
		rows.append([w, nm, un])
		for l in un:
			var key = num.sub(String(l), "N", true)
			line_w[key] = line_w.get(key, 0.0) + w / un.size()
			line_n[key] = line_n.get(key, 0) + 1
			if not line_ex.has(key): line_ex[key] = nm
	rows.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[2].size() < b[2].size())
	print("%s: %d of %d nonland cards playable; %.1f%% of what you'd open" % [code, ok_n, ok_n + rows.size(), 100.0 * ok_w / total])
	print("\nNot yet playable (commons first, fewest blocking lines first):")
	for r in rows.slice(0, top):
		print("%4.2f  %-28s %s" % [r[0], r[1], " | ".join(r[2].map(func(x): return String(x).substr(0, 100)))])
	var keys = line_w.keys()
	keys.sort_custom(func(a, b): return line_w[a] > line_w[b])
	print("\nBlocking lines by weight:")
	for k in keys.slice(0, nlines):
		print("%5.2f %3d  %s   (%s)" % [line_w[k], line_n[k], k.substr(0, 120), line_ex[k]])
	quit()
