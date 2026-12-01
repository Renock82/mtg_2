# Deck builder: cards on the left (your collection, every card, or a sealed pool), the deck on
# the right, and the numbers underneath: mana curve, colours, lands, draw odds, sample hands.
#
# Left click adds to the deck, right click adds to the sideboard. In the deck list, the − and +
# buttons change counts and ⇄ moves a card between deck and sideboard.
extends Control

const Kit = preload("res://ui/kit.gd")
const Deck = preload("res://sealed/deck.gd")

var app
var deck := {}
var pool := {}               # sealed pool (name -> copies); empty = not a sealed build
var on_done: Callable        # set by the sealed screen
var _deck_i := -1
var _source: OptionButton
var _search: LineEdit
var _types: OptionButton
var _colors := {}
var _grid: HFlowContainer
var _list: VBoxContainer
var _name: LineEdit
var _format: OptionButton
var _picker: OptionButton
var _curve: Control
var _stats: Label
var _problems: Label
var _top: HBoxContainer
var _done_btn: Button
var _left_info: Label


func build() -> void:
	var root = Kit.vbox(8)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 12
	root.offset_top = 10
	root.offset_right = -12
	root.offset_bottom = -10
	add_child(root)
	# deck bar
	_top = Kit.hbox(6)
	root.add_child(_top)
	_picker = OptionButton.new()
	_picker.custom_minimum_size.x = 220
	_picker.item_selected.connect(func(i): _open_deck(i))
	_top.add_child(_picker)
	_top.add_child(Kit.button("New", _new_deck))
	_name = LineEdit.new()
	_name.custom_minimum_size.x = 200
	_name.text_changed.connect(func(t): deck.name = t)
	_top.add_child(_name)
	_format = OptionButton.new()
	for f in ["Casual", "Constructed", "Sealed"]:
		_format.add_item(f)
	_format.item_selected.connect(func(i): deck.format = ["casual", "constructed", "sealed"][i]; _redraw())
	_top.add_child(_format)
	_top.add_child(Kit.button("Save", _save, "Save this deck"))
	_top.add_child(Kit.button("Delete", _delete))
	_top.add_child(Kit.button("Copy as text", func(): DisplayServer.clipboard_set(Deck.to_text(deck)); app.status("Deck list copied."), "Copy the list to paste elsewhere"))
	_top.add_child(Kit.button("Paste list", _paste, "Make a deck from a list on the clipboard (\"4 Lightning Bolt\" lines)"))
	_top.add_child(Kit.button("Play ▶", _play, "Play this deck against the computer (a random example deck)"))
	_top.add_child(Kit.spacer())
	_done_btn = Kit.button("Use this deck ▶", func(): if on_done.is_valid(): on_done.call(deck))
	_done_btn.visible = false
	_top.add_child(_done_btn)
	# body
	var body = Kit.hbox(12)
	Kit.expand(body, true, true)
	root.add_child(body)
	var left = Kit.vbox(6)
	Kit.expand(left, true, true)
	body.add_child(left)
	var filters = Kit.hbox(6)
	left.add_child(filters)
	_source = OptionButton.new()
	for s in ["My collection", "Every card"]:
		_source.add_item(s)
	_source.item_selected.connect(func(_i): _fill())
	filters.add_child(_source)
	_search = LineEdit.new()
	_search.placeholder_text = "Search"
	_search.custom_minimum_size.x = 170
	_search.text_changed.connect(func(_t): _fill())
	filters.add_child(_search)
	for c in ["W", "U", "B", "R", "G", "C"]:
		var b = Button.new()
		b.text = c
		b.toggle_mode = true
		b.custom_minimum_size.x = 32
		b.toggled.connect(func(_on): _fill())
		_colors[c] = b
		filters.add_child(b)
	_types = OptionButton.new()
	for t in ["Any type", "Creature", "Instant", "Sorcery", "Enchantment", "Artifact", "Land"]:
		_types.add_item(t)
	_types.item_selected.connect(func(_i): _fill())
	filters.add_child(_types)
	_left_info = Kit.label("", 13, Kit.DIM)
	left.add_child(_left_info)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	left.add_child(Kit.scroll(_grid))
	# right: list + stats
	var right = Kit.vbox(8)
	right.custom_minimum_size.x = 380
	body.add_child(right)
	_list = Kit.vbox(2)
	var lp = Kit.panel(Kit.scroll(_list), Color("0e1115"))
	Kit.expand(lp, true, true)
	right.add_child(lp)
	_curve = Control.new()
	_curve.custom_minimum_size = Vector2(360, 96)
	_curve.draw.connect(_draw_curve)
	right.add_child(_curve)
	_stats = Kit.label("", 13, Kit.TEXT)
	_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_stats)
	_problems = Kit.label("", 13, Kit.BAD)
	_problems.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_problems)
	var tools = Kit.hbox(6)
	tools.add_child(Kit.button("Add lands", _add_lands, "Fill up to 17 lands (40 cards) or 24 (60) split by your coloured mana symbols"))
	tools.add_child(Kit.button("Sample hand", _sample_hand))
	tools.add_child(Kit.button("Build for me", _auto, "Build the best 40-card deck it can from these cards"))
	right.add_child(tools)
	refresh()


