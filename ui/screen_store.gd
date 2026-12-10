# Open packs: pick a set and a product (booster, box, case, starter deck, display), open it,
# and flip the cards one by one. Everything opened goes straight into your collection.
extends Control

const Kit = preload("res://ui/kit.gd")

var app
var _sets: ItemList
var _products: VBoxContainer
var _odds: RichTextLabel
var _set_code = ""
var _main: VBoxContainer
var _shop: Control
var _open_view: Control
# opening state
var _opened = {}
var _pack_i = 0
var _revealed = {}
var _strip: HBoxContainer
var _grid: HFlowContainer
var _title: Label
var _summary: Label
var _new_before = {}
var _rng = RandomNumberGenerator.new()


var _card_w = 190
var _show_opt: OptionButton
var _find: LineEdit
var _offer: OptionButton
var _head_icon: TextureRect = null
var _ceremony


func build() -> void:
	_rng.randomize()
	var cf = ConfigFile.new()
	if cf.load("user://settings.cfg") == OK:
		_card_w = int(cf.get_value("ui", "pack_card_width", 190))
	_main = Kit.vbox(10)
	_main.set_anchors_preset(Control.PRESET_FULL_RECT)
	_main.offset_left = 12
	_main.offset_top = 10
	_main.offset_right = -12
	_main.offset_bottom = -10
	add_child(_main)
	_shop = Kit.hbox(12)
	Kit.expand(_shop, true, true)
	_main.add_child(_shop)
	# set list
	var left = Kit.vbox(6)
	left.custom_minimum_size.x = 290
	left.add_child(Kit.label("Sets · %d, 1993 to today" % app.packs.sets().size(), 18, Kit.GOLD))
	_find = LineEdit.new()
	_find.placeholder_text = "Find a set (name, code or year)"
	_find.clear_button_enabled = true
	_find.text_changed.connect(func(_t): _fill_sets())
	left.add_child(_find)
	_offer = OptionButton.new()
	for o in ["All sets", "Sets with booster packs", "Decks and box sets only"]:
		_offer.add_item(o)
	_offer.tooltip_text = "Commander decks, Duel Decks, From the Vault and similar products were never sold in booster packs"
	_offer.item_selected.connect(func(_i): _fill_sets())
	left.add_child(_offer)
	var fold = Kit.hbox(6)
	fold.add_child(Kit.button("Fold all years", func():
		var ys = []
		for s in app.packs.sets():
			var y = String(s.released).left(4)
			if not (y in ys):
				ys.append(y)
		app.set_setting("store_shut_years", ys)
		_fill_sets(), "Show just the years; click one to open it"))
	fold.add_child(Kit.button("Open all", func():
		app.set_setting("store_shut_years", [])
		_fill_sets()))
	left.add_child(fold)
	_sets = ItemList.new()
	_sets.fixed_icon_size = Vector2i(22, 22)
	app.set_icons.loaded.connect(_icon_loaded)
	Kit.expand(_sets, true, true)
	_sets.item_selected.connect(func(i):
		var md = String(_sets.get_item_metadata(i))
		if md.begins_with("year:"):
			_toggle_year(md.substr(5))      # a year heading: fold it open or shut
		else:
			_pick_set(md))
	left.add_child(_sets)
	_fill_sets()
	var show_row = Kit.hbox(6)
	show_row.add_child(Kit.label("Opening show", 14, Kit.DIM))
	_show_opt = OptionButton.new()
	for o in ["Ceremonial", "Quick", "Off"]:
		_show_opt.add_item(o)
	_show_opt.select(int(app.setting("show", 0)))
	_show_opt.item_selected.connect(func(i): app.set_setting("show", i))
	show_row.add_child(_show_opt)
	var snd = CheckBox.new()
	snd.text = "Sound"
	snd.button_pressed = app.sfx.enabled
	snd.toggled.connect(func(on): app.sfx.enabled = on; app.set_setting("sound", on))
	show_row.add_child(snd)
	left.add_child(show_row)
	_shop.add_child(left)
	# products + odds
	var mid = Kit.vbox(10)
	Kit.expand(mid, true, true)
	_shop.add_child(mid)
	_products = Kit.vbox(8)
	var psc = Kit.scroll(_products)
	psc.custom_minimum_size.y = 330
	psc.size_flags_vertical = Control.SIZE_FILL
	mid.add_child(psc)
	var oddsp = Kit.panel(null, Kit.PANEL)
	_odds = RichTextLabel.new()
	_odds.bbcode_enabled = true
	_odds.scroll_active = true
	_odds.selection_enabled = true
	_odds.add_theme_color_override("default_color", Kit.TEXT.darkened(0.1))
	for k in ["normal_font_size", "bold_font_size"]:
		_odds.add_theme_font_size_override(k, 14)
	Kit.expand(_odds, true, true)
	oddsp.add_child(_odds)
	Kit.expand(oddsp, true, true)
	mid.add_child(oddsp)
	# opening view (hidden until something is opened)
	_open_view = Kit.vbox(10)
	Kit.expand(_open_view, true, true)
	_open_view.visible = false
	_main.add_child(_open_view)
	var head = Kit.hbox(10)
	_title = Kit.label("", 20, Kit.GOLD)
	head.add_child(_title)
	head.add_child(Kit.spacer())
	head.add_child(Kit.label("Card size", 13, Kit.DIM))
	var zoom = HSlider.new()
	zoom.min_value = 120
	zoom.max_value = 340
	zoom.step = 10
	zoom.value = _card_w
	zoom.custom_minimum_size.x = 140
	zoom.value_changed.connect(func(v):
		_card_w = int(v)
		var conf = ConfigFile.new()
		conf.load("user://settings.cfg")
		conf.set_value("ui", "pack_card_width", _card_w)
		conf.save("user://settings.cfg")
		_show_pack(_pack_i))
	head.add_child(zoom)
	head.add_child(Kit.button("Reveal pack", _reveal_pack, "Turn over every card in this pack (Space)"))
	head.add_child(Kit.button("Next pack ▶", _next_pack))
	head.add_child(Kit.button("Reveal everything", _reveal_all))
	head.add_child(Kit.button("Done", _close_opening))
	_open_view.add_child(head)
	_strip = Kit.hbox(4)
	var sc = ScrollContainer.new()
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = 46
	sc.add_child(_strip)
	_open_view.add_child(sc)
	_grid = HFlowContainer.new()
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_open_view.add_child(Kit.scroll(_grid))
	_summary = Kit.label("", 14, Kit.DIM)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_open_view.add_child(_summary)
	var start = 0
	for i in _sets.item_count:
		if _sets.get_item_metadata(i) == "ice":
			start = i
	_sets.select(start)
	_pick_set(_sets.get_item_metadata(start))
	_sets.ensure_current_is_visible()


