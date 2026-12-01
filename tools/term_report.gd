# For each rules term: cards (1993-97 sets) whose text mentions it, how many are fully understood,
# and the lines still not understood.
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")
const TERMS = {"cumulative upkeep": "cumulative upkeep", "banding": "\\bband", "trample": "trample", "first strike": "first strike|double strike",
	"flying": "flying", "defender": "defender", "reach": "\\breach\\b", "landwalk": "walk\\b", "protection": "protection",
	"haste": "haste", "snow": "snow"}
func _init():
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	for t in TERMS:
		var re = RegEx.create_from_string(TERMS[t])
		var n = 0
		var full = 0
		var lines = {}
		for c in cards:
			var tx = (String(c.text) + " " + String(c.type)).to_lower()
			if re.search(tx) == null:
				continue
			n += 1
			var r = Parser.parse(c)
			var why = Game.support_problem(r) if r.complete else ""
			if r.complete and why == "":
				full += 1
			else:
				for l in r.unparsed:
					if re.search(String(l)) != null:
						lines[l] = lines.get(l, []) + [c.name]
				if why != "":
					lines["(engine) " + why] = lines.get("(engine) " + why, []) + [c.name]
		print("== %s: %d cards, %d fully understood" % [t, n, full])
		var ks = lines.keys()
		ks.sort_custom(func(a, b): return lines[a].size() > lines[b].size())
		for k in ks.slice(0, 14):
			print("   %2d  %s   [%s]" % [lines[k].size(), String(k).substr(0, 120), ", ".join(lines[k].slice(0, 3))])
	quit()
