# Cards held back by a line starting with <prefix>: name and every line still not understood.
# Run: godot --headless --path . --script res://tools/blocked_with.gd -- "<prefix>"
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")
func _init():
	var pre = OS.get_cmdline_user_args()[0]
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	for c in cards:
		var r = Parser.parse(c)
		var un: Array = r.unparsed.duplicate()
		if r.complete and Game.support_problem(r) != "":
			un.append("(engine) " + Game.support_problem(r))
		var hit = false
		for l in un:
			if String(l).begins_with(pre): hit = true
		if hit:
			print("%s%s: %s" % ["*" if un.size() == 1 else " ", c.name, " || ".join(un).substr(0, 260)])
	quit()
