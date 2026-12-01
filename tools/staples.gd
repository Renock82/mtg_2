# Staples first: early-set cards the engine can't yet play, ranked by how many sets
# they were printed in (all of Magic's history), with the lines holding each back.
#   godot --headless --path . --script res://tools/staples.gd -- [top=60] [lines=40]
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")

func _init():
	var args = {}
	for a in OS.get_cmdline_user_args():
		var kv = a.split("=")
		if kv.size() == 2: args[kv[0]] = kv[1]
	var top = int(args.get("top", "60"))
	var nlines = int(args.get("lines", "40"))
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var prints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/printings.json"))
	var sets_of = {}   # name -> {set: true}
	for k in prints:
		var nm = prints[k][0]
		if not sets_of.has(nm): sets_of[nm] = {}
		sets_of[nm][k.split(":")[0]] = true
	var rows = []
	var line_w = {}    # blocking line -> summed weight
	var line_n = {}
	var line_ex = {}
	var total_w = 0.0
	var ok_w = 0.0
	var num = RegEx.create_from_string("\\d+")
	for c in cards:
		var w = float(sets_of.get(c.name, {}).size())
		if w < 1: w = 1
		total_w += w
		var r = Parser.parse(c)
		var un: Array = r.unparsed.duplicate()
		var prob = Game.support_problem(r) if r.complete else ""
		if r.complete and prob == "":
			ok_w += w
			continue
		if prob != "": un.append("(engine) " + prob)
		rows.append([w, c.name, un])
		for l in un:
			var key = num.sub(String(l), "N", true)
			line_w[key] = line_w.get(key, 0.0) + w / un.size()
			line_n[key] = line_n.get(key, 0) + 1
			if not line_ex.has(key): line_ex[key] = c.name
	rows.sort_custom(func(a, b): return a[0] > b[0])
	print("Weighted by printings: %.1f%% of what you'd actually meet is playable (plain count: %d/%d)" % [100.0 * ok_w / total_w, cards.size() - rows.size(), cards.size()])
	print("\nMost-printed cards not yet playable:")
	for r in rows.slice(0, top):
		print("%3d  %-28s %s" % [r[0], r[1], " | ".join(r[2].map(func(x): return String(x).substr(0, 90)))])
	var keys = line_w.keys()
	keys.sort_custom(func(a, b): return line_w[a] > line_w[b])
	print("\nBlocking lines by weight:")
	for k in keys.slice(0, nlines):
		print("%6.1f %3d  %s   (%s)" % [line_w[k], line_n[k], k.substr(0, 110), line_ex[k]])
	quit()