func refresh() -> void:
	_picker.clear()
	for d in app.decks:
		_picker.add_item("%s (%d)" % [d.name, Deck.size(d.main)])
	if pool.is_empty():
		if app.decks.is_empty():
			_new_deck()
		else:
			_open_deck(clampi(_deck_i, 0, app.decks.size() - 1))
	_redraw()


# Sealed mode: build from a pool only.
func use_pool(p: Dictionary, start_deck: Dictionary, done: Callable) -> void:
	pool = p
	deck = start_deck
	on_done = done
	_done_btn.visible = true
	_picker.visible = false
	_source.visible = false
	_name.text = deck.name
	_format.select(2)
	_fill()
	_redraw()


func _new_deck() -> void:
	deck = Deck.new_deck("New deck", "casual")
	_deck_i = -1
	_name.text = deck.name
	_format.select(0)
	_fill()
	_redraw()


func _open_deck(i: int) -> void:
	if i < 0 or i >= app.decks.size():
		return
	_deck_i = i
	deck = app.decks[i].duplicate(true)
	_picker.select(i)
	_name.text = deck.name
	_format.select(["casual", "constructed", "sealed"].find(deck.format))
	_fill()
	_redraw()


func _save() -> void:
	if _deck_i < 0:
		app.decks.append(deck.duplicate(true))
		_deck_i = app.decks.size() - 1
	else:
		app.decks[_deck_i] = deck.duplicate(true)
	app.save_decks()
	app.status("Saved \"%s\"." % deck.name)
	refresh()


func _delete() -> void:
	if _deck_i >= 0:
		app.decks.remove_at(_deck_i)
		app.save_decks()
		_deck_i = -1
		refresh()


func _play() -> void:
	if Deck.size(deck.main) < 20:
		app.status("Add at least 20 cards first.")
		return
	var ex = JSON.parse_string(FileAccess.get_file_as_string("res://data/example_decks.json"))
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	var other = ex[rng.randi_range(0, ex.size() - 1)]
	app.open_table([Deck.to_list(deck.main), Deck.to_list(other.main)], ["You", other.name.get_slice(" (", 0)], rng.randi(), func(_r): pass)


func _paste() -> void:
	var d: Dictionary = Deck.from_text(DisplayServer.clipboard_get(), "Pasted deck", "casual")
	if Deck.size(d.main) == 0:
		app.status("The clipboard has no deck list.")
		return
	deck = d
	_deck_i = -1
	_name.text = deck.name
	_redraw()


# ---------------------------------------------------------------- card source
func _available() -> Dictionary:
	if not pool.is_empty():
		var p = pool.duplicate()
		for b in Deck.BASIC_NAMES:
			p[b] = 99
		return p
	if _source.selected == 0:
		var mine: Dictionary = app.collection.by_name()
		for b in Deck.BASIC_NAMES:
			mine[b] = 99      # basic lands are always free to add
		return mine
	var all = {}
	for n in app.db:
		if app.db[n].has("pp"):
			all[n] = 99
	return all