# Newest first, with a search box (name, set code or year).
func _fill_sets() -> void:
	var q = _find.text.strip_edges().to_lower() if _find else ""
	_sets.clear()
	var all: Array = app.packs.sets().duplicate()
	all.reverse()
	var want = _offer.selected if _offer else 0
	# the sets that pass the search and the filter, grouped by the year they came out (newest first)
	var by_year = {}
	var years = []
	for s in all:
		var year = String(s.released).left(4)
		var label = "%s  %s" % [year, s.name]
		if q != "" and not (label.to_lower().contains(q) or String(s.code).to_lower() == q):
			continue
		var boosters = _has_boosters(s)
		if want == 1 and not boosters or want == 2 and boosters:
			continue
		if not by_year.has(year):
			by_year[year] = []
			years.append(year)
		by_year[year].append(s)
	var shut: Array = app.setting("store_shut_years", [])
	for year in years:
		var open = q != "" or not (year in shut)       # a search shows every match
		var n: int = by_year[year].size()
		_sets.add_item("%s  %s   ·  %d set%s" % ["▾" if open else "▸", year, n, "" if n == 1 else "s"])
		var h = _sets.item_count - 1
		_sets.set_item_metadata(h, "year:" + year)
		_sets.set_item_custom_fg_color(h, Kit.GOLD)
		_sets.set_item_custom_bg_color(h, Color(0.16, 0.13, 0.08))
		_sets.set_item_tooltip(h, "Click to %s %s" % ["fold away" if open else "show the sets of", year])
		if open:
			for s in by_year[year]:
				_add_set_item(s)


