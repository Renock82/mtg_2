# Set symbols: Scryfall's set SVGs, kept in the shared cache (C:\MTG\cache\_spellbench\sets\<code>.svg,
# the same folder mtg_1 uses). A missing one downloads from svgs.scryfall.io; sets that borrow
# another set's symbol (promos, some supplements) are looked up through api.scryfall.com/sets/<code>.
# Pictures are turned into a light silhouette so they can be tinted (gold, rarity colours …).
extends Node

signal loaded(code: String)

var dir = ""
var _tex = {}          # "code@px" -> Texture2D
var _asked = {}
var _queue = []
var _busy = 0


func _ready() -> void:
	var base = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):
		base = OS.get_executable_path().get_base_dir().get_base_dir()
	dir = base.path_join("cache").path_join("_spellbench").path_join("sets")


func path_of(code: String) -> String:
	return dir.path_join(code.to_lower() + ".svg")


func has_icon(code: String) -> bool:
	return FileAccess.file_exists(path_of(code))


# The symbol fitted in a px × px square, or null until it has downloaded (then `loaded` fires).
func get_tex(code: String, px: int = 24) -> Texture2D:
	code = code.to_lower()
	var key = "%s@%d" % [code, px]
	if _tex.has(key):
		return _tex[key]
	var p = path_of(code)
	if FileAccess.file_exists(p):
		var t = _render(FileAccess.get_file_as_bytes(p), px)
		_tex[key] = t
		return t
	if not _asked.has(code):
		_asked[code] = true
		_queue.append(code)
		_pump()
	return null


func _render(svg: PackedByteArray, px: int) -> Texture2D:
	var img = Image.new()
	# render big, then shrink: thin strokes stay smooth
	if img.load_svg_from_buffer(svg, 1.0) != OK or img.get_width() == 0:
		return null
	var s = float(px * 3) / max(img.get_width(), img.get_height())
	img = Image.new()
	if img.load_svg_from_buffer(svg, s) != OK:
		return null
	img.convert(Image.FORMAT_RGBA8)
	# a light silhouette: keep the shape (alpha), drop the colour, so modulate can tint it
	for y in img.get_height():
		for x in img.get_width():
			var c = img.get_pixel(x, y)
			img.set_pixel(x, y, Color(1, 1, 1, c.a))
	var w = img.get_width()
	var h = img.get_height()
	var k = float(px) / max(w, h)
	img.resize(max(1, roundi(w * k)), max(1, roundi(h * k)), Image.INTERPOLATE_LANCZOS)
	var sq = Image.create(px, px, false, Image.FORMAT_RGBA8)
	sq.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i((px - img.get_width()) / 2, (px - img.get_height()) / 2))
	return ImageTexture.create_from_image(sq)


# a few at a time, politely
func _pump() -> void:
	while _busy < 3 and not _queue.is_empty():
		var code: String = _queue.pop_front()
		_busy += 1
		_fetch(code, "https://svgs.scryfall.io/sets/%s.svg" % code, true)


func _fetch(code: String, url: String, first_try: bool) -> void:
	var req = HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result, status, _h, body):
		req.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and status == 200 and body.size() > 60 and body.get_string_from_utf8().contains("<svg"):
			_save(code, body)
		elif first_try:
			_lookup(code)          # this set uses another set's symbol: ask Scryfall which
			return
		_done())
	req.request(url, ["User-Agent: mtg_2/0.1", "Accept: image/svg+xml"])


func _lookup(code: String) -> void:
	var req = HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result, status, _h, body):
		req.queue_free()
		var d = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and status == 200 else null
		if d is Dictionary and String(d.get("icon_svg_uri", "")) != "":
			_fetch(code, String(d.icon_svg_uri).get_slice("?", 0), false)
		else:
			_done())
	req.request("https://api.scryfall.com/sets/" + code, ["User-Agent: mtg_2/0.1", "Accept: application/json"])


func _save(code: String, body: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var f = FileAccess.open(path_of(code), FileAccess.WRITE)
	if f:
		f.store_buffer(body)
		f.close()
	for k in _tex.keys():
		if String(k).begins_with(code + "@"):
			_tex.erase(k)
	loaded.emit(code)


func _done() -> void:
	_busy -= 1
	await get_tree().create_timer(0.12).timeout
	_pump()
