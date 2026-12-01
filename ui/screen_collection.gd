# Collection: which collection, set completion on the left; a card grid with filters (text, colour,
# rarity, type, mana value, foil, price) and sorting, including "Most valuable first", with each
# card's price and the total value of what's shown, in Canadian dollars.
extends Control

const Kit = preload("res://ui/kit.gd")

var app
var _sets: VBoxContainer
var _grid: HFlowContainer
var _search: LineEdit
var _rarity: OptionButton
var _show: OptionButton
var _colors = {}
var _set_code = ""        # "" = all sets
var _info: Label
var _value: Label
var _type: OptionButton
var _mv: OptionButton
var _foil: OptionButton
var _sort: OptionButton
var _worth: OptionButton
var _set_find: LineEdit
var _all_sets: CheckBox
var _page = 0
var _which: OptionButton
var _tab_cards: Button
var _tab_sheet: Button
var _cards_view: Control
var _sheet
var _sheet_hint: Label
const SetSheet = preload("res://ui/set_sheet.gd")
const PAGE := 120


func build() -> void:
	var row = Kit.hbox(12)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_top = 10
	row.offset_right = -12
	row.offset_bottom = -10
	add_child(row)
	var left = Kit.vbox(6)
	left.custom_minimum_size.x = 290
	left.size_flags_horizontal = Control.SIZE_FILL
	# which collection, and what to do with it
	left.add_child(Kit.label("Collection", 18, Kit.GOLD))
	_which = OptionButton.new()
	_which.item_selected.connect(func(i):
		var n = _which.get_item_text(i)
		if n != app.active_collection():
			app.switch_collection(n)
			app.status("Switched to \"%s\"." % n)
			refresh())
	left.add_child(_which)
	var row1 = Kit.hbox(4)
	row1.add_child(Kit.button("Save as…", func(): _ask_name("Save this collection as", "Save", func(n):
		if app.save_collection_as(n):
			app.status("Saved as \"%s\"." % n)
			refresh()
		else:
			app.status("Choose a name that isn't already used.")), "Keep a copy of this collection under a new name, and carry on with the copy"))
	row1.add_child(Kit.button("New", func(): _ask_name("Name for the new, empty collection", "Create", func(n):
		if app.new_collection(n):
			app.status("Started \"%s\" — empty." % n)
			refresh()
		else:
			app.status("Choose a name that isn't already used.")), "Start a new empty collection; this one stays saved"))
	row1.add_child(Kit.button("Empty…", func(): _confirm("Remove all %d cards from \"%s\"?\nThis can't be undone (use Save as… first to keep a copy)." % [app.collection.total(), app.active_collection()], "Remove all cards", func():
		app.purge_collection()
		app.status("\"%s\" is now empty." % app.active_collection())
		refresh()), "Remove every card from this collection to start again"))
	row1.add_child(Kit.button("Delete…", func(): _confirm("Delete the collection \"%s\" and all its cards?\nThis can't be undone." % app.active_collection(), "Delete collection", func():
		var gone = app.active_collection()
		app.delete_collection(gone)
		app.status("Deleted \"%s\"; now using \"%s\"." % [gone, app.active_collection()])
		refresh()), "Delete this saved collection completely"))
	left.add_child(row1)
	left.add_child(Kit.label("Sets", 18, Kit.GOLD))
	var sr = Kit.hbox(4)
	_set_find = LineEdit.new()
	_set_find.placeholder_text = "Find a set"
	_set_find.clear_button_enabled = true
	Kit.expand(_set_find)
	_set_find.text_changed.connect(func(_t): _fill_sets())
	sr.add_child(_set_find)
	_all_sets = CheckBox.new()
	_all_sets.text = "All"
	_all_sets.tooltip_text = "Show every set, not only the ones you have cards from"
	_all_sets.toggled.connect(func(_on): _fill_sets())
	sr.add_child(_all_sets)
	left.add_child(sr)
	_sets = Kit.vbox(4)
	left.add_child(Kit.scroll(_sets))
	row.add_child(left)
	var outer = Kit.vbox(6)
	Kit.expand(outer, true, true)
	row.add_child(outer)
	# two views of the same collection: card pictures, or a set as a spreadsheet
	var tabs = Kit.hbox(4)
	_tab_cards = Kit.button("Cards", func(): _set_tab(false), "Your cards as pictures, with filters")
	_tab_sheet = Kit.button("Set spreadsheet", func(): _set_tab(true), "Every card in the chosen set, owned or not, with its value")
	for b in [_tab_cards, _tab_sheet]:
		b.toggle_mode = true
		tabs.add_child(b)
	outer.add_child(tabs)
	var mid = Kit.vbox(6)
	Kit.expand(mid, true, true)
	outer.add_child(mid)
	_cards_view = mid
	_sheet = SetSheet.new()
	_sheet.setup(app)
	_sheet.visible = false
	outer.add_child(_sheet)
	_sheet_hint = Kit.label("Choose a set on the left to see it as a spreadsheet (tick \"All\" to list every set).", 15, Kit.DIM)
	_sheet_hint.visible = false
	outer.add_child(_sheet_hint)
	# filters, first row
	var bar = Kit.hbox(6)
	mid.add_child(bar)
	_search = LineEdit.new()
	_search.placeholder_text = "Search names, types and rules text"
	_search.custom_minimum_size.x = 250
	_search.text_changed.connect(func(_t): _reset())
	bar.add_child(_search)
	for c in ["W", "U", "B", "R", "G", "C", "M"]:
		var b = Button.new()
		b.text = c
		b.toggle_mode = true
		b.tooltip_text = {"W": "White", "U": "Blue", "B": "Black", "R": "Red", "G": "Green", "C": "Colourless", "M": "Multicoloured"}[c]
		b.custom_minimum_size.x = 32
		b.toggled.connect(func(_on): _reset())
		_colors[c] = b
		bar.add_child(b)
	_rarity = _opt(bar, ["Any rarity", "Common", "Uncommon", "Rare", "Mythic rare", "Special", "Basic land"])
	_show = _opt(bar, ["Cards I own", "Cards I'm missing", "Every card"])
	# second row
	var bar2 = Kit.hbox(6)
	mid.add_child(bar2)
	_type = _opt(bar2, ["Any type", "Creature", "Instant", "Sorcery", "Enchantment", "Artifact", "Land", "Planeswalker", "Battle"])
	_mv = _opt(bar2, ["Any mana value", "0", "1", "2", "3", "4", "5", "6 or more"])
	_foil = _opt(bar2, ["Foil and non-foil", "Foils only", "Non-foil only"])
	_worth = _opt(bar2, ["Any value", "Worth CA$1+", "Worth CA$5+", "Worth CA$20+", "Worth CA$100+"])
	_sort = _opt(bar2, ["Name A–Z", "Most valuable first", "Rarity, rarest first", "Newest set first", "Oldest set first", "Mana value"])
	bar2.add_child(Kit.button("Update prices", _update_prices, "Look up today's prices for every card you own (Scryfall, in CAD)"))
	var info_row = Kit.hbox(10)
	_info = Kit.label("", 14, Kit.DIM)
	Kit.expand(_info)
	info_row.add_child(_info)
	_value = Kit.label("", 15, Kit.GOLD)
	info_row.add_child(_value)
	mid.add_child(info_row)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	mid.add_child(Kit.scroll(_grid))
	var pager = Kit.hbox(8)
	pager.add_child(Kit.button("◀ Previous", func(): _page = max(0, _page - 1); _fill()))
	pager.add_child(Kit.button("Next ▶", func(): _page += 1; _fill()))
	mid.add_child(pager)
	refresh()
	_set_tab(bool(app.setting("collection_sheet", false)))