func _add_set_item(s: Dictionary) -> void:
	_sets.add_item(s.name, app.set_icons.get_tex(s.code, 22))
	var i = _sets.item_count - 1
	_sets.set_item_metadata(i, s.code)
	_sets.set_item_icon_modulate(i, Color("e8d9b0"))
	_sets.set_item_tooltip(i, "%s (%s) · released %s\n%s" % [s.name, String(s.code).to_upper(), s.released, _offers_text(s)])
	if s.code == _set_code:
		_sets.select(i)


func _toggle_year(year: String) -> void:
	var shut: Array = app.setting("store_shut_years", []).duplicate()
	if year in shut:
		shut.erase(year)
	else:
		shut.append(year)
	app.set_setting("store_shut_years", shut)
	_fill_sets()


static func _has_boosters(s: Dictionary) -> bool:
	for p in s.get("products", []):
		if p.kind == "Booster pack":
			return true
	return false


# "Booster packs, booster box, starter decks" — what a set offers, in a few words.
static func _offers_text(s: Dictionary) -> String:
	var names = {"Booster pack": "booster packs", "Booster box": "booster boxes", "Booster case": "cases", "Bundle": "bundles",
		"Starter deck": "starter decks", "Starter deck display": "starter displays", "Deck": "decks", "Gift box": "gift boxes",
		"Box set": "box sets", "Kit": "kits", "Deck display": "deck displays", "Bundle case": "bundle cases"}
	var seen = []
	for k in names:
		for p in s.get("products", []):
			if p.kind == k and not (names[k] in seen):
				seen.append(names[k])
	var t = ", ".join(seen).capitalize() if not seen.is_empty() else "Nothing to open"
	return t if _has_boosters(s) else t + " · never sold in booster packs"


func _icon_loaded(code: String) -> void:
	for i in _sets.item_count:
		if _sets.get_item_metadata(i) == code:
			_sets.set_item_icon(i, app.set_icons.get_tex(code, 22))
	if code == _set_code and _head_icon != null and is_instance_valid(_head_icon):
		_head_icon.texture = app.set_icons.get_tex(code, 64)


