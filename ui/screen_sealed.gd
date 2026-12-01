# Sealed event: choose a set and format, open your pool, build in the deck builder, then
# play Swiss rounds against computer players who opened and built their own pools.
extends Control

const Kit = preload("res://ui/kit.gd")
const Event = preload("res://sealed/event.gd")
const Deck = preload("res://sealed/deck.gd")

var app
var event
var _root: VBoxContainer
var _set: OptionButton
var _fmt: OptionButton
var _players: SpinBox
var _formats := []
var _rng := RandomNumberGenerator.new()


func build() -> void:
	_rng.randomize()
	_root = Kit.vbox(10)
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.offset_left = 12
	_root.offset_top = 10
	_root.offset_right = -12
	_root.offset_bottom = -10
	add_child(_root)
	event = Event.new(app.packs, app.db)
	if FileAccess.file_exists(app.data_path("event.json")):
		event.load_file(app.data_path("event.json"))
		if event.ev.get("status", "done") != "done":
			_show_event()
			return
	_show_setup()


func _save() -> void:
	event.save(app.data_path("event.json"))


# ---------------------------------------------------------------- setup
func _show_setup() -> void:
	Kit.clear(_root)
	_root.add_child(Kit.label("New sealed event", 22, Kit.GOLD))
	_root.add_child(Kit.label("Everyone opens the same product, builds a 40-card deck (basic lands are free), and plays best-of-three Swiss rounds.", 14, Kit.DIM))
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	_root.add_child(grid)
	grid.add_child(Kit.label("Set", 15))
	_set = OptionButton.new()
	var i = 0
	for s in app.packs.sets():
		_set.add_item("%s (%s)" % [s.name, String(s.released).left(4)])
		_set.set_item_metadata(i, s.code)
		if s.code == "ice":
			_set.select(i)
		i += 1
	_set.item_selected.connect(func(_i): _fill_formats())
	grid.add_child(_set)
	grid.add_child(Kit.label("Product", 15))
	_fmt = OptionButton.new()
	grid.add_child(_fmt)
	grid.add_child(Kit.label("Players", 15))
	_players = SpinBox.new()
	_players.min_value = 2
	_players.max_value = 16
	_players.value = 8
	grid.add_child(_players)
	_fill_formats()
	var go = Kit.button("Open my pool ▶", _create)
	go.custom_minimum_size = Vector2(220, 40)
	_root.add_child(go)
	var past = Kit.label("", 13, Kit.DIM)
	if event.ev.get("status", "") == "done":
		var st: Array = event.standings()
		past.text = "Last event: %s — you finished %s." % [event.ev.name, _ordinal(_place(st))]
	_root.add_child(past)


func _place(st: Array) -> int:
	for i in st.size():
		if st[i].i == 0:
			return i + 1
	return 0


