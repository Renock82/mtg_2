# Parser coverage over the early sets: how many cards are fully understood, and which lines block the rest.
# Run: godot --headless --path . --script res://tools/coverage.gd
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")

func _init() -> void:
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var complete := 0
	var blockers := {}
	var examples := {}
	var by_set := {}
	for c in cards:
		var r = Parser.parse(c)
		if r.complete:
			var why = Game.support_problem(r)
			if why != "":
				r.complete = false
				r.unparsed = ["(engine) " + why]
		for s in c.sets:
			if not by_set.has(s): by_set[s] = [0, 0]
			by_set[s][0] += 1
			if r.complete: by_set[s][1] += 1
		if r.complete:
			complete += 1
			continue
		for line in r.unparsed:
			var key: String = RegEx.create_from_string("\\d+").sub(line, "N", true)
			blockers[key] = blockers.get(key, 0) + 1
			if not examples.has(key): examples[key] = c.name
	print("EARLY SETS %d cards: parser understands %d = %.1f%%" % [cards.size(), complete, 100.0 * complete / cards.size()])
	var sets := []
	for s in by_set: sets.append("%s %d%%" % [s, roundi(100.0 * by_set[s][1] / by_set[s][0])])
	print(" · ".join(sets))
	var keys := blockers.keys()
	keys.sort_custom(func(a, b): return blockers[a] > blockers[b])
	var n := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 40
	for k in keys.slice(0, n):
		print("%5d  %s   (e.g. %s)" % [blockers[k], k.substr(0, 110), examples[k]])
	quit()