func _set_tab(sheet: bool) -> void:
	_tab_cards.button_pressed = not sheet
	_tab_sheet.button_pressed = sheet
	_cards_view.visible = not sheet
	_sheet.visible = sheet and _set_code != ""
	_sheet_hint.visible = sheet and _set_code == ""
	app.set_setting("collection_sheet", sheet)
	if sheet and _set_code != "" and _sheet.code != _set_code:
		_sheet.show_set(_set_code)


func _pick(code: String) -> void:
	_set_code = code
	_reset()
	if _tab_sheet.button_pressed:
		_set_tab(true)


func _opt(parent: Control, items: Array) -> OptionButton:
	var o = OptionButton.new()
	for it in items:
		o.add_item(it)
	o.item_selected.connect(func(i):
		if o == _sort and i == 1:
			_need_prices()
		_reset())
	parent.add_child(o)
	return o


func refresh() -> void:
	_which.clear()
	var cnames: Array = app.collection_names()
	if not app.active_collection() in cnames:
		cnames.append(app.active_collection())
	for n in cnames:
		_which.add_item(n)
		if n == app.active_collection():
			_which.select(_which.item_count - 1)
	_fill_sets()
	_reset()
	if _sheet != null and _sheet.visible:
		_sheet.refresh()


# Sets with completion bars: newest first; only the ones you own cards from unless "All".
func _fill_sets() -> void:
	Kit.clear(_sets)
	var mine: Dictionary = app.collection.names_by_set()
	var all_b = Kit.button("All sets · %d cards" % app.collection.total(), func(): _pick(""))
	all_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_sets.add_child(all_b)
	var q = _set_find.text.strip_edges().to_lower()
	var list: Array = app.packs.sets().duplicate()
	list.reverse()
	var shown = 0
	for s in list:
		if not _all_sets.button_pressed and not mine.has(s.code):
			continue
		if q != "" and not (String(s.name).to_lower().contains(q) or String(s.code) == q or String(s.released).begins_with(q)):
			continue
		var c: Dictionary = app.collection.completion(s.code, mine)
		if c.total == 0:
			continue
		var b = Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.text = "%s   %d/%d" % [s.name, c.have, c.total]
		b.tooltip_text = "%s · %s\n%s" % [s.name, s.released, _rarity_text(c)]
		b.pressed.connect(func(): _pick(s.code))
		var box = Kit.vbox(2)
		box.add_child(b)
		var bar = ProgressBar.new()
		bar.max_value = 100
		bar.value = c.percent
		bar.show_percentage = false
		bar.custom_minimum_size.y = 5
		var fill = StyleBoxFlat.new()
		fill.bg_color = Kit.GOLD if c.percent >= 100 else Kit.GOOD.darkened(0.2)
		var bgs = StyleBoxFlat.new()
		bgs.bg_color = Kit.LINE
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", bgs)
		box.add_child(bar)
		_sets.add_child(box)
		shown += 1
		if shown >= 150:
			_sets.add_child(Kit.label("… narrow it with the search box", 13, Kit.DIM))
			break
	if shown == 0 and not _all_sets.button_pressed:
		_sets.add_child(Kit.label("No cards yet. Tick \"All\" to see every set.", 13, Kit.DIM))


