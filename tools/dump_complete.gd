# Lists the names of fully understood early cards (one per line) to user://complete.txt-style path given.
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
const Game = preload("res://engine/game.gd")

func _init() -> void:
	var out_path: String = OS.get_cmdline_user_args()[0]
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var f = FileAccess.open(out_path, FileAccess.WRITE)
	for c in cards:
		var r = Parser.parse(c)
		if r.complete and Game.support_problem(r) == "":
			f.store_line(c.name + "\t" + JSON.stringify(r))
	quit()
