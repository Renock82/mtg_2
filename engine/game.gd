# mtg_2 rules engine core.
# Pure logic: no graphics, no timers. All state lives in `s` (plain, JSON-safe data),
# the only way it changes is act(move), and every game replays from its seed + moves.
extends RefCounted

const Mana = preload("res://engine/mana.gd")
const Parser = preload("res://parser/oracle_parser.gd")

const STEPS = ["untap", "upkeep", "draw", "main1", "begin_combat", "attackers", "blockers",
	"damage", "end_combat", "main2", "end", "cleanup"]
const LAND_COLORS = {"Plains": "W", "Island": "U", "Swamp": "B", "Mountain": "R", "Forest": "G"}

# What the engine can actually carry out. A card counts as understood only when everything the
# parser read from it is in these lists (see support_problem).
const OPS = ["damage", "destroy", "draw", "gain_life", "lose_life", "pump", "counter", "bounce", "tap",
	"untap", "add_mana", "regenerate", "prevent", "discard", "delayed", "unless", "may_pay", "cumulative",
	"counter_unless", "add_counter", "remove_counter", "poison", "fog", "tutor", "raise", "token", "flag",
	"sacrifice_self", "to_library", "phase_out", "tap_or_untap", "mill", "shield", "shield_gain", "kw_choice",
	"plow", "boon", "boon_counters", "link_sac", "recolor_text", "hand_to_top", "arrange_top", "look_hand", "return_self",
	"sac_pick", "necro", "consult", "pox_life", "marton", "fight1", "tap_all_lands", "counter_id",
	# staples round
	"wheel", "winds", "coerce", "impulse", "exile_gy", "bounce_owned", "balance", "set_color", "text_swap", "whelp",
	"wind_up", "berserk", "extra_combat", "earthbind", "add_mana_sac", "kw_until", "puzzle", "return_self_hand",
	"animate_self",
	# Ice Age / Mirage commons
	"no_regen", "color_until", "tinker"]
const STATICS = ["anthem", "aura_pump", "aura_pacify", "aura_cant_attack", "aura_cant_block", "aura_no_untap",
	"cant_block", "unblockable", "no_untap", "cant_attack", "cond", "no_untap_kw", "cant_be_blocked_by", "cant_block_power",
	"attack_needs_land", "sac_no_land", "must_attack", "no_untap_counter", "aura_prevent_chosen", "max_hand", "pt_count",
	"walk_off", "no_aura_target", "attack_unless_no_big", "life_floor", "pump_per_aura", "pump_if_opp_color",
	"control_enchanted", "bound", "skip_draw", "discard_exile", "aura_extra_mana", "aura_lure",
	# staples round
	"no_untap_filter", "untap_limit", "skip_untap", "block_only", "aura_block_only", "aura_attack_defender",
	"aura_no_combat_dmg", "pt_special", "aura_wolf", "cost_tax", "any_lands", "no_max_hand", "leng",
	"land_type_all", "land_type_enchanted", "animate_all", "animate_enchanted", "mana_flare", "nop",
	# Ice Age / Mirage commons
	"max_one_blocker", "cant_block_color", "aura_attack_alone", "aura_color"]
const EVENTS = ["enters", "dies", "leaves", "your_upkeep", "each_upkeep", "opp_upkeep", "enchanted_upkeep",
	"your_draw", "your_end", "each_end", "attacks_or_blocks", "attacks", "blocks", "becomes_blocked",
	"blocks_or_blocked", "block_pair", "unblocked", "combat_damage_player", "dmg_player", "dmg_any", "cast",
	"chosen_upkeep", "targeted", "blocks_flyer",
	# staples round
	"each_draw", "tapped", "enchanted_tapped", "land_tapped", "land_mana", "dealt_damage", "enchanted_dmg",
	"enchanted_dies", "end_combat", "damaged_dies", "creature_dies", "land_dies", "land_enters", "opp_draws",
	"extra_land", "you_dealt",
	# Ice Age / Mirage commons
	"enchanted_dealt"]
# statics that change what other permanents are (land types, animation): tracked in s.fx so the
# common lookups (type_line, power) only look for them while one is on the battlefield
const FX_LAND = ["land_type_all", "land_type_enchanted"]
const FX_ANIM = ["animate_all", "animate_enchanted"]
const BASIC_TYPES = ["Plains", "Island", "Swamp", "Mountain", "Forest"]
const _NO_ABILITIES = {"keywords": [], "abilities": [], "spell": [], "statics": [], "modes": [], "complete": true, "unparsed": [], "etb_tapped": false, "etb_counters": 0}
const DELAYS = ["next_upkeep", "end_combat", "next_end"]
const COLOR_WORDS = ["white", "blue", "black", "red", "green"]
const COLOR_NAME = {"W": "white", "U": "blue", "B": "black", "R": "red", "G": "green"}

var cards = {}          # card name -> card data
var _no_prevent = false # Lava Burst: damage to creatures can't be prevented
var s = {}              # the whole game state
var rng = RandomNumberGenerator.new()
static var _parsed = {}


# ================================================================ setup
static func load_cards(path: String) -> Dictionary:
	var db = {}
	for c in JSON.parse_string(FileAccess.get_file_as_string(path)):
		db[c.name] = c
	return db


# "" when the engine can play everything the parser understood on this card, else what's missing.
static func support_problem(r: Dictionary) -> String:
	for st in r.statics:
		if not (st.kind in STATICS):
			return "static " + st.kind
	for ab in r.abilities:
		if ab.kind == "triggered" and not (ab.event in EVENTS):
			return "trigger " + ab.event
		var w = _effects_problem(ab.effects)
		if w != "":
			return w
	var w2 = _effects_problem(r.spell)
	if w2 != "":
		return w2
	for md in r.modes:
		var w3 = _effects_problem(md)
		if w3 != "":
			return w3
	return ""


static func _effects_problem(effects: Array) -> String:
	for e in effects:
		if not (e.op in OPS):
			return "effect " + e.op
		if e.op == "delayed" and not (e.when in DELAYS):
			return "delay " + e.when
		for key in ["then", "else", "effects"]:
			if e.has(key):
				if not (e.op == "may_pay" and key == "then") and not target_specs(e[key]).is_empty():
					return "a target inside a payment"
				var w = _effects_problem(e[key])
				if w != "":
					return w
	return ""


# decks: [[card names], [card names]]
func setup(db: Dictionary, decks: Array, names: Array, seed: int, first: int = 0) -> void:
	cards = db
	rng.seed = seed
	s = {"turn": 1, "active": first, "first": first, "step": "untap", "priority": first, "passes": 0,
		"players": [], "objects": {}, "stack": [], "combat": {}, "next_id": 1, "log": [],
		"over": false, "winner": -1, "question": null, "trig_queue": [], "delayed": [], "seed": seed,
		"rng_state": 0, "moves": [], "tokens": {}, "fog_turn": -1, "shields": []}
	for i in 2:
		s.players.append({"name": names[i], "life": 20, "poison": 0, "pool": Mana.empty_pool(),
			"library": [], "hand": [], "battlefield": [], "graveyard": [], "exile": [],
			"lands_played": 0, "lost": false, "drew_empty": false, "phased": []})
		var anted = 0
		for n in decks[i]:
			assert(cards.has(n), "unknown card " + n)
			if parsed(n).get("ante", false):
				anted += 1
				continue
			var id = _new_object(n, i)
			s.players[i].library.append(id)
		_shuffle(s.players[i].library)
		if anted > 0:
			_log("%s removes %d ante card%s (not playing for ante)." % [names[i], anted, "" if anted == 1 else "s"])
	for i in 2:
		draw(i, 7)
	_log("%s goes first." % names[first])
	_enter_step("untap")


func _new_object(card_name: String, owner: int) -> String:
	var id = "o%d" % s.next_id
	s.next_id += 1
	s.objects[id] = {"id": id, "card": card_name, "owner": owner, "ctl": owner, "zone": "library",
		"tapped": false, "sick": false, "dmg": 0, "ctr": {}, "temp": {"p": 0, "t": 0, "kw": []},
		"regen": 0, "prevent": 0, "attached": "", "dt": false, "uses": {}, "x": 0}
	return id


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j = rng.randi_range(0, i)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t
	s.rng_state = rng.state


# A separate copy to try things on (the AI's look-ahead). Shares the card data and the parse cache;
# the log and move list are left behind (they only grow, and nothing in a trial needs them).
func clone():
	var g2 = get_script().new()
	g2.cards = cards
	var log_keep = s.log
	var moves_keep = s.moves
	s.log = []
	s.moves = []
	g2.s = s.duplicate(true)
	s.log = log_keep
	s.moves = moves_keep
	g2.rng.seed = rng.seed
	g2.rng.state = rng.state
	return g2


func snapshot() -> String:
	return JSON.stringify(s)


func restore(json: String) -> void:
	s = _ints(JSON.parse_string(json))
	rng.seed = int(s.seed)
	rng.state = int(s.rng_state)


# JSON brings every number back as a float; whole numbers go back to ints.
static func _ints(v):
	if v is float and v == floorf(v):
		return int(v)
	if v is Array:
		return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out = {}
		for k in v:
			out[k] = _ints(v[k])
		return out
	return v


# ================================================================ lookups
func obj(id: String) -> Dictionary:
	return s.objects[id]


func card_of(id: String) -> Dictionary:
	return _card_data(s.objects[id].card)


func _card_data(name: String) -> Dictionary:
	if cards.has(name):
		return cards[name]
	return s.tokens[name]


func abil_of(id: String) -> Dictionary:
	var o: Dictionary = s.objects[id]
	if int(s.get("fx_land", 0)) > 0 and o.zone == "battlefield" and _land_type_override(id) != "":
		return _NO_ABILITIES       # Blood Moon, Evil Presence …: a land with a new basic type loses its other abilities
	if o.has("swap"):
		return _parsed_swapped(o.card, o.swap)
	return parsed(o.card)


# A card whose text had one word replaced by another (Sleight of Mind, Magical Hack, Balduvian Shaman);
# Balduvian Shaman's change also gives it cumulative upkeep {1}.
func _parsed_swapped(card_name: String, sw: Dictionary) -> Dictionary:
	var cu: bool = sw.get("cu", true)
	var key = "%s|%s>%s|%s" % [card_name, sw.from, sw.to, cu]
	if not _parsed.has(key):
		var c: Dictionary = _card_data(card_name).duplicate()
		var t = String(c.text)
		t = t.replace(sw.from, sw.to).replace(String(sw.from).capitalize(), String(sw.to).capitalize())
		c.text = ("Cumulative upkeep {1}\n" + t) if cu else t
		_parsed[key] = Parser.parse(c)
	return _parsed[key]


# The basic land type a land has been given (Blood Moon, Conversion, Evil Presence, Phantasmal Terrain), or "".
func _land_type_override(id: String) -> String:
	var o: Dictionary = s.objects[id]
	var base: String = String(_card_data(o.card).type)
	if not base.contains("Land"):
		return ""
	var cur = ""
	for t in BASIC_TYPES:
		if base.contains(t):
			cur = t
	var out = ""
	for src in battlefield():
		for st in parsed(s.objects[src].card).statics:
			if st.kind == "land_type_all":
				var hit = false
				if st.get("nonbasic", false):
					hit = not base.contains("Basic")
				elif st.has("from"):
					hit = cur == st.from
				if hit:
					cur = st.to
					out = cur
	for src in battlefield():
		if s.objects[src].attached == id:
			for st in parsed(s.objects[src].card).statics:
				if st.kind == "land_type_enchanted":
					var to = String(st.get("to", s.objects[src].get("chosen_land", "")))
					if to != "":
						out = to
	return out


# A creature made out of a non-creature (Mishra's Factory, Living Lands, Animate Artifact): {p, t, sub, extra, color} or {}.
func _anim(id: String) -> Dictionary:
	var o: Dictionary = s.objects[id]
	if o.temp.has("anim"):
		return o.temp.anim
	if int(s.get("fx_anim", 0)) == 0 or o.zone != "battlefield":
		return {}
	var base: String = String(_card_data(o.card).type)
	for src in battlefield():
		for st in parsed(s.objects[src].card).statics:
			if st.kind == "animate_all" and base.contains(String(st.subtype)):
				return {"p": st.p, "t": st.t, "color": st.get("color", "")}
			if st.kind == "animate_enchanted" and s.objects[src].attached == id and not base.contains("Creature"):
				var mv = int(_card_data(o.card).get("mv", 0))
				return {"p": mv, "t": mv}
	return {}


# Recount the battlefield's land-type and animation effects (called when something enters or leaves it).
func _recount_fx() -> void:
	var nl = 0
	var na = 0
	var nf = 0
	var watch = {}      # trigger events something on the battlefield listens for
	for src in battlefield():
		var o = s.objects[src]
		var pr = parsed(o.card)
		for st in pr.statics:
			if st.kind in FX_LAND:
				nl += 1
			elif st.kind in FX_ANIM:
				na += 1
			elif st.kind == "mana_flare":
				nf += 1
		for ab in pr.abilities:
			if ab.kind == "triggered":
				watch[ab.event] = true
		if o.has("swap"):
			for ab in abil_of(src).abilities:
				if ab.kind == "triggered":
					watch[ab.event] = true
	s["fx_land"] = nl
	s["fx_anim"] = na
	s["fx_flare"] = nf
	s["watch"] = watch


func _watched(event: String) -> bool:
	return s.get("watch", {}).has(event)


func parsed(card_name: String) -> Dictionary:
	if not _parsed.has(card_name):
		_parsed[card_name] = Parser.parse(_card_data(card_name))
	return _parsed[card_name]


func cname(id: String) -> String:
	return s.objects[id].card


func opp(p: int) -> int:
	return 1 - p


func type_line(id: String) -> String:
	var t = String(card_of(id).type)
	var o: Dictionary = s.objects[id]
	if int(s.get("fx_land", 0)) > 0 and o.zone == "battlefield":
		var lt = _land_type_override(id)
		if lt != "":
			var sup = []
			for w in ["Legendary", "Basic", "Snow"]:
				if t.contains(w):
					sup.append(w)
			t = " ".join(sup + ["Land — " + lt]).strip_edges()
	if o.temp.has("anim") or int(s.get("fx_anim", 0)) > 0:
		var an = _anim(id)
		if not an.is_empty() and not t.contains("Creature"):
			var head = t.get_slice(" — ", 0)
			var subs = t.get_slice(" — ", 1) if t.contains(" — ") else ""
			if an.get("artifact", false) and not head.contains("Artifact"):
				head = "Artifact " + head
			head += " Creature"
			if String(an.get("sub", "")) != "":
				subs = (subs + " " + String(an.sub)).strip_edges()
			t = head + (" — " + subs if subs != "" else "")
	return t


func is_type(id: String, t: String) -> bool:
	return type_line(id).to_lower().contains(t.to_lower())


func is_creature(id: String) -> bool:
	return obj(id).zone == "battlefield" and is_type(id, "Creature")


func is_land_card(name: String) -> bool:
	return String(_card_data(name).type).contains("Land")


func colors(id: String) -> Array:
	var o: Dictionary = s.objects[id]
	if o.temp.has("color"):
		return o.temp.color          # Raging Spirit: colorless until end of turn
	if o.has("color_set"):
		return o.color_set           # the Laces
	if o.zone == "battlefield" and _aura_has(id, "aura_color"):
		for au in battlefield():
			if obj(au).attached == id:
				for st in abil_of(au).statics:
					if st.kind == "aura_color":
						return [st.color]  # Grave Servitude: is black
	if int(s.get("fx_anim", 0)) > 0:
		var an = _anim(id)
		if String(an.get("color", "")) != "":
			return [an.color]          # Kormus Bell: black swamps
	return card_of(id).colors


func battlefield() -> Array:
	return s.players[0].battlefield + s.players[1].battlefield


func _int(v) -> int:
	var t = String(v)
	return int(t) if t.is_valid_int() else 0


func power(id: String) -> int:
	var o = obj(id)
	var c = card_of(id)
	var base: int = _int(c.power)
	if o.temp.has("anim") or int(s.get("fx_anim", 0)) > 0:
		var an = _anim(id)
		if not an.is_empty() and not String(c.type).contains("Creature"):
			base = int(an.p)
	var p: int = base + _counter_pt(o).x + int(o.temp.p)
	return p + _static_pt(id).x


func toughness(id: String) -> int:
	var o = obj(id)
	var c = card_of(id)
	var base: int = _int(c.toughness)
	if o.temp.has("anim") or int(s.get("fx_anim", 0)) > 0:
		var an = _anim(id)
		if not an.is_empty() and not String(c.type).contains("Creature"):
			base = int(an.t)
	var t: int = base + _counter_pt(o).y + int(o.temp.t)
	return t + _static_pt(id).y


# What +1/+1, -1/-1, +1/+0, +0/+1, -0/-1 … counters add up to.
func _counter_pt(o: Dictionary) -> Vector2i:
	var v = Vector2i.ZERO
	for k in o.ctr:
		var ks = String(k)
		if ks.contains("/") and (ks.begins_with("+") or ks.begins_with("-")):
			var a = ks.get_slice("/", 0)
			var b = ks.get_slice("/", 1)
			if a.substr(1).is_valid_int() and b.substr(1).is_valid_int():
				var n = int(o.ctr[k])
				v += Vector2i(int(a) * n, int(b) * n)
	return v


# anthems and auras on the battlefield
func _static_pt(id: String) -> Vector2i:
	var v = Vector2i.ZERO
	var o = obj(id)
	for src in battlefield():
		for st in abil_of(src).statics:
			if st.kind == "anthem":
				if _anthem_applies(st, src, id):
					v += Vector2i(st.p, st.t)
			elif st.kind == "cond" and (st.p != 0 or st.t != 0) and _cond_target(st, src) == id and _cond_holds(st.cond, src, id):
				v += Vector2i(st.p, st.t)
			elif st.kind == "aura_pump" and obj(src).attached == id:
				v += Vector2i(st.p, st.t)
			elif st.kind == "pump_per_aura" and src == id:
				for au in battlefield():
					if obj(au).attached == id:
						v += Vector2i(st.p, st.t)
			elif st.kind == "pump_if_opp_color" and src == id:
				for x in s.players[opp(o.ctl)].battlefield:
					if st.color in colors(x):
						v += Vector2i(st.p, st.t)
						break
			elif st.kind == "pt_special" and src == id:
				var n2 = 0
				if st.what == "hand":
					n2 = s.players[o.ctl].hand.size()
				elif st.what == "gy_creatures":
					for q in 2:
						for x in s.players[q].graveyard:
							if is_type(x, "Creature"):
								n2 += 1
				v += Vector2i(n2, n2 + int(st.get("t_plus", 0)))
			elif st.kind == "aura_wolf" and obj(src).attached == id:
				var nf = 0
				for x in s.players[obj(src).ctl].battlefield:
					if type_line(x).contains("Forest"):
						nf += 1
				v += Vector2i(nf / 2, (nf + 1) / 2)
			elif st.kind == "pt_count" and src == id:
				var n = int(st.base)
				var pool: Array
				match String(st.get("who", "chosen")):
					"chosen": pool = s.players[int(o.get("chosen_player", opp(o.ctl)))].battlefield
					"you": pool = s.players[o.ctl].battlefield
					_: pool = battlefield()
				for x in pool:
					if st.get("other", false) and x == id:
						continue
					if matches(x, st.filter, obj(x).ctl, id):
						n += 1
				v += Vector2i(n if st.get("p", true) else 0, n if st.get("t", true) else 0)
	return v


var _kw_depth = 0     # keywords() can ask matches(), which can ask keywords() (a "creatures with flying" filter)