func _rarity_text(c: Dictionary) -> String:
	var parts = []
	for r in ["mythic", "rare", "uncommon", "common", "special"]:
		if c.by_rarity.has(r):
			parts.append("%s %d/%d" % [r.capitalize(), c.by_rarity[r][0], c.by_rarity[r][1]])
	return ", ".join(parts)


func _reset() -> void:
	_page = 0
	_fill()


func _need_prices() -> void:
	if not app.collection.owned.is_empty():
		_update_prices()


func _update_prices() -> void:
	app.status("Looking up prices…")
	app.prices.lookup_many(app.collection.owned.keys(), func(d, total): app.status("Prices: %d of %d cards" % [d, total]), func():
		app.status("Prices updated (Scryfall, converted at the Bank of Canada rate).")
		_fill())


# Does a card pass the colour / type / mana value / text filters?
func _card_ok(c: Dictionary, want_cols: Array, tsel: String, mvsel: int, q: String) -> bool:
	if c.is_empty():
		return false
	if not want_cols.is_empty():
		var cols: Array = c.colors
		var key = "M" if cols.size() > 1 else ("C" if cols.is_empty() else cols[0])
		if not key in want_cols:
			return false
	if tsel != "" and not String(c.type).contains(tsel):
		return false
	if mvsel >= 0:
		var mv = int(c.get("mv", 0))
		if (mvsel < 6 and mv != mvsel) or (mvsel == 6 and mv < 6):
			return false
	if q != "" and not (String(c.name).to_lower().contains(q) or String(c.type).to_lower().contains(q) or String(c.text).to_lower().contains(q)):
		return false
	return true


