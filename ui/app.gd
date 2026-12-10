# The app shell: data services, the top bar, the card preview on the right, and the screens.
extends Control

const Kit = preload("res://ui/kit.gd")
const Packs = preload("res://sealed/packs.gd")
const Collection = preload("res://sealed/collection.gd")
const Deck = preload("res://sealed/deck.gd")
const Game = preload("res://engine/game.gd")
const Images = preload("res://ui/images.gd")
const CardView = preload("res://ui/card_view.gd")
const Assets = preload("res://ui/assets.gd")
const Sfx = preload("res://ui/sfx.gd")
const Ceremony = preload("res://ui/pack_ceremony.gd")
const Symbols = preload("res://ui/symbols.gd")
const SetIcons = preload("res://ui/set_icons.gd")
const Printed = preload("res://ui/printed.gd")
const Graphics = preload("res://ui/graphics.gd")
const CardViewScript = preload("res://ui/card_view.gd")
const AssetsScript = preload("res://ui/assets.gd")
const Prices = preload("res://ui/prices.gd")

const SCREENS := {
	"store": ["Open packs", "res://ui/screen_store.gd"],
	"collection": ["Collection", "res://ui/screen_collection.gd"],
	"decks": ["Decks", "res://ui/screen_decks.gd"],
	"sealed": ["Sealed event", "res://ui/screen_sealed.gd"],
	"play": ["Play", "res://ui/screen_play.gd"],
}

var packs
var collection
var db = {}
var deckkit
var images
var assets
var sfx
var settings = ConfigFile.new()
var symbols
var set_icons
var printed
var prices
var _extra = null
var decks = []            # saved decks
var screen_name = ""
var _body: Control
var _nav = {}
var _preview: Control
var _preview_card: Control
var _preview_text: Label
var screens = {}
var data_prefix = ""       # tests set "test_" so they never touch your real saves


func data_path(name: String) -> String:
	return "user://%s%s" % [data_prefix, name]


func _ready() -> void:
	get_window().title = "Spellbench Desktop"
	theme = Kit.theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	packs = Packs.new()
	packs.load_file()
	db = Game.load_cards("res://data/cards_all.json")
	deckkit = Deck.new(db)
	collection = Collection.new(packs)
	_open_active_collection()
	images = Images.new()
	add_child(images)
	assets = Assets.new()
	add_child(assets)
	sfx = Sfx.new()
	add_child(sfx)
	symbols = Symbols.new()
	add_child(symbols)
	set_icons = SetIcons.new()
	add_child(set_icons)
	printed = Printed.new()
	add_child(printed)
	prices = Prices.new()
	add_child(prices)
	settings.load(data_path("settings.cfg"))
	sfx.enabled = bool(settings.get_value("ui", "sound", true))
	AudioServer.set_bus_volume_db(0, linear_to_db(max(float(setting("volume", 80)) / 100.0, 0.0001)))
	load_decks()
	graphics_changed()
	_build()
	Graphics.apply(self)
	var start = "store"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("screen="):
			start = a.substr(7)
	show_screen(start)


func _build() -> void:
	var bg = ColorRect.new()
	bg.color = Kit.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root = Kit.vbox(0)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	# top bar
	var bar = Kit.hbox(6)
	var barp = Kit.panel(bar, Color("0b0d11"))
	root.add_child(barp)
	# the logo opens Options (as does Esc)
	var logo = Button.new()
	logo.text = "Spellbench Desktop"
	logo.flat = true
	logo.tooltip_text = "Options: graphics, display and sound (Esc)"
	logo.add_theme_font_size_override("font_size", 22)
	logo.add_theme_color_override("font_color", Kit.GOLD)
	logo.add_theme_color_override("font_hover_color", Kit.GOLD.lightened(0.3))
	logo.custom_minimum_size.x = 90
	logo.pressed.connect(open_options)
	bar.add_child(logo)
	for k in SCREENS:
		var b = Kit.button(SCREENS[k][0], show_screen.bind(k))
		b.toggle_mode = true
		_nav[k] = b
		bar.add_child(b)
	bar.add_child(Kit.spacer())
	_status = Kit.label("", 13, Kit.DIM)
	bar.add_child(_status)
	_fps = Kit.label("", 13, Kit.GOOD)
	_fps.visible = false
	bar.add_child(_fps)
	_preview_btn = Kit.button("Card preview", func():
		_preview_panel.visible = not _preview_panel.visible
		_preview_btn.button_pressed = _preview_panel.visible
		set_setting("preview", _preview_panel.visible), "Show or hide the card picture on the right. Z still zooms any card.")
	_preview_btn.toggle_mode = true
	_preview_btn.button_pressed = bool(setting("preview", true))
	bar.add_child(_preview_btn)
	# body + preview
	var row = Kit.hbox(0)
	Kit.expand(row, true, true)
	root.add_child(row)
	_body = Control.new()
	_body.clip_contents = true          # a screen never draws under the card preview
	Kit.expand(_body, true, true)
	row.add_child(_body)
	_preview = Kit.vbox(8)
	_preview.custom_minimum_size.x = 300
	var pp = Kit.panel(_preview, Color("0d1014"))
	pp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(pp)
	_preview_panel = pp
	pp.visible = bool(setting("preview", true))
	_preview_card = CardView.new()
	_preview_card.setup({"name": "", "type": "", "text": "Point at a card to see it here.", "colors": []}, {}, images, Vector2(280, 391))
	_preview.add_child(_preview_card)
	_preview_card.visible = false
	_preview_text = Kit.label("Point at a card to see it here.", 13, Kit.DIM)
	_preview_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_text.custom_minimum_size.x = 280
	_preview.add_child(_preview_text)


