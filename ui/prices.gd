# Card prices in Canadian dollars.
#   Price:  Scryfall's daily market price for that exact printing (TCGplayer, in US dollars).
#   Rate:   the Bank of Canada's daily USD→CAD rate (Valet API).
# Both are kept for a day in user://prices.json so the same card isn't looked up twice.
extends Node

const DAY := 86400
var _cache = {"cards": {}, "rate": {}}
var _path = "user://prices.json"
var _waiting = {}       # key -> [callables]
var _rate_waiting = []


func _ready() -> void:
	if FileAccess.file_exists(_path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(_path))
		if d is Dictionary:
			_cache = d
			_cache["cards"] = _cache.get("cards", {})
			_cache["rate"] = _cache.get("rate", {})


func _save() -> void:
	var f = FileAccess.open(_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_cache))
		f.close()


static func _now() -> int:
	return int(Time.get_unix_time_from_system())


# done.call(info) with {ok, usd, usd_foil, cad, cad_foil, rate, rate_date, when, why}
func lookup(set_code: String, number: String, done: Callable) -> void:
	var key = "%s:%s" % [set_code, number]
	var c = _cache.cards.get(key)
	if c is Dictionary and _now() - int(c.get("when", 0)) < DAY:
		_with_rate(c, done)
		return
	if _waiting.has(key):
		_waiting[key].append(done)
		return
	_waiting[key] = [done]
	var req = HTTPRequest.new()
	req.timeout = 15
	add_child(req)
	req.request_completed.connect(func(result, code, _h, body):
		req.queue_free()
		var info = {"when": _now()}
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var d = JSON.parse_string(body.get_string_from_utf8())
			if d is Dictionary and d.has("prices"):
				info["usd"] = d.prices.get("usd")
				info["usd_foil"] = d.prices.get("usd_foil")
				info["url"] = d.get("scryfall_uri", "")
				_cache.cards[key] = info
				_save()
		else:
			info["why"] = "couldn't reach Scryfall" if result != HTTPRequest.RESULT_SUCCESS else "Scryfall answered %d" % code
		var cbs: Array = _waiting.get(key, [])
		_waiting.erase(key)
		for cb in cbs:
			_with_rate(info, cb))
	req.request("https://api.scryfall.com/cards/%s/%s" % [set_code.to_lower(), number.uri_encode()], ["User-Agent: mtg_2/0.1 (personal collection app)", "Accept: application/json"])


func _with_rate(c: Dictionary, done: Callable) -> void:
	_get_rate(func(rate: float, date: String):
		if not _alive(done):
			return        # whoever asked (a zoom panel) has closed meanwhile
		var out = c.duplicate()
		out["ok"] = c.has("usd") or c.has("usd_foil")
		out["rate"] = rate
		out["rate_date"] = date
		for k in ["usd", "usd_foil"]:
			if c.get(k) != null and String(c.get(k)) != "" and rate > 0:
				out["cad" + k.substr(3)] = float(c[k]) * rate
		done.call(out))


# Whoever asked may be gone by the time an answer comes (a closed zoom panel). Pass a
# method, not a lambda that uses self: in Godot 4.3 only a method's freed object is detected.
static func _alive(cb: Callable) -> bool:
	return cb.is_valid() and (cb.get_object_id() == 0 or is_instance_id_valid(cb.get_object_id()))


func _get_rate(cb: Callable) -> void:
	var r: Dictionary = _cache.rate
	if r.has("v") and _now() - int(r.get("when", 0)) < DAY:
		cb.call(float(r.v), String(r.get("d", "")))
		return
	_rate_waiting.append(cb)
	if _rate_waiting.size() > 1:
		return
	var req = HTTPRequest.new()
	req.timeout = 15
	add_child(req)
	req.request_completed.connect(func(result, code, _h, body):
		req.queue_free()
		var v = float(r.get("v", 0.0))
		var d = String(r.get("d", ""))
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var j = JSON.parse_string(body.get_string_from_utf8())
			if j is Dictionary and j.has("observations") and not j.observations.is_empty():
				var ob: Dictionary = j.observations[-1]
				v = float(ob.FXUSDCAD.v)
				d = String(ob.d)
				_cache.rate = {"v": v, "d": d, "when": _now()}
				_save()
		var cbs = _rate_waiting
		_rate_waiting = []
		for f in cbs:
			f.call(v, d))
	req.request("https://www.bankofcanada.ca/valet/observations/FXUSDCAD/json?recent=1", ["Accept: application/json", "User-Agent: mtg_2/0.1"])