static func _ordinal(n: int) -> String:
	var suf = "th"
	if n % 100 < 11 or n % 100 > 13:
		suf = {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
	return "%d%s" % [n, suf]


func _fill_formats() -> void:
	_fmt.clear()
	_formats = event.formats(_set.get_item_metadata(_set.selected))
	for f in _formats:
		_fmt.add_item(f.name)


func _create() -> void:
	if _formats.is_empty():
		return
	var code: String = _set.get_item_metadata(_set.selected)
	var f: Dictionary = _formats[_fmt.selected]
	event.create("%s sealed · %s" % [app.packs.set_info(code).name, f.name], f.products, int(_players.value), _rng.randi())
	_save()
	_show_pool()


# ---------------------------------------------------------------- pool
func _show_pool() -> void:
	Kit.clear(_root)
	var me: Dictionary = event.you()
	var head = Kit.hbox(10)
	head.add_child(Kit.label("Your pool · %d cards" % me.pool_keys.size(), 22, Kit.GOLD))
	head.add_child(Kit.spacer())
	head.add_child(Kit.button("Build my deck ▶", _build_deck))
	_root.add_child(head)
	var by_r = {}
	for k in me.pool_keys:
		var r: String = app.packs.printing(k).rarity
		by_r[r] = int(by_r.get(r, 0)) + 1
	_root.add_child(Kit.label("%s · %d rares, %d uncommons, %d commons, %d basic lands" % [event.ev.name, by_r.get("rare", 0), by_r.get("uncommon", 0), by_r.get("common", 0), by_r.get("basic", 0)], 14, Kit.DIM))
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	var keys: Array = me.pool_keys.duplicate()
	var rank = {"rare": 0, "uncommon": 1, "common": 2, "basic": 3}
	keys.sort_custom(func(a, b):
		var pa: Dictionary = app.packs.printing(a)
		var pb: Dictionary = app.packs.printing(b)
		return rank.get(pa.rarity, 4) < rank.get(pb.rarity, 4) or (pa.rarity == pb.rarity and pa.name < pb.name))
	for k in keys:
		var pr: Dictionary = app.packs.printing(k)
		if pr.rarity == "basic":
			continue
		flow.add_child(app.card_view(pr.name, pr, Vector2(118, 165)))
	_root.add_child(Kit.scroll(flow))


func _build_deck() -> void:
	var me: Dictionary = event.you()
	var start: Dictionary = me.deck if not me.deck.is_empty() else Deck.new_deck("My sealed deck", "sealed")
	app.show_screen("decks")
	app.screens.decks.use_pool(me.pool, start, func(d):
		var probs: Array = event.set_my_deck(d)
		if not probs.is_empty():
			app.status(probs[0])
			return
		_save()
		app.screens.decks.pool = {}
		app.show_screen("sealed")
		_show_ready())


func _show_ready() -> void:
	Kit.clear(_root)
	_root.add_child(Kit.label("Deck registered", 22, Kit.GOLD))
	var st: Dictionary = app.deckkit.stats(event.you().deck)
	_root.add_child(Kit.label("%d cards, %d lands, colours %s. %d computer players have built their decks." % [st.cards, st.lands, "".join(st.colors), event.ev.players.size() - 1], 14, Kit.DIM))
	var h = Kit.hbox(8)
	h.add_child(Kit.button("Start round 1 ▶", func():
		var probs: Array = event.start()
		if probs.is_empty():
			_save()
			_show_event()
		else:
			app.status(probs[0])))
	h.add_child(Kit.button("Change my deck", _build_deck))
	_root.add_child(h)


# ---------------------------------------------------------------- rounds
func _show_event() -> void:
	Kit.clear(_root)
	var ev: Dictionary = event.ev
	var head = Kit.hbox(10)
	head.add_child(Kit.label(ev.name, 20, Kit.GOLD))
	head.add_child(Kit.spacer())
	if ev.status == "done":
		head.add_child(Kit.button("Add my pool to my collection", _keep_pool, "The cards you opened for this event join your collection"))
		head.add_child(Kit.button("New event", func(): _show_setup()))
	_root.add_child(head)
	var body = Kit.hbox(16)
	Kit.expand(body, true, true)
	_root.add_child(body)
	var left = Kit.vbox(8)
	Kit.expand(left, true, true)
	body.add_child(left)
	if ev.status == "playing":
		left.add_child(Kit.label("Round %d of %d" % [ev.rounds.size(), ev.round_count], 17))
		var mine: Dictionary = event.my_match()
		if not mine.is_empty() and not mine.done:
			var opp_i: int = mine.b if mine.a == 0 else mine.a
			var opp: Dictionary = ev.players[opp_i]
			var ost: Dictionary = app.deckkit.stats(opp.deck)
			var box = Kit.vbox(6)
			box.add_child(Kit.label("Your match: you vs %s (playing %s, record %d-%d)" % [opp.name, "".join(ost.colors), opp.match_w, opp.match_l], 16))
			var note = Kit.label("Best of three on the table, or let the computer play your deck, or enter a result from a game played elsewhere.", 13, Kit.DIM)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			note.custom_minimum_size.x = 400
			box.add_child(note)
			var bh = Kit.hbox(6)
			bh.add_child(Kit.button("Play it on the table ▶", func(): _play_on_table(mine, opp_i)))
			bh.add_child(Kit.button("Auto-play my match", func(): event.play_match(mine); _after_mine()))
			bh.add_child(Kit.button("I won 2–0", func(): event.record(mine, 0, [2, 0]); _after_mine()))
			bh.add_child(Kit.button("I won 2–1", func(): event.record(mine, 0, [2, 1]); _after_mine()))
			bh.add_child(Kit.button("I lost 1–2", func(): event.record(mine, opp_i, [1, 2]); _after_mine()))
			bh.add_child(Kit.button("I lost 0–2", func(): event.record(mine, opp_i, [0, 2]); _after_mine()))
			box.add_child(bh)
			left.add_child(Kit.panel(box, Kit.PANEL2))
	for r in range(ev.rounds.size() - 1, -1, -1):
		var lines = []
		for m in ev.rounds[r]:
			lines.append(_match_line(m))
		var t = Kit.label("Round %d\n%s" % [r + 1, "\n".join(lines)], 14, Kit.TEXT)
		left.add_child(Kit.panel(t))
	if ev.status == "playing" and event.round_done():
		left.add_child(Kit.button("Next round ▶" if ev.rounds.size() < ev.round_count else "Finish the event", func():
			event.advance()
			_save()
			_show_event()))
	# standings
	var right = Kit.vbox(6)
	right.custom_minimum_size.x = 420
	body.add_child(right)
	right.add_child(Kit.label("Standings", 17, Kit.GOLD))
	var rows = []
	var place = 1
	for s in event.standings():
		rows.append("%2d. %s%s   %d pts   %s   games %s   opp %s" % [place, s.name, "  ◀" if s.i == 0 else "", s.points, s.record, s.games, Kit.pct(s.omw)])
		place += 1
	right.add_child(Kit.panel(Kit.label("\n".join(rows), 14)))
	if ev.status == "done":
		var st: Array = event.standings()
		right.add_child(Kit.label("You finished %s of %d." % [_ordinal(_place(st)), st.size()], 16, Kit.GOOD))


func _match_line(m: Dictionary) -> String:
	var ev: Dictionary = event.ev
	if m.get("bye", false):
		return "%s has a bye" % ev.players[m.a].name
	var a: String = ev.players[m.a].name
	var b: String = ev.players[m.b].name
	if not m.done:
		return "%s vs %s — to play" % [a, b]
	var score = ""
	var wa = 0
	var wb = 0
	for g in m.games:
		if g.has("score"):
			wa = g.score[0] if m.a == 0 else g.score[1]
			wb = g.score[1] if m.a == 0 else g.score[0]
		elif g.winner == m.a:
			wa += 1
		elif g.winner == m.b:
			wb += 1
	var who = "draw" if m.winner < 0 else ev.players[m.winner].name + " wins"
	return "%s vs %s — %s %d–%d" % [a, b, who, max(wa, wb), min(wa, wb)]


# Best of three on the table: you against this round's opponent and their sealed deck.
func _play_on_table(m: Dictionary, opp_i: int) -> void:
	var opp: Dictionary = event.ev.players[opp_i]
	var wins = [0, 0]
	var game_no = [0]
	var next_game = func(self_ref):
		app.open_table([Deck.to_list(event.you().deck.main), Deck.to_list(opp.deck.main)], ["You", opp.name], int(event.ev.seed) + game_no[0] * 17 + event.ev.rounds.size(), func(r):
			game_no[0] += 1
			if not r.get("over", false):
				app.status("Match left unfinished; you can play it again.")
				return
			if r.winner == 0:
				wins[0] += 1
			elif r.winner == 1:
				wins[1] += 1
			if wins[0] < 2 and wins[1] < 2 and game_no[0] < 3:
				app.status("Games: you %d – %s %d. Next game…" % [wins[0], opp.name, wins[1]])
				self_ref.call(self_ref)
			else:
				var winner = 0 if wins[0] > wins[1] else (opp_i if wins[1] > wins[0] else -1)
				event.record(m, winner, [wins[0], wins[1]])
				_after_mine())
	next_game.call(next_game)


func _after_mine() -> void:
	event.play_cpu_matches()
	_save()
	_show_event()


func _keep_pool() -> void:
	if event.ev.get("kept", false):
		app.status("Already added.")
		return
	app.collection.add(event.you().pool_keys, event.ev.name)
	app.save_collection()
	event.ev.kept = true
	_save()
	app.status("Added %d cards to your collection." % event.you().pool_keys.size())


func demo(what: String) -> void:
	_rng.seed = 99
	_create()
	if what == "pool":
		return
	var d: Dictionary = app.deckkit.auto_build(event.you().pool, "My sealed deck")
	event.set_my_deck(d)
	event.start()
	if what == "round":
		_show_event()
		return
	while true:
		event.play_cpu_matches()
		var m: Dictionary = event.my_match()
		if not m.is_empty() and not m.done:
			event.play_match(m)
		if not event.advance():
			break
	_show_event()
