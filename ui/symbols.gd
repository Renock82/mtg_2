# Mana and tap symbols as pictures: Scryfall's symbol SVGs, from the shared cache
# (C:\MTG\cache\_spellbench\symbols\R.svg — mtg_1 already saved the common ones), downloaded
# when missing, or a drawn coloured disc until then.
extends Node

const PIP := {"W": Color("f8f2d8"), "U": Color("4f9be0"), "B": Color("3a3438"), "R": Color("e0533a"), "G": Color("3f9a52")}
var dir = ""
var _tex = {}
var _asked = {}


func _ready() -> void:
	var base = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):
		base = OS.get_executable_path().get_base_dir().get_base_dir()
	dir = base.path_join("cache").path_join("_spellbench").path_join("symbols")


static func file_name(sym: String) -> String:
	return sym.replace("/", "").to_upper() + ".svg"


# Texture for "R", "2", "T", "W/U" …; never null (a drawn disc stands in while downloading).
func get_tex(sym: String) -> Texture2D:
	sym = sym.to_upper()
	if _tex.has(sym):
		return _tex[sym]
	var p = dir.path_join(file_name(sym))
	if FileAccess.file_exists(p):
		var img = Image.new()
		if img.load_svg_from_buffer(FileAccess.get_file_as_bytes(p), 6.0) == OK:
			img.generate_mipmaps()
			_tex[sym] = ImageTexture.create_from_image(img)
			return _tex[sym]
	if not _asked.has(sym):
		_asked[sym] = true
		_download(sym)
	return _disc(sym)


func _download(sym: String) -> void:
	var req = HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(func(result, code, _h, body):
		req.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 100:
			DirAccess.make_dir_recursive_absolute(dir)
			var f = FileAccess.open(dir.path_join(file_name(sym)), FileAccess.WRITE)
			if f:
				f.store_buffer(body)
				f.close()
			_tex.erase(sym))
	req.request("https://svgs.scryfall.io/card-symbols/" + file_name(sym), ["User-Agent: mtg_2/0.1", "Accept: image/svg+xml"])


func _disc(sym: String) -> Texture2D:
	var key = "disc:" + sym
	if _tex.has(key):
		return _tex[key]
	var n = 64
	var img = Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c: Color = PIP.get(sym.left(1), Color("cac5c0"))
	for y in n:
		for x in n:
			var d = Vector2(x - n / 2.0 + 0.5, y - n / 2.0 + 0.5).length()
			var a = clampf(n / 2.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
	var t = ImageTexture.create_from_image(img)
	_tex[key] = t
	return t


# Writes text into a RichTextLabel, turning every {X} into its symbol picture.
# BBCode tags must not span a symbol (they don't in card text).
func append(rt: RichTextLabel, bbcode: String, size: int = 18) -> void:
	var re = RegEx.create_from_string("\\{([^}]+)\\}")
	var pos = 0
	for m in re.search_all(bbcode):
		if m.get_start() > pos:
			rt.append_text(bbcode.substr(pos, m.get_start() - pos))
		rt.add_image(get_tex(m.get_string(1)), size, size)
		pos = m.get_end()
	if pos < bbcode.length():
		rt.append_text(bbcode.substr(pos))