func keywords(id: String) -> Array:
	var out: Array = abil_of(id).keywords.duplicate()
	out.append_array(obj(id).temp.kw)
	_kw_depth += 1
	var outer = _kw_depth == 1      # lords and "as long as" grants only at the outer level (no loops)
	var earth = false               # Earthbind: "enchanted creature loses flying"
	for src in battlefield():
		if s.objects[src].attached == id and s.objects[src].get("earthbind", false):
			earth = true
		for st in abil_of(src).statics:
			if outer and st.kind == "anthem" and not st.get("kw", []).is_empty() and _anthem_applies(st, src, id):
				out.append_array(st.kw)
			elif outer and st.kind == "cond" and not st.kw.is_empty() and _cond_target(st, src) == id and _cond_holds(st.cond, src, id):
				out.append_array(st.kw)
			elif st.kind == "aura_pump" and obj(src).attached == id:
				for k in st.kw:
					if k == "protection from chosen":
						var cc = String(obj(src).get("chosen_color", ""))
						if cc != "":
							out.append("protection from " + COLOR_NAME[cc])
					else:
						out.append(k)
	_kw_depth -= 1
	for k in obj(id).get("kw_until", {}):       # Erhnam Djinn: "until your next upkeep"
		if s.turn < int(obj(id).kw_until[k]):
			out.append(k)
	var lose: Array = obj(id).temp.get("lose", []).duplicate()
	if earth:
		lose.append("flying")
	for k in lose:
		while k in out:
			out.erase(k)
	return out


func _anthem_applies(st: Dictionary, src: String, id: String) -> bool:
	if not is_creature(id) and not st.has("filter"):
		return false
	var o = obj(id)
	if st.who == "you" and obj(src).ctl != o.ctl:
		return false
	if st.who == "opp" and obj(src).ctl == o.ctl:
		return false
	if st.get("attacking", false) and (s.combat.is_empty() or not (id in s.combat.attackers)):
		return false
	if st.get("others", false) and src == id:
		return false
	if st.has("color") and not (st.color in colors(id)):
		return false
	if st.has("filter"):
		var f: Dictionary = st.filter.duplicate()
		f.erase("controller")
		if not matches(id, f, o.ctl, src):
			return false
	return true


# The object a conditional static is about: the card itself, or what it enchants.
func _cond_target(st: Dictionary, src: String) -> String:
	return src if st.who == "self" else String(obj(src).attached)


func _cond_holds(cond: Array, src: String, id: String) -> bool:
	var me: int = obj(src).ctl
	for c in cond:
		if c.has("state"):
			match String(c.state):
				"attacking": if s.combat.is_empty() or not (id in s.combat.attackers): return false
				"blocking": if s.combat.is_empty() or not s.combat.blocks.has(id): return false
				"tapped": if not obj(id).tapped: return false
				"untapped": if obj(id).tapped: return false
		else:
			var who: int = me if c.who == "you" else opp(me)
			if c.who == "defending":
				if s.combat.is_empty():
					return false
				who = opp(s.active)
			var found = false
			for x in s.players[who].battlefield:
				if matches(x, c.controls, who, src):
					found = true
					break
			if found == bool(c.get("none", false)):
				return false
	return true


func has_kw(id: String, k: String) -> bool:
	return k in keywords(id)


func _has_static(id: String, kind: String) -> bool:
	for st in abil_of(id).statics:
		if st.kind == kind:
			return true
	return false


func _aura_has(id: String, kind: String) -> bool:
	for src in battlefield():
		if obj(src).attached == id:
			for st in abil_of(src).statics:
				if st.kind == kind:
					return true
	return false


func _log(msg: String) -> void:
	s.log.append(msg)


# ================================================================ zones
func move(id: String, to: String, to_player: int = -1, top: bool = true) -> void:
	var o = obj(id)
	var from: String = o.zone
	if from == "stack":
		for i in range(s.stack.size() - 1, -1, -1):
			if s.stack[i].kind == "spell" and s.stack[i].id == id:
				s.stack.remove_at(i)
	elif from != "token" and from != "gone":
		var list: Array = s.players[o.ctl if from == "battlefield" else o.owner][from]
		list.erase(id)
	var was_creature = from == "battlefield" and is_type(id, "Creature")
	var was_land = from == "battlefield" and is_type(id, "Land")
	var was_attached: String = o.attached
	var was_bound = from == "battlefield" and to != "battlefield" and _has_static(id, "bound")
	var ctl_before: int = o.ctl
	var last_t: int = toughness(id) if was_creature else 0
	var hit_by: Dictionary = o.get("hit_by", {})
	if from == "battlefield" and to == "graveyard" and int(o.get("exile_turn", -1)) == s.turn and was_creature:
		to = "exile"                # Disintegrate: "if it would die this turn, exile it instead"
		_log("%s is exiled instead." % cname(id))
	if to != "battlefield":
		o.erase("color_set")
	if from == "battlefield" and to != "battlefield":
		o.erase("swap")
		o.erase("face_down")
		o.erase("hit_by")
		o.erase("kw_until")
		o.erase("earthbind")
		o.erase("exile_turn")
		if o.has("orig"):           # a Clone is a Clone again once it leaves
			o.card = o.orig
			o.erase("orig")
		o.tapped = false
		o.dmg = 0
		o.ctr = {}
		o.temp = {"p": 0, "t": 0, "kw": []}
		o.regen = 0
		o.prevent = 0
		o.attached = ""
		o.ctl = o.owner
		_remove_from_combat(id)
	var p: int = to_player if to_player >= 0 else (o.ctl if to == "battlefield" else o.owner)
	o.zone = to
	if to == "battlefield":
		o.ctl = p
		o.sick = true
		var ab = abil_of(id)
		o.tapped = ab.etb_tapped
		o.erase("chosen_color")
		o.erase("chosen_player")
		o["ctl_turn"] = s.turn
		if ab.get("choose", "") == "opponent":
			o["chosen_player"] = opp(p)      # two players: the opponent is the only choice
		elif ab.get("choose", "") == "color":
			if s.question == null:
				s.question = {"kind": "choose", "p": p, "id": id, "options": ["W", "U", "B", "R", "G"], "why": "%s: choose a colour" % cname(id)}
			else:
				o["chosen_color"] = "W"
		elif ab.get("choose", "") == "land_type":
			if s.question == null:
				s.question = {"kind": "choose", "p": p, "id": id, "options": BASIC_TYPES.duplicate(), "set": "land_type", "why": "%s: choose a basic land type" % cname(id)}
			else:
				o["chosen_land"] = "Swamp"
		if int(ab.etb_counters) > 0:
			o.ctr[ab.get("etb_counter_kind", "+1/+1")] = int(ab.etb_counters)
	if to == "stack":
		return
	var dest: Array = s.players[p][to]
	if to == "library" and not top:
		dest.append(id)
	elif to == "library":
		dest.insert(0, id)
	else:
		dest.append(id)
	if (from == "battlefield") != (to == "battlefield"):
		_recount_fx()
	if to == "battlefield":
		_trigger_self(id, "enters")
		if is_type(id, "Land"):
			_fire_all("land_enters", {"that_player": p})
	if from == "battlefield" and to != "battlefield":
		_trigger_self(id, "leaves")
		if to == "graveyard" and was_land:
			_fire_all("land_dies", {"that_player": ctl_before})
		if to == "graveyard" and was_creature:
			_trigger_self(id, "dies")
			var died: Dictionary = s.get("died", {})
			died[str(s.turn)] = int(died.get(str(s.turn), 0)) + 1
			s["died"] = died
			_fire_all("creature_dies", {"that": id})
			# Sengir Vampire: "whenever a creature dealt damage by self this turn dies"
			for src in hit_by:
				if int(hit_by[src]) == s.turn and s.objects.has(src) and obj(src).zone == "battlefield" and src != id:
					_trigger_self(src, "damaged_dies")
			# Creature Bond: the aura is still on the battlefield as its creature dies
			for au in (battlefield() if _watched("enchanted_dies") else []):
				if obj(au).attached == id:
					_trigger_self(au, "enchanted_dies", {"that_player": ctl_before, "amount": last_t})
		if o.get("token", false):
			dest.erase(id)       # a token that leaves the battlefield ceases to exist
			o.zone = "gone"
		# Kjeldoran Guard: "when that creature leaves the battlefield this turn, sacrifice self"
		for ln in s.get("links", []).duplicate():
			if ln.watch == id and int(ln.turn) == s.turn and s.objects.has(ln.sac) and obj(ln.sac).zone == "battlefield":
				s.links.erase(ln)
				_log("%s is sacrificed (%s left the battlefield)." % [cname(ln.sac), cname(id)])
				move(ln.sac, "graveyard")
		# Dance of the Dead: when it leaves, the creature it brought back is sacrificed
		if was_bound and was_attached != "" and s.objects.has(was_attached) and obj(was_attached).zone == "battlefield":
			_log("%s is sacrificed (%s left the battlefield)." % [cname(was_attached), cname(id)])
			move(was_attached, "graveyard")


func _remove_from_combat(id: String) -> void:
	var c: Dictionary = s.combat
	if c.is_empty():
		return
	c.attackers.erase(id)
	if c.get("blocks", {}).has(id):
		if not c.has("left_blocks"):
			c["left_blocks"] = {}
		c.left_blocks[id] = c.blocks[id]
	c.blocks.erase(id)
	c.get("band_of", {}).erase(id)


func draw(p: int, n: int) -> void:
	for i in n:
		var lib: Array = s.players[p].library
		if lib.is_empty():
			s.players[p].drew_empty = true
			return
		move(lib[0], "hand", p)
		_fire_all("opp_draws", {"that_player": p}, "", p)


# ================================================================ mana
# What an untapped permanent can tap for (one mana): basic land types and "{T}: Add …" abilities.
func mana_options(id: String) -> Array:
	var o = obj(id)
	if o.tapped or o.zone != "battlefield":
		return []
	if is_creature(id) and o.sick and not has_kw(id, "haste"):
		return []
	var out = []
	for t in LAND_COLORS:
		if type_line(id).contains(t):
			out.append(LAND_COLORS[t])
	for ab in abil_of(id).abilities:
		if ab.kind == "activated" and ab.mana and ab.cost.tap and ab.cost.mana == "" and not ab.cost.sac_self and ab.cost.life == 0 and not ab.cost.has("sac") and not ab.cost.has("remove") and not ab.cost.has("discard"):
			var allowed = _opp_land_colors(o.ctl) if ab.effects[0].get("restrict", "") == "opp_lands" else []
			for opt in ab.effects[0].options:
				var same = opt.size() > 1 and opt.count(opt[0]) == opt.size()
				var col = String(opt[0]) if opt.size() == 1 or (same and ab.effects[0].options.size() == 1) else ""
				if col == "chosen":
					col = String(o.get("chosen_color", ""))
				if ab.effects[0].get("restrict", "") == "opp_lands" and not (col in allowed):
					continue
				if col != "" and not (col in out):
					out.append(col)
	return out


# Fellwar Stone: the colours a land an opponent controls could produce (tapped or not).
func _opp_land_colors(p: int) -> Array:
	var out = []
	for id in s.players[opp(p)].battlefield:
		if not is_type(id, "Land"):
			continue
		for t in LAND_COLORS:
			if type_line(id).contains(t) and not (LAND_COLORS[t] in out):
				out.append(LAND_COLORS[t])
		for ab in abil_of(id).abilities:
			if ab.kind == "activated" and ab.mana and ab.effects[0].get("restrict", "") == "":
				for opt in ab.effects[0].options:
					for col in opt:
						if String(col) in ["W", "U", "B", "R", "G", "C"] and not (col in out):
							out.append(col)
	return out


func mana_sources(p: int, avoid: String = "") -> Array:
	var out = []
	var ctx = _mana_ctx(battlefield())
	for id in s.players[p].battlefield:
		if id == avoid:
			continue
		var opts = mana_options(id)
		if not opts.is_empty():
			out.append({"id": id, "opts": opts, "extra": extra_mana(id, opts[0] if opts.size() == 1 else "", ctx), "pain": _painful(id, ctx)})
	return out


# One look over the battlefield for what mana payments need to know: auras by what they enchant, Mana Flares.
func _mana_ctx(bf: Array) -> Dictionary:
	var on = {}
	for x in bf:
		var o = s.objects[x]
		if o.attached != "":
			if not on.has(o.attached):
				on[o.attached] = []
			on[o.attached].append(x)
	return {"on": on, "flares": int(s.get("fx_flare", 0))}


# A source that hurts to tap (City of Brass, a land with Psychic Venom): payments use it last.
func _painful(id: String, ctx: Dictionary = {}) -> bool:
	for ab in abil_of(id).abilities:
		if ab.kind == "triggered" and ab.event == "tapped":
			return true
	if not ctx.has("on"):
		ctx = _mana_ctx(battlefield())
	for au in ctx.on.get(id, []):
		for ab in abil_of(au).abilities:
			if ab.kind == "triggered" and ab.event == "enchanted_tapped":
				return true
	return false


# Mana added on top whenever this permanent is tapped for mana: Wild Growth on a land, Mana Flare
# (one more of the colour it made: col), and the Urza lands once all three are together.
func extra_mana(id: String, col: String = "", ctx: Dictionary = {}) -> Array:
	var out = []
	if not ctx.has("on"):
		ctx = _mana_ctx(battlefield())
	for au in ctx.on.get(id, []):
		for st in abil_of(au).statics:
			if st.kind == "aura_extra_mana":
				out.append(st.color)
	for ab in abil_of(id).abilities:
		if ab.kind == "activated" and ab.mana and ab.effects[0].has("tron") and _tron(obj(id).ctl):
			for k in int(ab.effects[0].tron):
				out.append("C")
		# "{T}: Add {C}{C}{C}" (Mana Vault, Sol Ring): the first is the source's mana, the rest come along
		if ab.kind == "activated" and ab.mana and ab.cost.tap and ab.effects[0].options.size() == 1 and ab.effects[0].options[0].size() > 1:
			var opt0: Array = ab.effects[0].options[0]
			if opt0.count(opt0[0]) == opt0.size():
				for k in opt0.size() - 1:
					out.append(String(opt0[0]))
	if col != "" and int(ctx.flares) > 0 and is_type(id, "Land"):
		for k in int(ctx.flares):
			out.append(col)
	return out


# Urza's Mine, Power-Plant and Tower all under one player's control.
func _tron(p: int) -> bool:
	var need = {"Urza's Mine": false, "Urza's Power-Plant": false, "Urza's Tower": false}
	for id in s.players[p].battlefield:
		var tl = type_line(id)
		for k in need:
			if tl.contains(k):
				need[k] = true
	return need.values().all(func(v): return v)


# Tap a permanent, telling whatever watches for it (City of Brass, Psychic Venom, Lifetap, Manabarbs).
func tap_obj(id: String, for_mana: bool = false) -> void:
	var o = obj(id)
	if o.tapped:
		return
	o.tapped = true
	var w: Dictionary = s.get("watch", {})
	if w.is_empty():
		return
	var ctl: int = o.ctl
	if w.has("tapped"):
		_trigger_self(id, "tapped")
	if w.has("enchanted_tapped"):
		for au in battlefield():
			if obj(au).attached == id:
				_trigger_self(au, "enchanted_tapped", {"that_player": ctl})
	if (w.has("land_tapped") or w.has("land_mana")) and is_type(id, "Land"):
		_fire_all("land_tapped", {"that_player": ctl}, id)
		if for_mana:
			_fire_all("land_mana", {"that_player": ctl})


# A payment plan: which sources to tap for which colour, or null if it can't be paid.
func plan_payment(p: int, cost: String, x: int = 0, avoid: String = ""):
	var c = Mana.parse(cost)
	if c.other > 0:
		return null
	var need = Mana.needs(c, x)
	var pool: Dictionary = s.players[p].pool.duplicate()
	var colored: Array = []
	for col in need.colored:
		if pool[col] > 0:
			pool[col] -= 1
		else:
			colored.append(col)
	var generic: int = need.generic
	for col in pool:
		var use: int = min(pool[col], generic)
		generic -= use
	var srcs = mana_sources(p, avoid)
	srcs.sort_custom(func(a, b): return a.opts.size() - a.extra.size() + int(a.pain) * 10 < b.opts.size() - b.extra.size() + int(b.pain) * 10)
	var used = {}
	var plan = []
	var bonus = []      # mana that comes along with a source already tapped (Wild Growth)
	for col in colored:
		if col in bonus:
			bonus.erase(col)
			continue
		var found = false
		for src in srcs:
			if not used.has(src.id) and col in src.opts:
				used[src.id] = true
				plan.append([src.id, col])
				bonus.append_array(src.extra)
				found = true
				break
		if not found:
			return null
	generic -= bonus.size()
	for src in srcs:
		if generic <= 0:
			break
		if not used.has(src.id):
			used[src.id] = true
			plan.append([src.id, src.opts[0]])
			generic -= 1 + src.extra.size()
	if generic > 0:
		return null
	return plan


func can_pay(p: int, cost: String, x: int = 0, avoid: String = "") -> bool:
	return plan_payment(p, cost, x, avoid) != null


func pay(p: int, cost: String, x: int = 0, avoid: String = "") -> bool:
	var plan = plan_payment(p, cost, x, avoid)
	if plan == null:
		return false
	var pool: Dictionary = s.players[p].pool
	for step in plan:
		tap_obj(step[0], true)
		pool[step[1]] += 1
		for col in extra_mana(step[0], step[1]):
			pool[col] += 1
	var need = Mana.needs(Mana.parse(cost), x)
	for col in need.colored:
		pool[col] -= 1
	var generic: int = need.generic
	for col in ["C", "G", "R", "B", "U", "W"]:
		var use: int = min(pool[col], generic)
		pool[col] -= use
		generic -= use
	return true


# ================================================================ who acts
func actor() -> int:
	if s.over:
		return -1
	if s.get("mull") != null:
		return int(s.mull.order[int(s.mull.i)])
	if s.question != null:
		return s.question.p
	if s.step == "attackers" and not s.combat.get("declared", false):
		return s.active
	if s.step == "blockers" and not s.combat.get("blocked", false):
		return opp(s.active)
	if s.step == "cleanup":
		return s.active
	return s.priority


func pending() -> String:
	if s.over:
		return "over"
	if s.get("mull") != null:
		return "mulligan"
	if s.question != null:
		return "question"
	if s.step == "attackers" and not s.combat.get("declared", false):
		return "attack"
	if s.step == "blockers" and not s.combat.get("blocked", false):
		return "block"
	if s.step == "cleanup":
		return "discard"
	return "priority"


# ================================================================ moves
func act(m: Dictionary) -> Dictionary:
	if s.over:
		return _no("The game is over.")
	var p = actor()
	var r: Dictionary
	match String(m.t):
		"pass": r = _do_pass(p)
		"land": r = _do_land(p, m)
		"cast": r = _do_cast(p, m)
		"activate": r = _do_activate(p, m)
		"attack": r = _do_attack(p, m)
		"block": r = _do_block(p, m)
		"discard": r = _do_discard(p, m)
		"answer": r = _do_answer(p, m)
		"mulligan": r = _do_mulligan(p)
		"keep": r = _do_keep(p, m)
		"mana": r = _do_mana(p, m)
		"concede":
			s.players[p].lost = true
			_log("%s concedes." % s.players[p].name)
			r = {"ok": true}
		_: r = _no("Unknown move.")
	if r.ok:
		s.moves.append(m)
		_settle()
	return r


func _no(why: String) -> Dictionary:
	return {"ok": false, "why": why}


# ================================================================ opening hands (London mulligan)
# Called right after setup when players may mulligan: the starting player decides first. Each
# mulligan shuffles the hand away and draws seven; keeping puts one card per mulligan on the bottom.
func begin_mulligans() -> void:
	s["mull"] = {"order": [s.first, opp(s.first)], "i": 0, "count": [0, 0]}


func mulligans_taken(p: int) -> int:
	return int(s.mull.count[p]) if s.get("mull") != null else 0


func _do_mulligan(p: int) -> Dictionary:
	if pending() != "mulligan":
		return _no("It's too late to mulligan.")
	if int(s.mull.count[p]) >= 6:
		return _no("No more mulligans.")
	var pl: Dictionary = s.players[p]
	for id in pl.hand.duplicate():
		move(id, "library", p)
	_shuffle(pl.library)
	draw(p, 7)
	s.mull.count[p] = int(s.mull.count[p]) + 1
	_log("%s mulligans (keeping will cost %d card%s)." % [pl.name, s.mull.count[p], "" if int(s.mull.count[p]) == 1 else "s"])
	return {"ok": true}