func _pick_set(code: String) -> void:
	_set_code = code
	Kit.clear(_products)
	var si: Dictionary = app.packs.set_info(code)
	var head = Kit.hbox(14)
	_head_icon = TextureRect.new()
	_head_icon.custom_minimum_size = Vector2(64, 64)
	_head_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_head_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_head_icon.texture = app.set_icons.get_tex(code, 64)
	_head_icon.modulate = Kit.GOLD
	head.add_child(_head_icon)
	var htxt = Kit.vbox(2)
	var ht = Kit.label("%s (%s) · released %s" % [si.name, code.to_upper(), si.released], 20, Kit.TEXT)
	ht.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	htxt.add_child(ht)
	var ho = Kit.label(_offers_text(si), 13, Kit.DIM)
	ho.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	htxt.add_child(ho)
	Kit.expand(htxt)
	head.add_child(htxt)
	_products.add_child(head)
	var order = {"Booster pack": 0, "Booster box": 1, "Booster case": 2, "Bundle": 3, "Bundle case": 4, "Starter deck": 5, "Starter deck display": 6, "Deck": 7, "Gift box": 8, "Box set": 9, "Kit": 10, "Deck display": 11}
	var plist: Array = app.packs.products(code).duplicate()
	plist.sort_custom(func(a, b): return order.get(a.kind, 9) < order.get(b.kind, 9))
	for p in plist:
		var row = Kit.hbox(10)
		# your own photo of the pack or starter if you have one (C:\MTG\packs), otherwise the set symbol
		var thumb = TextureRect.new()
		thumb.custom_minimum_size = Vector2(40, 54)
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var photo_kind = "starter" if p.kind in ["Starter deck", "Starter deck display", "Deck", "Deck display"] else "booster"
		var photo = app.assets.pack_photo(si.name, code, photo_kind, _rng)
		if photo != null:
			thumb.texture = photo
		else:
			thumb.texture = app.set_icons.get_tex(code, 40)
			thumb.modulate = Color("c9b98f")
		row.add_child(thumb)
		var info = Kit.vbox(0)
		var pn = Kit.label(p.name, 16)
		pn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(pn)
		var pd = Kit.label(_describe(p), 13, Kit.DIM)
		pd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pd.max_lines_visible = 3
		pd.tooltip_text = _describe(p)
		pd.mouse_filter = Control.MOUSE_FILTER_PASS
		info.add_child(pd)
		info.custom_minimum_size.x = 120
		Kit.expand(info)
		row.add_child(info)
		var qty = SpinBox.new()
		qty.min_value = 1
		qty.max_value = 36 if p.kind in ["Booster pack", "Starter deck"] else 6
		qty.value = 1
		row.add_child(qty)
		row.add_child(Kit.button("Open", func(): _open(p.name, int(qty.value))))
		_products.add_child(Kit.panel(row, Kit.PANEL2))
	_odds.text = _odds_text(code)
	_odds.scroll_to_line(0)


# What's inside, counted: {"pack name": n, "deck name": n, "promo cards": n}
func _count(code: String, contents: Array, mult: int, out: Dictionary) -> void:
	for c in contents:
		var n = int(c.get("n", 1)) * mult
		if c.has("pack"):
			var nm: String = app.packs.set_info(c.get("pack_set", code)).packs.get(c.pack, c.pack)
			out[nm] = int(out.get(nm, 0)) + n
		elif c.has("product"):
			var sub = app.packs.product(c.get("product_set", code), c.product)
			if not sub.is_empty():
				_count(c.get("product_set", code), sub.contents, n, out)
		elif c.has("deck"):
			out["deck: " + c.deck] = int(out.get("deck: " + c.deck, 0)) + n
		elif c.has("card"):
			out["promo cards"] = int(out.get("promo cards", 0)) + n
		elif c.has("variable"):
			out["one of %d decks" % c.variable.size()] = int(out.get("one of %d decks" % c.variable.size(), 0)) + n


func _describe(p: Dictionary) -> String:
	var counts = {}
	_count(_set_code, p.contents, 1, counts)
	var parts = []
	for k in counts:
		parts.append("%d× %s" % [counts[k], k] if counts[k] > 1 else k)
	var extras = []
	for c in p.contents:
		if c.has("other"):
			extras.append(String(c.other))
	var t = p.kind + " · " + ", ".join(parts)
	if not extras.is_empty():
		t += " · plus " + ", ".join(extras.slice(0, 4)) + ("…" if extras.size() > 4 else "")
	return t


