# Card pictures: looked up in the picture cache first (shared with mtg_1: C:\MTG\cache\<set>\normal\
# <number> <name>.jpg), then downloaded from Scryfall and saved there. Downloads are queued
# (a few at a time, ~8 a second, as Scryfall asks).
extends Node

signal loaded(key: String, tex: Texture2D)

var cache_dir = ""
var online = true
var _tex = {}          # key -> Texture2D (memory cache)
var _queue = []        # [key, set, number, name, size]
var _busy = 0
var _wanted = {}
var _failed = {}
var _clock = 0.0
var mipmaps = true      # Options → Card picture filtering
const MAX_BUSY := 3


func _ready() -> void:
	# C:\MTG\mtg_2 -> C:\MTG\cache (where mtg_1 keeps its pictures), else the user folder
	var base = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):
		base = OS.get_executable_path().get_base_dir().get_base_dir()
	var try = base.path_join("cache")
	if DirAccess.dir_exists_absolute(try) or DirAccess.make_dir_recursive_absolute(try) == OK:
		cache_dir = try
	else:
		cache_dir = ProjectSettings.globalize_path("user://cache")
		DirAccess.make_dir_recursive_absolute(cache_dir)


static func fs_name(x: String) -> String:
	var re = RegEx.create_from_string("[<>:\"/\\\\|?*\\x00-\\x1f]")
	var s = re.sub(x, "", true)
	s = RegEx.create_from_string("\\s+").sub(s, " ", true).strip_edges().left(90)
	while s.ends_with(".") or s.ends_with(" "):
		s = s.left(s.length() - 1)
	return s if s != "" else "card"


func path_for(set_code: String, number: String, name: String, size: String = "normal") -> String:
	return cache_dir.path_join(fs_name(set_code.to_lower())).path_join(size).path_join("%s %s.%s" % [fs_name(number), fs_name(name), "png" if size == "png" else "jpg"])


# Only what's already on disk or in memory: never starts a download.
func peek(set_code: String, number: String, name: String, size: String = "normal") -> Texture2D:
	var key = "%s:%s:%s" % [set_code, number, size]
	if _tex.has(key):
		return _tex[key]
	var p = path_for(set_code, number, name, size)
	if FileAccess.file_exists(p):
		return get_tex(set_code, number, name, size)
	return null


func _texture(img: Image) -> Texture2D:
	round_corners(img)
	if mipmaps:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# After a filtering change: reload pictures from disk as they're next needed.
func forget() -> void:
	_tex.clear()


# Returns the texture now if it's cached, otherwise null and emits `loaded` later.
func get_tex(set_code: String, number: String, name: String, size: String = "normal") -> Texture2D:
	var key = "%s:%s:%s" % [set_code, number, size]
	if _tex.has(key):
		return _tex[key]
	var p = path_for(set_code, number, name, size)
	if FileAccess.file_exists(p):
		var img = Image.load_from_file(p)
		if img != null and not img.is_empty():
			var t = _texture(img)
			_tex[key] = t
			return t
	if online and not _wanted.has(key) and not _failed.has(key):
		_wanted[key] = true
		_queue.append([key, set_code, number, name, size])
	return null


func _process(delta: float) -> void:
	_clock += delta
	if _queue.is_empty() or _busy >= MAX_BUSY or _clock < 0.12:
		return
	_clock = 0.0
	var job: Array = _queue.pop_back()     # newest first: what's on screen now
	_busy += 1
	var req = HTTPRequest.new()
	req.max_redirects = 4
	req.timeout = 20
	add_child(req)
	var url = "https://api.scryfall.com/cards/%s/%s?format=image&version=%s" % [job[1].to_lower(), job[2].uri_encode(), job[4]]
	req.request_completed.connect(func(result, code, _headers, body):
		_busy -= 1
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.size() < 1000:
			_failed[job[0]] = true
			if result == HTTPRequest.RESULT_CANT_CONNECT or result == HTTPRequest.RESULT_CANT_RESOLVE:
				online = false
			return
		var img = Image.new()
		var ok = img.load_png_from_buffer(body) if job[4] == "png" else img.load_jpg_from_buffer(body)
		if ok != OK:
			_failed[job[0]] = true
			return
		var p = path_for(job[1], job[2], job[3], job[4])
		DirAccess.make_dir_recursive_absolute(p.get_base_dir())
		var f = FileAccess.open(p, FileAccess.WRITE)
		if f:
			f.store_buffer(body)
			f.close()
		var t = _texture(img)
		_tex[job[0]] = t
		loaded.emit(job[0], t))
	req.request(url, ["User-Agent: mtg_2/0.1 (personal deck builder)", "Accept: image/*"])


# Scans have square corners filled with white or black; make them see-through with the
# rounded corners of a real card (radius about 5% of the width), softened by a pixel.
static func round_corners(img: Image, frac: float = 0.05) -> void:
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w = img.get_width()
	var h = img.get_height()
	var r = max(3.0, w * frac)
	var ri = int(ceil(r))
	for corner in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var cx = r if corner.x == 0 else w - r
		var cy = r if corner.y == 0 else h - r
		for yy in ri:
			var y = yy if corner.y == 0 else h - 1 - yy
			for xx in ri:
				var x = xx if corner.x == 0 else w - 1 - xx
				var d = Vector2(x + 0.5 - cx, y + 0.5 - cy).length()
				var a = clampf(r - d + 0.5, 0.0, 1.0)
				# only outside the arc (the quarter-square beyond the centre)
				if (corner.x == 0 and x + 0.5 > cx) or (corner.x == 1 and x + 0.5 < cx) or (corner.y == 0 and y + 0.5 > cy) or (corner.y == 1 and y + 0.5 < cy):
					continue
				if a < 1.0:
					var c = img.get_pixel(x, y)
					c.a *= a
					img.set_pixel(x, y, c)