func _do_keep(p: int, m: Dictionary) -> Dictionary:
	if pending() != "mulligan":
		return _no("There's no opening hand to keep.")
	var n: int = int(s.mull.count[p])
	var bottom: Array = m.get("bottom", [])
	if bottom.size() != n:
		return _no("Put exactly %d card%s on the bottom of your library." % [n, "" if n == 1 else "s"])
	for id in bottom:
		if not (id in s.players[p].hand):
			return _no("That card isn't in your hand.")
	for id in bottom:
		move(id, "library", p, false)
	_log("%s keeps %d card%s." % [s.players[p].name, s.players[p].hand.size(), "" if s.players[p].hand.size() == 1 else "s"])
	s.mull.i = int(s.mull.i) + 1
	if int(s.mull.i) >= 2:
		s.mull = null
	return {"ok": true}


# ================================================================ tapping a land for mana by hand
# The mana goes to the pool and pays for the next spell or ability before anything is tapped automatically.
func _do_mana(p: int, m: Dictionary) -> Dictionary:
	if pending() != "priority" and pending() != "question":
		return _no("You can't add mana now.")
	var id: String = m.get("id", "")
	if not s.objects.has(id) or obj(id).zone != "battlefield" or obj(id).ctl != p:
		return _no("That isn't your permanent.")
	var opts = mana_options(id)
	if opts.is_empty():
		return _no("That can't be tapped for mana now.")
	var col: String = m.get("color", opts[0])
	if not (col in opts):
		return _no("It can't make that colour.")
	tap_obj(id, true)
	s.players[p].pool[col] += 1
	for c2 in extra_mana(id, col):
		s.players[p].pool[c2] += 1
	return {"ok": true}


func pool_text(p: int) -> String:
	var out = ""
	for c in ["W", "U", "B", "R", "G", "C"]:
		out += ("{%s}" % c).repeat(int(s.players[p].pool.get(c, 0)))
	return out


func _main_phase_empty_stack(p: int) -> bool:
	return s.active == p and s.step in ["main1", "main2"] and s.stack.is_empty()


func _do_pass(p: int) -> Dictionary:
	if pending() != "priority":
		return _no("You can't pass now: " + pending() + " first.")
	s.passes += 1
	if s.passes >= 2:
		s.passes = 0
		if not s.stack.is_empty():
			_resolve_top()
			s.priority = s.active
		else:
			_next_step()
	else:
		s.priority = opp(p)
	return {"ok": true}


func _do_land(p: int, m: Dictionary) -> Dictionary:
	var id: String = m.id
	if not (id in s.players[p].hand):
		return _no("That card isn't in your hand.")
	if not is_land_card(cname(id)):
		return _no("That isn't a land.")
	if not _main_phase_empty_stack(p) or pending() != "priority" or s.priority != p:
		return _no("Lands are played in your main phase, with the stack empty.")
	var fastbond = s.players[p].battlefield.any(func(x): return _has_static(x, "any_lands"))
	if s.players[p].lands_played >= 1 and not fastbond:
		return _no("You've already played a land this turn.")
	s.players[p].lands_played += 1
	move(id, "battlefield", p)
	s.passes = 0
	_log("%s plays %s." % [s.players[p].name, cname(id)])
	if s.players[p].lands_played > 1:
		for x in s.players[p].battlefield:
			_trigger_self(x, "extra_land")
	return {"ok": true}


func is_fast(id: String) -> bool:
	return is_type(id, "Instant") or has_kw(id, "flash")


func cast_problem(p: int, id: String, m: Dictionary) -> String:
	if not (id in s.players[p].hand):
		return "That card isn't in your hand."
	if is_land_card(cname(id)):
		return "Lands are played, not cast."
	if pending() != "priority" or s.priority != p:
		return "You don't have priority."
	var ab = abil_of(id)
	if ab.has("cast_steps"):
		if not (s.step in ab.cast_steps):
			return "%s can be cast only in these steps: %s." % [cname(id), ", ".join(ab.cast_steps)]
	elif not is_fast(id) and not _main_phase_empty_stack(p):
		return "That can only be cast in your main phase with the stack empty."
	if ab.get("cast_when", "") == "your_turn" and s.active != p:
		return "That can be cast only during your turn."
	if ab.get("cast_when", "") == "their_turn" and s.active == p:
		return "That can be cast only during an opponent's turn."
	if ab.has("extra_cost"):
		var why_c = _extra_cost_problem(p, id, ab.extra_cost)
		if why_c != "":
			return why_c
	var specs = spell_target_specs(id, int(m.get("mode", 0)))
	var tg: Array = m.get("targets", [])
	if tg.size() < specs.size():
		return "Choose %d target%s." % [specs.size(), "" if specs.size() == 1 else "s"]
	for i in specs.size():
		if not is_legal_target(specs[i], tg[i], p, id):
			return "That target isn't legal."
		if specs[i].get("mv_x", false) and tg[i] is Dictionary and tg[i].kind == "obj" and int(card_of(tg[i].id).get("mv", 0)) != int(m.get("x", 0)):
			return "X must equal its mana value (%d)." % int(card_of(tg[i].id).get("mv", 0))
	if not ab.modes.is_empty() and (int(m.get("mode", 0)) < 0 or int(m.get("mode", 0)) >= ab.modes.size()):
		return "Choose a mode."
	if ab.get("reanimate", false) and graveyard_creatures().is_empty():
		return "There's no creature card in a graveyard."
	var cc = cast_cost(id, int(m.get("x", 0)))
	if not can_pay(p, cc[0], cc[1]):
		return "Not enough mana."
	return ""


# The mana to pay for a spell: [cost, x]. X that must be paid with black mana is written out as {B}s.
func cast_cost(id: String, x: int) -> Array:
	var c = String(card_of(id).cost) + _tax(id, "spell")
	if abil_of(id).has("x_colors") and c.contains("{X}"):
		return [c.replace("{X}", "{B}".repeat(x)), 0]
	return [c, x]


# Gloom: "white spells cost {3} more to cast", "activated abilities of white enchantments cost {3} more".
func _tax(id: String, what: String) -> String:
	var n = 0
	for src in battlefield():
		for st in abil_of(src).statics:
			if st.kind == "cost_tax" and st.what == what and st.color in colors(id):
				if what == "ability" and not is_type(id, String(st.get("type", "Permanent"))):
					continue
				n += int(st.n)
	return "{%d}" % n if n > 0 else ""


func ability_mana(id: String, ab: Dictionary) -> String:
	return String(ab.cost.mana) + _tax(id, "ability")


# The largest X this spell can be cast with now (0 if none).
func max_x(p: int, id: String) -> int:
	for x in range(12, 0, -1):
		var cc = cast_cost(id, x)
		if can_pay(p, cc[0], cc[1]):
			return x
	return 0


func graveyard_creatures() -> Array:
	var out = []
	for q in 2:
		for id in s.players[q].graveyard:
			if is_type(id, "Creature"):
				out.append(id)
	return out


func spell_target_specs(id: String, mode: int = 0) -> Array:
	var ab = abil_of(id)
	if ab.has("enchant") and ab.enchant != null:
		return [{"target": true, "kind": "object", "filter": ab.enchant}]
	var effects: Array = ab.modes[mode] if not ab.modes.is_empty() else ab.spell
	return target_specs(effects)


func _do_cast(p: int, m: Dictionary) -> Dictionary:
	var id: String = m.id
	var why = cast_problem(p, id, m)
	if why != "":
		return _no(why)
	var ab = abil_of(id)
	# additional costs that need a choice ask first; nothing is paid until the choice is made
	if ab.has("extra_cost"):
		var ask = _cost_choice(p, id, ab.extra_cost, m, "cast")
		if ask:
			return {"ok": true}
	var x = int(m.get("x", 0))
	var fast_sac = ab.get("flash_sac", false) and not _main_phase_empty_stack(p)
	var cc = cast_cost(id, x)
	pay(p, cc[0], cc[1])
	if ab.has("extra_cost"):
		_pay_choices(p, ab.extra_cost, m)
	move(id, "stack", p)
	obj(id).x = x
	s.stack.append({"kind": "spell", "id": id, "p": p, "targets": m.get("targets", []), "x": x, "mode": int(m.get("mode", 0)), "flash_sac": fast_sac})
	s.passes = 0
	_log("%s casts %s%s." % [s.players[p].name, cname(id), _targets_text(m.get("targets", []))])
	_targeted(m.get("targets", []))
	_cast_triggers(p, id)
	return {"ok": true}


func _targeted(tg: Array) -> void:
	for t in tg:
		if t is Dictionary and t.get("kind", "") == "obj" and s.objects.has(t.id) and obj(t.id).zone == "battlefield":
			_trigger_self(t.id, "targeted")


# "whenever a player casts a red spell, …"
func _cast_triggers(caster: int, spell: String) -> void:
	for src in battlefield():
		for ab in abil_of(src).abilities:
			if ab.kind != "triggered" or ab.event != "cast":
				continue
			var ctl: int = obj(src).ctl
			if ab.caster == "opp" and caster == ctl or ab.caster == "you" and caster != ctl:
				continue
			if ab.has("color") and not (ab.color in colors(spell)):
				continue
			if ab.get("spell_type", "") == "noncreature":
				if is_type(spell, "Creature"):
					continue
			elif ab.has("spell_type") and not is_type(spell, ab.spell_type.capitalize()):
				continue
			_queue_trigger(src, ab.effects, ab.optional, "a spell was cast", -1, {"that_player": caster})


# --------------------------------------------------------------- extra costs (sacrifice, discard, life, counters)
func _sac_options(p: int, f: Dictionary, src: String) -> Array:
	var out = []
	for id in s.players[p].battlefield:
		if id != src and matches(id, f, p, src):
			out.append(id)
	return out


func _extra_cost_problem(p: int, src: String, c: Dictionary) -> String:
	if int(c.get("life", 0)) > 0 and s.players[p].life < int(c.life):
		return "Not enough life."
	if c.get("sac") != null and _sac_options(p, c.sac.filter, src).size() < int(c.sac.n):
		return "You have nothing to sacrifice for it."
	if int(c.get("discard", 0)) > 0:
		var others = s.players[p].hand.filter(func(x): return x != src)
		if others.size() < int(c.discard):
			return "You have no card to discard for it."
	if c.has("remove") and int(obj(src).ctr.get(c.remove.kind, 0)) < int(c.remove.n):
		return "It doesn't have enough %s counters." % c.remove.kind
	return ""


# If a cost needs a choice the move hasn't made yet, ask (pick question) and return true.
func _cost_choice(p: int, src: String, c: Dictionary, m: Dictionary, purpose: String) -> bool:
	var chosen: Dictionary = m.get("chosen", {})
	if c.get("sac") != null and not chosen.has("sac"):
		var opts = _sac_options(p, c.sac.filter, src)
		if opts.size() == int(c.sac.n):
			chosen["sac"] = opts
		else:
			s.question = {"kind": "pick", "p": p, "ids": opts, "n": int(c.sac.n), "min": int(c.sac.n), "best": false,
				"why": "%s: choose %d to sacrifice" % [cname(src), int(c.sac.n)], "slot": "sac", "move": m, "purpose": purpose, "cancel": true}
			return true
	if int(c.get("discard", 0)) > 0 and not chosen.has("discard"):
		var opts2 = s.players[p].hand.filter(func(x): return x != src)
		if opts2.size() == int(c.discard):
			chosen["discard"] = opts2
		else:
			s.question = {"kind": "pick", "p": p, "ids": opts2, "n": int(c.discard), "min": int(c.discard), "best": false,
				"why": "%s: choose %d to discard" % [cname(src), int(c.discard)], "slot": "discard", "move": m, "purpose": purpose, "cancel": true}
			return true
	m["chosen"] = chosen
	return false


func _pay_choices(p: int, c: Dictionary, m: Dictionary) -> void:
	var chosen: Dictionary = m.get("chosen", {})
	if int(c.get("life", 0)) > 0:
		s.players[p].life -= int(c.life)
	for id in chosen.get("sac", []):
		_log("%s sacrifices %s." % [s.players[p].name, cname(id)])
		s["last_sac_mv"] = int(card_of(id).get("mv", 0))
		move(id, "graveyard")
	for id in chosen.get("discard", []):
		_log("%s discards %s." % [s.players[p].name, cname(id)])
		discard_card(id)


func _targets_text(tg: Array) -> String:
	if tg.is_empty():
		return ""
	var names = []
	for t in tg:
		names.append(target_name(t))
	return " targeting " + " and ".join(names)


func target_name(t: Dictionary) -> String:
	if t.kind == "player":
		return s.players[int(t.p)].name
	return cname(t.id)


func ability_problem(p: int, id: String, idx: int, m: Dictionary) -> String:
	var o = obj(id)
	var abl = abil_of(id).abilities
	if idx < 0 or idx >= abl.size() or abl[idx].kind != "activated":
		return "That card has no such ability."
	var ab: Dictionary = abl[idx]
	if ab.get("zone", "") == "graveyard":
		if o.zone != "graveyard" or o.owner != p:
			return "That ability works only from your graveyard."
	elif o.zone != "battlefield" or o.ctl != p:
		return "That isn't a permanent you control."
	if ab.get("once", false) and o.uses.has("once:%d" % idx):
		return "That ability can be activated only once."
	for need in ab.get("needs", []):
		var why_n = _need_problem(p, id, String(need))
		if why_n != "":
			return why_n
	if not ab.mana and (pending() != "priority" or s.priority != p):
		return "You don't have priority."
	if ab.sorcery and not _main_phase_empty_stack(p):
		return "That ability can be activated only as a sorcery."
	if ab.cost.tap and o.tapped:
		return "It's tapped."
	if ab.cost.tap and is_creature(id) and o.sick and not has_kw(id, "haste"):
		return "It has summoning sickness."
	if _aura_has(id, "aura_pacify") and is_creature(id):
		return "Its activated abilities can't be activated."
	if ab.limit > 0 and int(o.uses.get(str(s.turn) + ":" + str(idx), 0)) >= ab.limit:
		return "That ability can be activated only once each turn."
	if ab.cost.life > 0 and s.players[p].life < ab.cost.life:
		return "Not enough life."
	var why_c = _extra_cost_problem(p, id, _ab_extra(ab))
	if why_c != "":
		return why_c
	var specs = target_specs(ab.effects)
	var tg: Array = m.get("targets", [])
	if tg.size() < specs.size():
		return "Choose a target."
	for i in specs.size():
		if not is_legal_target(specs[i], tg[i], p, id):
			return "That target isn't legal."
	if not can_pay(p, ability_mana(id, ab), int(m.get("x", 0)), id if ab.cost.tap else ""):
		return "Not enough mana."
	return ""


func _do_activate(p: int, m: Dictionary) -> Dictionary:
	var id: String = m.id
	var idx = int(m.get("ab", 0))
	var why = ability_problem(p, id, idx, m)
	if why != "":
		return _no(why)
	var ab: Dictionary = abil_of(id).abilities[idx]
	var o = obj(id)
	var x = int(m.get("x", 0))
	var extra = _ab_extra(ab)
	if _cost_choice(p, id, extra, m, "activate"):
		return {"ok": true}
	_pay_choices(p, extra, m)
	if extra.has("remove"):
		o.ctr[extra.remove.kind] = int(o.ctr.get(extra.remove.kind, 0)) - int(extra.remove.n)
	if ab.cost.has("put"):           # Wall of Roots: "put a -0/-1 counter on self"
		o.ctr[ab.cost.put] = int(o.ctr.get(ab.cost.put, 0)) + 1
	if ab.cost.tap:
		tap_obj(id, ab.mana)
	pay(p, ability_mana(id, ab), x, id)
	if ab.cost.life > 0:
		s.players[p].life -= ab.cost.life
	if ab.limit > 0:
		var key = str(s.turn) + ":" + str(idx)
		o.uses[key] = int(o.uses.get(key, 0)) + 1
	if ab.get("once", false):
		o.uses["once:%d" % idx] = 1
	var entry = {"kind": "ability", "id": id, "p": p, "effects": ab.effects, "targets": m.get("targets", []), "x": x, "choice": int(m.get("choice", 0)),
		"land_mana": ab.mana and ab.cost.tap and is_type(id, "Land"), "ab_index": idx}
	if ab.cost.sac_self:
		move(id, "graveyard")
	if ab.mana:
		_apply_effects(entry)       # mana abilities don't use the stack
		return {"ok": true}
	s.stack.append(entry)
	s.passes = 0
	_log("%s activates %s%s." % [s.players[p].name, cname(id), _targets_text(entry.targets)])
	_targeted(entry.targets)
	return {"ok": true}


# "Activate only during combat", "only if you control a snow Mountain" …
func _need_problem(p: int, id: String, need: String) -> String:
	match need:
		"combat":
			if not (s.step in ["begin_combat", "attackers", "blockers", "damage", "end_combat"]):
				return "That can be activated only during combat."
		"def_no_snow":
			for x in s.players[opp(s.active)].battlefield:
				if is_type(x, "Land") and is_type(x, "Snow"):
					return "The defending player controls a snow land."
		"snow_mountain":
			if not s.players[p].battlefield.any(func(x): return is_type(x, "Snow") and is_type(x, "Mountain")):
				return "You need a snow Mountain."
		"your_upkeep":
			if s.step != "upkeep" or s.active != p:
				return "That can be activated only during your upkeep."
		"your_turn":
			if s.active != p:
				return "That can be activated only during your turn."
		"above3":
			var gy: Array = s.players[p].graveyard
			var n = 0
			for x in gy.slice(gy.find(id) + 1):
				if is_type(x, "Creature"):
					n += 1
			if n < 3:
				return "There must be three creature cards above it in your graveyard."
	return ""


func _ab_extra(ab: Dictionary) -> Dictionary:
	var c = {"sac": ab.cost.get("sac"), "discard": int(ab.cost.get("discard", 0))}
	if ab.cost.has("remove"):
		c["remove"] = ab.cost.remove
	return c


# ================================================================ targets
# The targeted parts of an effect list, in order: each targeted effect takes the next target.
static func target_specs(effects: Array) -> Array:
	var out = []
	for e in effects:
		for key in ["to", "what", "who"]:
			if e.has(key) and e[key] is Dictionary and e[key].get("target", false):
				out.append(e[key])
		if e.op == "may_pay":
			out.append_array(target_specs(e.then))   # chosen when the trigger is put on the stack
	return out


func is_legal_target(spec: Dictionary, t, p: int, src: String) -> bool:
	if not (t is Dictionary):
		return false
	var kind: String = spec.get("kind", "")
	if t.kind == "player":
		if s.players[int(t.p)].lost:
			return false
		if kind == "any" or kind == "player":
			return true
		return kind == "opponent" and int(t.p) != p
	if not s.objects.has(t.id):
		return false
	if kind == "spell_or_perm":
		if obj(t.id).zone == "stack":
			return t.id != src and s.stack.any(func(e): return e.kind == "spell" and e.id == t.id)
		if obj(t.id).zone != "battlefield" or has_kw(t.id, "shroud") or (has_kw(t.id, "hexproof") and obj(t.id).ctl != p):
			return false
		return not protected_from(t.id, src)
	if kind == "spell":
		for e in s.stack:
			if e.kind == "spell" and e.id == t.id and t.id != src:
				var st: String = spec.get("spell_type", "")
				if spec.has("color") and not (spec.color in colors(t.id)):
					return false
				if st == "creature":
					return is_type(t.id, "Creature")
				if st == "noncreature":
					return not is_type(t.id, "Creature")
				return st == "" or is_type(t.id, st)
		return false
	var o = obj(t.id)
	if o.zone != "battlefield":
		return false
	if _has_static(t.id, "no_aura_target") and s.objects.has(src) and obj(src).zone == "stack" and type_line(src).contains("Aura"):
		return false
	if kind == "any":
		if not is_creature(t.id):
			return false
	elif kind == "object":
		if not matches(t.id, spec.filter, p, src):
			return false
	else:
		return false
	# shroud, hexproof, protection
	if has_kw(t.id, "shroud"):
		return false
	if has_kw(t.id, "hexproof") and o.ctl != p:
		return false
	return not protected_from(t.id, src)