func _fill() -> void:
	Kit.clear(_grid)
	var avail = _available()
	var q = _search.text.strip_edges().to_lower()
	var want = []
	for c in _colors:
		if _colors[c].button_pressed:
			want.append(c)
	var t = ["", "Creature", "Instant", "Sorcery", "Enchantment", "Artifact", "Land"][_types.selected]
	var names = []
	for n in avail:
		var c: Dictionary = app.db.get(n, {})
		if c.is_empty():
			continue
		if t != "" and not String(c.type).contains(t):
			continue
		if not want.is_empty():
			var cols: Array = c.colors
			var ok = cols.is_empty() and "C" in want
			for col in cols:
				if col in want:
					ok = true
			if not ok:
				continue
		if q != "" and not (n.to_lower().contains(q) or String(c.text).to_lower().contains(q) or String(c.type).to_lower().contains(q)):
			continue
		names.append(n)
	if names.size() > 2000:
		names.sort()      # too many to sort by cost quickly; alphabetical until the search narrows it
	else:
		names.sort_custom(func(a, b):
			var ca: Dictionary = app.db[a]
			var cb: Dictionary = app.db[b]
			var la = String(ca.type).contains("Land")
			var lb = String(cb.type).contains("Land")
			if la != lb:
				return lb
			if int(ca.mv) != int(cb.mv):
				return int(ca.mv) < int(cb.mv)
			return a < b)
	_left_info.text = "%d cards · left click: add to deck · right click: add to sideboard" % names.size()
	for n in names.slice(0, 300):
		var v = app.card_view(n, app.printing_for(n), Vector2(118, 165))
		var have = int(avail[n])
		var used = int(deck.main.get(n, 0)) + int(deck.side.get(n, 0))
		v.count = -1 if have >= 99 else have - used
		v.dim = have < 99 and used >= have
		v.clicked.connect(func(_v, btn): _add(n, "side" if btn == MOUSE_BUTTON_RIGHT else "main"))
		_grid.add_child(v)
	if names.size() > 300:
		_left_info.text += " · showing the first 300, narrow the search"


func _add(n: String, part: String) -> void:
	var avail = _available()
	var used = int(deck.main.get(n, 0)) + int(deck.side.get(n, 0))
	if used >= int(avail.get(n, 0)):
		app.status("No more copies of %s available." % n)
		return
	Deck.add(deck, n, 1, part)
	_redraw()
	_fill()


# ---------------------------------------------------------------- deck list and numbers
func _redraw() -> void:
	Kit.clear(_list)
	var groups = {"Creatures": [], "Spells": [], "Lands": []}
	for n in deck.main:
		var c: Dictionary = app.db.get(n, {"type": "", "mv": 0})
		var g = "Lands" if String(c.type).contains("Land") else ("Creatures" if String(c.type).contains("Creature") else "Spells")
		groups[g].append(n)
	for g in groups:
		var names: Array = groups[g]
		if names.is_empty():
			continue
		names.sort_custom(func(a, b): return int(app.db[a].mv) < int(app.db[b].mv) or (int(app.db[a].mv) == int(app.db[b].mv) and a < b))
		var tot = 0
		for n in names:
			tot += int(deck.main[n])
		_list.add_child(Kit.label("%s (%d)" % [g, tot], 14, Kit.GOLD))
		for n in names:
			_list.add_child(_row(n, "main"))
	if not deck.side.is_empty():
		_list.add_child(Kit.label("Sideboard (%d)" % Deck.size(deck.side), 14, Kit.GOLD))
		var sn: Array = deck.side.keys()
		sn.sort()
		for n in sn:
			_list.add_child(_row(n, "side"))
	if deck.main.is_empty():
		_list.add_child(Kit.label("Click cards on the left to add them.", 13, Kit.DIM))
	var st: Dictionary = app.deckkit.stats(deck)
	var od: Dictionary = app.deckkit.odds(deck)
	var pips = []
	for col in st.pips:
		if st.pips[col] > 0:
			pips.append("%s %d (%d sources)" % [col, st.pips[col], st.sources[col]])
	var col_odds = []
	for col in od.color_by_turn3:
		col_odds.append("%s %s" % [col, Kit.pct(od.color_by_turn3[col])])
	_stats.text = "%d cards · %d lands · %d spells · average mana value %.2f · %d fully automated\nColoured symbols: %s\nOpening hand with 2–5 lands: %s · four land drops by turn 4: %s\nEach colour's mana by turn 3 (on the play): %s" % [
		st.cards, st.lands, st.spells, st.avg_mv, st.automated, ", ".join(pips) if not pips.is_empty() else "none",
		Kit.pct(od.keepable), Kit.pct(od.land_drops_4), ", ".join(col_odds) if not col_odds.is_empty() else "—"]
	var probs: Array = app.deckkit.problems(deck, pool)
	_problems.text = "\n".join(probs) if not probs.is_empty() else ""
	_curve.set_meta("curve", st.curve)
	_curve.queue_redraw()
	_done_btn.disabled = not probs.is_empty()


