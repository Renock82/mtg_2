# A set as a spreadsheet: every card printed in it, one row per printing (collector number),
# whether you own it or not, with what it is and what it's worth in Canadian dollars.
# Click a column title to sort by it (again to reverse); click a row to see the card on the right.
# "Export CSV" writes the sheet to C:\MTG\exports\ for Excel or Google Sheets.
extends VBoxContainer

const Kit = preload("res://ui/kit.gd")

# what matters most first (card, rarity, what you own, what it's worth), details after
const COLS = ["#", "Card", "Rarity", "Own", "Foil", "CA$", "CA$ foil", "My value", "Cost", "Type", "P/T", "Artist"]
const WIDTH = [50, 200, 96, 48, 46, 74, 78, 86, 70, 190, 44, 130]
const MONEY = [5, 6, 7]
const NUMBERS = [3, 4, 5, 6, 7]
const RANK = {"mythic": 0, "special": 1, "rare": 2, "uncommon": 3, "common": 4, "basic": 5}

var app
var code = ""
var _tree: Tree
var _show: OptionButton
var _find: LineEdit
var _sum: Label
var _rows = []            # one Dictionary per printing
var _sort_col = 0
var _sort_desc = false
var _cost_tex = {}        # "{2}{W}{W}" -> one picture of the symbols side by side
const SYM = 17            # symbol size in the sheet


func setup(application) -> void:
	app = application
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar = Kit.hbox(6)
	add_child(bar)
	_find = LineEdit.new()
	_find.placeholder_text = "Search this set"
	_find.clear_button_enabled = true
	_find.custom_minimum_size.x = 220
	_find.text_changed.connect(func(_t): _fill())
	bar.add_child(_find)
	_show = OptionButton.new()
	for o in ["Every card", "Cards I own", "Cards I'm missing"]:
		_show.add_item(o)
	_show.item_selected.connect(func(_i): _fill())
	bar.add_child(_show)
	bar.add_child(Kit.spacer())
	bar.add_child(Kit.button("Update prices", _price_set, "Today's price of every card in this set, owned or not (Scryfall, converted to CAD)"))
	bar.add_child(Kit.button("Export CSV", func(): export_csv(true), "Save this sheet as a .csv file in C:\\MTG\\exports (opens in Excel or Google Sheets)"))
	_tree = Tree.new()
	_tree.columns = COLS.size()
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.add_theme_font_size_override("font_size", 14)
	_tree.add_theme_font_size_override("title_button_font_size", 13)
	for i in COLS.size():
		_tree.set_column_title(i, COLS[i])
		_tree.set_column_custom_minimum_width(i, WIDTH[i])
		_tree.set_column_expand(i, i in [1, 9, 11])
		_tree.set_column_clip_content(i, true)
		if i in NUMBERS:
			_tree.set_column_title_alignment(i, HORIZONTAL_ALIGNMENT_RIGHT)
	_tree.set_column_custom_minimum_width(8, 100)
	_tree.column_title_clicked.connect(func(col, _b):
		if col == _sort_col:
			_sort_desc = not _sort_desc
		else:
			_sort_col = col
			_sort_desc = col in MONEY or col in [3, 4]     # money and copies: most first
		_fill())
	_tree.item_selected.connect(func():
		var it = _tree.get_selected()
		if it != null:
			var k: String = it.get_metadata(0)
			app.preview(app.packs.card_name(k), app.packs.printing(k)))
	add_child(_tree)
	_sum = Kit.label("", 14, Kit.GOLD)
	_sum.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_sum)


# Show a set (and price it if today's prices aren't in yet).
func show_set(set_code: String) -> void:
	code = set_code
	_load()
	_fill()
	var missing = 0
	for r in _rows:
		if r.cad < 0.0 and r.cad_f < 0.0:
			missing += 1
	if missing > 0:
		_price_set()


func refresh() -> void:
	if code != "":
		_load()
		_fill()