func protected_from(id: String, src: String) -> bool:
	if src == "" or not s.objects.has(src):
		return false
	for k in keywords(id):
		if k.begins_with("protection from "):
			var w: String = k.substr(16)
			if w == "artifacts" and is_type(src, "Artifact"):
				return true
			if w == "creatures" and is_type(src, "Creature"):
				return true
			if Parser.COLOR_WORDS.has(w) and Parser.COLOR_WORDS[w] in colors(src):
				return true
	return false


# Does object id match a parsed filter (types, colours, controller, tapped …)?
func matches(id: String, f: Dictionary, p: int, src: String) -> bool:
	var tl = type_line(id).to_lower()
	var ok_type = false
	for t in f.types:
		if t == "permanent" or tl.contains(t):
			ok_type = true
	if not ok_type:
		return false
	for t in f.get("not_types", []):
		if tl.contains(t):
			return false
	var cols = colors(id)
	if not f.get("colors", []).is_empty():
		var any = false
		for c in f.colors:
			if c in cols:
				any = true
		if not any:
			return false
	for c in f.get("not_colors", []):
		if c in cols:
			return false
	var o = obj(id)
	if f.has("controller"):
		if f.controller == "you" and o.ctl != p:
			return false
		if f.controller == "opp" and o.ctl == p:
			return false
	if f.get("other", false) and id == src:
		return false
	if f.get("enchanted", false) and not battlefield().any(func(x): return obj(x).attached == id and type_line(x).contains("Aura")):
		return false
	if f.get("tapped", false) and not o.tapped:
		return false
	if f.get("untapped", false) and o.tapped:
		return false
	var att: bool = not s.combat.is_empty() and id in s.combat.attackers
	var blk: bool = not s.combat.is_empty() and s.combat.blocks.has(id)
	if f.get("attacking", false) and f.get("blocking", false):
		if not (att or blk):
			return false
	elif f.get("attacking", false) and not att:
		return false
	elif f.get("blocking", false) and not blk:
		return false
	if f.has("flying") and has_kw(id, "flying") != f.flying:
		return false
	if f.get("snow", false) and not tl.contains("snow"):
		return false
	if f.get("legendary", false) and not tl.contains("legendary"):
		return false
	if f.get("basic", false) and not tl.contains("basic"):
		return false
	if f.get("nonbasic", false) and tl.contains("basic"):
		return false
	if f.has("power_le") and power(id) > int(f.power_le):
		return false
	if f.has("pt_exact") and (power(id) != int(f.pt_exact[0]) or toughness(id) != int(f.pt_exact[1])):
		return false
	if f.has("subtype") and not tl.contains(String(f.subtype).to_lower()):
		return false
	if f.get("named_self", false) and src != "" and s.objects.has(src) and cname(id) != cname(src):
		return false
	if f.has("power_ge") and power(id) < int(f.power_ge):
		return false
	if f.get("not_attacking", false) and att:
		return false
	if f.get("blocked_by_src", false):
		# "target creature self is blocking" (self may already be sacrificed as the cost)
		var bl = s.combat.get("blocks", {}).get(src, s.combat.get("left_blocks", {}).get(src, "")) if not s.combat.is_empty() else ""
		if bl != id:
			return false
	if f.get("blocking_src", false) and not (blk and s.combat.blocks[id] == src):
		return false
	if f.get("on_creature", false):
		var host: String = o.get("attached", "")
		if host == "" or not s.objects.has(host) or not is_creature(host):
			return false
	if f.get("tough_lt_src_power", false) and src != "" and s.objects.has(src) and toughness(id) >= power(src):
		return false
	if f.get("no_cu", false):
		for ab in abil_of(id).abilities:
			for e in ab.get("effects", []):
				if String(e.get("op", "")) == "cumulative":
					return false
	return true


func legal_targets(spec: Dictionary, p: int, src: String) -> Array:
	var out = []
	for i in 2:
		var t = {"kind": "player", "p": i}
		if is_legal_target(spec, t, p, src):
			out.append(t)
	for id in battlefield():
		var t = {"kind": "obj", "id": id}
		if is_legal_target(spec, t, p, src):
			out.append(t)
	for e in s.stack:
		if e.kind == "spell":
			var t = {"kind": "obj", "id": e.id}
			if is_legal_target(spec, t, p, src):
				out.append(t)
	return out


# ================================================================ resolving
func _resolve_top() -> void:
	var e: Dictionary = s.stack.pop_back()
	if e.kind == "spell":
		var id: String = e.id
		s.stack.append(e)   # still on the stack while it resolves
		var ab = abil_of(id)
		var specs = spell_target_specs(id, int(e.get("mode", 0)))
		if not specs.is_empty() and not _any_target_legal(specs, e.targets, e.p, id):
			move(id, "graveyard")
			_log("%s is countered on resolution: its target is no longer legal." % cname(id))
			return
		if is_type(id, "Instant") or is_type(id, "Sorcery"):
			_log("%s resolves." % cname(id))
			var effects: Array = ab.modes[int(e.mode)] if not ab.modes.is_empty() else ab.spell
			_apply_effects({"kind": "spell", "id": id, "p": e.p, "effects": effects, "targets": e.targets, "x": e.x})
			if obj(id).zone == "stack":
				move(id, "graveyard")
		elif ab.get("reanimate", false):
			s.stack.pop_back()
			var opts = graveyard_creatures()
			if opts.is_empty():
				move(id, "graveyard")
				_log("%s has no creature card to bring back." % cname(id))
				return
			s.question = {"kind": "pick", "p": e.p, "ids": opts, "n": 1, "min": 1, "best": true, "slot": "dance", "spell": id,
				"purpose": "effect", "cancel": false, "why": "%s: choose a creature card in a graveyard" % cname(id),
				"untapped": ab.get("reanimate_untapped", false)}
		elif ab.has("clone") and battlefield().any(func(x): return is_type(x, String(ab.clone))):
			s.stack.pop_back()
			var copts = battlefield().filter(func(x): return is_type(x, String(ab.clone)))
			s.question = {"kind": "pick", "p": e.p, "ids": copts, "n": 1, "min": 0, "best": true, "slot": "clone", "spell": id,
				"purpose": "effect", "cancel": false, "why": "%s: choose a %s to copy (or none)" % [cname(id), String(ab.clone).to_lower()]}
		else:
			move(id, "battlefield", e.p)
			if e.get("flash_sac", false):
				obj(id)["sac_cleanup"] = true
			if ab.has("enchant") and ab.enchant != null and not e.targets.is_empty():
				obj(id).attached = e.targets[0].id
			_log("%s enters the battlefield." % cname(id))
	else:
		var specs = target_specs(e.effects)
		if not specs.is_empty() and not _any_target_legal(specs, e.targets, e.p, e.id):
			_log("%s's ability does nothing: its target is no longer legal." % cname(e.id))
			return
		_apply_effects(e)


func _any_target_legal(specs: Array, tg: Array, p: int, src: String) -> bool:
	for i in specs.size():
		if i < tg.size() and is_legal_target(specs[i], tg[i], p, src):
			return true
	return false


# Run an effect list. ctx: {id (source), p, effects, targets, x, choice}
func _apply_effects(ctx: Dictionary) -> void:
	var slot = 0
	for i in ctx.effects.size():
		var e: Dictionary = ctx.effects[i]
		var tg = null
		for key in ["to", "what", "who"]:
			if e.has(key) and e[key] is Dictionary and e[key].get("target", false):
				tg = ctx.targets[slot] if slot < ctx.targets.size() else null
				slot += 1
				if tg != null and not is_legal_target(e[key], tg, ctx.p, ctx.id):
					tg = "illegal"
		if tg is String and tg == "illegal":
			continue
		if e.op == "may_pay":
			var k = target_specs(e.then).size()
			ctx["inner_targets"] = ctx.targets.slice(slot, slot + k)
			slot += k
		_apply(e, ctx, tg)
		if s.question != null:
			var rest = ctx.duplicate()
			rest.effects = ctx.effects.slice(i + 1)
			rest.targets = ctx.targets.slice(slot)
			s.question["rest"] = rest
			return


func _amount(v, ctx: Dictionary) -> int:
	if v is Dictionary and v.has("that_much"):
		return int(ctx.get("amount", 0))
	if v is Dictionary and v.has("per_extra_blocker"):
		var nb = 0
		for b in s.combat.get("blocks", {}):
			if s.combat.blocks[b] == ctx.id:
				nb += 1
		return int(v.per_extra_blocker) * max(0, nb - 1)
	if v is Dictionary and v.has("count"):
		# "equal to the number of mountains you control" / "… swamps they control"
		var whose: int = int(ctx.get("that_player", s.active)) if v.get("who", "you") == "that_player" else int(ctx.p)
		var n = 0
		for x in s.players[whose].battlefield:
			if matches(x, v.count, whose, ctx.id):
				n += 1
		return n
	if v is Dictionary and v.has("untapped_start"):
		var who_u = int(ctx.get("that_player", s.active))
		return int(s.get("untapped_start", {}).get(str(who_u), 0))
	if v is Dictionary and v.has("died_turn"):
		return int(s.get("died", {}).get(str(s.turn), 0))
	if v is Dictionary and v.has("target_mv"):
		for t in ctx.targets:
			if t is Dictionary and t.kind == "obj" and s.objects.has(t.id):
				return int(card_of(t.id).get("mv", 0))
		return 0
	if v is Dictionary and v.has("if_snow_swamp"):
		var snow_sw = s.players[int(ctx.p)].battlefield.any(func(x): return type_line(x).contains("Snow") and type_line(x).contains("Swamp"))
		return int(v.if_snow_swamp[1] if snow_sw else v.if_snow_swamp[0])
	if v is Dictionary and v.has("other_attacking_named"):
		var nm = 0
		for a in s.combat.get("attackers", []):
			if a != ctx.id and cname(a) == cname(ctx.id):
				nm += 1
		return int(v.other_attacking_named) * nm
	if v is Dictionary and v.has("hand_you"):
		return max(0, s.players[int(ctx.p)].hand.size() - int(v.hand_you))
	if v is Dictionary:
		var who = int(ctx.get("that_player", s.active))
		var h: int = s.players[who].hand.size()
		return max(0, h - int(v.minus)) if v.has("minus") else max(0, int(v.from) - h)
	if v is String:
		return -int(ctx.x) if v.begins_with("-") else int(ctx.x)
	return int(v)


# The objects/players a spec refers to.
func _refs(spec: Dictionary, ctx: Dictionary, tg) -> Array:
	if spec.get("target", false):
		return [] if tg == null else [tg]
	var p: int = ctx.p
	match String(spec.get("ref", "")):
		"self":
			return [{"kind": "obj", "id": ctx.id}] if obj(ctx.id).zone == "battlefield" else []
		"you":
			return [{"kind": "player", "p": p}]
		"each_player":
			return [{"kind": "player", "p": 0}, {"kind": "player", "p": 1}]
		"each_opponent":
			return [{"kind": "player", "p": opp(p)}]
		"enchanted":
			var a: String = obj(ctx.id).attached
			return [{"kind": "obj", "id": a}] if a != "" and s.objects.has(a) and obj(a).zone == "battlefield" else []
		"target_controller":
			for t in ctx.targets:
				if t is Dictionary and t.kind == "obj" and s.objects.has(t.id):
					return [{"kind": "player", "p": obj(t.id).ctl}]
			return []
		"obj":
			return [{"kind": "obj", "id": spec.id}] if obj(spec.id).zone == "battlefield" else []
		"it":
			var last: String = ctx.get("last", "")
			if last != "" and s.objects.has(last):
				return [{"kind": "obj", "id": last}] if obj(last).zone == "battlefield" else []
			return [{"kind": "obj", "id": ctx.id}] if obj(ctx.id).zone == "battlefield" else []
		"target_obj":      # "untap target creature. it gets +1/+3": the creature targeted earlier
			for t0 in ctx.targets:
				if t0 is Dictionary and t0.kind == "obj" and s.objects.has(t0.id) and obj(t0.id).zone == "battlefield":
					return [{"kind": "obj", "id": t0.id}]
			return []
		"that_creature":
			var t: String = ctx.get("that", "")
			return [{"kind": "obj", "id": t}] if t != "" and s.objects.has(t) and obj(t).zone == "battlefield" else []
		"that_player":
			return [{"kind": "player", "p": int(ctx.get("that_player", s.active))}]
		"defending":
			return [{"kind": "player", "p": opp(s.active)}]
		"fixed_player":
			return [{"kind": "player", "p": int(spec.p)}]
		"enchanted_controller":
			var a2: String = obj(ctx.id).attached
			return [{"kind": "player", "p": obj(a2).ctl}] if a2 != "" and s.objects.has(a2) else []
		"each":
			var out = []
			for id in battlefield():
				if matches(id, spec.filter, p, ctx.id):
					out.append({"kind": "obj", "id": id})
			if spec.get("players", false):
				out.append_array([{"kind": "player", "p": 0}, {"kind": "player", "p": 1}])
			return out
	return []