# The real odds, from the collation research: every pack type, its layouts, and per sheet the
# chance of each card turning up in one pack (grouped by rarity, foil and weight).
func _odds_text(code: String) -> String:
	var out = []
	var si: Dictionary = app.packs.set_info(code)
	var pks: Array = si.packs.keys()
	pks.sort_custom(func(a, b): return int(a.contains("-")) < int(b.contains("-")) or (int(a.contains("-")) == int(b.contains("-")) and a < b))
	for pk in pks:
		var d: Dictionary = app.packs.pack_def(pk)
		var lay: Array = d.layouts
		var ltot = 0
		for l in lay:
			ltot += int(l[1])
		var unit = "deck" if pk.ends_with("starter") else "pack"
		out.append("[b]%s[/b]" % d.name)
		var shown = 0
		for l in lay:
			if shown >= 6:
				out.append("    … %d more layouts" % (lay.size() - shown))
				break
			var parts = []
			for sh in l[0]:
				parts.append("%d %s" % [l[0][sh], _sheet_label(sh)])
			out.append("    %s%s" % [", ".join(parts), ("  [color=#9097a3](%s of %ss)[/color]" % [Kit.pct(float(l[1]) / ltot), unit]) if lay.size() > 1 else ""])
			shown += 1
		for sh in d.sheets:
			var s: Dictionary = d.sheets[sh]
			if s.cards.is_empty():
				continue
			# chance a given card on this sheet shows up in one pack, over all layouts
			var groups = {}
			for c in s.cards:
				var key = "%s|%s|%d" % [app.packs.rarity(c[0]), "foil" if c[0].contains("#") else "", int(c[1])]
				groups[key] = int(groups.get(key, 0)) + 1
			var desc = []
			var gk: Array = groups.keys()
			gk.sort_custom(func(a, b): return int(a.get_slice("|", 2)) > int(b.get_slice("|", 2)))
			for g in gk:
				var w = int(g.get_slice("|", 2))
				var p_pack = 0.0
				for l in lay:
					var slots = int(l[0].get(sh, 0))
					var p1 = 1.0 if s.kind == "fixed" else float(w) / max(1, s.size)
					p_pack += float(l[1]) / ltot * (1.0 - pow(1.0 - p1, slots) if slots > 0 else 0.0)
				var what = g.get_slice("|", 0) + (" foil" if g.get_slice("|", 1) != "" else "")
				desc.append("%d %s%s each %s per %s" % [groups[g], what, "s" if groups[g] > 1 else "", Kit.one_in(p_pack), unit])
			var kind = {"balanced": "colour-balanced", "duplicates": "repeats allowed", "plain": "no repeats", "fixed": "always included"}.get(s.kind, s.kind)
			out.append("    [color=#e0b85a]%s[/color] (%s): %s" % [_sheet_label(sh).capitalize(), kind, "; ".join(desc.slice(0, 6)) + ("…" if desc.size() > 6 else "")])
		out.append("")
	out.append("[color=#9097a3]Odds come from the collation research by magic-sealed-data / magic-search-engine: the original print sheets for the old sets (a card printed 3× on a 121-card sheet turns up three times as often), and published collation, opening data and Wizards' own rates for newer sets.[/color]")
	return "\n".join(out)


static func _sheet_label(sh: String) -> String:
	return sh.replace("_with_duplicates", "").replace("_", " ")


# ---------------------------------------------------------------- opening
func _open(product: String, qty: int) -> void:
	_new_before = app.collection.by_name()
	_opened = {"name": product if qty == 1 else "%d× %s" % [qty, product], "packs": [], "extras": []}
	for i in qty:
		var o: Dictionary = app.packs.open_product(_set_code, product, _rng)
		_opened.packs.append_array(o.packs)
		_opened.extras.append_array(o.extras)
	app.collection.add_opened(_opened)
	app.save_collection()
	_revealed = {}
	_pack_i = 0
	var show = int(app.setting("show", 0))
	if show < 2:
		_ceremony = app.open_ceremony(_opened.packs, _set_code, 1.0 if show == 0 else 0.35, func(_skipped):
			_ceremony = null
			_reveal_all())
	_shop.visible = false
	_open_view.visible = true
	Kit.clear(_strip)
	for i in _opened.packs.size():
		var b = Kit.button(str(i + 1), _show_pack.bind(i))
		b.custom_minimum_size = Vector2(38, 34)
		_strip.add_child(b)
		if i >= 199:
			_strip.add_child(Kit.label("… %d packs" % _opened.packs.size(), 13, Kit.DIM))
			break
	_show_pack(0)


