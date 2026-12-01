# For each example deck: the non-land cards the engine can't fully play, with the reason.
extends SceneTree
const Game = preload("res://engine/game.gd")
func _init():
	var db = Game.load_cards("res://data/cards_early.json")
	var ex = JSON.parse_string(FileAccess.get_file_as_string("res://data/example_decks.json"))
	var seen = {}
	for d in ex:
		for nm in d.main:
			if seen.has(nm) or String(db[nm].type).contains("Land"):
				continue
			seen[nm] = true
			var pr = Game.Parser.parse(db[nm])
			var prob = Game.support_problem(pr)
			if not pr.complete or prob != "":
				print("%s\t%s\t%s\t%s" % [nm, d.name.split(" ")[0], str(pr.unparsed), prob])
				print("      TEXT: ", String(db[nm].text).replace("\n", " / "))
	quit()