func _apply(e: Dictionary, ctx: Dictionary, tg) -> void:
	var src_name = cname(ctx.id)
	match String(e.op):
		"damage":
			var n = _amount(e.amount, ctx)
			if e.get("if_target_snow", false):
				var snowy = false
				for t in ctx.targets:
					if t is Dictionary and t.kind == "obj" and s.objects.has(t.id) and is_type(t.id, "Snow"):
						snowy = true
				if not snowy:
					return
			if e.get("if_target_nonbasic", false):
				var nb2 = false
				for t in ctx.targets:
					if t is Dictionary and t.kind == "obj" and s.objects.has(t.id) and not type_line(t.id).contains("Basic"):
						nb2 = true
				if not nb2:
					return
			_no_prevent = e.get("no_prevent", false)
			for r in _refs(e.to, ctx, tg):
				var before: int = toughness(r.id) if r.kind == "obj" and is_creature(r.id) else int(s.players[int(r.get("p", 0))].life) if r.kind == "player" else 0
				var dealt = deal_damage(ctx.id, r, n, false)
				if e.get("drain", false):
					var gain: int = min(dealt, max(0, before), n)
					if gain > 0:
						s.players[ctx.p].life += gain
						_log("%s: %s gains %d life (%d)." % [src_name, s.players[ctx.p].name, gain, s.players[ctx.p].life])
			_no_prevent = false
			if e.get("no_regen", false) or e.get("exile_if_dies", false):
				for r in _refs(e.to, ctx, tg):
					if r.kind == "obj" and obj(r.id).zone == "battlefield":
						if e.get("no_regen", false):
							obj(r.id)["no_regen_turn"] = s.turn
						if e.get("exile_if_dies", false):
							obj(r.id)["exile_turn"] = s.turn
		"destroy":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					if e.get("if_attacked", false) and int(obj(r.id).get("attacked_turn", -1)) != s.turn:
						continue
					if e.get("mv_x", false) and int(card_of(r.id).get("mv", 0)) != int(ctx.x):
						continue
					destroy(r.id, e.get("no_regen", false))
		"draw":
			for r in _refs(e.who, ctx, tg):
				draw(int(r.p), _amount(e.amount, ctx))
				_log("%s: %s draws %d." % [src_name, s.players[int(r.p)].name, _amount(e.amount, ctx)])
		"gain_life", "lose_life":
			for r in _refs(e.who, ctx, tg):
				var n = _amount(e.amount, ctx)
				s.players[int(r.p)].life += n if e.op == "gain_life" else -n
				_log("%s: %s %s %d life (%d)." % [src_name, s.players[int(r.p)].name, "gains" if e.op == "gain_life" else "loses", n, s.players[int(r.p)].life])
		"pump":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var o = obj(r.id)
					o.temp.p += _amount(e.p, ctx)
					o.temp.t += _amount(e.t, ctx)
					for k in e.kw:
						o.temp.kw.append(k)
						o.temp.get("lose", []).erase(k)
					for k in e.get("lose", []):
						var lose: Array = o.temp.get("lose", [])
						lose.append(k)
						o.temp["lose"] = lose
						o.temp.kw.erase(k)
		"kw_choice":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					s.question = {"kind": "choose", "p": ctx.p, "id": r.id, "options": e.options,
						"why": "%s: %s which ability?" % [src_name, "lose" if e.lose else "gain"], "set": "lose_kw" if e.lose else "gain_kw"}
		"counter":
			if tg != null and tg.kind == "obj":
				if e.what.get("mv_x", false) and int(card_of(tg.id).get("mv", 0)) != int(ctx.x):
					_log("%s does nothing: X isn't %s's mana value." % [src_name, cname(tg.id)])
					return
				var whose: int = obj(tg.id).owner
				for se in s.stack:
					if se.kind == "spell" and se.id == tg.id:
						whose = int(se.p)
				match String(e.get("to", "graveyard")):
					"top":
						move(tg.id, "library")
						_log("%s counters %s and puts it on top of its owner's library." % [src_name, cname(tg.id)])
					"exile":
						move(tg.id, "exile")
						_log("%s counters %s and exiles it." % [src_name, cname(tg.id)])
					_:
						move(tg.id, "graveyard")
						_log("%s counters %s." % [src_name, cname(tg.id)])
				if e.get("denial", false):
					# Arcane Denial: its controller draws two, you draw one, at the next upkeep
					s.delayed.append({"when": "next_upkeep", "turn": s.turn, "p": ctx.p, "id": ctx.id, "that": "",
						"effects": [{"op": "draw", "amount": 2, "who": {"ref": "fixed_player", "p": whose}}, {"op": "draw", "amount": 1, "who": {"ref": "you"}}]})
		"bounce":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					if e.has("with_auras"):
						for au in battlefield():
							if obj(au).attached == r.id and obj(au).owner == ctx.p and is_type(au, "Aura") and String(e.with_auras) in colors(au):
								move(au, "hand")
								_log("%s returns %s to its owner's hand." % [src_name, cname(au)])
					move(r.id, "hand")
					_log("%s returns %s to its owner's hand." % [src_name, cname(r.id)])
		"tap", "untap":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					if e.op == "tap":
						tap_obj(r.id)
					else:
						obj(r.id).tapped = false
		"add_mana":
			var opts: Array = e.options
			var pick: Array = opts[clampi(int(ctx.get("choice", 0)), 0, opts.size() - 1)]
			var made = ""
			for col in pick:
				if col == "chosen":
					col = String(obj(ctx.id).get("chosen_color", ""))
					if col == "":
						continue
				s.players[ctx.p].pool[col] += 1
				made = col
			if ctx.get("land_mana", false) or e.has("tron"):
				for c2 in extra_mana(ctx.id, made if ctx.get("land_mana", false) else ""):
					s.players[ctx.p].pool[c2] += 1
		"regenerate":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					obj(r.id).regen += 1
		"prevent":
			for r in _refs(e.to, ctx, tg):
				if r.kind == "obj":
					var amt: int = _amount(e.amount, ctx)
					if e.has("bonus_color") and is_creature(r.id) and e.bonus_color in colors(r.id):
						amt = int(e.bonus_amount)
					obj(r.id).prevent += amt
				else:
					s.players[int(r.p)]["prevent"] = int(s.players[int(r.p)].get("prevent", 0)) + _amount(e.amount, ctx)
		"discard":
			for r in _refs(e.who, ctx, tg):
				var who = int(r.p)
				var hand: Array = s.players[who].hand
				var n = _amount(e.amount, ctx)
				if e.get("third", false):
					n = ceili(hand.size() / 3.0)
					if n == 0:
						continue
				if e.get("all", false):
					n = hand.size()
				if e.get("balance", false):
					n = hand.size() - min(s.players[0].hand.size(), s.players[1].hand.size())
					if n <= 0:
						continue
				if e.get("random", false) and hand.size() > n:
					var gone_r = []
					for k in n:
						var pick_r: String = hand[rng.randi_range(0, hand.size() - 1)]
						gone_r.append(cname(pick_r))
						discard_card(pick_r)
					s.rng_state = rng.state
					_log("%s: %s discards %s at random." % [src_name, s.players[who].name, ", ".join(gone_r)])
					continue
				if hand.size() <= n:
					var gone = []
					for id in hand.duplicate():
						gone.append(cname(id))
						discard_card(id)
					if gone.is_empty():
						_log("%s: %s has no cards to discard." % [src_name, s.players[who].name])
					else:
						_log("%s: %s discards %s." % [src_name, s.players[who].name, ", ".join(gone)])
				else:
					s.question = {"kind": "discard", "p": who, "n": n, "why": "%s: discard %d" % [src_name, n]}
		"delayed":
			var that: String = ctx.get("that", "")
			if e.get("that_target", false):
				for t in ctx.targets:
					if t is Dictionary and t.kind == "obj":
						that = t.id
			s.delayed.append({"when": e.when, "turn": s.turn, "p": ctx.p, "id": ctx.id, "effects": e.effects, "that": that})
		"sacrifice_self":
			if obj(ctx.id).zone == "battlefield":
				_log("%s is sacrificed." % src_name)
				move(ctx.id, "graveyard")
		"unless":
			var payer: int = ctx.p
			for r in _refs(e.payer, ctx, tg):
				payer = int(r.p)
			_ask_pay(payer, e.cost, ctx, [], e["else"], "%s: pay %s, or %s" % [src_name, cost_text(e.cost), _else_text(e["else"])])
		"may_pay":
			var payer2: int = ctx.p
			if e.has("payer"):
				for r in _refs(e.payer, ctx, tg):
					payer2 = int(r.p)
			_ask_pay(payer2, e.cost, ctx, e.then, [], "%s: pay %s?" % [src_name, cost_text(e.cost)], ctx.get("inner_targets", []))
		"cumulative":
			var o2 = obj(ctx.id)
			if o2.zone != "battlefield":
				return
			o2.ctr["age"] = int(o2.ctr.get("age", 0)) + 1
			var n2: int = int(o2.ctr.age)
			var c2 = {"mana": String(e.cost.mana).repeat(n2), "life": int(e.cost.life) * n2}
			if e.cost.has("sac"):
				c2["sac"] = {"filter": e.cost.sac.filter, "n": int(e.cost.sac.n) * n2}
			_ask_pay(ctx.p, c2, ctx, [], [{"op": "sacrifice_self"}], "%s: cumulative upkeep — pay %s or sacrifice it" % [src_name, cost_text(c2)])
		"counter_unless":
			if tg != null and tg.kind == "obj":
				var who2: int = obj(tg.id).ctl
				for se in s.stack:
					if se.kind == "spell" and se.id == tg.id:
						who2 = int(se.p)
				var cost: Dictionary = {"mana": "{%d}" % int(ctx.x), "life": 0} if e.get("x_cost", false) else e.cost
				var otherwise = [{"op": "counter_id", "id": tg.id}]
				if e.get("tap_lands", false):
					otherwise.append({"op": "tap_all_lands", "p": who2})
				_ask_pay(who2, cost, ctx, [], otherwise, "%s: pay %s or %s is countered" % [src_name, cost_text(cost), cname(tg.id)])
		"counter_id":
			if s.objects.has(e.id) and obj(e.id).zone == "stack":
				move(e.id, "graveyard")
				_log("%s counters %s." % [src_name, cname(e.id)])
		"add_counter", "remove_counter":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var o3 = obj(r.id)
					var n3 = _amount(e.amount, ctx)
					var cur = int(o3.ctr.get(e.kind, 0))
					o3.ctr[e.kind] = cur + n3 if e.op == "add_counter" else max(0, cur - n3)
		"poison":
			for r in _refs(e.who, ctx, tg):
				s.players[int(r.p)].poison += _amount(e.amount, ctx)
				_log("%s: %s gets %d poison (%d)." % [src_name, s.players[int(r.p)].name, _amount(e.amount, ctx), s.players[int(r.p)].poison])
		"fog":
			s.fog_turn = s.turn
			_log("%s: combat damage is prevented this turn." % src_name)
		"tutor", "raise":
			var zone = "library" if e.op == "tutor" else "graveyard"
			var opts = []
			for id in s.players[ctx.p][zone]:
				if _card_matches(id, e.filter):
					opts.append(id)
			if opts.is_empty():
				if e.op == "tutor":
					_shuffle(s.players[ctx.p].library)
				_log("%s: no matching card." % src_name)
				return
			s.question = {"kind": "pick", "p": ctx.p, "ids": opts, "n": int(e.get("n", 1)), "min": 0 if e.op == "tutor" else 1, "best": true,
				"why": "%s: choose a card from your %s" % [src_name, zone], "slot": e.op, "to": e.get("to", "hand"), "purpose": "effect", "cancel": false}
		"token":
			var key = "%s token (%d/%d)" % [e.subtype, e.p, e.t]
			if not s.tokens.has(key):
				var kws = []
				for k in e.kw:
					kws.append(String(k).capitalize())
				s.tokens[key] = {"name": e.subtype + " token", "type": "Token Creature — " + e.subtype, "power": str(e.p), "toughness": str(e.t),
					"text": ", ".join(kws), "cost": "", "mv": 0, "colors": e.colors, "token": true}
			for k in _amount(e.amount, ctx):
				var tid = _new_object(key, ctx.p)
				obj(tid)["token"] = true
				obj(tid).zone = "token"
				move(tid, "battlefield", ctx.p)
			_log("%s creates %d %s token%s." % [src_name, _amount(e.amount, ctx), e.subtype, "" if _amount(e.amount, ctx) == 1 else "s"])
		"shield":
			var to_list = [{"kind": "any"}] if e.to.get("ref", "") == "anything" else ([{"kind": "you_and_creatures", "p": ctx.p}] if e.to.get("ref", "") == "you_and_creatures" else _refs(e.to, ctx, tg))
			if to_list.is_empty():
				return
			var opts = shield_sources(e.filter, ctx.id)
			if opts.is_empty():
				_log("%s: there's no such source to choose." % src_name)
				return
			s.question = {"kind": "pick", "p": ctx.p, "ids": opts, "n": 1, "min": 1, "best": true, "slot": "shield",
				"why": "%s: choose the source whose damage is prevented" % src_name, "purpose": "effect", "cancel": false,
				"to": to_list[0], "half": e.get("half", false), "redirect": e.get("redirect", false), "keep": e.get("keep", false),
				"echo": e.get("echo", null), "spell": ctx.id}
		"shield_gain":
			if not s.shields.is_empty() and int(s.shields[-1].owner) == ctx.p:
				if e.has("color") and e.get("echo", false):
					s.shields[-1]["echo"] = e.color
				elif e.has("color"):
					s.shields[-1]["gain_if"] = e.color
				else:
					s.shields[-1]["gain"] = true
		"mill":
			for r in _refs(e.who, ctx, tg):
				for k in _amount(e.amount, ctx):
					var lib: Array = s.players[int(r.p)].library
					if lib.is_empty():
						break
					move(lib[0], "graveyard")
				_log("%s: %s mills %d." % [src_name, s.players[int(r.p)].name, _amount(e.amount, ctx)])
		"to_library":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					move(r.id, "library")
					_log("%s puts %s on top of its owner's library." % [src_name, cname(r.id)])
		"phase_out":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					_phase_out(r.id)
		"tap_or_untap":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					s.question = {"kind": "choose", "p": ctx.p, "id": r.id, "options": ["tap", "untap"], "why": "%s: tap or untap %s?" % [src_name, cname(r.id)], "set": "tapped"}
		"flag":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var o4 = obj(r.id)
					var fl: Array = o4.temp.get("flags", [])
					fl.append(e.flag)
					o4.temp["flags"] = fl
		"no_regen":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					obj(r.id)["no_regen_turn"] = s.turn
					_log("%s: %s can't be regenerated this turn." % [src_name, cname(r.id)])
		"color_until":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					obj(r.id).temp["color"] = [] if String(e.color) == "" else [e.color]
					_log("%s becomes %s until end of turn." % [cname(r.id), "colorless" if String(e.color) == "" else COLOR_NAME[e.color]])
		"tinker":         # Goblin Tinkerer: destroy the artifact; it deals damage equal to its mana value to self
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var mv_t: int = int(card_of(r.id).get("mv", 0))
					destroy(r.id)
					if mv_t > 0 and obj(ctx.id).zone == "battlefield":
						deal_damage(r.id, {"kind": "obj", "id": ctx.id}, mv_t, false)
						_sba()
		"tap_all_lands":
			var whos = [int(e.get("p", 0))]
			if e.has("who"):
				whos = _refs(e.who, ctx, tg).map(func(r): return int(r.p))
			for who3 in whos:
				for id in s.players[who3].battlefield.duplicate():
					if is_type(id, "Land"):
						tap_obj(id)
				s.players[who3].pool = Mana.empty_pool()
				_log("%s: %s taps all their lands." % [src_name, s.players[who3].name])
		"plow":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj" and obj(r.id).zone == "battlefield":
					var pw: int = max(0, power(r.id))
					var who4: int = obj(r.id).ctl
					move(r.id, "exile")
					s.players[who4].life += pw
					_log("%s exiles %s; %s gains %d life (%d)." % [src_name, cname(r.id), s.players[who4].name, pw, s.players[who4].life])
		"boon":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var ob = obj(r.id)
					var n5 = _amount(e.amount, ctx)
					ob.prevent += n5
					ob["boon"] = int(ob.get("boon", 0)) + n5
					s.delayed.append({"when": "next_end", "turn": s.turn, "p": ctx.p, "id": ctx.id, "effects": [{"op": "boon_counters"}], "that": r.id})
		"boon_counters":
			var bt: String = ctx.get("that", "")
			if bt != "" and s.objects.has(bt) and obj(bt).zone == "battlefield":
				var used: int = int(obj(bt).get("boon_used", 0))
				if used > 0:
					obj(bt).ctr["+0/+1"] = int(obj(bt).ctr.get("+0/+1", 0)) + used
					_log("%s: %s gets %d +0/+1 counter%s." % [src_name, cname(bt), used, "" if used == 1 else "s"])
		"link_sac":
			for t in ctx.targets:
				if t is Dictionary and t.kind == "obj":
					if not s.has("links"):
						s["links"] = []
					s.links.append({"watch": t.id, "sac": ctx.id, "turn": s.turn})
		"recolor_text":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var txt = String(card_of(r.id).text).to_lower()
					var opts = []
					for c1 in COLOR_WORDS:
						if txt.contains(c1):
							for c2 in COLOR_WORDS:
								if c2 != c1:
									opts.append("%s>%s" % [c1, c2])
					if opts.is_empty():
						_log("%s: %s has no colour word to change." % [src_name, cname(r.id)])
						return
					s.question = {"kind": "choose", "p": ctx.p, "id": r.id, "options": opts, "set": "recolor",
						"why": "%s: replace which colour word with which?" % src_name}
		"hand_to_top":
			_ask_to_top(ctx.p, int(e.n), src_name)
		"arrange_top":
			for r in _refs(e.who, ctx, tg):
				var lp = int(r.p)
				var top: Array = s.players[lp].library.slice(0, int(e.n))
				if top.size() > 1:
					s.question = {"kind": "pick", "p": ctx.p, "ids": top, "n": 1, "min": 1, "best": lp == ctx.p, "slot": "arrange",
						"placed": [], "lib_p": lp, "purpose": "effect", "cancel": false,
						"why": "%s: choose the card to put on top of %s library" % [src_name, "your" if lp == ctx.p else s.players[lp].name + "'s"]}
		"look_hand":
			for r in _refs(e.who, ctx, tg):
				var names = s.players[int(r.p)].hand.map(func(x): return cname(x))
				_log("%s: %s looks at %s's hand: %s." % [src_name, s.players[ctx.p].name, s.players[int(r.p)].name, ", ".join(names) if not names.is_empty() else "nothing"])
		"return_self":
			if obj(ctx.id).zone == "graveyard":
				move(ctx.id, "battlefield", ctx.p)
				_log("%s returns from the graveyard to the battlefield." % src_name)
		"sac_pick":
			for r in _refs(e.who, ctx, tg):
				var w = int(r.p)
				var opts2 = s.players[w].battlefield.filter(func(x): return matches(x, e.filter, w, "") and not (e.get("other", false) and x == ctx.id))
				var n6: int = ceili(opts2.size() / 3.0) if e.get("third", false) else int(e.get("n", 1))
				if e.get("balance", false):
					# Balance: down to as many as the player with the fewest
					var fewest = 999
					for q2 in 2:
						fewest = min(fewest, s.players[q2].battlefield.filter(func(x): return matches(x, e.filter, q2, "")).size())
					n6 = opts2.size() - fewest
				if opts2.is_empty() and e.has("else"):
					# Lord of the Pit: "if you can't, self deals 7 damage to you"
					var run2 = ctx.duplicate()
					run2.effects = e["else"]
					run2.targets = []
					_apply_effects(run2)
					continue
				if n6 <= 0 or opts2.is_empty():
					continue
				var chooser: int = opp(w) if e.get("chooser", "") == "opp" else w
				if opts2.size() <= n6:
					for id in opts2:
						move(id, "graveyard")
					_log("%s: %s sacrifices %s." % [src_name, s.players[w].name, ", ".join(opts2.map(func(x): return cname(x)))])
				else:
					s.question = {"kind": "pick", "p": chooser, "ids": opts2, "n": n6, "min": n6, "best": chooser != w, "slot": "sac_effect",
						"purpose": "effect", "cancel": false, "why": "%s: choose %d to sacrifice" % [src_name, n6] if chooser == w else "%s: choose %d of %s's to be sacrificed" % [src_name, n6, s.players[w].name]}
					return
		"necro":
			var lib2: Array = s.players[ctx.p].library
			if lib2.is_empty():
				return
			var nid: String = lib2[0]
			move(nid, "exile")
			obj(nid)["face_down"] = true
			if not s.has("necro"):
				s["necro"] = []
			s.necro.append({"p": ctx.p, "id": nid})
			_log("%s: %s exiles the top card of their library face down." % [src_name, s.players[ctx.p].name])
		"consult":
			var names2 = []
			for id in s.players[ctx.p].library:
				if not (cname(id) in names2):
					names2.append(cname(id))
			if names2.is_empty():
				return
			names2.sort()
			s.question = {"kind": "choose", "p": ctx.p, "id": ctx.id, "options": names2, "set": "consult", "why": "%s: name a card" % src_name}
		"pox_life":
			for q in [s.active, opp(s.active)]:
				var lose: int = ceili(max(0, s.players[q].life) / 3.0)
				s.players[q].life -= lose
				_log("%s: %s loses %d life (%d)." % [src_name, s.players[q].name, lose, s.players[q].life])
		"marton":
			var others = []
			if not s.combat.is_empty():
				if e.mode == "attacking":
					others = s.combat.attackers.filter(func(x): return x != ctx.id)
				else:
					others = s.combat.blocks.keys().filter(func(x): return x != ctx.id)
			for id in others:
				obj(id).temp.p += others.size()
				obj(id).temp.t += others.size()
			if not others.is_empty():
				_log("%s: other %s creatures get +%d/+%d." % [src_name, e.mode, others.size(), others.size()])
		"fight1":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj" and is_creature(r.id) and is_creature(ctx.id):
					var mine: int = power(ctx.id)
					var theirs: int = power(r.id)
					deal_damage(ctx.id, r, mine, false)
					deal_damage(r.id, {"kind": "obj", "id": ctx.id}, theirs, false)
		# ---------------------------------------------------------------- staples round
		"wheel":     # Wheel of Fortune
			for q in [s.active, opp(s.active)]:
				var hand2: Array = s.players[q].hand.duplicate()
				for id in hand2:
					discard_card(id)
				draw(q, 7)
				_log("%s: %s discards %d and draws seven." % [src_name, s.players[q].name, hand2.size()])
		"winds":     # Winds of Change
			for q in [s.active, opp(s.active)]:
				var hand3: Array = s.players[q].hand.duplicate()
				for id in hand3:
					move(id, "library", q)
				_shuffle(s.players[q].library)
				draw(q, hand3.size())
				_log("%s: %s shuffles %d card%s away and draws as many." % [src_name, s.players[q].name, hand3.size(), "" if hand3.size() == 1 else "s"])
		"coerce":    # Coercion: look at their hand, choose the card they discard
			for r in _refs(e.who, ctx, tg):
				var hand4: Array = s.players[int(r.p)].hand
				_log("%s: %s reveals %s." % [src_name, s.players[int(r.p)].name, ", ".join(hand4.map(func(x): return cname(x))) if not hand4.is_empty() else "an empty hand"])
				if not hand4.is_empty():
					s.question = {"kind": "pick", "p": ctx.p, "ids": hand4.duplicate(), "n": 1, "min": 1, "best": true, "slot": "coerce",
						"purpose": "effect", "cancel": false, "why": "%s: choose the card %s discards" % [src_name, s.players[int(r.p)].name]}
					return
		"impulse":   # look at the top N, one into your hand, the rest on the bottom
			var top2: Array = s.players[ctx.p].library.slice(0, int(e.n))
			if not top2.is_empty():
				s.question = {"kind": "pick", "p": ctx.p, "ids": top2, "n": 1, "min": 1, "best": true, "slot": "impulse",
					"purpose": "effect", "cancel": false, "why": "%s: choose a card to put into your hand (the rest go to the bottom)" % src_name}
		"exile_gy":
			for r in _refs(e.who, ctx, tg):
				var gy: Array = s.players[int(r.p)].graveyard.duplicate()
				for id in gy:
					move(id, "exile")
				_log("%s exiles %s's graveyard (%d card%s)." % [src_name, s.players[int(r.p)].name, gy.size(), "" if gy.size() == 1 else "s"])
		"bounce_owned":   # Hurkyl's Recall
			for r in _refs(e.who, ctx, tg):
				var back = []
				for id in battlefield():
					if obj(id).owner == int(r.p) and is_type(id, String(e.type)):
						back.append(id)
				for id in back:
					move(id, "hand")
				_log("%s returns %d %s%s to %s's hand." % [src_name, back.size(), String(e.type).to_lower(), "" if back.size() == 1 else "s", s.players[int(r.p)].name])
		"set_color":      # the Laces
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					obj(r.id)["color_set"] = [e.color]
					_log("%s: %s becomes %s." % [src_name, cname(r.id), COLOR_NAME[e.color]])
		"text_swap":      # Sleight of Mind (colour words), Magical Hack (basic land types)
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var txt2 = String(card_of(r.id).text).to_lower()
					var words: Array = COLOR_WORDS if e.words == "color" else ["plains", "island", "swamp", "mountain", "forest"]
					var opts3 = []
					for w1 in words:
						if txt2.contains(w1):
							for w2 in words:
								if w2 != w1:
									opts3.append("%s>%s" % [w1, w2])
					if opts3.is_empty():
						_log("%s: %s has no such word to change." % [src_name, cname(r.id)])
						return
					s.question = {"kind": "choose", "p": ctx.p, "id": r.id, "options": opts3, "set": "swap",
						"why": "%s: replace which word with which?" % src_name}
		"whelp":     # Dragon Whelp: the fourth activation in a turn means sacrifice at end of turn
			var key2 = "whelp:%d" % s.turn
			var o5 = obj(ctx.id)
			o5.uses[key2] = int(o5.uses.get(key2, 0)) + 1
			if int(o5.uses[key2]) == 4:
				s.delayed.append({"when": "next_end", "turn": s.turn, "p": ctx.p, "id": ctx.id, "effects": [{"op": "sacrifice_self"}], "that": ""})
				_log("%s will be sacrificed at the end of the turn." % src_name)
		"wind_up":   # Clockwork Beast / Avian: up to X counters, never more than the maximum
			var o6 = obj(ctx.id)
			if o6.zone == "battlefield":
				var cur2 = int(o6.ctr.get(e.kind, 0))
				var add2: int = clampi(int(ctx.x), 0, max(0, int(e.max) - cur2))
				o6.ctr[e.kind] = cur2 + add2
				_log("%s gets %d %s counter%s." % [src_name, add2, e.kind, "" if add2 == 1 else "s"])
		"berserk":
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj" and is_creature(r.id):
					var o7 = obj(r.id)
					o7.temp.p += max(0, power(r.id))
					o7.temp.kw.append("trample")
					s.delayed.append({"when": "next_end", "turn": s.turn, "p": ctx.p, "id": ctx.id, "that": r.id,
						"effects": [{"op": "destroy", "what": {"ref": "that_creature"}, "if_attacked": true}]})
		"extra_combat":   # Relentless Assault
			for id in s.players[ctx.p].battlefield:
				if is_creature(id) and int(obj(id).get("attacked_turn", -1)) == s.turn:
					obj(id).tapped = false
			s["extra_combats"] = int(s.get("extra_combats", 0)) + 1
			_log("%s: there's an additional combat phase after this main phase." % src_name)
		"earthbind":
			var a3: String = obj(ctx.id).attached
			if a3 != "" and s.objects.has(a3) and obj(a3).zone == "battlefield" and has_kw(a3, "flying"):
				deal_damage(ctx.id, {"kind": "obj", "id": a3}, 2, false)
				obj(ctx.id)["earthbind"] = true
		"add_mana_sac":   # Sacrifice: mana equal to the sacrificed creature's mana value
			var nb = int(s.get("last_sac_mv", 0))
			s.players[ctx.p].pool[e.color] += nb
			_log("%s: %s adds %s." % [src_name, s.players[ctx.p].name, ("{%s}" % e.color).repeat(nb) if nb > 0 else "nothing"])
		"kw_until":       # Erhnam Djinn: "… gains forestwalk until your next upkeep"
			for r in _refs(e.what, ctx, tg):
				if r.kind == "obj":
					var ku: Dictionary = obj(r.id).get("kw_until", {})
					ku[e.kw] = s.turn + 2
					obj(r.id)["kw_until"] = ku
					_log("%s: %s gains %s until %s's next upkeep." % [src_name, cname(r.id), e.kw, s.players[ctx.p].name])
		"puzzle":         # Teferi's Puzzle Box
			for r in _refs(e.who, ctx, tg):
				var q3 = int(r.p)
				var hand5: Array = s.players[q3].hand.duplicate()
				_shuffle(hand5)
				for id in hand5:
					move(id, "library", q3, false)
				draw(q3, hand5.size())
				_log("%s: %s puts %d card%s on the bottom and draws as many." % [src_name, s.players[q3].name, hand5.size(), "" if hand5.size() == 1 else "s"])
		"return_self_hand":
			if obj(ctx.id).zone == "graveyard":
				move(ctx.id, "hand", ctx.p)
				_log("%s returns from the graveyard to %s's hand." % [src_name, s.players[ctx.p].name])
		"animate_self":   # Mishra's Factory
			if obj(ctx.id).zone == "battlefield":
				obj(ctx.id).temp["anim"] = {"p": e.p, "t": e.t, "sub": e.get("sub", ""), "artifact": e.get("artifact", false)}
				_log("%s becomes a %d/%d creature until end of turn." % [src_name, e.p, e.t])
		_:
			_log("(%s: effect %s isn't supported yet)" % [src_name, e.op])