var _status: Label
var _fps: Label
var _fps_t = 0.0
var _options: Control = null
var _preview_panel: Control
var _preview_btn: Button


func status(t: String) -> void:
	_status.text = t


func show_screen(k: String) -> void:
	for n in _nav:
		_nav[n].button_pressed = n == k
	if _body.get_child_count() > 0:
		_body.get_child(0).visible = false
		_body.remove_child(_body.get_child(0))
	if not screens.has(k):
		var s: Control = load(SCREENS[k][1]).new()
		s.set_anchors_preset(Control.PRESET_FULL_RECT)
		s.app = self
		screens[k] = s
		_body.add_child(s)
		s.build()
	else:
		_body.add_child(screens[k])
		screens[k].visible = true
		if screens[k].has_method("refresh"):
			screens[k].refresh()
	screen_name = k


# The big card on the right, with collection and odds details underneath.
func preview(name: String, pr: Dictionary = {}, extra: String = "") -> void:
	if not db.has(name):
		return
	var old = _preview_card
	_preview_card = CardView.new()
	_preview_card.setup(db[name], pr, images, Vector2(280, 391))
	_preview.add_child(_preview_card)
	_preview.move_child(_preview_card, 0)
	old.queue_free()
	var lines = []
	if not pr.is_empty():
		var si: Dictionary = packs.set_info(pr.set)
		lines.append("%s · %s · #%s%s" % [si.name, String(pr.rarity).capitalize(), pr.number, ("  (print sheet %s)" % pr.ps) if String(pr.get("ps", "")) != "" else ""])
		if String(pr.get("artist", "")) != "":
			lines.append("Art: " + pr.artist)
	var have: int = collection.copies_of(name)
	lines.append("You own %d." % have if have > 0 else "Not in your collection.")
	var p = Deck.parsed(db[name])
	lines.append("Rules engine: " + ("fully automated" if p.complete else "partly automated"))
	if extra != "":
		lines.append(extra)
	_preview_text.text = "\n".join(lines)


var token_cards = {}     # tokens made during a game: drawn, never looked up as real cards


func card_view(name: String, pr: Dictionary = {}, sz: Vector2 = Vector2(146, 204)) -> Control:
	var v = CardView.new()
	v.setup(db.get(name, token_cards.get(name, {"name": name, "type": "", "text": "", "colors": []})), pr, images, sz)
	v.hovered.connect(func(_v):
		preview(name, pr)
		_hover = v)
	v.unhovered.connect(func(_v):
		if _hover == v:
			_hover = null)
	v.tooltip_text = "Z: zoom in and read this card"
	return v


# Background facts for the zoom panel (data/card_extra.json, loaded the first time it's needed).
func card_extra(name: String) -> Dictionary:
	if _extra == null:
		_extra = {}
	var ch = name.left(1).to_lower()
	var b = ch if ch >= "a" and ch <= "z" else "_"
	if not _extra.has(b):
		var p = "res://data/extra/%s.json" % b
		_extra[b] = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else {}
	return _extra[b].get(name, {})


# ---------------------------------------------------------------- Z to zoom
var _hover = null
var _zoom = null


func zoom_open() -> bool:
	return _zoom != null and is_instance_valid(_zoom)


func close_zoom() -> void:
	if zoom_open():
		_zoom.queue_free()
	_zoom = null


func zoom(view: Control) -> void:
	close_zoom()
	var z = preload("res://ui/zoom.gd").new()
	# above everything: the game table lifts its cards, arrows and prompts with z_index (up to ~350)
	z.z_as_relative = false
	z.z_index = 2000
	add_child(z)
	move_child(z, get_child_count() - 1)
	z.open(self, view.card.get("name", ""), view.printing, view.get_global_rect())
	_zoom = z


func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed) or e.echo:
		return
	if e.keycode == KEY_Z:
		if zoom_open():
			close_zoom()
		elif _hover != null and is_instance_valid(_hover) and _hover.is_visible_in_tree():
			zoom(_hover)
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_ESCAPE:
		# Esc closes what's open, otherwise opens Options (the table and the pack show use it first to cancel)
		if zoom_open():
			close_zoom()
		elif options_open():
			_options.close()
		else:
			open_options()
		get_viewport().set_input_as_handled()


func options_open() -> bool:
	return _options != null and is_instance_valid(_options)


func open_options() -> void:
	if options_open():
		return
	close_zoom()
	_options = preload("res://ui/options.gd").new()
	add_child(_options)
	move_child(_options, get_child_count() - 1)
	_options.open(self)