func _show_pack(i: int) -> void:
	_pack_i = i
	var p: Dictionary = _opened.packs[i]
	_title.text = "%s — %s %d of %d" % [_opened.name, "deck" if p.cards.size() > 20 else "pack", i + 1, _opened.packs.size()]
	for k in _strip.get_child_count():
		var b = _strip.get_child(k)
		if b is Button:
			b.modulate = Kit.GOLD if k == i else (Color(1, 1, 1, 0.6) if _revealed.has(k) and _revealed[k] is bool else Color.WHITE)
	Kit.clear(_grid)
	var small: bool = p.cards.size() > 20
	# real card proportions: 63 × 88 mm
	var w = 110 if small else _card_w
	var sz = Vector2(w, round(w * 88.0 / 63.0))
	var flipped: Dictionary = _revealed.get(i, {}) if _revealed.get(i) is Dictionary else ({} if not _revealed.has(i) else _all(p))
	for j in p.cards.size():
		var key: String = p.cards[j]
		var pr: Dictionary = app.packs.printing(key)
		var holder = Control.new()
		holder.custom_minimum_size = sz
		_grid.add_child(holder)
		if flipped.has(j) or small:
			_face(holder, key, pr, sz)
		else:
			var back = _back(sz)
			holder.add_child(back)
			back.gui_input.connect(func(e):
				if e is InputEventMouseButton and e.pressed:
					_flip(i, j, holder, key, pr, sz))
	_summarize()


func _all(p: Dictionary) -> Dictionary:
	var d = {}
	for j in p.cards.size():
		d[j] = true
	return d


func _back(sz: Vector2) -> Control:
	if app.assets.card_back:
		var tr = TextureRect.new()
		tr.texture = app.assets.card_back
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.custom_minimum_size = sz
		tr.size = sz
		tr.mouse_filter = Control.MOUSE_FILTER_STOP
		tr.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tr.tooltip_text = "Click to turn over"
		return tr
	var b = Panel.new()
	b.custom_minimum_size = sz
	b.size = sz
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color("2a2340")
	sb.border_color = Color("0d0b14")
	sb.set_border_width_all(6)
	sb.set_corner_radius_all(9)
	b.add_theme_stylebox_override("panel", sb)
	var l = Kit.label("Spellbench", 22, Color(1, 1, 1, 0.25))
	l.set_anchors_preset(Control.PRESET_CENTER)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = sz / 2 - Vector2(56, 14)
	b.add_child(l)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = "Click to turn over"
	return b


func _face(holder: Control, key: String, pr: Dictionary, sz: Vector2) -> void:
	var v: Control = app.card_view(pr.name, pr, sz)
	holder.add_child(v)
	if not _new_before.has(pr.name):
		var tag = Kit.label(" NEW ", 12, Color.BLACK)
		var sb = StyleBoxFlat.new()
		sb.bg_color = Kit.GOLD
		sb.set_corner_radius_all(4)
		tag.add_theme_stylebox_override("normal", sb)
		tag.position = Vector2(6, sz.y - 24)
		holder.add_child(tag)


func _flip(i: int, j: int, holder: Control, key: String, pr: Dictionary, sz: Vector2) -> void:
	if not (_revealed.get(i) is Dictionary):
		_revealed[i] = {}
	_revealed[i][j] = true
	var back: Control = holder.get_child(0)
	var tw = create_tween()
	back.pivot_offset = sz / 2
	tw.tween_property(back, "scale:x", 0.0, 0.09)
	tw.tween_callback(func():
		back.queue_free()
		_face(holder, key, pr, sz)
		var v: Control = holder.get_child(holder.get_child_count() - 1) if holder.get_child_count() == 1 else holder.get_child(1)
		v.pivot_offset = sz / 2
		v.scale.x = 0.0
		var t2 = create_tween()
		t2.tween_property(v, "scale:x", 1.0, 0.09)
		app.preview(pr.name, pr))
	if _revealed[i].size() == _opened.packs[i].cards.size():
		_revealed[i] = true
	_summarize()


func _reveal_pack() -> void:
	_revealed[_pack_i] = true
	_show_pack(_pack_i)