# Brainstorm: put cards from your hand on top of your library one at a time (the last one ends up on top).
func _ask_to_top(p: int, left: int, src_name: String) -> void:
	if left <= 0 or s.players[p].hand.is_empty():
		return
	s.question = {"kind": "pick", "p": p, "ids": s.players[p].hand.duplicate(), "n": 1, "min": 1, "best": false, "slot": "to_top",
		"left": left, "src_name": src_name, "purpose": "effect", "cancel": false,
		"why": "%s: put a card from your hand on top of your library (%d more%s)" % [src_name, left, ", the last one goes on top" if left > 1 else ""]}


# Sources a "source of your choice" ability can pick: permanents and spells matching the filter,
# the likeliest threats first (the spell on top of the stack, then the biggest attackers).
func shield_sources(f: Dictionary, src: String) -> Array:
	var out = []
	var ok = func(id: String) -> bool:
		if f.get("chosen", false):
			return String(obj(src).get("chosen_color", "")) in colors(id)
		if f.has("colors"):
			return f.colors.any(func(c): return c in colors(id))
		if f.has("types"):
			return type_line(id).to_lower().contains(f.types[0])
		return true
	for i in range(s.stack.size() - 1, -1, -1):
		var e = s.stack[i]
		if e.kind == "spell" and ok.call(e.id) and not (e.id in out):
			out.append(e.id)
		elif e.kind == "ability" and s.objects.has(e.id) and obj(e.id).zone == "battlefield" and ok.call(e.id) and not (e.id in out):
			out.append(e.id)
	var rest = battlefield().filter(func(x): return ok.call(x) and not (x in out))
	var att: Array = s.combat.get("attackers", []) if not s.combat.is_empty() else []
	rest.sort_custom(func(a, b): return (int(a in att) * 100 + power(a)) > (int(b in att) * 100 + power(b)))
	out.append_array(rest)
	return out


# A shield waiting for this damage? Then prevent it (or half of it) and use the shield up.
func _shielded(src: String, r: Dictionary, n: int) -> int:
	for i in s.shields.size():
		var sh: Dictionary = s.shields[i]
		if sh.src != src or int(sh.turn) != s.turn:
			continue
		var to: Dictionary = sh.to
		var same = to.kind == "any"
		same = same or (r.kind == "player" and to.kind == "player" and int(to.p) == int(r.p))
		same = same or (r.kind == "obj" and to.kind == "obj" and to.id == r.id)
		if to.kind == "you_and_creatures":
			same = (r.kind == "player" and int(r.p) == int(to.p)) or (r.kind == "obj" and obj(r.id).ctl == int(to.p) and is_creature(r.id))
		if not same:
			continue
		s.shields.remove_at(i)
		var ctl: int = obj(src).ctl
		var echo_src: String = sh.get("spell", "")
		if echo_src == "" or not s.objects.has(echo_src):
			echo_src = src
		if sh.get("redirect", false):
			_log("%s's damage is dealt to its controller instead." % cname(src))
			deal_damage(src, {"kind": "player", "p": ctl}, n, false)
			return 0
		if sh.get("keep", false):
			deal_damage(echo_src, {"kind": "player", "p": ctl}, n, false)
			return n
		var cut: int = n / 2 if sh.half else n
		_log("%s's damage to %s is prevented (%d)." % [cname(src), target_name(r), cut])
		if sh.gain and cut > 0:
			s.players[int(sh.owner)].life += cut
		if sh.has("gain_if") and sh.gain_if in colors(src) and cut > 0:
			s.players[int(sh.owner)].life += cut
		if sh.get("echo") != null and String(sh.echo) in colors(src) and cut > 0:
			deal_damage(echo_src, {"kind": "player", "p": ctl}, cut, false)
		return n - cut
	return n


func cost_text(c: Dictionary) -> String:
	var parts = []
	if String(c.get("mana", "")) != "":
		parts.append(c.mana)
	if int(c.get("life", 0)) > 0:
		parts.append("%d life" % int(c.life))
	if c.has("bounce"):
		parts.append("return %s %s%s" % ["two" if int(c.bounce.n) == 2 else "a", "untapped " if c.bounce.untapped else "", c.bounce.land])
	if c.has("sac"):
		var what = String(c.sac.filter.get("subtype", c.sac.filter.types[0] if not c.sac.filter.types.is_empty() else "permanent"))
		parts.append("sacrifice %d %s%s" % [int(c.sac.n), what, "" if int(c.sac.n) == 1 else "s"])
	if c.has("discard_random"):
		parts.append("discard at random")
	return " and ".join(parts) if not parts.is_empty() else "nothing"


func _else_text(effects: Array) -> String:
	if effects.size() == 1 and effects[0].op == "sacrifice_self":
		return "sacrifice it"
	if effects.size() == 1 and effects[0].op == "destroy":
		return "it's destroyed"
	return "something bad happens"


func _bounce_options(p: int, b: Dictionary) -> Array:
	var out = []
	for id in s.players[p].battlefield:
		if type_line(id).to_lower().contains(b.land) and (not b.untapped or not obj(id).tapped):
			out.append(id)
	return out


func can_pay_cost(p: int, c: Dictionary, src: String = "") -> bool:
	if s.players[p].life < int(c.get("life", 0)):
		return false
	if String(c.get("mana", "")) != "" and not can_pay(p, c.mana):
		return false
	if c.has("bounce") and _bounce_options(p, c.bounce).size() < int(c.bounce.n):
		return false
	if c.has("sac") and _sac_options(p, c.sac.filter, src).size() < int(c.sac.n):
		return false
	if c.has("discard_random") and s.players[p].hand.is_empty():
		return false
	return true


func _pay_cost(p: int, c: Dictionary, src: String) -> void:
	if String(c.get("mana", "")) != "":
		pay(p, c.mana)
	if int(c.get("life", 0)) > 0:
		s.players[p].life -= int(c.life)
	if c.has("bounce"):
		var opts = _bounce_options(p, c.bounce)
		for i in int(c.bounce.n):
			move(opts[i], "hand")
	if c.has("sac"):
		var o2 = _sac_options(p, c.sac.filter, src)
		o2.sort_custom(func(a, b): return int(card_of(a).get("mv", 0)) < int(card_of(b).get("mv", 0)))
		for i in int(c.sac.n):
			move(o2[i], "graveyard")
	if c.has("discard_random"):
		var hand: Array = s.players[p].hand
		move(hand[rng.randi_range(0, hand.size() - 1)], "graveyard")


# Ask player p whether to pay; then[] runs if they do, otherwise else[].
func _ask_pay(p: int, c: Dictionary, ctx: Dictionary, then: Array, otherwise: Array, why: String, then_targets: Array = []) -> void:
	var run = ctx.duplicate()
	run.targets = []
	run.erase("inner_targets")
	if not can_pay_cost(p, c, ctx.id):
		run.effects = otherwise
		if not otherwise.is_empty():
			_log("%s can't pay %s." % [s.players[p].name, cost_text(c)])
			_apply_effects(run)
		return
	s.question = {"kind": "pay", "p": p, "cost": c, "why": why, "then": then, "else": otherwise, "ctx": run, "then_targets": then_targets}


func _card_matches(id: String, f: Dictionary) -> bool:
	var tl = type_line(id).to_lower()
	if f.get("basic", false) and not tl.contains("basic"):
		return false
	if f.has("subtype") and not tl.contains(f.subtype):
		return false
	if f.has("subtypes") and not f.subtypes.any(func(x): return tl.contains(x)):
		return false
	if f.get("types", []).is_empty():
		return true
	for t in f.types:
		if tl.contains(t):
			for c in f.get("colors", []):
				if not (c in card_of(id).colors):
					return false
			return true
	return false


# ================================================================ damage and destruction
func deal_damage(src: String, r: Dictionary, n: int, combat: bool) -> int:
	if n <= 0:
		return 0
	if not (_no_prevent and r.kind == "obj"):
		n = _shielded(src, r, n)
	if n <= 0:
		return 0
	if r.kind == "player":
		var pl: Dictionary = s.players[int(r.p)]
		var pv = int(pl.get("prevent", 0))
		if pv > 0:
			var cut: int = min(pv, n)
			pl.prevent = pv - cut
			n -= cut
		if n <= 0:
			return 0
		var floor_n = -999
		for x in pl.battlefield:
			for st in abil_of(x).statics:
				if st.kind == "life_floor":
					floor_n = max(floor_n, int(st.n))
		if floor_n > -999 and pl.life - n < floor_n:
			n = max(0, pl.life - floor_n)
		pl.life -= n
	else:
		var id: String = r.id
		var o = obj(id)
		if o.zone != "battlefield" or not is_creature(id):
			return 0
		if protected_from(id, src) and not _no_prevent:
			return 0
		if s.objects.has(src) and not _no_prevent:
			for au in battlefield():
				if obj(au).attached == id and _has_static(au, "aura_prevent_chosen") and String(obj(au).get("chosen_color", "")) in colors(src):
					return 0
		if o.prevent > 0 and not _no_prevent:
			var cut: int = min(o.prevent, n)
			o.prevent -= cut
			n -= cut
			var bo = int(o.get("boon", 0))
			if bo > 0:
				var used: int = min(bo, cut)
				o["boon"] = bo - used
				o["boon_used"] = int(o.get("boon_used", 0)) + used
		if n <= 0:
			return 0
		o.dmg += n
		if s.objects.has(src) and has_kw(src, "deathtouch"):
			o.dt = true
		if s.objects.has(src):
			var hb: Dictionary = o.get("hit_by", {})
			hb[src] = s.turn
			o["hit_by"] = hb
		_trigger_self(id, "dealt_damage", {"amount": n})
		if _watched("enchanted_dealt"):     # Binding Agony: the enchanted creature is dealt damage
			for au in battlefield():
				if obj(au).attached == id:
					_trigger_self(au, "enchanted_dealt", {"amount": n, "that_player": o.ctl})
	if r.kind == "player" and _watched("you_dealt"):
		for x in s.players[int(r.p)].battlefield:
			_trigger_self(x, "you_dealt", {"amount": n})
	if s.objects.has(src) and has_kw(src, "lifelink"):
		s.players[obj(src).ctl].life += n
	if s.objects.has(src) and obj(src).zone == "battlefield":
		if r.kind == "player":
			_trigger_self(src, "dmg_player", {"that_player": int(r.p)})
			if int(r.p) != obj(src).ctl:
				obj(src)["dealt_opp_turn"] = s.turn
		_trigger_self(src, "dmg_any", {"amount": n})
		if _watched("enchanted_dmg"):
			for au in battlefield():
				if obj(au).attached == src:
					_trigger_self(au, "enchanted_dmg", {"amount": n})
	if not combat:
		_log("%s deals %d damage to %s." % [cname(src), n, target_name(r)])
	return n


func destroy(id: String, no_regen: bool = false) -> void:
	var o = obj(id)
	if o.zone != "battlefield":
		return
	if has_kw(id, "indestructible"):
		return
	if o.regen > 0 and not no_regen and int(o.get("no_regen_turn", -1)) != s.turn:
		o.regen -= 1
		tap_obj(id)
		o.dmg = 0
		o.dt = false
		_remove_from_combat(id)
		_log("%s regenerates." % cname(id))
		return
	move(id, "graveyard")
	_log("%s is destroyed." % cname(id))


# ================================================================ combat
func can_attack(id: String) -> String:
	var o = obj(id)
	if not is_creature(id) or o.ctl != s.active:
		return "It isn't a creature you control."
	if o.tapped:
		return "It's tapped."
	if o.sick and not has_kw(id, "haste"):
		return "It has summoning sickness."
	if (has_kw(id, "defender") and not "attack_defender" in o.temp.get("flags", []) and not _aura_has(id, "aura_attack_defender")) or _has_static(id, "cant_attack") or _aura_has(id, "aura_pacify") or _aura_has(id, "aura_cant_attack"):
		return "It can't attack."
	for st in abil_of(id).statics:
		if st.kind == "attack_unless_no_big":
			for x in s.players[opp(s.active)].battlefield:
				if is_creature(x) and not obj(x).tapped and power(x) >= int(st.power):
					return "It can't attack while the defending player controls an untapped creature with power %d or greater." % st.power
		if st.kind == "attack_needs_land" and not _controls_land_type(opp(s.active), st.land):
			return "It can't attack unless the defending player controls a %s." % st.land
	return ""


# "island", "snow forest", "legendary land", "nonbasic land": does the defending player control one?
func _walk_applies(what: String, defender: int) -> bool:
	var base = what.get_slice(" ", what.get_slice_count(" ") - 1)
	if base != "land" and _walk_off(base):
		return false
	for x in s.players[defender].battlefield:
		var tl = type_line(x).to_lower()
		if not tl.contains("land"):
			continue
		if base != "land" and not tl.contains(base):
			continue
		if what.begins_with("snow ") and not tl.contains("snow"):
			continue
		if what.begins_with("legendary ") and not tl.contains("legendary"):
			continue
		if what.begins_with("nonbasic ") and tl.contains("basic"):
			continue
		return true
	return false


func _walk_off(land: String) -> bool:
	for id in battlefield():
		for st in abil_of(id).statics:
			if st.kind == "walk_off" and st.land == land:
				return true
	return false


func _controls_land_type(p: int, land: String) -> bool:
	for id in s.players[p].battlefield:
		if type_line(id).to_lower().contains(land):
			return true
	return false


func can_block(b: String, a: String) -> String:
	var ob = obj(b)
	if not is_creature(b) or ob.ctl != opp(s.active):
		return "It isn't a creature the defending player controls."
	if ob.tapped:
		return "It's tapped."
	if _has_static(b, "cant_block") or _aura_has(b, "aura_pacify") or _aura_has(b, "aura_cant_block") or "cant_block" in ob.temp.get("flags", []):
		return "It can't block."
	if not (a in s.combat.attackers):
		return "That isn't attacking."
	if has_kw(a, "flying") and not (has_kw(b, "flying") or has_kw(b, "reach")):
		return "Flying: only creatures with flying or reach can block it."
	if _has_static(a, "unblockable") or "unblockable" in obj(a).temp.get("flags", []):
		return "It can't be blocked."
	for k in keywords(a):
		if k.ends_with("walk") and _walk_applies(k.trim_suffix("walk"), ob.ctl):
			return "Landwalk: the defending player controls a %s." % k.trim_suffix("walk")
	if protected_from(a, b):
		return "Protection: it can't be blocked by that creature."
	if has_kw(a, "fear") and not (is_type(b, "Artifact") or "B" in colors(b)):
		return "Fear: only artifact or black creatures can block it."
	var only: Array = []
	for st in abil_of(a).statics:
		if st.kind == "block_only":
			only.append(st)
	for au in battlefield():
		if obj(au).attached == a:
			for st in abil_of(au).statics:
				if st.kind == "aura_block_only":
					only.append(st)
	for st in only:
		var ok_b = (st.get("walls", false) and is_type(b, "Wall")) or (st.get("flyers", false) and has_kw(b, "flying"))
		if not ok_b:
			return "It can't be blocked except by %s." % ("walls and/or creatures with flying" if st.get("flyers", false) else "walls")
	for st in abil_of(a).statics:
		if st.kind == "cant_be_blocked_by" and matches(b, st.filter, obj(a).ctl, a):
			if st.get("if_def_snow", false) and not s.players[ob.ctl].battlefield.any(func(x): return is_type(x, "Land") and type_line(x).contains("Snow")):
				continue
			return "It can't be blocked by that creature."
	for st in abil_of(b).statics:
		if st.kind == "cant_block_color" and st.color in colors(a):
			return "It can't block %s creatures." % COLOR_NAME[st.color]
	for st in abil_of(b).statics:
		if st.kind == "cant_block_power" and power(a) >= int(st.power) and (not st.has("color") or st.color in colors(a)):
			return "It can't block creatures with power %d or greater." % st.power
	return ""


# Rules about how many creatures block one attacker: menace (two or more) and
# "can't be blocked by more than one creature". "" when the blocks are fine.
func block_set_problem(blocks: Dictionary) -> String:
	var n = {}
	for b in blocks:
		n[blocks[b]] = int(n.get(blocks[b], 0)) + 1
	for a in n:
		if n[a] == 1 and has_kw(a, "menace"):
			return "%s has menace: block it with two or more creatures, or not at all." % cname(a)
		if n[a] > 1 and _has_static(a, "max_one_blocker"):
			return "%s can't be blocked by more than one creature." % cname(a)
	return ""


# The same blocks with any that break those rules taken out (for the computer players).
func legal_blocks(blocks: Dictionary) -> Dictionary:
	var out: Dictionary = blocks.duplicate()
	var by = {}
	for b in out:
		if not by.has(out[b]):
			by[out[b]] = []
		by[out[b]].append(b)
	for a in by:
		if by[a].size() == 1 and has_kw(a, "menace"):
			out.erase(by[a][0])
		elif by[a].size() > 1 and _has_static(a, "max_one_blocker"):
			for b in by[a].slice(1):
				out.erase(b)
	return out