func _load() -> void:
	_rows = []
	var keys: Array = app.packs.keys_of_set(code)
	for k in keys:
		var pr: Dictionary = app.packs.printing(k)
		var nm: String = pr.get("name", app.packs.card_name(k))
		var c: Dictionary = app.db.get(nm, {})
		var own = int(app.collection.owned.get(k, 0))
		var own_f = int(app.collection.owned.get(k + "#f", 0)) + int(app.collection.owned.get(k + "#e", 0))
		var cad = app.prices.cad(k)
		var cad_f = app.prices.cad(k + "#f")
		var mine = 0.0
		if own > 0 and cad >= 0.0:
			mine += own * cad
		if own_f > 0 and cad_f >= 0.0:
			mine += own_f * cad_f
		var pt = ""
		if String(c.get("power", "")) != "" or String(c.get("toughness", "")) != "":
			pt = "%s/%s" % [c.get("power", ""), c.get("toughness", "")]
		_rows.append({"key": k, "num": String(pr.get("number", k.get_slice(":", 1))), "name": nm,
			"cost": String(c.get("cost", "")), "type": String(c.get("type", "")), "pt": pt,
			"rarity": String(pr.get("rarity", app.packs.rarity(k))), "artist": String(pr.get("artist", "")),
			"own": own, "own_f": own_f, "cad": cad, "cad_f": cad_f, "mine": mine})


# "12", "58a", "58b" … in printed order
static func _num_key(n: String) -> Array:
	var digits = ""
	for ch in n:
		if ch >= "0" and ch <= "9":
			digits += ch
		elif digits != "":
			break
	return [int(digits) if digits != "" else 99999, n]


func _value_of(r: Dictionary, col: int):
	match col:
		0: return _num_key(r.num)
		1: return r.name
		2: return RANK.get(r.rarity, 9)
		3: return r.own
		4: return r.own_f
		5: return r.cad
		6: return r.cad_f
		7: return r.mine
		8: return int(app.db.get(r.name, {}).get("mv", 0))
		9: return r.type
		10: return r.pt
		_: return r.artist


func _fill() -> void:
	_tree.clear()
	var root = _tree.create_item()
	var q = _find.text.strip_edges().to_lower()
	var shown = []
	for r in _rows:
		var have = r.own + r.own_f > 0
		if _show.selected == 1 and not have or _show.selected == 2 and have:
			continue
		if q != "" and not (r.name.to_lower().contains(q) or r.type.to_lower().contains(q) or r.artist.to_lower().contains(q) or r.num == q):
			continue
		shown.append(r)
	var col = _sort_col
	var desc = _sort_desc
	shown.sort_custom(func(a, b):
		var va = _value_of(a, col)
		var vb = _value_of(b, col)
		if va == vb:
			return _num_key(a.num) < _num_key(b.num)
		return va > vb if desc else va < vb)
	for i in COLS.size():
		var t = COLS[i]
		if i == _sort_col:
			t += " ▼" if _sort_desc else " ▲"
		_tree.set_column_title(i, t)
	var dim = Kit.DIM
	var rar_col = {"mythic": Color("e8742f"), "rare": Kit.GOLD, "uncommon": Color("b9c4cf"), "special": Color("c59be0")}
	for r in shown:
		var it = root.create_child()
		it.set_metadata(0, r.key)
		var have = r.own + r.own_f > 0
		var vals = [r.num, r.name, r.rarity.capitalize(), str(r.own) if r.own > 0 else "", str(r.own_f) if r.own_f > 0 else "",
			_money(r.cad), _money(r.cad_f), _money(r.mine) if have and r.mine > 0.0 else "",
			"", r.type, r.pt, r.artist]
		for i in vals.size():
			it.set_text(i, vals[i])
			it.set_text_alignment(i, HORIZONTAL_ALIGNMENT_RIGHT if i in NUMBERS else HORIZONTAL_ALIGNMENT_LEFT)
			if not have:
				it.set_custom_color(i, dim)
		var ct = _cost_icon(r.cost)
		if ct != null:
			it.set_icon(8, ct)
			if not have:
				it.set_icon_modulate(8, Color(1, 1, 1, 0.55))
		if rar_col.has(r.rarity):
			it.set_custom_color(2, rar_col[r.rarity] if have else rar_col[r.rarity].darkened(0.35))
		if have:
			it.set_custom_color(7, Kit.GOLD)
		it.set_tooltip_text(1, "%s · %s · %s\n%s" % [r.name, r.type, r.rarity, app.db.get(r.name, {}).get("text", "")])
	_summary()