# The rows to show: [name, key, count, cad]. Owned cards are one row per printing (foils apart);
# missing / every card are one row per card name (per set when a set is chosen).
func _rows() -> Array:
	var want_cols = []
	for c in _colors:
		if _colors[c].button_pressed:
			want_cols.append(c)
	var rar = ["", "common", "uncommon", "rare", "mythic", "special", "basic"][_rarity.selected]
	var tsel = ["", "Creature", "Instant", "Sorcery", "Enchantment", "Artifact", "Land", "Planeswalker", "Battle"][_type.selected]
	var mvsel = _mv.selected - 1
	var foil = _foil.selected
	var min_cad = [0.0, 1.0, 5.0, 20.0, 100.0][_worth.selected]
	var q = _search.text.strip_edges().to_lower()
	var rows = []
	if _show.selected == 0:
		for k in app.collection.owned:
			if _set_code != "" and k.get_slice(":", 0) != _set_code:
				continue
			var is_f = k.contains("#")
			if (foil == 1 and not is_f) or (foil == 2 and is_f):
				continue
			if rar != "" and app.packs.rarity(k) != rar:
				continue
			var nm: String = app.packs.card_name(k)
			if not _card_ok(app.db.get(nm, {}), want_cols, tsel, mvsel, q):
				continue
			var v = app.prices.cad(k)
			if min_cad > 0.0 and v < min_cad:
				continue
			rows.append([nm, k, int(app.collection.owned[k]), v])
	else:
		var owned_names = {}
		for k in app.collection.owned:
			if _set_code == "" or k.get_slice(":", 0) == _set_code:
				owned_names[app.packs.card_name(k)] = true
		var seen = {}
		var source: Array = app.packs.names.keys() if _set_code == "" else app.packs.keys_of_set(_set_code)
		for k in source:
			var nm: String = app.packs.names[k][0]
			if seen.has(nm):
				continue
			var have = owned_names.has(nm)
			if _show.selected == 1 and have:
				continue
			if rar != "" and app.packs.rarity(k) != rar:
				continue
			if not _card_ok(app.db.get(nm, {}), want_cols, tsel, mvsel, q):
				continue
			var v = app.prices.cad(k)
			if min_cad > 0.0 and v < min_cad:
				continue
			seen[nm] = true
			rows.append([nm, k, 1 if have else 0, v])
	var rank = {"mythic": 0, "special": 1, "rare": 2, "uncommon": 3, "common": 4, "basic": 5}
	match _sort.selected:
		0:
			rows.sort_custom(func(a, b): return a[0] < b[0])
		1:
			rows.sort_custom(func(a, b): return a[3] > b[3] or (a[3] == b[3] and a[0] < b[0]))
		2:
			rows.sort_custom(func(a, b):
				var ra = rank.get(app.packs.rarity(a[1]), 9)
				var rb = rank.get(app.packs.rarity(b[1]), 9)
				return ra < rb or (ra == rb and a[0] < b[0]))
		3, 4:
			var newest = _sort.selected == 3
			rows.sort_custom(func(a, b):
				var da = String(app.packs.set_info(a[1].get_slice(":", 0)).released)
				var db_ = String(app.packs.set_info(b[1].get_slice(":", 0)).released)
				if da == db_:
					return a[0] < b[0]
				return da > db_ if newest else da < db_)
		5:
			rows.sort_custom(func(a, b):
				var ma = int(app.db.get(a[0], {}).get("mv", 0))
				var mb = int(app.db.get(b[0], {}).get("mv", 0))
				return ma < mb or (ma == mb and a[0] < b[0]))
	return rows


func _fill() -> void:
	Kit.clear(_grid)
	var rows = _rows()
	var pages = max(1, int(ceil(rows.size() / float(PAGE))))
	_page = clampi(_page, 0, pages - 1)
	var where = "all sets" if _set_code == "" else app.packs.set_info(_set_code).name
	_info.text = "%d cards · %s · page %d of %d" % [rows.size(), where, _page + 1, pages]
	if rows.is_empty() and app.collection.total() == 0 and _show.selected == 0:
		_info.text = "Your collection is empty. Open some packs, or switch to \"Every card\"."
	# value of what's shown (owned cards only)
	if _show.selected == 0:
		var total = 0.0
		var priced = 0
		var copies = 0
		for r in rows:
			copies += r[2]
			if r[3] >= 0.0:
				total += r[3] * r[2]
				priced += r[2]
		if priced > 0:
			_value.text = "Worth ≈ CA$%s  (%d of %d cards priced)" % [_money(total), priced, copies]
		else:
			_value.text = "Press \"Update prices\" to see what it's worth" if copies > 0 else ""
	else:
		_value.text = ""
	for r in rows.slice(_page * PAGE, (_page + 1) * PAGE):
		var pr: Dictionary = app.packs.printing(r[1])
		var v = app.card_view(r[0], pr, Vector2(132, 184))
		v.count = r[2]
		v.dim = r[2] == 0
		if r[3] >= 0.0:
			v.corner_text = "$" + _money(r[3])
		_grid.add_child(v)


static func _money(x: float) -> String:
	if x >= 1000.0:
		var s = str(int(round(x)))
		var out = ""
		while s.length() > 3:
			out = "," + s.right(3) + out
			s = s.left(s.length() - 3)
		return s + out
	return "%.2f" % x


func _ask_name(title: String, ok_text: String, done: Callable) -> void:
	var dlg = ConfirmationDialog.new()
	dlg.title = title
	dlg.ok_button_text = ok_text
	var edit = LineEdit.new()
	edit.custom_minimum_size.x = 320
	edit.placeholder_text = "Name"
	dlg.add_child(edit)
	dlg.register_text_enter(edit)
	dlg.confirmed.connect(func(): done.call(edit.text.strip_edges()); dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()
	edit.grab_focus()


func _confirm(text: String, ok_text: String, done: Callable) -> void:
	var dlg = ConfirmationDialog.new()
	dlg.title = "Are you sure?"
	dlg.dialog_text = text
	dlg.ok_button_text = ok_text
	dlg.confirmed.connect(func(): done.call(); dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


func demo(what: String) -> void:
	if what.begins_with("sheet:"):
		_all_sets.button_pressed = true
		_pick(what.substr(6))
		_set_tab(true)
		await get_tree().process_frame
		return
	if what == "value":
		_sort.select(1)
		_reset()