# Attackers without the ones that may only attack alone, when others attack too (Errantry).
func legal_attackers(ids: Array) -> Array:
	if ids.size() <= 1:
		return ids
	var alone = ids.filter(func(x): return _aura_has(x, "aura_attack_alone"))
	if alone.is_empty():
		return ids
	var rest = ids.filter(func(x): return not (x in alone))
	return rest if not rest.is_empty() else [alone[0]]


func _do_attack(p: int, m: Dictionary) -> Dictionary:
	if pending() != "attack":
		return _no("Attackers are declared in the declare attackers step.")
	var ids: Array = m.get("ids", [])
	for id in ids:
		var why = can_attack(id)
		if why != "":
			return _no(cname(id) + ": " + why)
	if ids.size() > 1:
		for id in ids:
			if _aura_has(id, "aura_attack_alone"):
				return _no("%s can only attack alone." % cname(id))
	for id in s.players[p].battlefield:
		if _has_static(id, "must_attack") and can_attack(id) == "" and not (id in ids):
			return _no("%s attacks each combat if able." % cname(id))
	var bands: Array = m.get("bands", [])
	var why_b = band_problem(ids, bands)
	if why_b != "":
		return _no(why_b)
	s.combat = {"attackers": ids.duplicate(), "blocks": {}, "declared": true, "blocked": ids.is_empty(), "was_blocked": {}, "band_of": {}}
	for bi in bands.size():
		if bands[bi].size() > 1:
			for id in bands[bi]:
				s.combat.band_of[id] = bi
			_log("%s attack as a band." % " and ".join(bands[bi].map(func(x): return cname(x))))
	for id in ids:
		obj(id)["attacked_turn"] = s.turn
		if not has_kw(id, "vigilance"):
			tap_obj(id)
	if ids.is_empty():
		_log("%s doesn't attack." % s.players[p].name)
	else:
		var names = []
		for id in ids:
			names.append(cname(id))
		_log("%s attacks with %s." % [s.players[p].name, ", ".join(names)])
		for id in ids:
			_trigger_self(id, "attacks")
			_trigger_self(id, "attacks_or_blocks")
	s.priority = s.active
	s.passes = 0
	return {"ok": true}


# Bands: any number of attacking creatures with banding plus at most one without.
func band_problem(ids: Array, bands: Array) -> String:
	var seen = {}
	for band in bands:
		var plain = 0
		for id in band:
			if not (id in ids):
				return "Only attacking creatures can be in a band."
			if seen.has(id):
				return "A creature can be in only one band."
			seen[id] = true
			if not has_kw(id, "banding"):
				plain += 1
		if band.size() > 1 and (plain > 1 or plain == band.size()):
			return "A band is creatures with banding plus at most one creature without it."
	return ""


# The attackers in a's band (just [a] when it isn't in one).
func band_mates(a: String) -> Array:
	var bo: Dictionary = s.combat.get("band_of", {})
	if not bo.has(a):
		return [a]
	var out = []
	for id in bo:
		if int(bo[id]) == int(bo[a]):
			out.append(id)
	return out


# A good default band for an attack: every banding attacker plus the strongest attacker without banding.
func default_bands(ids: Array) -> Array:
	var banders = ids.filter(func(x): return has_kw(x, "banding"))
	if banders.is_empty():
		return []
	var band: Array = banders.duplicate()
	var best = ""
	for id in ids:
		if not has_kw(id, "banding") and (best == "" or power(id) + toughness(id) > power(best) + toughness(best)):
			best = id
	if best != "":
		band.append(best)
	return [band] if band.size() > 1 else []


func _do_block(p: int, m: Dictionary) -> Dictionary:
	if pending() != "block":
		return _no("Blockers are declared in the declare blockers step.")
	var blocks: Dictionary = m.get("blocks", {}).duplicate()
	for b in blocks:
		var why = can_block(b, blocks[b])
		if why != "":
			return _no(cname(b) + ": " + why)
	var why_g = block_set_problem(blocks)
	if why_g != "":
		return _no(why_g)
	# Lure: every creature able to block the enchanted attacker does so
	for a in s.combat.attackers:
		if battlefield().any(func(au): return obj(au).attached == a and _has_static(au, "aura_lure")):
			var forced = []
			for b in s.players[p].battlefield:
				if is_creature(b) and blocks.get(b, "") != a and can_block(b, a) == "":
					blocks[b] = a
					forced.append(cname(b))
			if not forced.is_empty():
				_log("Lure: %s must block %s." % [", ".join(forced), cname(a)])
	s.combat.blocks = blocks.duplicate()
	s.combat.blocked = true
	var by = {}
	for b in blocks:
		var a: String = blocks[b]
		if not by.has(a):
			by[a] = []
		by[a].append(b)
		for mate in band_mates(a):
			s.combat.was_blocked[mate] = true
	if blocks.is_empty():
		_log("%s doesn't block." % s.players[p].name)
	for a in by:
		_log("%s blocks %s with %s." % [s.players[p].name, cname(a), ", ".join(by[a].map(func(x): return cname(x)))])
		_trigger_self(a, "becomes_blocked")
		for k in keywords(a):
			if k == "flanking":
				for b in by[a]:
					if not has_kw(b, "flanking"):
						_queue_trigger(a, [{"op": "pump", "what": {"ref": "obj", "id": b}, "p": -1, "t": -1, "kw": []}], false, "flanking")
			elif k.begins_with("rampage ") and by[a].size() > 1:
				var n: int = int(k.substr(8)) * (by[a].size() - 1)
				_queue_trigger(a, [{"op": "pump", "what": {"ref": "self"}, "p": n, "t": n, "kw": []}], false, "rampage")
	for b in blocks:
		_trigger_self(b, "blocks")
		_trigger_self(b, "attacks_or_blocks")
		if has_kw(blocks[b], "flying"):
			_trigger_self(b, "blocks_flyer")
	for b in blocks:
		var a2: String = blocks[b]
		_trigger_self(b, "blocks_or_blocked", {"that": a2})
		_trigger_self(a2, "blocks_or_blocked", {"that": b})
		_trigger_pair(b, a2)
		_trigger_pair(a2, b)
	for a3 in s.combat.attackers:
		if not s.combat.was_blocked.get(a3, false):
			_trigger_self(a3, "unblocked", {"that_player": opp(s.active)})
	s.priority = s.active
	s.passes = 0
	return {"ok": true}


func _trigger_pair(me: String, other: String) -> void:
	for ab in abil_of(me).abilities:
		if ab.kind == "triggered" and ab.event == "block_pair" and matches(other, ab.filter, obj(me).ctl, me):
			_queue_trigger(me, ab.effects, ab.optional, "blocking", -1, {"that": other})


func _combat_damage() -> void:
	if int(s.get("fog_turn", -1)) == s.turn:
		_log("All combat damage is prevented.")
		return
	var c: Dictionary = s.combat
	var d = opp(s.active)
	var all: Array = c.attackers + c.blocks.keys()
	var first_strike = false
	for id in all:
		if has_kw(id, "first strike") or has_kw(id, "double strike"):
			first_strike = true
	var rounds = ["first", "regular"] if first_strike else ["regular"]
	for rnd in rounds:
		var events = []   # [src, recipient, n]
		var pending = {}  # damage already given out this round, for banding's division
		var deals = func(id: String) -> bool:
			if not first_strike:
				return true
			var fs = has_kw(id, "first strike")
			var ds = has_kw(id, "double strike")
			return (fs or ds) if rnd == "first" else (not fs or ds)
		for a in c.attackers:
			if obj(a).zone != "battlefield" or not deals.call(a):
				continue
			var pw: int = max(0, power(a))
			if pw == 0:
				continue
			var blockers = []
			var mates = band_mates(a)
			for b in c.blocks:
				if c.blocks[b] in mates and obj(b).zone == "battlefield":
					blockers.append(b)
			if blockers.is_empty():
				if not c.was_blocked.get(a, false) or has_kw(a, "trample"):
					events.append([a, {"kind": "player", "p": d}, pw])
				continue
			# a blocker with banding lets the defending player divide the attacker's damage
			if blockers.any(func(x): return has_kw(x, "banding")):
				for pr in _chosen_split(a, pw, blockers, pending):
					events.append([a, {"kind": "obj", "id": pr[0]}, pr[1]])
				continue
			var left = pw
			for i in blockers.size():
				var b: String = blockers[i]
				var lethal: int = 1 if has_kw(a, "deathtouch") else max(0, toughness(b) - obj(b).dmg)
				var give: int = left if (i == blockers.size() - 1 and not has_kw(a, "trample")) else min(left, lethal)
				if give > 0:
					events.append([a, {"kind": "obj", "id": b}, give])
					left -= give
			if left > 0 and has_kw(a, "trample"):
				events.append([a, {"kind": "player", "p": d}, left])
		for b in c.blocks:
			var a: String = c.blocks[b]
			if obj(b).zone != "battlefield" or not deals.call(b):
				continue
			var pw: int = max(0, power(b))
			if pw <= 0:
				continue
			var mates2 = band_mates(a).filter(func(x): return obj(x).zone == "battlefield")
			if mates2.size() > 1:
				# the attacking player divides a blocker's damage among the band
				for pr in _chosen_split(b, pw, mates2, pending):
					events.append([b, {"kind": "obj", "id": pr[0]}, pr[1]])
			elif obj(a).zone == "battlefield":
				events.append([b, {"kind": "obj", "id": a}, pw])
		var lines = []
		for ev in events:
			# Gaseous Form: no combat damage to or from the enchanted creature
			if _aura_has(ev[0], "aura_no_combat_dmg") or (ev[1].kind == "obj" and _aura_has(ev[1].id, "aura_no_combat_dmg")):
				continue
			# Warning: none dealt by it; Foxfire: none dealt to or by it
			var fl_from: Array = obj(ev[0]).temp.get("flags", [])
			if "no_combat_dmg_by" in fl_from or "no_combat_dmg" in fl_from:
				continue
			if ev[1].kind == "obj" and s.objects.has(ev[1].id) and "no_combat_dmg" in obj(ev[1].id).temp.get("flags", []):
				continue
			var dealt = deal_damage(ev[0], ev[1], ev[2], true)
			if dealt > 0:
				lines.append("%s deals %d to %s" % [cname(ev[0]), dealt, target_name(ev[1])])
				if ev[1].kind == "player":
					_trigger_self(ev[0], "combat_damage_player")
		if not lines.is_empty():
			_log("Combat damage: " + "; ".join(lines) + ".")
		_sba()


# Banding: before damage, a player who divides damage by hand (manual_split) is asked how.
# Returns true when a question was put.
func _ask_split() -> bool:
	var c: Dictionary = s.combat
	if c.is_empty() or int(s.get("fog_turn", -1)) == s.turn:
		return false
	if not c.has("splits"):
		c["splits"] = {}
	var d = opp(s.active)
	for a in c.attackers:
		if obj(a).zone != "battlefield" or power(a) <= 0:
			continue
		var mates = band_mates(a)
		var blockers = c.blocks.keys().filter(func(b): return c.blocks[b] in mates and obj(b).zone == "battlefield")
		if blockers.size() > 1 and blockers.any(func(x): return has_kw(x, "banding")) and s.players[d].get("manual_split", false) and not c.splits.has(a):
			_split_question(d, a, power(a), blockers, "%s's %d damage: divide it among your blockers" % [cname(a), power(a)])
			return true
	for b in c.blocks:
		if obj(b).zone != "battlefield" or power(b) <= 0:
			continue
		var mates2 = band_mates(c.blocks[b]).filter(func(x): return obj(x).zone == "battlefield")
		if mates2.size() > 1 and s.players[s.active].get("manual_split", false) and not c.splits.has(b):
			_split_question(s.active, b, power(b), mates2, "%s's %d damage: divide it among your band" % [cname(b), power(b)])
			return true
	return false


func _split_question(p: int, src: String, n: int, ids: Array, why: String) -> void:
	var dflt = {}
	for id in ids:
		dflt[id] = 0
	for pr in assign_damage(n, ids, {}):
		dflt[pr[0]] = int(pr[1])
	s.question = {"kind": "split", "p": p, "src": src, "n": n, "ids": ids, "default": dflt, "why": why}


# Divide n damage among creatures the way their controller would: kill as few (and as cheap) as possible.
# pending: damage already headed for them this round. Returns [[id, n], …].
func assign_damage(n: int, ids: Array, pending: Dictionary) -> Array:
	var room = func(id) -> int:
		return max(0, toughness(id) - int(obj(id).dmg) - int(pending.get(id, 0)) - 1)
	var alive: Array = ids.duplicate()
	var give = {}
	var total_room = 0
	for id in alive:
		total_room += room.call(id)
	alive.sort_custom(func(x, y): return power(x) * 2 + toughness(x) < power(y) * 2 + toughness(y))
	var left = n
	while left > total_room and not alive.is_empty():
		var victim: String = alive.pop_front()
		total_room -= room.call(victim)
		var take: int = left - total_room if alive.size() > 0 else left
		take = max(take, min(left, room.call(victim) + 1))
		give[victim] = take
		left -= take
	alive.sort_custom(func(x, y): return room.call(x) > room.call(y))
	for id in alive:
		if left <= 0:
			break
		var t: int = min(left, room.call(id))
		if t > 0:
			give[id] = int(give.get(id, 0)) + t
			left -= t
	var out = []
	for id in give:
		pending[id] = int(pending.get(id, 0)) + int(give[id])
		out.append([id, int(give[id])])
	return out


# A division chosen by hand earlier this combat, if it still fits; otherwise the automatic one.
func _chosen_split(src: String, n: int, ids: Array, pending: Dictionary) -> Array:
	var ch: Dictionary = s.combat.get("splits", {}).get(src, {})
	var total = 0
	var out = []
	for id in ch:
		if id in ids and int(ch[id]) > 0:
			total += int(ch[id])
			out.append([id, int(ch[id])])
	if total != n:
		return assign_damage(n, ids, pending)
	for pr in out:
		pending[pr[0]] = int(pending.get(pr[0], 0)) + int(pr[1])
	return out


# ================================================================ turn structure
func _next_step() -> void:
	for p in 2:
		s.players[p].pool = Mana.empty_pool()
	if s.step == "main2" and int(s.get("extra_combats", 0)) > 0:
		s.extra_combats = int(s.extra_combats) - 1
		_log("Additional combat phase.")
		_enter_step("begin_combat")
		return
	var i = STEPS.find(s.step) + 1
	if i >= STEPS.size():
		s["extra_combats"] = 0
		s.active = opp(s.active)
		s.turn += 1
		_log("— Turn %d: %s —" % [s.turn, s.players[s.active].name])
		_enter_step("untap")
	else:
		_enter_step(STEPS[i])


func _enter_step(step: String) -> void:
	s.step = step
	s.priority = s.active
	s.passes = 0
	var a: int = s.active
	match step:
		"untap":
			_phase(a)
			# Power Surge counts the lands that were untapped as the turn began
			var us: Dictionary = s.get("untapped_start", {})
			us[str(a)] = s.players[a].battlefield.filter(func(x): return is_type(x, "Land") and not obj(x).tapped).size()
			s["untapped_start"] = us
			var stasis = battlefield().any(func(x): return _has_static(x, "skip_untap"))
			var lim = _untap_limits()
			var used = {"land": 0, "creature": 0}
			for id in s.players[a].battlefield:
				var o = obj(id)
				o.sick = false
				if stasis:
					continue
				if o.tapped and not _has_static(id, "no_untap") and not _aura_has(id, "aura_no_untap") and not _counter_lock(id) and not _kw_untap_lock(id):
					var kind = "land" if is_type(id, "Land") else ("creature" if is_type(id, "Creature") else "")
					if kind != "" and lim.has(kind):
						if used[kind] >= int(lim[kind]):
							continue
						used[kind] += 1
					o.tapped = false
			if stasis:
				_log("%s skips their untap step (Stasis)." % s.players[a].name)
			s.players[a].lands_played = 0
			_next_step()
		"upkeep":
			_fire_delayed("next_upkeep")
			for id in battlefield():
				if obj(id).ctl == a:
					_trigger_self(id, "your_upkeep")
				else:
					_trigger_self(id, "opp_upkeep", {"that_player": a})
				_trigger_self(id, "each_upkeep", {"that_player": a})
				if int(obj(id).get("chosen_player", -1)) == a:
					_trigger_self(id, "chosen_upkeep", {"that_player": a})
				var att: String = obj(id).attached
				if att != "" and s.objects.has(att) and obj(att).ctl == a:
					_trigger_self(id, "enchanted_upkeep", {"that_player": a})
		"draw":
			if s.turn == 1 and a == s.first:
				_log("%s skips the first draw." % s.players[a].name)
			elif s.players[a].battlefield.any(func(x): return _has_static(x, "skip_draw")):
				_log("%s skips their draw step." % s.players[a].name)
			else:
				draw(a, 1)
			for id in battlefield():
				if obj(id).ctl == a:
					_trigger_self(id, "your_draw")
				_trigger_self(id, "each_draw", {"that_player": a})
		"begin_combat":
			var any = false
			for id in s.players[a].battlefield:
				if can_attack(id) == "":
					any = true
			if not any:
				s.combat = {}
				_enter_step("main2")
				return
			_next_step()
		"attackers":
			s.combat = {"attackers": [], "blocks": {}, "declared": false, "blocked": false, "was_blocked": {}}
		"blockers":
			if s.combat.attackers.is_empty():
				s.combat = {}
				_enter_step("main2")
				return
		"damage":
			if not _ask_split():
				_combat_damage()
		"end_combat":
			_fire_delayed("end_combat")
			for id in battlefield():
				_trigger_self(id, "end_combat")
		"main2":
			s.combat = {}
		"end":
			var back = []
			for nc in s.get("necro", []).duplicate():
				if int(nc.p) == a:
					s.necro.erase(nc)
					if obj(nc.id).zone == "exile":
						move(nc.id, "hand", a)
						back.append(nc.id)
			if not back.is_empty():
				_log("%s puts %d card%s exiled with Necropotence into their hand." % [s.players[a].name, back.size(), "" if back.size() == 1 else "s"])
			_fire_delayed("next_end")
			for id in battlefield():
				if obj(id).ctl == a:
					_trigger_self(id, "your_end")
				_trigger_self(id, "each_end")
		"cleanup":
			for id in battlefield():
				if obj(id).get("sac_cleanup", false):
					obj(id).erase("sac_cleanup")
					_log("%s is sacrificed (cast as though it had flash)." % cname(id))
					move(id, "graveyard")
			if s.players[a].hand.size() <= hand_limit(a):
				_cleanup()
				_next_step()
				return
	_settle()


func _cleanup() -> void:
	for id in battlefield():
		var o = obj(id)
		o.dmg = 0
		o.dt = false
		o.temp = {"p": 0, "t": 0, "kw": []}
		o.regen = 0
		o.prevent = 0
		o.erase("boon")
		o.erase("boon_used")
	for p in 2:
		s.players[p]["prevent"] = 0
	s.shields = []
	s["links"] = []


func hand_limit(p: int) -> int:
	if s.players[p].battlefield.any(func(x): return _has_static(x, "no_max_hand")):
		return 999
	var n = 7
	for id in battlefield():
		for st in abil_of(id).statics:
			if st.kind == "max_hand" and int(obj(id).get("chosen_player", -1)) == p:
				n = min(n, int(st.n))
	return n


# A discarded card goes to the graveyard, or to exile under Necropotence.
func discard_card(id: String) -> void:
	var p: int = obj(id).owner
	if s.players[p].battlefield.any(func(x): return _has_static(x, "discard_exile")):
		move(id, "exile")
	elif s.players[p].battlefield.any(func(x): return _has_static(x, "leng")):
		move(id, "library", p)       # Library of Leng: onto the library instead
		_log("%s puts the discarded card on top of their library (Library of Leng)." % s.players[p].name)
	else:
		move(id, "graveyard")


