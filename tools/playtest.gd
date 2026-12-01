# Plays two deck lists against each other with the strong computer player on both sides and prints the game log.
# godot --headless --path . --script res://tools/playtest.gd -- a=decks/x.txt b=decks/y.txt seed=1 out=/tmp/log.txt
extends SceneTree
const Game = preload("res://engine/game.gd")
const Smart = preload("res://ai/smart_ai.gd")
const Deck = preload("res://sealed/deck.gd")

func _init():
	var args = {}
	for a in OS.get_cmdline_user_args():
		var i = a.find("=")
		if i > 0: args[a.left(i)] = a.substr(i + 1)
	var db = Game.load_cards("res://data/cards_early.json")
	var names = []
	var lists = []
	for k in ["a", "b"]:
		var text = FileAccess.get_file_as_string("res://" + args[k])
		var first = text.split("\n")[0]
		names.append(first.trim_prefix("//").strip_edges().split(",")[0])
		lists.append(Deck.to_list(Deck.from_text(text).main))
	var seed = int(args.get("seed", "1"))
	var g = Game.new()
	g.setup(db, lists, names, seed, int(args.get("first", "0")))
	var steps = 0
	var last_turn = g.s.turn
	var marks = {}      # log length at each new turn -> life line
	var lines = []
	for k in 2:
		lines.append("%s" % names[k])
		for l in FileAccess.get_file_as_string("res://" + args["ab"[k]]).split("\n"):
			if l.strip_edges() != "" and not l.begins_with("//"):
				lines.append("    " + l.strip_edges())
		lines.append("")
	lines.append("=".repeat(70))
	while not g.s.over and steps < 6000 and g.s.turn < 60:
		if g.s.turn != last_turn:
			last_turn = g.s.turn
			marks[g.s.log.size() - 1] = "      [Life: %s %d · %s %d]" % [names[0], g.s.players[0].life, names[1], g.s.players[1].life]
		var who = g.actor()
		var m = Smart.choose(g, who)
		if args.has("debug") and g.pending() == "block":
			var un = []
			for id in g.s.players[who].battlefield:
				if g.is_creature(id) and not g.obj(id).tapped:
					un.append("%s %d/%d%s" % [g.cname(id), g.power(id), g.toughness(id), "" if g.s.combat.attackers.any(func(a): return g.can_block(id, a) == "") else " (can't block)"])
			var inc = 0
			for a in g.s.combat.attackers: inc += g.power(a)
			g.s.log.append("   [debug] life %d, incoming %d, untapped: %s -> %s" % [g.s.players[who].life, inc, ", ".join(un), str(m.get("blocks", {}).size())])
		if not g.act(m).ok:
			g.act({"t": "pass"})
		steps += 1
	for i in g.s.log.size():
		if marks.has(i):
			lines.append(marks[i])
		lines.append(str(g.s.log[i]))
	for k in 2:
		var h = []
		for id in g.s.players[k].hand: h.append(g.cname(id))
		lines.append("HAND %d: %s" % [k, ", ".join(h)])
	var result = "Draw / no winner" if g.s.winner < 0 else "%s wins" % names[g.s.winner]
	lines.append("")
	lines.append("RESULT: %s on turn %d · life %d to %d" % [result, g.s.turn, g.s.players[0].life, g.s.players[1].life])
	var out = "\n".join(lines)
	if args.has("out"):
		var f = FileAccess.open(args["out"], FileAccess.WRITE)
		f.store_string(out)
	print(lines[-1])
	quit()
