# A sealed event: everyone opens the same products, builds a 40-card deck, and plays
# Swiss rounds. Computer players build their own decks and play each other on the rules
# engine; your matches are played on the table (or auto-played until the table exists).
#
# The event is plain data (save/load as JSON); this class runs it.
extends RefCounted

const Game = preload("res://engine/game.gd")
const AI = preload("res://ai/simple_ai.gd")
const Deck = preload("res://sealed/deck.gd")

const CPU_NAMES := ["Ravi", "Hana", "Tomas", "Ines", "Kofi", "Mira", "Jonas", "Lena", "Arjun", "Yuki", "Sofia",
	"Mateo", "Aiko", "Bram", "Noor", "Elif"]

var packs      # sealed/packs.gd
var db = {}   # engine card data
var deckkit    # sealed/deck.gd instance
var ev = {}   # the event


func _init(p, cards: Dictionary) -> void:
	packs = p
	db = cards
	deckkit = Deck.new(cards)


# Ready-made formats for a set: starter + 2 boosters when the set had starters (the
# tournament sealed format of 1995–97), otherwise six boosters (eight for the small 8-card sets).
func formats(code: String) -> Array:
	var out = []
	var booster = ""
	var booster_rank = 99
	var starter = ""
	for p in packs.products(code):
		if p.kind == "Booster pack":
			# the pack people played sealed with: Play Booster, then Draft Booster, then the plain one
			var low = String(p.name).to_lower()
			if low.contains("collector") or low.contains("promo") or low.contains("prerelease") or low.contains("sample") or low.contains("jumpstart") or low.contains("theme") or low.contains("box topper") or low.contains("set booster"):
				continue
			var r = 0 if low.contains("play booster") else (1 if low.contains("draft") else 2)
			if low.contains(" arena ") or low.contains("magic online"):
				r += 3      # a digital booster only when the set never had a paper one
			if r < booster_rank:
				booster_rank = r
				booster = p.name
		elif p.kind == "Starter deck" and starter == "":
			starter = p.name
	if starter != "" and booster != "":
		out.append({"name": "Starter deck + 2 boosters", "products": [[code, starter, 1], [code, booster, 2]]})
	if booster != "":
		var first = packs.product(code, booster).contents[0]
		var sz: int = packs.open_pack(first.pack, _rng(1)).size() if first.has("pack") else 15
		var n = 6 if sz >= 12 else 10
		out.append({"name": "%d × %s" % [n, booster.replace(packs.set_info(code).name + " ", "")], "products": [[code, booster, n]]})
	return out


static func _rng(seed: int) -> RandomNumberGenerator:
	var r = RandomNumberGenerator.new()
	r.seed = seed
	return r


# ---------------------------------------------------------------- setup
func create(name: String, products: Array, players: int, seed: int, you: String = "You", rounds: int = -1) -> Dictionary:
	var rng = _rng(seed)
	ev = {"name": name, "created": Time.get_datetime_string_from_system(), "seed": seed, "products": products,
		"players": [], "rounds": [], "round_count": rounds if rounds > 0 else _rounds_for(players),
		"status": "building", "best_of": 3}
	var names = CPU_NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var t = names[i]
		names[i] = names[j]
		names[j] = t
	for i in players:
		var opened = []
		for pr in products:
			for n in int(pr[2]):
				opened.append(packs.open_product(pr[0], pr[1], rng))
		var keys = []
		for o in opened:
			for p in o.packs:
				keys.append_array(p.cards)
		var pool = {}
		for k in keys:
			var nm: String = packs.card_name(k)
			if not db.has(nm):
				continue
			pool[nm] = int(pool.get(nm, 0)) + 1
		var pl = {"name": you if i == 0 else names[i - 1], "cpu": i > 0, "pool_keys": keys, "pool": pool,
			"opened": opened, "deck": {}, "points": 0, "match_w": 0, "match_l": 0, "match_d": 0, "game_w": 0, "game_l": 0,
			"opponents": []}
		if pl.cpu:
			pl.deck = deckkit.auto_build(pool, "%s's deck" % pl.name)
		ev.players.append(pl)
	return ev


static func _rounds_for(players: int) -> int:
	var r = 1
	while (1 << r) < players:
		r += 1
	return r


func you() -> Dictionary:
	return ev.players[0]


func set_my_deck(deck: Dictionary) -> Array:
	var probs: Array = deckkit.problems(deck, you().pool)
	if probs.is_empty():
		you().deck = deck
	return probs


func start() -> Array:
	var probs: Array = deckkit.problems(you().deck, you().pool) if not you().deck.is_empty() else ["Build your deck first."]
	if probs.is_empty():
		ev.status = "playing"
		pair_round()
	return probs


