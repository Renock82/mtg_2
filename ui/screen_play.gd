# Play: pick your deck and an opponent, then play on the table against the computer.
extends Control

const Kit = preload("res://ui/kit.gd")
const Deck = preload("res://sealed/deck.gd")

var app
var _mine: OptionButton
var _theirs: OptionButton
var _info: Label
var _examples := []
var _rng = RandomNumberGenerator.new()
var _record := {"w": 0, "l": 0}


func build() -> void:
	_rng.randomize()
	_examples = JSON.parse_string(FileAccess.get_file_as_string("res://data/example_decks.json"))
	var v = Kit.vbox(12)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 24
	v.offset_top = 18
	v.offset_right = -24
	add_child(v)
	v.add_child(Kit.label("Play a game", 24, Kit.GOLD))
	v.add_child(Kit.label("You against the computer, on the table. Your deck plays from the bottom of the screen.", 14, Kit.DIM))
	var grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	v.add_child(grid)
	grid.add_child(Kit.label("Your deck", 16))
	_mine = OptionButton.new()
	_mine.custom_minimum_size.x = 420
	grid.add_child(_mine)
	grid.add_child(Kit.label("Opponent", 16))
	_theirs = OptionButton.new()
	_theirs.custom_minimum_size.x = 420
	grid.add_child(_theirs)
	var go = Kit.button("Start the game ▶", _start)
	go.custom_minimum_size = Vector2(240, 46)
	go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(go)
	_info = Kit.label("", 14, Kit.DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_info)
	var help = Kit.label("How to play: click a land to play it, a spell to cast it (then click its target), a permanent to use its ability. Mana is paid from your lands automatically. To attack, click your creatures, then the big button; to block, click your creature, then the attacker. Space presses the big button, Esc cancels, Z zooms the card under the mouse. Cards glowing green are the ones you can use right now.", 14, Kit.TEXT)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size.x = 900
	v.add_child(help)
	refresh()


# [label, card-name list] for each choice
func _choices(include_random: bool) -> Array:
	var out = []
	for d in app.decks:
		out.append(["Your deck: %s (%d)" % [d.name, Deck.size(d.main)], Deck.to_list(d.main)])
	for d in _examples:
		out.append(["Example: %s" % d.name, Deck.to_list(d.main)])
	if include_random:
		out.append(["Computer builds a sealed deck (Ice Age)", "random:ice"])
		out.append(["Computer builds a sealed deck (Fourth Edition)", "random:4ed"])
		out.append(["Computer builds a sealed deck (Mirage)", "random:mir"])
	return out


func refresh() -> void:
	var a = _mine.selected
	var b = _theirs.selected
	_mine.clear()
	_theirs.clear()
	for c in _choices(false):
		_mine.add_item(c[0])
	for c in _choices(true):
		_theirs.add_item(c[0])
	_mine.select(clampi(a, 0, _mine.item_count - 1))
	_theirs.select(clampi(b if b >= 0 else 2, 0, _theirs.item_count - 1))
	_info.text = "Record this session: %d won, %d lost." % [_record.w, _record.l] if _record.w + _record.l > 0 else ""


func _deck_from(choice) -> Array:
	if choice is String and choice.begins_with("random:"):
		var code = choice.substr(7)
		var ev = preload("res://sealed/event.gd").new(app.packs, app.db)
		var f = ev.formats(code)[0]
		var pool = {}
		for pr in f.products:
			for n in int(pr[2]):
				for p in app.packs.open_product(pr[0], pr[1], _rng).packs:
					for k in p.cards:
						var nm = app.packs.card_name(k)
						pool[nm] = int(pool.get(nm, 0)) + 1
		return Deck.to_list(app.deckkit.auto_build(pool, "Computer").main)
	return choice


func _start() -> void:
	var mine = _choices(false)[_mine.selected][1]
	var theirs = _choices(true)[_theirs.selected][1]
	start_game(_deck_from(mine), _deck_from(theirs), func(r):
		if r.get("over", false):
			if r.winner == 0:
				_record.w += 1
			elif r.winner == 1:
				_record.l += 1
		refresh())


func start_game(my_deck: Array, their_deck: Array, done: Callable) -> Control:
	return app.open_table([my_deck, their_deck], ["You", "Computer"], _rng.randi(), done)


func demo(what: String) -> void:
	# "table:<turns>" — start an example match and let both sides play to that turn
	var a = what.split(":")
	_rng.seed = 7
	var t = start_game(Deck.to_list(_examples[3].main), Deck.to_list(_examples[0].main), func(_r): pass)
	if a.size() > 1 and a[1] == "mull":
		# the opening hand, after one mulligan, choosing the card for the bottom
		if t.g.actor() != 0:
			t.g.act(t.AI.choose(t.g, t.g.actor()))
		t.g.act({"t": "mulligan"})
		t._sync()
		if a.size() > 2 and a[2] == "bottom":
			t._press_main()
			t._clicked_card(t._cards[t.g.s.players[0].hand[0]], MOUSE_BUTTON_LEFT)
		return
	if a.size() > 1 and a[1] == "split":
		t.demo_advance(6, "")
		for nm in ["Kjeldoran Warrior", "Order of the White Shield"]:
			var cid = t.g._new_object(nm, 0)
			t.g.move(cid, "battlefield", 0)
		var mine = t.g.s.players[0].battlefield.filter(func(x): return t.g.is_creature(x))
		mine = mine.slice(mine.size() - 2)
		var anyc = t.g.s.players[1].battlefield.filter(func(x): return t.g.is_creature(x))
		if mine.size() >= 2:
			t.g.s.question = {"kind": "split", "p": 0, "src": anyc[0] if not anyc.is_empty() else mine[0], "n": 3, "ids": mine.slice(0, 2),
				"default": {mine[0]: 3, mine[1]: 0}, "why": "3 damage from the blocker: divide it among your band"}
			t._sync()
		return
	t.demo_advance(int(a[1]) if a.size() > 1 else 5, a[2] if a.size() > 2 and not (a[2] in ["pick", "choose"]) else "")
	if a.size() > 2 and a[2] == "choose":
		var any_id: String = t.g.s.players[0].hand[0]
		t.g.s.question = {"kind": "choose", "p": 0, "id": any_id, "options": ["W", "U", "B", "R", "G"], "why": "Ward of Lights: choose a colour"}
		t._sync()
	if a.size() > 2 and a[2] == "pick":
		var lib: Array = t.g.s.players[0].library
		t.g.s.question = {"kind": "pick", "p": 0, "ids": lib.slice(0, 5), "n": 1, "min": 0, "best": true,
			"why": "Demonic Tutor: choose a card from your library", "slot": "tutor", "to": "hand", "purpose": "effect", "cancel": false}
		t._sync()
		t._picked = {lib[1]: true}
		t._sync()
	if a.size() > 3 and a[3] == "zoom":
		var hand2 = t.g.s.players[0].hand
		for i in 30:
			await get_tree().process_frame
		if not hand2.is_empty() and t._cards.has(hand2[0]):
			var tc = t._cards[hand2[0]]
			if tc._view != null:
				app.zoom(tc._view)
	if a.size() > 3 and a[3] == "hover":
		var hand = t.g.s.players[0].hand
		if not hand.is_empty():
			t._hover_hand = hand[hand.size() / 2]
			t._sync()