func close_options() -> void:
	if options_open():
		_options.queue_free()
	_options = null


# Settings that other parts read: picture quality and filtering, effects, the frame rate counter.
func graphics_changed() -> void:
	CardViewScript.quality = Graphics.card_size(self)
	CardViewScript.foil_on = Graphics.effects(self) > 0
	AssetsScript.vignette_on = Graphics.effects(self) > 0
	var mm = bool(Graphics.get_value(self, "mipmaps"))
	if images != null and images.mipmaps != mm:
		images.mipmaps = mm
		images.forget()
	if _fps != null:
		_fps.visible = bool(Graphics.get_value(self, "show_fps"))


func _process(delta: float) -> void:
	if _fps != null and _fps.visible:
		_fps_t -= delta
		if _fps_t <= 0.0:
			_fps_t = 0.5
			_fps.text = "%d fps" % Engine.get_frames_per_second()


# A representative printing for a card name: its earliest printing that came in packs.
func printing_for(name: String, prefer_set: String = "") -> Dictionary:
	if prefer_set != "":
		for k in packs.keys_of_set(prefer_set):
			if packs.card_name(k) == name:
				return packs.printing(k)
	var pp = String(db.get(name, {}).get("pp", ""))
	return packs.printing(pp) if pp != "" else {}




# ---------------------------------------------------------------- saved decks
func load_decks() -> void:
	var p = data_path("decks.json")
	decks = []
	if FileAccess.file_exists(p):
		var d = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Array:
			decks = Game._ints(d)


func save_decks() -> void:
	var f = FileAccess.open(data_path("decks.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(decks))
	f.close()


func setting(key: String, default_value):
	return settings.get_value("ui", key, default_value)


func set_setting(key: String, value) -> void:
	settings.set_value("ui", key, value)
	settings.save(data_path("settings.cfg"))


# The pack opening show over the whole window; calls done(skipped_all) at the end.
func open_ceremony(opened_packs: Array, set_code: String, speed: float, done: Callable) -> Control:
	var c = Ceremony.new()
	add_child(c)
	c.setup(self, opened_packs, set_code, speed)
	c.finished.connect(done)
	return c


func save_collection() -> void:
	collection.save()


# A game on the table, over the whole window. decks: [[your card names], [theirs]].
func open_table(decks: Array, player_names: Array, seed: int, done: Callable) -> Control:
	var t = preload("res://ui/table.gd").new()
	add_child(t)
	t.start(self, decks, player_names, seed)
	t.finished.connect(done)
	return t


# ---------------------------------------------------------------- several collections
# Each collection is its own file in user://<prefix>collections/<name>.json; the one in use is
# remembered in the settings. A collection.json from before this existed becomes "My collection".
func collections_dir() -> String:
	return "user://%scollections" % data_prefix


func _collection_file(name: String) -> String:
	var safe = name.strip_edges().replace("/", "-").replace("\\", "-").replace(":", "-").replace("*", "").replace("?", "").replace("\"", "").replace("<", "").replace(">", "").replace("|", "")
	return collections_dir().path_join(safe + ".json")


func collection_names() -> Array:
	var out = []
	var d = DirAccess.open(collections_dir())
	if d:
		for f in d.get_files():
			if f.ends_with(".json"):
				out.append(f.get_basename())
	out.sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
	return out


func active_collection() -> String:
	return String(setting("collection", "My collection"))


func _open_active_collection() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(collections_dir()))
	var name = active_collection()
	var legacy = data_path("collection.json")
	if collection_names().is_empty() and FileAccess.file_exists(legacy):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(legacy), ProjectSettings.globalize_path(_collection_file("My collection")))
		name = "My collection"
	collection.clear()
	collection.path = _collection_file(name)
	collection.load_file()
	if not FileAccess.file_exists(collection.path):
		collection.save()
	settings.set_value("ui", "collection", name)
	settings.save(data_path("settings.cfg"))


# Switch to another saved collection (the current one is saved first).
func switch_collection(name: String) -> void:
	collection.save()
	set_setting("collection", name)
	_open_active_collection()


# Save a copy of the current collection under a new name and carry on with the copy.
func save_collection_as(name: String) -> bool:
	if name.strip_edges() == "" or name in collection_names():
		return false
	collection.save()
	collection.path = _collection_file(name)
	collection.save()
	set_setting("collection", name.strip_edges())
	return true


# Start a new, empty collection (the current one stays saved).
func new_collection(name: String) -> bool:
	if name.strip_edges() == "" or name in collection_names():
		return false
	collection.save()
	collection.clear()
	collection.path = _collection_file(name)
	collection.save()
	set_setting("collection", name.strip_edges())
	return true


# Remove every card from the current collection.
func purge_collection() -> void:
	collection.clear()
	collection.save()


# Delete a saved collection file; deleting the one in use moves you to another (or a new empty one).
func delete_collection(name: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_collection_file(name)))
	if name == active_collection():
		var rest = collection_names()
		set_setting("collection", rest[0] if not rest.is_empty() else "My collection")
		_open_active_collection()