# ---------------------------------------------------------------- many cards at once
# Prices for a whole collection: Scryfall's /cards/collection takes 75 cards a request.
# progress.call(done_count, total); done.call() at the end. Cards priced within a day are skipped.
var _batch_busy = false

func lookup_many(keys: Array, progress: Callable, done: Callable) -> void:
	if _batch_busy:
		return
	var todo = []
	var seen = {}
	for k in keys:
		var b = String(k).get_slice("#", 0)
		if seen.has(b):
			continue
		seen[b] = true
		var c = _cache.cards.get(b)
		if not (c is Dictionary and _now() - int(c.get("when", 0)) < DAY):
			todo.append(b)
	_batch_busy = true
	_get_rate(func(_r, _d): _batch_step(todo, 0, progress, done))


func _batch_step(todo: Array, at: int, progress: Callable, done: Callable) -> void:
	if at >= todo.size():
		_batch_busy = false
		_save()
		if _alive(done):
			done.call()
		return
	var chunk = todo.slice(at, at + 75)
	var ids = []
	for b in chunk:
		ids.append({"set": b.get_slice(":", 0), "collector_number": b.get_slice(":", 1)})
	var req = HTTPRequest.new()
	req.timeout = 30
	add_child(req)
	req.request_completed.connect(func(result, code, _h, body):
		req.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code == 200:
			var d = JSON.parse_string(body.get_string_from_utf8())
			if d is Dictionary:
				for card in d.get("data", []):
					var key = "%s:%s" % [String(card.get("set", "")), String(card.get("collector_number", ""))]
					var pr: Dictionary = card.get("prices", {})
					_cache.cards[key] = {"when": _now(), "usd": pr.get("usd"), "usd_foil": pr.get("usd_foil"), "usd_etched": pr.get("usd_etched"), "url": card.get("scryfall_uri", "")}
				for nf in d.get("not_found", []):
					_cache.cards["%s:%s" % [nf.get("set", ""), nf.get("collector_number", "")]] = {"when": _now()}
		elif result != HTTPRequest.RESULT_SUCCESS:
			# offline: stop here, keep what we have
			_batch_busy = false
			_save()
			if _alive(done):
				done.call()
			return
		if _alive(progress):
			progress.call(min(at + 75, todo.size()), todo.size())
		# Scryfall asks for a short pause between requests
		get_tree().create_timer(0.12).timeout.connect(func(): _batch_step(todo, at + 75, progress, done)))
	req.request("https://api.scryfall.com/cards/collection", ["User-Agent: mtg_2/0.1 (personal collection app)", "Accept: application/json", "Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify({"identifiers": ids}))


# Price of one opened card in Canadian dollars from the cache (-1 if unknown).
# "#f" uses the foil price, "#e" the etched-foil price.
func cad(key: String) -> float:
	var b = key.get_slice("#", 0)
	var c = _cache.cards.get(b)
	var rate = float(_cache.rate.get("v", 0.0))
	if not (c is Dictionary) or rate <= 0.0:
		return -1.0
	var field = "usd_etched" if key.ends_with("#e") else ("usd_foil" if key.contains("#") else "usd")
	var v = c.get(field)
	if v == null and field == "usd_etched":
		v = c.get("usd_foil")
	if v == null or String(v) == "":
		return -1.0
	return float(v) * rate


func has_rate() -> bool:
	return float(_cache.rate.get("v", 0.0)) > 0.0
