# Smart computer player against the simple one: win rate and thinking time.
# godot --headless --path . --script res://tools/ai_match.gd -- games=40 decks=random|examples
extends SceneTree
const Game = preload("res://engine/game.gd")
const Simple = preload("res://ai/simple_ai.gd")
const Smart = preload("res://ai/smart_ai.gd")
const Deck = preload("res://sealed/deck.gd")

const NEW_OPS = ["plow", "boon", "link_sac", "recolor_text", "hand_to_top", "arrange_top", "look_hand", "return_self", "sac_pick", "necro", "consult", "pox_life", "marton", "fight1"]
static func _new_card(pr) -> bool:
	var t = JSON.stringify(pr)
	for k in NEW_OPS:
		if t.contains("\"" + k + "\""):
			return true
	return t.contains("no_prevent") or t.contains("x_cost") or t.contains("with_auras") or t.contains("noncreature") or t.contains("reanimate") or t.contains("aura_lure") or t.contains("blocks_flyer") or t.contains("aura_extra_mana") or t.contains("control_enchanted") or t.contains("skip_draw")

func _init():
	var args = {}
	for a in OS.get_cmdline_user_args():
		var i = a.find("=")
		if i > 0: args[a.left(i)] = a.substr(i + 1)
	var n = int(args.get("games", "20"))
	Smart.RESERVE_ON = args.get("reserve", "1") == "1"
	var db = Game.load_cards("res://data/cards_early.json")
	var complete = []
	for nm in db:
		var c: Dictionary = db[nm]
		if String(c.type).contains("Land") or c.colors.size() != 1:
			continue
		var pr = Game.Parser.parse(c)
		if pr.complete and Game.support_problem(pr) == "" and not String(c.cost).contains("X"):
			if args.get("old_pool", "0") == "1" and JSON.stringify(pr).contains("op\":\"") and _new_card(pr):
				continue
			complete.append(nm)
	var ex = JSON.parse_string(FileAccess.get_file_as_string("res://data/example_decks.json"))
	var wins = 0
	var draws = 0
	var times = []
	var worst = 0
	var t_start = Time.get_ticks_msec()
	for gi in range(int(args.get("from", "0")), n):
		var rng = RandomNumberGenerator.new()
		rng.seed = 1000 + gi
		var decks = []
		if args.get("decks", "random") == "examples":
			var a = gi % ex.size()
			var b = (gi / 2 + 1) % ex.size()
			decks = [Deck.to_list(ex[a].main), Deck.to_list(ex[b].main)]
		else:
			var basics = {"W": "Plains", "U": "Island", "B": "Swamp", "R": "Mountain", "G": "Forest"}
			for d in 2:
				var cols = ["W", "U", "B", "R", "G"]
				var c1: String = cols[rng.randi_range(0, 4)]
				cols.erase(c1)
				var c2: String = cols[rng.randi_range(0, 3)]
				var pool = complete.filter(func(x): return db[x].colors[0] in [c1, c2])
				var deck = []
				for i in 23: deck.append(pool[rng.randi_range(0, pool.size() - 1)])
				for i in 9: deck.append(basics[c1])
				for i in 8: deck.append(basics[c2])
				decks.append(deck)
		# same decks both ways round: game gi has the smart player in seat gi % 2
		var smart_seat = gi % 2
		if args.get("decks", "random") != "examples" and (gi / 2) % 2 == 1:
			decks.reverse()
		var g = Game.new()
		g.setup(db, decks, ["P0", "P1"], 77 + gi, gi % 2)
		var steps = 0
		while not g.s.over and steps < 4000 and g.s.turn < 60:
			var who = g.actor()
			var m
			if who == smart_seat:
				var t0 = Time.get_ticks_usec()
				m = Smart.choose(g, who)
				var dt = Time.get_ticks_usec() - t0
				times.append(dt)
				worst = max(worst, dt)
			else:
				m = Simple.choose(g, who)
			if not g.act(m).ok:
				g.act({"t": "pass"})
			steps += 1
		if g.s.winner == smart_seat:
			wins += 1
		elif g.s.winner < 0:
			draws += 1
		if args.has("log") and int(args["log"]) == gi:
			print("SMART seat %d" % smart_seat)
			for l in g.s.log: print("   ", l)
			for k in 2:
				var bf = []
				for id in g.s.players[k].battlefield:
					if g.is_creature(id): bf.append("%s %d/%d" % [g.cname(id), g.power(id), g.toughness(id)])
				var h = []
				for id in g.s.players[k].hand: h.append(g.cname(id))
				print("END P%d life %d · creatures: %s · hand: %s" % [k, g.s.players[k].life, ", ".join(bf), ", ".join(h)])
		if args.get("trace", "0") == "1":
			var me = "P%d " % smart_seat
			var them = "P%d " % (1 - smart_seat)
			var mine = []
			var theirs = []
			for l in g.s.log:
				var t = String(l)
				if t.begins_with(me + "casts") or t.begins_with(me + "activates"):
					mine.append(t.substr(3).replace("casts ", "c:").replace("activates ", "a:").split(" targeting")[0])
				elif t.begins_with(them + "casts"):
					theirs.append(t.substr(3).replace("casts ", "").split(" targeting")[0])
			print("  smart: ", ", ".join(mine))
			print("  simple: ", ", ".join(theirs))
		print("game %d: %s in %d turns" % [gi, "smart wins" if g.s.winner == smart_seat else ("draw" if g.s.winner < 0 else "simple wins"), g.s.turn])
	times.sort()
	var avg = 0.0
	for t in times: avg += t
	avg /= max(1, times.size())
	print("SMART %d / %d wins (%.0f%%), %d draws · decision avg %.1f ms, 95%% %.1f ms, worst %.0f ms · %.1f s total" % [wins, n, 100.0 * wins / n, draws, avg / 1000.0, times[int(times.size() * 0.95)] / 1000.0 if not times.is_empty() else 0.0, worst / 1000.0, (Time.get_ticks_msec() - t_start) / 1000.0])
	quit()