# The mana cost as real symbols: Scryfall's symbol pictures (app.symbols) laid side by side.
func _cost_icon(cost: String) -> Texture2D:
	if cost == "":
		return null
	if _cost_tex.has(cost):
		return _cost_tex[cost]
	var syms = []
	for m in RegEx.create_from_string("\\{([^}]+)\\}").search_all(cost):
		syms.append(m.get_string(1))
	if syms.is_empty():
		return null
	var gap = 2
	var img = Image.create(syms.size() * (SYM + gap) - gap, SYM, false, Image.FORMAT_RGBA8)
	for i in syms.size():
		var t: Texture2D = app.symbols.get_tex(syms[i])
		var si = t.get_image() if t != null else null
		if si != null and not si.is_empty():
			si = si.duplicate()
			si.clear_mipmaps()
			si.convert(Image.FORMAT_RGBA8)
			si.resize(SYM, SYM, Image.INTERPOLATE_LANCZOS)
			img.blend_rect(si, Rect2i(0, 0, SYM, SYM), Vector2i(i * (SYM + gap), 0))
	var tex = ImageTexture.create_from_image(img)
	_cost_tex[cost] = tex
	return tex


func _summary() -> void:
	var names = {}
	var have_names = {}
	var copies = 0
	var mine = 0.0
	var full = 0.0
	var priced = 0
	for r in _rows:
		names[r.name] = true
		if r.own + r.own_f > 0:
			have_names[r.name] = true
		copies += r.own + r.own_f
		mine += r.mine
		var v = r.cad if r.cad >= 0.0 else r.cad_f
		if v >= 0.0:
			full += v
			priced += 1
	var si: Dictionary = app.packs.set_info(code)
	var pct = 100.0 * have_names.size() / max(1, names.size())
	var t = "%s: you own %d of %d different cards (%d%%) · %d copies · your cards ≈ CA$%s" % [si.get("name", code), have_names.size(), names.size(), roundi(pct), copies, _money(mine, true)]
	if priced > 0:
		t += " · one of every printing ≈ CA$%s" % _money(full, true)
	if priced < _rows.size():
		t += "  (%d of %d printings priced%s)" % [priced, _rows.size(), "" if app.prices.has_rate() else "; press Update prices"]
	_sum.text = t


static func _money(x: float, zero_ok: bool = false) -> String:
	if x < 0.0:
		return "—"
	if x == 0.0 and not zero_ok:
		return "—"
	var whole = int(floor(x))
	var cents = roundi((x - whole) * 100.0)
	if cents == 100:
		whole += 1
		cents = 0
	var s = str(whole)
	var out = ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return "%s%s.%02d" % [s, out, cents]


func _price_set() -> void:
	if code == "":
		return
	var keys: Array = app.packs.keys_of_set(code)
	app.status("Pricing %s…" % app.packs.set_info(code).get("name", code))
	app.prices.lookup_many(keys, func(d, total): app.status("Prices: %d of %d cards" % [d, total]), func():
		app.status("Prices updated (Scryfall, converted at the Bank of Canada rate).")
		if is_inside_tree():
			refresh())


# CSV with the same columns plus rules text, for Excel / Google Sheets.
func export_csv(reveal: bool) -> String:
	if code == "":
		return ""
	var base = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):
		base = OS.get_executable_path().get_base_dir().get_base_dir()
	var dir = base.path_join("exports")
	DirAccess.make_dir_recursive_absolute(dir)
	var si: Dictionary = app.packs.set_info(code)
	var safe = String(si.get("name", code)).validate_filename()
	var path = dir.path_join("%s (%s).csv" % [safe, code.to_upper()])
	var f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		app.status("Couldn't write " + path)
		return ""
	f.store_string("\ufeff")      # so Excel reads the accents and the dashes correctly
	f.store_csv_line(PackedStringArray(["Number", "Card", "Cost", "Mana value", "Type", "P/T", "Rarity", "Artist", "Owned", "Owned foil", "CAD", "CAD foil", "My value CAD", "Rules text"]))
	var rows = _rows.duplicate()
	rows.sort_custom(func(a, b): return _num_key(a.num) < _num_key(b.num))
	for r in rows:
		var c: Dictionary = app.db.get(r.name, {})
		f.store_csv_line(PackedStringArray([r.num, r.name, r.cost, str(int(c.get("mv", 0))), r.type, r.pt, r.rarity, r.artist,
			str(r.own), str(r.own_f), "%.2f" % r.cad if r.cad >= 0.0 else "", "%.2f" % r.cad_f if r.cad_f >= 0.0 else "",
			"%.2f" % r.mine, String(c.get("text", "")).replace("\n", " / ")]))
	f.close()
	app.status("Saved " + path)
	if reveal:
		OS.shell_show_in_file_manager(path)
	return path