func _row(n: String, part: String) -> Control:
	var h = Kit.hbox(4)
	var c: Dictionary = app.db.get(n, {"cost": ""})
	var name_l = Kit.label("%d  %s" % [deck[part][n], n], 14)
	Kit.expand(name_l)
	name_l.mouse_filter = Control.MOUSE_FILTER_STOP
	name_l.mouse_entered.connect(func(): app.preview(n, app.printing_for(n)))
	h.add_child(name_l)
	h.add_child(Kit.label(String(c.cost).replace("}{", " ").replace("{", "").replace("}", ""), 13, Kit.DIM))
	for spec in [["−", func(): Deck.add(deck, n, -1, part); _redraw(); _fill()], ["+", func(): _add(n, part)], ["⇄", func(): Deck.move_card(deck, n, part, "side" if part == "main" else "main"); _redraw()]]:
		var b = Kit.button(spec[0], spec[1])
		b.custom_minimum_size = Vector2(26, 24)
		h.add_child(b)
	return h


func _draw_curve() -> void:
	var curve: Array = _curve.get_meta("curve", [0, 0, 0, 0, 0, 0, 0])
	var mx = 1
	for v in curve:
		mx = max(mx, v)
	var w = _curve.size.x / 7.0
	var f = get_theme_default_font()
	for i in 7:
		var h = (_curve.size.y - 34) * curve[i] / mx
		var r = Rect2(i * w + 6, _curve.size.y - 18 - h, w - 12, h)
		_curve.draw_rect(r, Kit.GOLD.darkened(0.15))
		_curve.draw_string(f, Vector2(i * w, _curve.size.y - 3), "6+" if i == 6 else str(i), HORIZONTAL_ALIGNMENT_CENTER, w, 12, Kit.DIM)
		if curve[i] > 0:
			_curve.draw_string(f, Vector2(i * w, r.position.y - 3), str(curve[i]), HORIZONTAL_ALIGNMENT_CENTER, w, 12, Kit.TEXT)


func _add_lands() -> void:
	var lands: Dictionary = app.deckkit.suggest_lands(deck)
	for l in lands:
		Deck.add(deck, l, lands[l])
	app.status("Added " + ", ".join(lands.keys().map(func(k): return "%d %s" % [lands[k], k])) if not lands.is_empty() else "The deck already has enough lands.")
	_redraw()


func _auto() -> void:
	var src = pool if not pool.is_empty() else _available()
	if pool.is_empty() and _source.selected == 1:
		app.status("Choose \"My collection\" or a sealed pool to build from.")
		return
	var d: Dictionary = app.deckkit.auto_build(src, deck.name, 23, 99 if not pool.is_empty() else 4, not pool.is_empty())
	d.format = deck.format if pool.is_empty() else "sealed"
	deck = d
	_redraw()
	_fill()


func _sample_hand() -> void:
	if Deck.size(deck.main) < 7:
		return
	var rng = RandomNumberGenerator.new()
	rng.randomize()
	var hand: Array = Deck.sample_hand(deck, rng)
	var dlg = AcceptDialog.new()
	dlg.title = "Sample opening hand"
	dlg.ok_button_text = "Close"
	var row = Kit.hbox(6)
	for n in hand:
		row.add_child(app.card_view(n, app.printing_for(n), Vector2(150, 210)))
	dlg.add_child(row)
	add_child(dlg)
	dlg.popup_centered()


func demo(what: String) -> void:
	if what == "auto":
		_source.select(0)
		_auto()
		_fill()
	if what == "hand":
		_source.select(0)
		_auto()
		_sample_hand()