# ---------------------------------------------------------------- Swiss
func pair_round() -> void:
	var order = range(ev.players.size())
	var rng = _rng(int(ev.seed) * 31 + ev.rounds.size())
	for i in range(order.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	order.sort_custom(func(a, b): return int(ev.players[a].points) > int(ev.players[b].points))
	var matches = []
	var free = order.duplicate()
	while free.size() > 1:
		var a: int = free.pop_front()
		var pick = 0
		for k in free.size():
			if not (free[k] in ev.players[a].opponents):
				pick = k
				break
		var b: int = free[pick]
		free.remove_at(pick)
		matches.append({"a": a, "b": b, "games": [], "winner": -2, "done": false})
	if free.size() == 1:
		matches.append({"a": free[0], "b": -1, "games": [], "winner": free[0], "done": true, "bye": true})
		_score(matches[-1])
	ev.rounds.append(matches)


func current_round() -> Array:
	return ev.rounds[-1] if not ev.rounds.is_empty() else []


func my_match() -> Dictionary:
	for m in current_round():
		if m.a == 0 or m.b == 0:
			return m
	return {}


# Plays every computer-vs-computer match in the current round.
func play_cpu_matches() -> void:
	for m in current_round():
		if not m.done and m.a != 0 and m.b != 0:
			play_match(m)


# Best of three on the rules engine, both sides driven by the computer player.
func play_match(m: Dictionary) -> void:
	var wins = {m.a: 0, m.b: 0}
	var g = 0
	while wins[m.a] < 2 and wins[m.b] < 2 and g < 3:
		var r = play_game(m.a, m.b, g, int(ev.seed) * 1000 + ev.rounds.size() * 100 + g * 7 + m.a)
		m.games.append(r)
		if r.winner >= 0:
			wins[r.winner] += 1
		g += 1
	record(m, m.a if wins[m.a] > wins[m.b] else (m.b if wins[m.b] > wins[m.a] else -1))


func play_game(a: int, b: int, game_no: int, seed: int) -> Dictionary:
	var g = Game.new()
	var da: Array = Deck.to_list(ev.players[a].deck.main)
	var dbk: Array = Deck.to_list(ev.players[b].deck.main)
	g.setup(db, [da, dbk], [ev.players[a].name, ev.players[b].name], seed, game_no % 2)
	var steps = 0
	while not g.s.over and steps < 5000 and g.s.turn <= 40:
		var r: Dictionary = g.act(AI.choose(g, g.actor()))
		if not r.ok:
			g.act({"t": "pass"} if g.pending() == "priority" else {"t": "concede"})
		steps += 1
	var w = -1
	if g.s.over and g.s.winner >= 0:
		w = a if g.s.winner == 0 else b
	elif not g.s.over:
		# turn limit: the player with more life takes it, like a time-out decided on life
		var la: int = g.s.players[0].life
		var lb: int = g.s.players[1].life
		w = a if la > lb else (b if lb > la else -1)
	return {"winner": w, "turns": g.s.turn, "life": [g.s.players[0].life, g.s.players[1].life]}


func record(m: Dictionary, winner: int, game_wins: Array = []) -> void:
	m.winner = winner
	m.done = true
	if not game_wins.is_empty():
		m.games = [{"score": game_wins}]
	_score(m)


func _score(m: Dictionary) -> void:
	var a: Dictionary = ev.players[m.a]
	if m.get("bye", false):
		a.points += 3
		a.match_w += 1
		return
	var b: Dictionary = ev.players[m.b]
	a.opponents.append(m.b)
	b.opponents.append(m.a)
	for gm in m.games:
		if gm.has("winner"):
			if gm.winner == m.a:
				a.game_w += 1
				b.game_l += 1
			elif gm.winner == m.b:
				b.game_w += 1
				a.game_l += 1
	if m.winner == m.a:
		a.points += 3
		a.match_w += 1
		b.match_l += 1
	elif m.winner == m.b:
		b.points += 3
		b.match_w += 1
		a.match_l += 1
	else:
		a.points += 1
		b.points += 1
		a.match_d += 1
		b.match_d += 1


func round_done() -> bool:
	for m in current_round():
		if not m.done:
			return false
	return true


# Next round, or finish. Returns false when the event is over.
func advance() -> bool:
	if not round_done():
		return true
	if ev.rounds.size() >= int(ev.round_count):
		ev.status = "done"
		return false
	pair_round()
	return true


func standings() -> Array:
	var rows = []
	for i in ev.players.size():
		var p: Dictionary = ev.players[i]
		var omw = 0.0
		for o in p.opponents:
			var op: Dictionary = ev.players[o]
			var played: int = op.match_w + op.match_l + op.match_d
			omw += max(0.33, float(op.match_w) / max(1, played))
		omw = omw / max(1, p.opponents.size())
		rows.append({"i": i, "name": p.name, "points": p.points, "record": "%d-%d-%d" % [p.match_w, p.match_l, p.match_d],
			"omw": omw, "games": "%d-%d" % [p.game_w, p.game_l]})
	rows.sort_custom(func(x, y): return x.points > y.points or (x.points == y.points and x.omw > y.omw))
	return rows


# ---------------------------------------------------------------- save
func save(path: String) -> void:
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(ev))
	f.close()


func load_file(path: String) -> void:
	ev = Game._ints(JSON.parse_string(FileAccess.get_file_as_string(path)))
