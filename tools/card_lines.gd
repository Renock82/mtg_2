# Prints each named card's lines as the parser sees them (normalized), marking the ones not understood.
#   godot --headless --path . --script res://tools/card_lines.gd -- "Fireball" "Howling Mine"
#   … -- staples=100     (the 100 most-printed early cards not yet playable)
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")

func _init():
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_all.json"))
	var by = {}
	for c in cards:
		by[c.name] = c
	var names = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("staples="):
			names.append_array(_staples(int(a.substr(8))))
		else:
			names.append(a)
	for n in names:
		if not by.has(n):
			print("?? ", n)
			continue
		var c = by[n]
		var r = Parser.parse(c)
		var prob = Game.support_problem(r) if r.complete else ""
		print("== %s  [%s] %s  %s %s" % [n, c.get("cost", ""), c.type, "" if not c.has("power") or c.power == null else "%s/%s" % [c.power, c.toughness], "(engine: %s)" % prob if prob != "" else ""])
		for l in Parser.normalize(c).split("\n", false):
			print(("  ✗ " if l.strip_edges() in r.unparsed else "    ") + l.strip_edges())
	quit()

func _staples(n: int) -> Array:
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var prints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/printings.json"))
	var sets_of = {}
	for k in prints:
		var nm = prints[k][0]
		if not sets_of.has(nm): sets_of[nm] = {}
		sets_of[nm][k.split(":")[0]] = true
	var rows = []
	for c in cards:
		var r = Parser.parse(c)
		if r.complete and Game.support_problem(r) == "":
			continue
		rows.append([sets_of.get(c.name, {}).size(), c.name])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	return rows.slice(0, n).map(func(x): return x[1])