func _do_discard(p: int, m: Dictionary) -> Dictionary:
	if pending() != "discard":
		return _no("You don't need to discard.")
	var n: int = s.players[p].hand.size() - hand_limit(p)
	var ids: Array = m.get("ids", [])
	if ids.size() != n:
		return _no("Discard exactly %d." % n)
	for id in ids:
		if not (id in s.players[p].hand):
			return _no("That card isn't in your hand.")
	for id in ids:
		discard_card(id)
	_log("%s discards %d to hand size." % [s.players[p].name, n])
	_cleanup()
	_next_step()
	return {"ok": true}


# Phasing: permanents with phasing phase out, phased-out ones phase back in (with their auras).
func _phase(a: int) -> void:
	var pl: Dictionary = s.players[a]
	if not pl.has("phased"):
		pl["phased"] = []
	var back: Array = pl.phased.duplicate()
	var out = []
	for id in pl.battlefield:
		if has_kw(id, "phasing"):
			out.append(id)
			for au in battlefield():
				if obj(au).attached == id and not (au in out):
					out.append(au)
	for id in out:
		var o = obj(id)
		s.players[o.ctl].battlefield.erase(id)
		s.players[o.ctl].phased.append(id)
		o.zone = "phased"
		_log("%s phases out." % cname(id))
	for id in back:
		if obj(id).attached != "":
			continue      # auras come back with what they enchant
		_phase_in(id)
		for q in 2:
			for au in s.players[q].phased.duplicate():
				if obj(au).attached == id and not (au in out):
					_phase_in(au)


func _phase_out(id: String) -> void:
	var out = [id]
	for au in battlefield():
		if obj(au).attached == id:
			out.append(au)
	for x in out:
		var o = obj(x)
		s.players[o.ctl].battlefield.erase(x)
		if not s.players[o.ctl].has("phased"):
			s.players[o.ctl]["phased"] = []
		s.players[o.ctl].phased.append(x)
		o.zone = "phased"
		_remove_from_combat(x)
		_log("%s phases out." % cname(x))


func _phase_in(id: String) -> void:
	var o2 = obj(id)
	s.players[o2.ctl].phased.erase(id)
	s.players[o2.ctl].battlefield.append(id)
	o2.zone = "battlefield"
	_log("%s phases in." % cname(id))
	_recount_fx()


# "creatures with flying don't untap during their controllers' untap steps" (Energy Storm, Blizzard),
# "creatures with power 3 or greater don't untap …" (Meekstone)
func _kw_untap_lock(id: String) -> bool:
	if not is_creature(id):
		return false
	for src in battlefield():
		for st in abil_of(src).statics:
			if st.kind == "no_untap_kw" and has_kw(id, st.kw):
				return true
			if st.kind == "no_untap_filter" and matches(id, st.filter, obj(id).ctl, src):
				return true
	return false


# Winter Orb (while untapped): one land; Smoke: one creature.
func _untap_limits() -> Dictionary:
	var out = {}
	for src in battlefield():
		for st in abil_of(src).statics:
			if st.kind == "untap_limit" and not (st.get("if_untapped", false) and obj(src).tapped):
				out[st.type] = min(int(out.get(st.type, 99)), int(st.n))
	return out


func _counter_lock(id: String) -> bool:
	for st in abil_of(id).statics:
		if st.kind == "no_untap_counter" and int(obj(id).ctr.get(st.counter, 0)) > 0:
			return true
	return false


func _fire_delayed(when: String) -> void:
	var keep = []
	for d in s.delayed:
		if d.when == when and (int(d.turn) < s.turn or when in ["end_combat", "next_end"]):
			_queue_trigger(d.id, d.effects, false, "delayed", d.p, {"that": d.get("that", "")})
		else:
			keep.append(d)
	s.delayed = keep


# ================================================================ triggers
func _trigger_self(id: String, event: String, extra: Dictionary = {}) -> void:
	for ab in abil_of(id).abilities:
		if ab.kind == "triggered" and ab.event == event:
			if ab.has("if") and not _if_holds(ab["if"], id):
				continue
			_queue_trigger(id, ab.effects, ab.optional, event, -1, extra)


# Triggers on every permanent watching for something that happened elsewhere ("whenever a land enters",
# "whenever a creature dies", "whenever an opponent draws a card" …). f_id: the object the trigger's
# filter is checked against; opp_of: only permanents controlled by an opponent of that player.
func _fire_all(event: String, extra: Dictionary, f_id: String = "", opp_of: int = -1) -> void:
	if not _watched(event):
		return
	for src in battlefield():
		if opp_of >= 0 and obj(src).ctl == opp_of:
			continue
		for ab in abil_of(src).abilities:
			if ab.kind != "triggered" or ab.event != event:
				continue
			if ab.has("filter") and f_id != "" and not matches(f_id, ab.filter, obj(src).ctl, src):
				continue
			if ab.has("if") and not _if_holds(ab["if"], src):
				continue
			_queue_trigger(src, ab.effects, ab.optional, event, -1, extra)


# Intervening "if" clauses: "if self is tapped", "if no creatures are on the battlefield" …
func _if_holds(c: Dictionary, id: String) -> bool:
	var o = obj(id)
	match String(c.kind):
		"tapped": return o.tapped
		"untapped": return not o.tapped
		"no_creatures": return not battlefield().any(func(x): return is_creature(x))
		"no_counter": return int(o.ctr.get(c.counter, 0)) == 0
		"has_counter": return int(o.ctr.get(c.counter, 0)) > 0
		"opp_more_lands":
			var mine = s.players[o.ctl].battlefield.filter(func(x): return is_type(x, "Land")).size()
			var theirs = s.players[opp(o.ctl)].battlefield.filter(func(x): return is_type(x, "Land")).size()
			return theirs > mine
		"attacked_or_blocked":
			return not s.combat.is_empty() and (id in s.combat.get("attackers", []) or s.combat.get("blocks", {}).has(id))
		"dealt_opp": return int(o.get("dealt_opp_turn", -1)) == s.turn
		"didnt_attack": return int(o.get("attacked_turn", -1)) != s.turn and int(o.get("ctl_turn", -1)) != s.turn
	return true


func _queue_trigger(id: String, effects: Array, optional: bool, why: String, p: int = -1, extra: Dictionary = {}) -> void:
	s.trig_queue.append({"id": id, "p": p if p >= 0 else obj(id).ctl, "effects": effects, "optional": optional, "why": why, "targets": null, "asked": false, "extra": extra})


# Put waiting triggers on the stack, active player's first; ask for targets / "you may" as needed.
func _flush_triggers() -> void:
	while not s.trig_queue.is_empty() and s.question == null:
		s.trig_queue.sort_custom(func(x, y): return int(x.p == s.active) > int(y.p == s.active))
		var t: Dictionary = s.trig_queue[0]
		var specs = target_specs(t.effects)
		if t.optional and not t.asked:
			s.question = {"kind": "may", "p": t.p, "why": "%s: use this ability?" % cname(t.id)}
			return
		if not specs.is_empty() and t.targets == null:
			var opts = legal_targets(specs[0], t.p, t.id)
			if opts.is_empty():
				s.trig_queue.pop_front()
				_log("%s's ability has no legal target." % cname(t.id))
				continue
			s.question = {"kind": "targets", "p": t.p, "spec": specs[0], "why": "%s: choose a target" % cname(t.id)}
			return
		s.trig_queue.pop_front()
		var entry = {"kind": "ability", "id": t.id, "p": t.p, "effects": t.effects, "targets": t.targets if t.targets != null else [], "x": 0, "trigger": t.why}
		_targeted(entry.targets)
		entry.merge(t.get("extra", {}))
		s.stack.append(entry)
		_log("Trigger: %s (%s)." % [cname(t.id), t.why])
		s.priority = s.active
		s.passes = 0


func _do_answer(p: int, m: Dictionary) -> Dictionary:
	var q = s.question
	if q == null:
		return _no("Nothing to answer.")
	match String(q.kind):
		"may":
			var t: Dictionary = s.trig_queue[0]
			s.question = null
			if m.get("yes", false):
				t.asked = true
			else:
				s.trig_queue.pop_front()
				_log("%s chooses not to use %s." % [s.players[p].name, cname(t.id)])
		"targets":
			var tg = m.get("target")
			if not is_legal_target(q.spec, tg, p, s.trig_queue[0].id):
				return _no("That target isn't legal.")
			s.trig_queue[0].targets = [tg]
			s.question = null
		"discard":
			var ids: Array = m.get("ids", [])
			if ids.size() != int(q.n):
				return _no("Choose exactly %d." % q.n)
			for id in ids:
				if not (id in s.players[p].hand):
					return _no("That card isn't in your hand.")
			for id in ids:
				discard_card(id)
			_log("%s discards %s." % [s.players[p].name, ", ".join(ids.map(func(x): return cname(x)))])
			s.question = null
		"choose":
			var ch = String(m.get("choice", ""))
			if not (ch in q.options):
				return _no("Choose one of: " + ", ".join(q.options))
			s.question = null
			if q.get("set", "") in ["gain_kw", "lose_kw"]:
				_apply({"op": "pump", "what": {"ref": "obj", "id": q.id}, "p": 0, "t": 0, "kw": [ch] if q.set == "gain_kw" else [], "lose": [ch] if q.set == "lose_kw" else []}, {"id": q.id, "p": p, "targets": [], "x": 0}, null)
				_log("%s: %s %s %s." % [s.players[p].name, cname(q.id), "gains" if q.set == "gain_kw" else "loses", ch])
			elif q.get("set", "") == "recolor":
				var parts = ch.split(">")
				obj(q.id)["swap"] = {"from": parts[0], "to": parts[1]}
				_log("%s changes %s's text: %s becomes %s, and it gains cumulative upkeep {1}." % [s.players[p].name, cname(q.id), parts[0], parts[1]])
			elif q.get("set", "") == "consult":
				var lib: Array = s.players[p].library
				var gone = 0
				for k in 6:
					if lib.is_empty():
						break
					move(lib[0], "exile")
					gone += 1
				var found = ""
				while not lib.is_empty():
					var top: String = lib[0]
					if cname(top) == ch:
						found = top
						move(top, "hand", p)
						break
					move(top, "exile")
					gone += 1
				_log("%s names %s, exiles %d card%s and %s." % [s.players[p].name, ch, gone, "" if gone == 1 else "s", "finds it" if found != "" else "doesn't find it"])
			elif q.get("set", "") == "shuffle_lib":
				if ch == "shuffle":
					_shuffle(s.players[int(q.lib_p)].library)
					_log("%s's library is shuffled." % s.players[int(q.lib_p)].name)
			elif q.get("set", "") == "tapped":
				if ch == "tap":
					tap_obj(q.id)
				else:
					obj(q.id).tapped = false
				_log("%s %ss %s." % [s.players[p].name, ch, cname(q.id)])
			elif q.get("set", "") == "land_type":
				obj(q.id)["chosen_land"] = ch
				_recount_fx()
				_log("%s chooses %s for %s." % [s.players[p].name, ch, cname(q.id)])
			elif q.get("set", "") == "swap":
				var sp2 = ch.split(">")
				obj(q.id)["swap"] = {"from": sp2[0], "to": sp2[1], "cu": false}
				_log("%s changes %s's text: %s becomes %s." % [s.players[p].name, cname(q.id), sp2[0], sp2[1]])
			elif s.objects.has(q.id):
				obj(q.id)["chosen_color"] = ch
				_log("%s chooses %s for %s." % [s.players[p].name, COLOR_NAME.get(ch, ch), cname(q.id)])
		"pay":
			s.question = null
			var run: Dictionary = q.ctx.duplicate()
			if m.get("yes", false):
				if not can_pay_cost(p, q.cost, run.id):
					s.question = q
					return _no("You can't pay that.")
				_pay_cost(p, q.cost, run.id)
				_log("%s pays %s." % [s.players[p].name, cost_text(q.cost)])
				run.effects = q.then
				run.targets = q.get("then_targets", [])
			else:
				_log("%s doesn't pay." % s.players[p].name)
				run.effects = q["else"]
			_apply_effects(run)
		"split":
			var sp: Dictionary = m.get("split", {})
			var total = 0
			for id in sp:
				if not (id in q.ids) or int(sp[id]) < 0:
					return _no("You can't put damage there.")
				total += int(sp[id])
			if total != int(q.n):
				return _no("Divide exactly %d damage." % int(q.n))
			s.combat.splits[q.src] = sp
			s.question = null
			var parts = []
			for id in sp:
				if int(sp[id]) > 0:
					parts.append("%d to %s" % [int(sp[id]), cname(id)])
			_log("%s divides %s's damage: %s." % [s.players[p].name, cname(q.src), ", ".join(parts)])
			if not _ask_split():
				_combat_damage()
		"pick":
			var ids2: Array = m.get("ids", [])
			if ids2.is_empty() and q.get("cancel", false):
				s.question = null
				_log("%s changes their mind." % s.players[p].name)
				return {"ok": true}
			if ids2.size() < int(q.min) or ids2.size() > int(q.n):
				return _no("Choose %d." % int(q.n))
			for id in ids2:
				if not (id in q.ids):
					return _no("You can't choose that.")
			s.question = null
			match String(q.slot):
				"sac", "discard":
					var mv: Dictionary = q.move
					var ch: Dictionary = mv.get("chosen", {})
					ch[q.slot] = ids2
					mv["chosen"] = ch
					var r = _do_cast(p, mv) if q.purpose == "cast" else _do_activate(p, mv)
					if not r.ok:
						return r
				"sac_effect":
					for id in ids2:
						move(id, "graveyard")
					_log("%s sacrifices %s." % [s.players[p].name, ", ".join(ids2.map(func(x): return cname(x)))])
				"to_top":
					move(ids2[0], "library", p)
					_log("%s puts a card on top of their library." % s.players[p].name)
					_ask_to_top(p, int(q.left) - 1, String(q.src_name))
				"arrange":
					var placed: Array = q.placed.duplicate()
					placed.append(ids2[0])
					var remaining: Array = q.ids.filter(func(x): return x != ids2[0])
					if remaining.size() > 1:
						var q2 = q.duplicate()
						q2.ids = remaining
						q2.placed = placed
						q2.erase("rest")
						s.question = q2
					else:
						placed.append_array(remaining)
						var lib3: Array = s.players[int(q.lib_p)].library
						for id in placed:
							lib3.erase(id)
						for k in range(placed.size() - 1, -1, -1):
							lib3.insert(0, placed[k])
						_log("%s puts %d cards back in the order they chose." % [s.players[p].name, placed.size()])
						s.question = {"kind": "choose", "p": p, "id": "", "options": ["keep", "shuffle"], "set": "shuffle_lib", "lib_p": q.lib_p,
							"why": "Keep that order, or shuffle the library?"}
				"dance":
					var cid: String = ids2[0]
					var sp: String = q.spell
					move(cid, "battlefield", p)
					obj(cid).tapped = not q.get("untapped", false)
					move(sp, "battlefield", p)
					obj(sp).attached = cid
					_log("%s returns %s to the battlefield tapped with %s." % [s.players[p].name, cname(cid), cname(sp)])
				"shield":
					s.shields.append({"src": ids2[0], "to": q.to, "turn": s.turn, "half": q.half, "owner": p, "gain": false,
						"redirect": q.get("redirect", false), "keep": q.get("keep", false), "echo": q.get("echo", null), "spell": q.get("spell", "")})
					_log("%s chooses %s as the source." % [s.players[p].name, cname(ids2[0])])
				"clone":
					var sp3: String = q.spell
					if not ids2.is_empty():
						obj(sp3)["orig"] = obj(sp3).card
						obj(sp3).card = obj(ids2[0]).card
						_log("%s enters as a copy of %s." % [obj(sp3).orig, cname(ids2[0])])
					move(sp3, "battlefield", p)
				"coerce":
					var who5: int = obj(ids2[0]).owner
					discard_card(ids2[0])
					_log("%s discards %s." % [s.players[who5].name, cname(ids2[0])])
				"impulse":
					move(ids2[0], "hand", p)
					for id in q.ids:
						if id != ids2[0]:
							move(id, "library", p, false)
					_log("%s puts a card into their hand and %d on the bottom of their library." % [s.players[p].name, q.ids.size() - 1])
				"tutor", "raise":
					if q.slot == "tutor" and q.get("to", "") == "top":
						_shuffle(s.players[p].library)
						for id in ids2:
							move(id, "library", p)
						_log("%s puts a card on top of their library." % s.players[p].name)
						if q.has("rest") and not ids2.is_empty():
							q.rest["last"] = ids2[0]
						ids2 = []
					for id in ids2:
						if q.slot == "tutor":
							move(id, "battlefield" if String(q.to).begins_with("battlefield") else "hand", p)
							if q.to == "battlefield_tapped":
								obj(id).tapped = true
						else:
							move(id, "battlefield" if q.to == "battlefield" else "hand", p)
						_log("%s puts %s into %s." % [s.players[p].name, cname(id), "play" if String(q.to).begins_with("battlefield") else "their hand"])
					if q.slot == "tutor" and q.get("to", "") != "top":
						_shuffle(s.players[p].library)
					if q.has("rest") and not ids2.is_empty():
						q.rest["last"] = ids2[0]
	# effects that were waiting behind the question (a follow-up question carries them on)
	if s.question != null and q.has("rest") and not s.question.has("rest"):
		s.question["rest"] = q.rest
	elif s.question == null and q.has("rest") and not q.rest.effects.is_empty():
		_apply_effects(q.rest)
	return {"ok": true}


# ================================================================ state-based actions
func _settle() -> void:
	for guard in 20:
		var changed = _sba()
		if s.over:
			return
		_flush_triggers()
		if not changed:
			break


func _sba() -> bool:
	var changed = false
	for id in battlefield():
		if not s.objects.has(id) or obj(id).zone != "battlefield":
			continue
		var o = obj(id)
		if is_creature(id):
			if toughness(id) <= 0:
				move(id, "graveyard")
				_log("%s dies (toughness 0 or less)." % cname(id))
				changed = true
			elif o.dmg >= toughness(id) or o.dt:
				destroy(id)
				changed = true
		var ab = abil_of(id)
		for st in ab.statics:
			if st.kind == "sac_no_land" and not _controls_land_type(o.ctl, st.land):
				move(id, "graveyard")
				_log("%s is sacrificed (no %s)." % [cname(id), st.land])
				changed = true
				break
		if o.zone != "battlefield":
			continue
		if (ab.has("enchant") and ab.enchant != null) or ab.get("reanimate", false):
			var a: String = o.attached
			if a == "" or not s.objects.has(a) or obj(a).zone != "battlefield":
				move(id, "graveyard")
				_log("%s goes to the graveyard (nothing to enchant)." % cname(id))
				changed = true
			elif protected_from(a, id) and not ab.statics.any(func(x): return x.get("keeps", false)):
				move(id, "graveyard")
				_log("%s falls off %s (protection)." % [cname(id), cname(a)])
				changed = true
	# Binding Grasp, Dance of the Dead: whoever controls the aura controls the creature
	for id in battlefield():
		if not s.objects.has(id) or obj(id).zone != "battlefield":
			continue
		var want: int = obj(id).owner
		for au in battlefield():
			if obj(au).attached == id and _has_static(au, "control_enchanted"):
				want = obj(au).ctl
		var oc = obj(id)
		if oc.ctl != want:
			s.players[oc.ctl].battlefield.erase(id)
			s.players[want].battlefield.append(id)
			oc.ctl = want
			oc.sick = true
			oc["ctl_turn"] = s.turn
			_remove_from_combat(id)
			_log("%s gains control of %s." % [s.players[want].name, cname(id)])
			changed = true
	var alive = []
	for p in 2:
		var pl: Dictionary = s.players[p]
		if not pl.lost and (pl.life <= 0 or pl.poison >= 10 or pl.drew_empty):
			pl.lost = true
			_log("%s loses (%s)." % [pl.name, "0 or less life" if pl.life <= 0 else ("10 poison" if pl.poison >= 10 else "drew from an empty library")])
		if not pl.lost:
			alive.append(p)
	if alive.size() < 2 and not s.over:
		s.over = true
		s.winner = alive[0] if alive.size() == 1 else -1
		_log("Game over: %s." % ("%s wins" % s.players[s.winner].name if s.winner >= 0 else "draw"))
	return changed
