# The wording actually printed on a card ("Summon Wall", "Play this ability as an interrupt"),
# from MTGJSON's originalText / originalType. Oracle text (the rules today) is often worded very
# differently from old cards, so the zoom panel shows the printed wording to match the picture.
#
# The first time a set is needed its MTGJSON file (mtgjson.com/api/v5/<SET>.json) is downloaded,
# only number -> {t: text, y: type} is kept, in C:\MTG\cache\_spellbench\printed\<set>.json,
# and the download itself is deleted. Every later look-up is instant and works offline.
extends Node

signal set_ready(code: String)

var dir = ""
var _sets = {}          # code -> Dictionary(number -> {t, y}) once loaded; "busy" / "failed" otherwise


func _ready() -> void:
	var base = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):
		base = OS.get_executable_path().get_base_dir().get_base_dir()
	dir = base.path_join("cache").path_join("_spellbench").path_join("printed")


func path_of(code: String) -> String:
	return dir.path_join(code.to_lower() + ".json")


# {t: printed text, y: printed type} for a printing; {} if the set has none on record;
# null while it's being fetched (set_ready fires when it's in).
func lookup(set_code: String, number: String):
	var code = set_code.to_lower()
	if not _sets.has(code):
		var p = path_of(code)
		if FileAccess.file_exists(p):
			var d = JSON.parse_string(FileAccess.get_file_as_string(p))
			_sets[code] = d if d is Dictionary else {}
		else:
			_sets[code] = "busy"
			_download(code)
	var s = _sets[code]
	if s is String:
		return null if s == "busy" else {}
	return s.get(number, {})


func _download(code: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var tmp = dir.path_join("_" + code + ".download")
	var req = HTTPRequest.new()
	req.download_file = tmp
	req.timeout = 120
	add_child(req)
	req.request_completed.connect(func(result, status, _h, _b):
		req.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or status != 200:
			DirAccess.remove_absolute(tmp)
			_sets[code] = "failed"
			set_ready.emit(code)
			return
		# reading a big set file takes a moment: do it off the main thread
		WorkerThreadPool.add_task(func():
			var out = extract(FileAccess.get_file_as_string(tmp))
			DirAccess.remove_absolute(tmp)
			_finish.call_deferred(code, out)))
	req.request("https://mtgjson.com/api/v5/%s.json" % code.to_upper(), ["User-Agent: mtg_2/0.1 (personal collection app)"])


func _finish(code: String, out: Dictionary) -> void:
	_sets[code] = out
	var f = FileAccess.open(path_of(code), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(out))
		f.close()
	set_ready.emit(code)


# MTGJSON set file -> {number: {t: originalText, y: originalType}} (sides of a double-faced card
# are stored as number + side, e.g. "12a").
static func extract(json_text: String) -> Dictionary:
	var out = {}
	var d = JSON.parse_string(json_text)
	if not (d is Dictionary):
		return out
	for c in d.get("data", {}).get("cards", []):
		var num = String(c.get("number", ""))
		if num == "":
			continue
		var e = {}
		if c.get("originalText") != null:
			e["t"] = String(c.originalText)
		if c.get("originalType") != null:
			e["y"] = String(c.originalType)
		if e.is_empty():
			continue
		var side = String(c.get("side", "")) if c.get("side") != null else ""
		if side != "" and side != "a":
			out[num + side] = e
			continue
		out[num] = e
	return out
