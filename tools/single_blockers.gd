# Lines that are the only thing keeping a card from being understood, most common first.
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")
func _init():
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var fam = {}
	var ex = {}
	for c in cards:
		var r = Parser.parse(c)
		var un: Array = r.unparsed.duplicate()
		if r.complete and Game.support_problem(r) != "":
			un.append("(engine) " + Game.support_problem(r))
		if un.size() != 1:
			continue
		var l = RegEx.create_from_string("\\d+").sub(String(un[0]), "N", true)
		fam[l] = fam.get(l, 0) + 1
		ex[l] = c.name
	var keys = fam.keys()
	keys.sort_custom(func(a, b): return fam[a] > fam[b])
	for k in keys.slice(0, int(OS.get_cmdline_user_args()[0])):
		print("%3d  %s   (%s)" % [fam[k], k.substr(0, 150), ex[k]])
	quit()