func _next_pack() -> void:
	if _pack_i + 1 < _opened.packs.size():
		_show_pack(_pack_i + 1)


func _reveal_all() -> void:
	for i in _opened.packs.size():
		_revealed[i] = true
	_show_pack(_pack_i)


func _unhandled_key_input(e: InputEvent) -> void:
	if _open_view.visible and e is InputEventKey and e.pressed:
		if e.keycode == KEY_SPACE:
			if _revealed.get(_pack_i) is bool:
				_next_pack()
			else:
				_reveal_pack()


func _summarize() -> void:
	var by_r = {}
	var rares = []
	var newc = {}
	var total = 0
	for p in _opened.packs:
		for k in p.cards:
			var pr: Dictionary = app.packs.printing(k)
			by_r[pr.rarity] = int(by_r.get(pr.rarity, 0)) + 1
			total += 1
			if pr.rarity == "rare" and not pr.name in rares:
				rares.append(pr.name)
			if not _new_before.has(pr.name):
				newc[pr.name] = true
	var parts = []
	for r in ["rare", "uncommon", "common", "basic"]:
		if by_r.has(r):
			parts.append("%d %s" % [by_r[r], r])
	var t = "%d cards: %s. %d new to your collection." % [total, ", ".join(parts), newc.size()]
	if _revealed.size() >= _opened.packs.size() and not rares.is_empty():
		t += "\nRares: " + ", ".join(rares.slice(0, 40)) + ("…" if rares.size() > 40 else "")
	if not _opened.extras.is_empty():
		t += "\nAlso in the box: " + ", ".join(_opened.extras)
	_summary.text = t


func _close_opening() -> void:
	_open_view.visible = false
	_shop.visible = true


# for screenshots and tests: "open:<set>:<product>[:flip]", "show:<set>:<product>:<seconds>[:click]"
func demo(what: String) -> void:
	var a = what.split(":")
	if a[0] == "show":
		# show:<set>:<product>:<seconds>[:<clicks during the reveal>[:zoom]]
		_set_code = a[1]
		_rng.seed = 2024
		app.set_setting("show", 0)
		_open(a[2], 1)
		var c = _ceremony
		c.set_process(false)
		var steps = int(float(a[3]) * 60)
		var clicks = int(a[4]) if a.size() > 4 else 0
		var done_clicks = 0
		var wait = 0
		for i in steps:
			if i == 60:
				c._click()
			if c.phase == "reveal" and done_clicks < clicks:
				wait += 1
				if wait >= 20:
					wait = 0
					c._click()
					done_clicks += 1
			c.advance(1.0 / 60.0)
			if i % 30 == 0:
				await get_tree().process_frame
		if a.size() > 5 and a[5] == "zoom":
			var sl = c._slots[c._order[int(a[6]) if a.size() > 6 else 0]]
			app.zoom(sl.front)
		if a.size() > 5 and a[5] == "zoomcard":
			var pr = app.packs.printing(a[6] + ":" + a[7])
			var v = app.card_view(pr.name, pr, Vector2(200, 280))
			v.position = Vector2(1200, 300)
			app.add_child(v)
			app.zoom(v)
			app._zoom._price = {"ok": true, "usd": "48.10", "cad": 68.53, "rate": 1.4247, "rate_date": "2026-11-27", "url": "https://scryfall.com/card/ice/154"}
			app._zoom._render()
		return
	if a[0] == "set":
		_pick_set(a[1])
		await get_tree().process_frame
		return
	if a[0] == "open":
		_set_code = a[1]
		_rng.seed = 2024
		_open(a[2], 1)
		if a.size() > 3:
			for j in int(a[3]):
				_revealed[0] = _revealed.get(0, {}) if _revealed.get(0) is Dictionary else {}
				_revealed[0][_opened.packs[0].cards.size() - 1 - j] = true
			_show_pack(0)
		if a.size() > 4:
			_reveal_all()
