# mtg_2 card-text parser: Oracle text -> ability objects the engine runs.
# Compositional: a sentence rule for each action ("deal N damage to <objects>")
# plus reusable readers for object phrases, numbers, mana, durations.
# A card is "complete" only when every line was understood.
extends RefCounted

const NUMBERS := {"a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
	"six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10}
const COLOR_WORDS := {"white": "W", "blue": "U", "black": "B", "red": "R", "green": "G"}
const TYPE_WORDS := ["creature", "artifact", "enchantment", "land", "permanent", "spell", "player", "opponent"]
const SIMPLE_KEYWORDS := ["flying", "first strike", "double strike", "trample", "vigilance", "reach",
	"haste", "defender", "deathtouch", "lifelink", "shroud", "hexproof", "indestructible", "fear", "menace"]

static var _re_cache := {}
static var _ctypes := {}     # creature types (kobold, merfolk, zombie …), from data/creature_types.json
const PLURALS := {"elves": "elf", "dwarves": "dwarf", "wolves": "wolf", "merfolk": "merfolk", "werewolves": "werewolf",
	"thieves": "thief", "mice": "mouse", "dryads": "dryad", "lizards": "lizard", "efreet": "efreet", "djinn": "djinn"}
const LAND_TYPES := ["plains", "island", "swamp", "mountain", "forest"]


static func creature_type(w: String) -> String:
	if _ctypes.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/creature_types.json")) if FileAccess.file_exists("res://data/creature_types.json") else []
		for x in d:
			_ctypes[x] = true
		_ctypes["_loaded"] = true
	if PLURALS.has(w):
		return PLURALS[w]
	if _ctypes.has(w):
		return w
	if w.ends_with("s") and _ctypes.has(w.trim_suffix("s")):
		return w.trim_suffix("s")
	return ""

static func _re(pattern: String) -> RegEx:
	if not _re_cache.has(pattern):
		var r = RegEx.new()
		var err = r.compile(pattern)
		assert(err == OK, "bad regex " + pattern)
		_re_cache[pattern] = r
	return _re_cache[pattern]

static func _m(pattern: String, text: String) -> RegExMatch:
	return _re(pattern).search(text)


# ---------------------------------------------------------------- entry point
const Scripts = preload("res://parser/card_scripts.gd")


static func _merge_script(sc: Dictionary, out: Dictionary) -> void:
	for k in ["spell", "abilities", "statics"]:
		if sc.has(k):
			out[k].append_array(sc[k])
	for k in sc.get("set", {}):
		out[k] = sc.set[k]


static func parse(card: Dictionary) -> Dictionary:
	var out = {"keywords": [], "abilities": [], "spell": [], "statics": [], "modes": [], "complete": true, "unparsed": [], "etb_tapped": false, "etb_counters": 0}
	# extras (only present when used): ante, cast_steps, cast_when, flash_sac, extra_cost, etb_counter_kind
	var is_spell = _is_instant_or_sorcery(card)
	var lines = normalize(card).split("\n", false)
	var i = -1
	while i + 1 < lines.size():
		i += 1
		var line = lines[i].strip_edges()
		if line == "":
			continue
		# "choose one —" followed by "• …" lines: a modal spell
		if line == "choose one —" and is_spell:
			var ok = true
			while i + 1 < lines.size() and lines[i + 1].strip_edges().begins_with("• "):
				i += 1
				var msc = Scripts.lookup(lines[i].strip_edges())
				var eff = msc.mode if msc != null and msc.has("mode") else parse_effects(lines[i].strip_edges().substr(2))
				if eff == null:
					ok = false
					out.unparsed.append(lines[i].strip_edges())
				else:
					out.modes.append(eff)
			if not ok or out.modes.is_empty():
				out.complete = false
			continue
		var sc = Scripts.lookup(line)
		if sc != null:
			_merge_script(sc, out)
			continue
		if _try_special_line(line, out, is_spell):
			continue
		var em = _m("^enchant (.+)$", line)
		if em and not em.get_string(1).contains("graveyard"):
			var ef = filter_phrase(em.get_string(1))
			if ef != null:
				out["enchant"] = ef
				continue
		if line == "self enters tapped." or line == "self enters tapped":
			out.etb_tapped = true
			continue
		var ec = _m("^self enters with (\\w+) (\\S+) counters? on it\\.?$", line)
		if ec and number(ec.get_string(1)) != null:
			out.etb_counters = number(ec.get_string(1))
			out["etb_counter_kind"] = ec.get_string(2)
			continue
		if _try_keywords(line, out):
			continue
		var ab = _try_activated(line)
		if ab != null:
			out.abilities.append(ab)
			continue
		var tr = _try_triggered(line)
		if tr != null:
			out.abilities.append(tr)
			continue
		if is_spell:
			var eff = parse_effects(line)
			if eff != null:
				out.spell.append_array(eff)
				continue
		var st = _try_static(line)
		if st != null:
			out.statics.append(st)
			continue
		out.unparsed.append(line)
		out.complete = false
	# an ante card is taken out of the deck before play, so the rest of its text never matters
	if out.get("ante", false):
		out.complete = true
		out.unparsed = []
	return out


# Lines that set a property of the card rather than an ability.
static func _try_special_line(line: String, out: Dictionary, is_spell: bool) -> bool:
	var l = line.trim_suffix(".")
	if l == "remove self from your deck before playing if you're not playing for ante":
		out["ante"] = true
		return true
	var steps = {
		"cast self only during combat before blockers are declared": ["begin_combat", "attackers"],
		"cast self only during combat": ["begin_combat", "attackers", "blockers", "damage", "end_combat"],
		"cast self only during the declare blockers step": ["blockers"],
		"cast self only during the declare attackers step": ["attackers"],
		"cast self only after combat": ["main2", "end"],
		"cast self only before combat": ["upkeep", "draw", "main1"],
		"cast self only before the combat damage step": ["upkeep", "draw", "main1", "begin_combat", "attackers", "blockers"],
		"cast self only during an opponent's upkeep": ["upkeep"],
		"cast self only during your upkeep": ["upkeep"],
	}
	if steps.has(l):
		out["cast_steps"] = steps[l]
		if l.ends_with("opponent's upkeep"):
			out["cast_when"] = "their_turn"
		elif l.ends_with("your upkeep"):
			out["cast_when"] = "your_turn"
		return true
	if l == "cast self only during an opponent's turn after their upkeep step":
		out["cast_when"] = "their_turn"
		out["cast_steps"] = ["draw", "main1", "begin_combat", "attackers", "blockers", "damage", "end_combat", "main2", "end"]
		return true
	if l == "cast self only during your turn":
		out["cast_when"] = "your_turn"
		return true
	if l == "cast self only during an opponent's turn":
		out["cast_when"] = "their_turn"
		return true
	if l.begins_with("you may cast self as though it had flash. if you cast it any time a sorcery couldn't have been cast"):
		out.keywords.append("flash")
		out["flash_sac"] = true
		return true
	var m = _m("^as an additional cost to cast self, (.+)$", l)
	if m:
		var c = _extra_cost(m.get_string(1))
		if c == null:
			return false
		out["extra_cost"] = c
		return true
	m = _m("^when you control no (plains|islands|swamps|mountains|forests), sacrifice self$", l)
	if m:
		var land = m.get_string(1)
		out.statics.append({"kind": "sac_no_land", "land": "plains" if land == "plains" else land.trim_suffix("s")})
		return true
	if l == "as self enters, choose a color":
		out["choose"] = "color"
		return true
	if l == "as self enters, choose an opponent":
		out["choose"] = "opponent"
		return true
	if l == "enchanted creature has protection from the chosen color. this effect doesn't remove self":
		out.statics.append({"kind": "aura_pump", "p": 0, "t": 0, "kw": ["protection from chosen"], "keeps": true})
		return true
	if l == "prevent all damage that would be dealt to enchanted creature by sources of the chosen color":
		out.statics.append({"kind": "aura_prevent_chosen"})
		return true
	var hm = _m("^the chosen player's maximum hand size is (\\w+)$", l)
	if hm and number(hm.get_string(1)) is int:
		out.statics.append({"kind": "max_hand", "n": number(hm.get_string(1))})
		return true
	hm = _m("^self's power and toughness are each equal to (\\d+) plus the number of (.+) the chosen player controls$", l)
	if hm and filter_phrase(hm.get_string(2)) != null:
		out.statics.append({"kind": "pt_count", "base": int(hm.get_string(1)), "filter": filter_phrase(hm.get_string(2))})
		return true
	if l == "self attacks each combat if able":
		out.statics.append({"kind": "must_attack"})
		return true
	m = _m("^self doesn't untap during your untap step if it has an? (\\S+) counter on it$", l)
	if m:
		out.statics.append({"kind": "no_untap_counter", "counter": m.get_string(1)})
		return true
	return false


# "has flying" / "gets +1/+1" / "gets +1/+1 and has trample" -> {p, t, kw}
static func _gives(verb: String, what: String):
	if verb == "has":
		var k = keyword_list(what)
		return null if k == null else {"p": 0, "t": 0, "kw": k}
	var m = _m("^([+-]\\d+)/([+-]\\d+)(?: and has (.+))?$", what)
	if not m:
		return null
	var kws = [] if m.get_string(3) == "" else keyword_list(m.get_string(3))
	return null if kws == null else {"p": int(m.get_string(1)), "t": int(m.get_string(2)), "kw": kws}


# "you control a snow land", "it's attacking", "defending player controls an island", "… and …"
static func _condition(t: String):
	var parts = []
	for c in t.split(" and "):
		c = c.strip_edges()
		var m = _m("^(you|an opponent|defending player) controls? (?:an? |two or more |no )?(.+)$", c)
		if c == "it's attacking" or c == "it's blocking" or c == "it's untapped" or c == "it's tapped":
			parts.append({"state": c.substr(5)})
		elif m:
			var f = filter_phrase(m.get_string(2))
			if f == null:
				return null
			var who = {"you": "you", "an opponent": "opp", "defending player": "defending"}[m.get_string(1)]
			parts.append({"controls": f, "who": who, "none": c.contains(" no ")})
		else:
			return null
	return parts


static func _extra_cost(t: String):
	var c = {"sac": null, "life": 0, "discard": 0}
	for part in t.replace(" and ", ", ").split(", "):
		var p = part.strip_edges()
		var m = _m("^sacrifice (a|an|one|two|three) (.+)$", p)
		if m:
			var f = filter_phrase(m.get_string(2))
			if f == null:
				return null
			c.sac = {"filter": f, "n": number(m.get_string(1))}
			continue
		m = _m("^pay (\\w+) life$", p)
		if m and number(m.get_string(1)) is int:
			c.life = number(m.get_string(1))
			continue
		m = _m("^discard (a|an|one|two) cards?$", p)
		if m:
			c.discard = number(m.get_string(1))
			continue
		return null
	return c


static func _is_instant_or_sorcery(card: Dictionary) -> bool:
	var t = String(card.get("type", ""))
	return t.contains("Instant") or t.contains("Sorcery")


# Lower case, reminder text removed, the card's own name and "this creature" -> "self".
static func normalize(card: Dictionary) -> String:
	var text = String(card.get("text", ""))
	text = _re("\\([^)]*\\)").sub(text, "", true)
	var name = String(card.get("name", ""))
	if name != "":
		text = text.replace(name, "SELF")
		var short = name.split(",")[0]
		if short != name and short.length() > 3:
			text = text.replace(short, "SELF")
	text = text.to_lower()
	text = _re("\\bthis (creature|artifact|enchantment|land|permanent|spell|card|aura)\\b").sub(text, "self", true)
	text = text.replace("enters the battlefield", "enters")
	text = text.replace("’", "'")
	return text


# ---------------------------------------------------------------- keyword lines
static func _try_keywords(line: String, out: Dictionary) -> bool:
	var parts = line.trim_suffix(".").replace(";", ",").split(",")
	var found = []
	for p in parts:
		var k = p.strip_edges()
		var kw = _keyword(k)
		if kw == null:
			return false
		found.append(kw)
	for k in found:
		if k is Dictionary and k.has("unsupported"):
			out.complete = false
			out.unparsed.append(k.unsupported)
		elif k is Dictionary and k.has("ability"):
			out.abilities.append(k.ability)
		else:
			out.keywords.append(k)
	return true


static func _keyword(k: String):
	if k in SIMPLE_KEYWORDS:
		return k
	var m = _m("^protection from (white|blue|black|red|green|artifacts)$", k)
	if m:
		return "protection from " + m.get_string(1)
	m = _m("^((?:snow )?(?:plains|island|swamp|mountain|forest)|legendary land|nonbasic land)walk$", k)
	if m:
		return m.get_string(1) + "walk"
	if k == "protection from creatures":
		return k
	if k == "flanking":
		return "flanking"
	m = _m("^rampage (\\d+)$", k)
	if m:
		return "rampage " + m.get_string(1)
	# cumulative upkeep {1}{U} / cumulative upkeep—pay 2 life: an upkeep trigger
	m = _m("^cumulative upkeep ((?:\\{[0-9wubrgc]+\\})+)$", k)
	if m:
		return {"ability": {"kind": "triggered", "event": "your_upkeep", "optional": false,
			"effects": [{"op": "cumulative", "cost": {"mana": m.get_string(1).to_upper(), "life": 0}}]}}
	m = _m("^cumulative upkeep\\s*[—-]\\s*pay (\\w+) life$", k)
	if m and number(m.get_string(1)) is int:
		return {"ability": {"kind": "triggered", "event": "your_upkeep", "optional": false,
			"effects": [{"op": "cumulative", "cost": {"mana": "", "life": number(m.get_string(1))}}]}}
	m = _m("^cumulative upkeep\\s*[—-]\\s*pay ((?:\\{[0-9wubrgc]+\\})+) and (\\w+) life$", k)
	if m and number(m.get_string(2)) is int:
		return {"ability": {"kind": "triggered", "event": "your_upkeep", "optional": false,
			"effects": [{"op": "cumulative", "cost": {"mana": m.get_string(1).to_upper(), "life": number(m.get_string(2))}}]}}
	m = _m("^cumulative upkeep\\s*[—-]\\s*sacrifice an? (.+)$", k)
	if m and filter_phrase(m.get_string(1)) != null:
		return {"ability": {"kind": "triggered", "event": "your_upkeep", "optional": false,
			"effects": [{"op": "cumulative", "cost": {"mana": "", "life": 0, "sac": {"filter": filter_phrase(m.get_string(1)), "n": 1}}}]}}
	if k == "phasing" or k == "banding":
		return k
	if _m("^(banding|phasing|cumulative upkeep.*|bands with other.*|echo.*|enchant .+|equip .+)$", k):
		return {"unsupported": k}
	return null


# ---------------------------------------------------------------- activated abilities
static func _try_activated(line: String):
	var idx = line.find(": ")
	if idx <= 0:
		return null
	var cost_text = line.substr(0, idx)
	if not (cost_text.contains("{") or cost_text.begins_with("sacrifice") or cost_text.begins_with("pay ") or cost_text.begins_with("remove ") or cost_text.begins_with("discard ") or cost_text.begins_with("put ")):
		return null
	var cost = parse_cost(cost_text)
	if cost == null:
		return null
	var rest = line.substr(idx + 2)
	var ab = {"kind": "activated", "cost": cost, "effects": [], "limit": 0, "sorcery": false, "mana": false}
	var sentences = split_sentences(rest)
	var effect_sentences = []
	for sen in sentences:
		if sen == "activate only once each turn":
			ab.limit = 1
		elif sen == "activate no more than twice each turn":
			ab.limit = 2
		elif sen == "activate no more than three times each turn":
			ab.limit = 3
		elif sen == "activate only as a sorcery":
			ab.sorcery = true
		elif sen == "activate only during your turn":
			ab["needs"] = ab.get("needs", []) + ["your_turn"]
		elif sen == "activate only during your turn and only once each turn":
			ab["needs"] = ab.get("needs", []) + ["your_turn"]
			ab.limit = 1
		elif sen == "activate only during your upkeep":
			ab["needs"] = ab.get("needs", []) + ["your_upkeep"]
		else:
			effect_sentences.append(sen)
	var eff = _effects_from_sentences(effect_sentences)
	if eff == null:
		return null
	ab.effects = eff
	ab.mana = eff.size() == 1 and eff[0].op == "add_mana"
	return ab


static func parse_cost(text: String):
	var cost = {"mana": "", "tap": false, "sac_self": false, "life": 0}
	for part in text.split(", "):
		var p = part.strip_edges()
		var mm = _m("^sacrifice (a|an|one|two|three) (.+)$", p)
		var rm = _m("^remove (a|an|one|two|three|four|five|\\d+) (\\S+) counters? from self$", p)
		if p == "{t}":
			cost.tap = true
		elif p == "sacrifice self":
			cost.sac_self = true
		elif mm and filter_phrase(mm.get_string(2)) != null:
			cost["sac"] = {"filter": filter_phrase(mm.get_string(2)), "n": number(mm.get_string(1))}
		elif rm:
			cost["remove"] = {"kind": rm.get_string(2), "n": number(rm.get_string(1))}
		elif _m("^discard (a|one) cards?$", p):
			cost["discard"] = 1
		elif _m("^put an? ([+-]\\d+/[+-]\\d+) counter on self$", p):
			cost["put"] = _m("^put an? ([+-]\\d+/[+-]\\d+) counter on self$", p).get_string(1)
		elif _m("^pay (\\d+) life$", p):
			cost.life = int(_m("^pay (\\d+) life$", p).get_string(1))
		elif _m("^(\\{[0-9wubrgcx]+\\})+$", p):
			cost.mana += p.to_upper()
		else:
			return null
	return cost


# ---------------------------------------------------------------- triggered abilities
const TRIGGERS := [
	["^when self enters, (.+)$", "enters"],
	["^at the beginning of each player's upkeep, (.+)$", "each_upkeep"],
	["^at the beginning of the chosen player's upkeep, (.+)$", "chosen_upkeep"],
	["^at the beginning of each opponent's upkeep, (.+)$", "opp_upkeep"],
	["^at the beginning of the upkeep of enchanted (?:creature|land|artifact|enchantment|permanent)'s controller, (.+)$", "enchanted_upkeep"],
	["^at the beginning of your draw step, (.+)$", "your_draw"],
	["^at the beginning of the end step, (.+)$", "each_end"],
	["^at the beginning of each player's end step, (.+)$", "each_end"],
	["^whenever self blocks or becomes blocked, (.+)$", "blocks_or_blocked"],
	["^whenever self attacks and isn't blocked, (.+)$", "unblocked"],
	["^whenever self deals damage to a player, (.+)$", "dmg_player"],
	["^whenever self deals damage to an opponent, (.+)$", "dmg_player"],
	["^whenever self deals damage, (.+)$", "dmg_any"],
	["^when self becomes the target of a spell or ability, (.+)$", "targeted"],
	["^when self dies, (.+)$", "dies"],
	["^when self is put into a graveyard from the battlefield, (.+)$", "dies"],
	["^when self leaves the battlefield, (.+)$", "leaves"],
	["^at the beginning of your upkeep, (.+)$", "your_upkeep"],
	["^at the beginning of each upkeep, (.+)$", "each_upkeep"],
	["^at the beginning of your end step, (.+)$", "your_end"],
	["^at the beginning of each end step, (.+)$", "each_end"],
	["^whenever self attacks or blocks, (.+)$", "attacks_or_blocks"],
	["^whenever self attacks, (.+)$", "attacks"],
	["^whenever self blocks, (.+)$", "blocks"],
	["^whenever self becomes blocked, (.+)$", "becomes_blocked"],
	["^whenever self deals combat damage to a player, (.+)$", "combat_damage_player"],
	["^whenever self deals combat damage to an opponent, (.+)$", "combat_damage_player"],
	["^at the beginning of each player's draw step, (.+)$", "each_draw"],
	["^whenever self becomes tapped, (.+)$", "tapped"],
	["^whenever enchanted land becomes tapped, (.+)$", "enchanted_tapped"],
	["^whenever self is dealt damage, (.+)$", "dealt_damage"],
	["^whenever enchanted creature deals damage, (.+)$", "enchanted_dmg"],
	["^when enchanted creature dies, (.+)$", "enchanted_dies"],
	["^at end of combat, (.+)$", "end_combat"],
	["^whenever a creature dealt damage by self this turn dies, (.+)$", "damaged_dies"],
	["^whenever a creature dies, (.+)$", "creature_dies"],
	["^whenever a land is put into a graveyard from the battlefield, (.+)$", "land_dies"],
	["^whenever a land enters, (.+)$", "land_enters"],
	["^whenever a player taps a land for mana, (.+)$", "land_mana"],
	["^whenever an opponent draws a card, (.+)$", "opp_draws"],
	["^whenever you're dealt damage, (.+)$", "you_dealt"],
]

# Intervening "if" clauses at the start of a trigger's body.
const TRIGGER_IFS := [
	["^if self is tapped, ", {"kind": "tapped"}],
	["^if self is untapped, ", {"kind": "untapped"}],
	["^if no creatures are on the battlefield, ", {"kind": "no_creatures"}],
	["^if an opponent controls more lands than you, ", {"kind": "opp_more_lands"}],
	["^if self attacked or blocked this combat, ", {"kind": "attacked_or_blocked"}],
	["^if self dealt damage to an opponent this turn, ", {"kind": "dealt_opp"}],
]

static func _try_triggered(line: String):
	# "whenever a player casts a red spell, …" / "whenever an opponent casts a white spell, …"
	var cm = _m("^whenever (a player|an opponent|you) casts? an? (white|blue|black|red|green|artifact|creature|instant|sorcery|enchantment) spell, (.+)$", line)
	if cm:
		var eff0 = _trigger_body(cm.get_string(3))
		if eff0 == null:
			return null
		var who = {"a player": "any", "an opponent": "opp", "you": "you"}[cm.get_string(1)]
		var what = cm.get_string(2)
		var tr0 = {"kind": "triggered", "event": "cast", "optional": eff0[0], "effects": eff0[1], "caster": who}
		if COLOR_WORDS.has(what):
			tr0["color"] = COLOR_WORDS[what]
		else:
			tr0["spell_type"] = what
		return tr0
	# "whenever self blocks or becomes blocked by a non-wall creature, destroy that creature at end of combat"
	var bm = _m("^whenever self blocks or becomes blocked by (?:a |an )?(.+?), (.+)$", line)
	if bm:
		var f = filter_phrase(bm.get_string(1))
		var eff1 = _trigger_body(bm.get_string(2))
		if f == null or eff1 == null:
			return null
		return {"kind": "triggered", "event": "block_pair", "filter": f, "optional": eff1[0], "effects": eff1[1]}
	# "whenever a forest an opponent controls becomes tapped, …" (Lifetap)
	var lm = _m("^whenever an? (.+?) becomes tapped, (.+)$", line)
	if lm and not lm.get_string(1).begins_with("self") and not lm.get_string(1).begins_with("enchanted"):
		var lf = filter_phrase(lm.get_string(1))
		var eff2 = _trigger_body(lm.get_string(2))
		if lf == null or eff2 == null:
			return null
		return {"kind": "triggered", "event": "land_tapped", "filter": lf, "optional": eff2[0], "effects": eff2[1]}
	for t in TRIGGERS:
		var m = _m(t[0], line)
		if m:
			var body = m.get_string(1)
			var cond = null
			for ti in TRIGGER_IFS:
				var im = _m(ti[0], body)
				if im:
					cond = ti[1]
					body = body.substr(im.get_end())
					break
			var cm2 = _m("^if there are no (\\S+) counters on self, ", body)
			if cm2:
				cond = {"kind": "no_counter", "counter": cm2.get_string(1)}
				body = body.substr(cm2.get_end())
			var eff = _trigger_body(body)
			if eff == null:
				return null
			var tr = {"kind": "triggered", "event": t[1], "optional": eff[0], "effects": eff[1]}
			if cond != null:
				tr["if"] = cond
			return tr
	return null


# [optional, effects] — "you may X" is optional, except "you may pay …" which is a payment
static func _trigger_body(body: String):
	var optional = false
	if body.begins_with("you may ") and not body.begins_with("you may pay "):
		optional = true
		body = body.substr(8)
	var eff = _effects_from_sentences(split_sentences(body))
	return null if eff == null else [optional, eff]


# ---------------------------------------------------------------- statics
static func _try_static(line: String):
	var l = line.trim_suffix(".")
	var m = _m("^(other )?creatures you control get ([+-]\\d+)/([+-]\\d+)$", l)
	if m:
		return {"kind": "anthem", "others": m.get_string(1) != "", "who": "you", "p": int(m.get_string(2)), "t": int(m.get_string(3))}
	m = _m("^(white|blue|black|red|green) creatures get ([+-]\\d+)/([+-]\\d+)$", l)
	if m:
		return {"kind": "anthem", "others": false, "who": "all", "color": COLOR_WORDS[m.get_string(1)], "p": int(m.get_string(2)), "t": int(m.get_string(3))}
	m = _m("^(other )?(white|blue|black|red|green) creatures you control get ([+-]\\d+)/([+-]\\d+)$", l)
	if m:
		return {"kind": "anthem", "others": m.get_string(1) != "", "who": "you", "color": COLOR_WORDS[m.get_string(2)], "p": int(m.get_string(3)), "t": int(m.get_string(4))}
	if l == "self can't block":
		return {"kind": "cant_block"}
	# conditional: "self has trample as long as you control a snow land", "… has first strike as long as it's attacking"
	m = _m("^(self|enchanted creature) (has|gets) (.+?) as long as (.+)$", l)
	if m:
		var gives = _gives(m.get_string(2), m.get_string(3))
		var cond = _condition(m.get_string(4))
		if gives != null and cond != null:
			gives["kind"] = "cond"
			gives["who"] = "self" if m.get_string(1) == "self" else "enchanted"
			gives["cond"] = cond
			return gives
	# lords: "other kobold creatures you control have first strike", "wall creatures you control get +1/+0 and have banding",
	# "other merfolk get +1/+1 and have islandwalk", "all creatures have haste", "creatures with flying get +1/+1"
	m = _m("^(other )?(?:all )?(.+?) (get [+-]\\d+/[+-]\\d+(?: and have .+)?|have .+)$", l)
	if m and not m.get_string(2).begins_with("self") and not m.get_string(2).begins_with("enchanted"):
		var subj = m.get_string(2)
		var fl = null
		if subj in ["creatures", "creature"]:
			fl = {"types": ["creature"], "colors": [], "not_colors": [], "not_types": []}
		else:
			fl = filter_phrase(subj)
		var verb = m.get_string(3)
		var g2 = null
		var gm = _m("^get ([+-]\\d+)/([+-]\\d+)(?: and have (.+))?$", verb)
		if gm:
			var kws = [] if gm.get_string(3) == "" else keyword_list(gm.get_string(3))
			if kws != null:
				g2 = {"p": int(gm.get_string(1)), "t": int(gm.get_string(2)), "kw": kws}
		else:
			var kws2 = keyword_list(verb.substr(5))
			if kws2 != null:
				g2 = {"p": 0, "t": 0, "kw": kws2}
		if fl != null and g2 != null and fl.types.has("creature") or fl != null and g2 != null and fl.types.has("wall"):
			return {"kind": "anthem", "others": m.get_string(1) != "", "who": String(fl.get("controller", "all")).replace("opp", "opp"),
				"filter": fl, "p": g2.p, "t": g2.t, "kw": g2.kw}
	m = _m("^creatures with (flying|.+walk) don't untap during their controllers' untap steps$", l)
	if m:
		return {"kind": "no_untap_kw", "kw": m.get_string(1)}
	# "creatures with power 3 or greater don't untap …" (Meekstone), "blue creatures don't untap …"
	m = _m("^(.+?) don't untap during their controllers' untap steps$", l)
	if m and _blocker_filter(m.get_string(1)) != null:
		return {"kind": "no_untap_filter", "filter": _blocker_filter(m.get_string(1))}
	# land types: "nonbasic lands are mountains" (Blood Moon), "all mountains are plains" (Conversion),
	# "enchanted land is a swamp" (Evil Presence), "enchanted land is the chosen type"
	m = _m("^(?:all )?(nonbasic lands|plains|islands|swamps|mountains|forests) are (plains|islands|swamps|mountains|forests)$", l)
	if m:
		var to = _land_type_word(m.get_string(2))
		if m.get_string(1) == "nonbasic lands":
			return {"kind": "land_type_all", "nonbasic": true, "to": to}
		return {"kind": "land_type_all", "from": _land_type_word(m.get_string(1)), "to": to}
	m = _m("^enchanted land is an? (plains|island|swamp|mountain|forest)$", l)
	if m:
		return {"kind": "land_type_enchanted", "to": _land_type_word(m.get_string(1))}
	if l == "enchanted land is the chosen type":
		return {"kind": "land_type_enchanted"}
	if l == "enchanted creature can attack as though it had haste":
		return {"kind": "aura_pump", "p": 0, "t": 0, "kw": ["haste"]}
	m = _m("^creatures with (plains|island|swamp|mountain|forest)walk can be blocked as though they didn't have \\1walk$", l)
	if m:
		return {"kind": "walk_off", "land": m.get_string(1)}
	m = _m("^self gets ([+-]\\d+)/([+-]\\d+) for each aura attached to it$", l)
	if m:
		return {"kind": "pump_per_aura", "p": int(m.get_string(1)), "t": int(m.get_string(2))}
	m = _m("^self gets ([+-]\\d+)/([+-]\\d+) as long as an opponent controls an? (white|blue|black|red|green) permanent$", l)
	if m:
		return {"kind": "pump_if_opp_color", "p": int(m.get_string(1)), "t": int(m.get_string(2)), "color": COLOR_WORDS[m.get_string(3)]}
	if l == "self can't be the target of aura spells":
		return {"kind": "no_aura_target"}
	m = _m("^self can't attack if defending player controls an untapped creature with power (\\d+) or greater$", l)
	if m:
		return {"kind": "attack_unless_no_big", "power": int(m.get_string(1))}
	m = _m("^damage that would reduce your life total to less than (\\d+) reduces it to \\1 instead$", l)
	if m:
		return {"kind": "life_floor", "n": int(m.get_string(1))}
	m = _m("^attacking creatures you control get ([+-]\\d+)/([+-]\\d+)$", l)
	if m:
		return {"kind": "anthem", "others": false, "who": "you", "attacking": true, "p": int(m.get_string(1)), "t": int(m.get_string(2))}
	m = _m("^self can't block (white|blue|black|red|green) creatures with power (\\d+) or greater$", l)
	if m:
		return {"kind": "cant_block_power", "power": int(m.get_string(2)), "color": COLOR_WORDS[m.get_string(1)]}
	# "self's power is equal to the number of other rats on the battlefield", "self's toughness is equal to the number of forests you control"
	m = _m("^self's (power|toughness|power and toughness are each) (?:is )?equal to (?:(\\d+) plus )?the number of (other )?(.+?) (on the battlefield|you control)$", l)
	if m:
		var what = m.get_string(4)
		var f = {"types": ["creature"], "subtype": what.trim_suffix("s").capitalize()} if what == "rats" or what.begins_with("creatures named") else filter_phrase(what)
		if what.begins_with("creatures named self"):
			f = {"types": ["creature"], "named_self": true}
		if f == null:
			f = _card_filter(what.trim_suffix("s"))
		if f == null:
			return null
		var part = m.get_string(1)
		return {"kind": "pt_count", "base": int(m.get_string(2)) if m.get_string(2) != "" else 0, "filter": f, "other": m.get_string(3) != "",
			"who": "you" if m.get_string(5) == "you control" else "all", "p": part != "toughness", "t": part != "power"}
	if l == "self can't be blocked":
		return {"kind": "unblockable"}
	if l == "self doesn't untap during your untap step":
		return {"kind": "no_untap"}
	if l == "self can't attack":
		return {"kind": "cant_attack"}
	if l == "you may choose not to untap self during your untap step":
		return {"kind": "may_not_untap"}
	m = _m("^enchanted creature gets ([+-]\\d+)/([+-]\\d+)(?: and has (.+))?$", l)
	if m:
		var kws = keyword_list(m.get_string(3)) if m.get_string(3) != "" else []
		if kws == null:
			return null
		return {"kind": "aura_pump", "p": int(m.get_string(1)), "t": int(m.get_string(2)), "kw": kws}
	m = _m("^enchanted (?:creature|artifact|permanent) has (.+?)(?:\\. this effect doesn't remove self)?$", l)
	if m:
		var kws = keyword_list(m.get_string(1))
		return null if kws == null else {"kind": "aura_pump", "p": 0, "t": 0, "kw": kws, "keeps": l.ends_with("doesn't remove self")}
	if l == "enchanted creature can't attack or block" or l == "enchanted creature can't attack or block, and its activated abilities can't be activated":
		return {"kind": "aura_pacify", "abilities": l.ends_with("activated")}
	if l == "enchanted creature can't attack":
		return {"kind": "aura_cant_attack"}
	if l == "enchanted creature can't block":
		return {"kind": "aura_cant_block"}
	if l == "enchanted creature doesn't untap during its controller's untap step":
		return {"kind": "aura_no_untap"}
	m = _m("^self can't be blocked by (.+)$", l)
	if m:
		var f = _blocker_filter(m.get_string(1))
		return null if f == null else {"kind": "cant_be_blocked_by", "filter": f}
	m = _m("^self can't block creatures with power (\\d+) or greater$", l)
	if m:
		return {"kind": "cant_block_power", "power": int(m.get_string(1))}
	m = _m("^self can't attack unless defending player controls an? (plains|island|swamp|mountain|forest)$", l)
	if m:
		return {"kind": "attack_needs_land", "land": m.get_string(1)}
	return null


# "walls", "artifact creatures", "creatures with power 3 or greater", "black creatures"
static func _blocker_filter(s: String):
	var m = _m("^creatures with power (\\d+) or greater$", s)
	if m:
		return {"types": ["creature"], "power_ge": int(m.get_string(1)), "colors": [], "not_colors": [], "not_types": []}
	m = _m("^more than one creature$", s)
	if m:
		return null
	return filter_phrase(s)


# ---------------------------------------------------------------- effects
static func split_sentences(text: String) -> Array:
	var out = []
	for s in text.strip_edges().trim_suffix(".").split(". "):
		var t = s.strip_edges().trim_suffix(".")
		if t != "":
			out.append(t)
	return out


static func parse_effects(line: String):
	return _effects_from_sentences(split_sentences(line))


static func _effects_from_sentences(sentences: Array):
	var out = []
	var i = -1
	while i + 1 < sentences.size():
		i += 1
		var sen: String = sentences[i]
		var pm = _m("^you may pay ((?:\\{[0-9wubrgcx]+\\})+|\\w+ life)$", sen)
		if pm and i + 1 < sentences.size() and String(sentences[i + 1]).begins_with("if you do, "):
			var then = parse_sentence(String(sentences[i + 1]).substr(11))
			if then == null:
				return null
			out.append({"op": "may_pay", "cost": _pay_cost(pm.get_string(1)), "then": then})
			i += 1
			continue
		# modifiers that change the previous effect
		if sen in ["it can't be regenerated", "they can't be regenerated", "that creature can't be regenerated"] and out.size() > 0 and out[-1].op in ["destroy", "damage"]:
			out[-1]["no_regen"] = true
			continue
		var eff = parse_sentence(sen)
		if eff == null:
			return null
		out.append_array(eff)
	return out


# One sentence -> one or more effects, or null when not understood.
static func parse_sentence(sen: String):
	var m: RegExMatch
	# The Rack / Black Vise
	m = _m("^self deals x damage to that player, where x is (?:the number of cards in their hand minus (\\d+)|(\\d+) minus the number of cards in their hand)$", sen)
	if m:
		var amt = {"hand_of": "that_player", "minus": int(m.get_string(1))} if m.get_string(1) != "" else {"hand_of": "that_player", "from": int(m.get_string(2))}
		return [{"op": "damage", "amount": amt, "to": {"ref": "that_player"}}]
	# "… unless you pay …": sacrifice / destroy self unless a cost is paid
	m = _m("^(sacrifice|destroy) (self|it) unless you (.+)$", sen)
	if m:
		var c = _unless_cost(m.get_string(3))
		if c == null:
			return null
		return [{"op": "unless", "cost": c, "payer": {"ref": "you"}, "else": [{"op": "sacrifice_self"} if m.get_string(1) == "sacrifice" else {"op": "destroy", "what": {"ref": "self"}}]}]
	m = _m("^counter target spell unless its controller pays ((?:\\{[0-9wubrgcx]+\\})+)$", sen)
	if m:
		return [{"op": "counter_unless", "what": {"target": true, "kind": "spell", "spell_type": ""}, "cost": {"mana": m.get_string(1).to_upper(), "life": 0}}]
	# counters
	m = _m("^put (a|an|one|two|three|four|five|\\d+|x) (\\S+) counters? on (.+)$", sen)
	if m:
		var who = objects(m.get_string(3))
		var n = number(m.get_string(1))
		return null if who == null or n == null else [{"op": "add_counter", "kind": m.get_string(2), "amount": n, "what": who}]
	m = _m("^remove (a|an|one|two|three|\\d+) (\\S+) counters? from (self|it)$", sen)
	if m:
		return [{"op": "remove_counter", "kind": m.get_string(2), "amount": number(m.get_string(1)), "what": {"ref": "self"}}]
	# poison
	m = _m("^(.+?) gets? (a|an|one|two|three|\\d+) poison counters?$", sen)
	if m:
		var who = players(m.get_string(1))
		return null if who == null else [{"op": "poison", "amount": number(m.get_string(2)), "who": who}]
	# damage to something and to you (Orcish Artillery)
	m = _m("^(?:self|it) deals (\\w+) damage to (.+?) and (\\w+) damage to (you|itself)$", sen)
	if m:
		var who = objects(m.get_string(2))
		var n1 = number(m.get_string(1))
		var n2 = number(m.get_string(3))
		if who == null or n1 == null or n2 == null:
			return null
		return [{"op": "damage", "amount": n1, "to": who}, {"op": "damage", "amount": n2, "to": {"ref": "you"} if m.get_string(4) == "you" else {"ref": "self"}}]
	# Circles of Protection and friends: "the next time a red source of your choice would deal damage to you this turn, prevent that damage"
	m = _m("^the next time (?:an? )?((?:white|blue|black|red|green|artifact)(?: or (?:white|blue|black|red|green))? )?source of your choice( of the chosen color)? would deal damage to (you|any target|target creature|you and/or creatures you control) this turn, (prevent that damage|prevent half that damage, rounded down)$", sen)
	if m:
		var f = {}
		var words = m.get_string(1).strip_edges()
		if words == "artifact":
			f = {"types": ["artifact"]}
		elif words != "":
			var cols = []
			for w in words.split(" or "):
				cols.append(COLOR_WORDS[w])
			f = {"colors": cols}
		if m.get_string(2) != "":
			f = {"chosen": true}
		var to = {"ref": "you_and_creatures"} if m.get_string(3).begins_with("you and") else {"ref": "you"} if m.get_string(3) == "you" else ({"target": true, "kind": "any"} if m.get_string(3) == "any target" else {"target": true, "kind": "object", "filter": {"types": ["creature"], "colors": [], "not_colors": [], "not_types": []}})
		return [{"op": "shield", "filter": f, "to": to, "half": m.get_string(4).begins_with("prevent half")}]
	if sen == "the next time a source of your choice would deal damage this turn, that damage is dealt to that source's controller instead":
		return [{"op": "shield", "filter": {}, "to": {"ref": "anything"}, "half": false, "redirect": true}]
	if sen == "the next time a source of your choice would deal damage to you this turn, instead that source deals that much damage to you and self deals that much damage to that source's controller":
		return [{"op": "shield", "filter": {}, "to": {"ref": "you"}, "half": false, "keep": true, "echo": ""}]
	m = _m("^if damage from an? (white|blue|black|red|green) source is prevented this way, (self deals that much damage to the source's controller|you gain that much life)$", sen)
	if m:
		return [{"op": "shield_gain", "color": COLOR_WORDS[m.get_string(1)], "echo": m.get_string(2).begins_with("self deals")}]
	if sen == "you gain life equal to the damage prevented this way":
		return [{"op": "shield_gain"}]
	if sen == "you gain that much life":
		return [{"op": "gain_life", "amount": {"that_much": true}, "who": {"ref": "you"}}]
	m = _m("^(?:self|it) gets ([+-]\\d+)/([+-]\\d+) until end of turn for each creature blocking it beyond the first$", sen)
	if m:
		return [{"op": "pump", "what": {"ref": "self"}, "p": {"per_extra_blocker": int(m.get_string(1))}, "t": {"per_extra_blocker": int(m.get_string(2))}, "kw": []}]
	m = _m("^put (target .+) on top of its owner's library$", sen)
	if m and objects(m.get_string(1)) != null:
		return [{"op": "to_library", "what": objects(m.get_string(1))}]
	if sen == "self phases out":
		return [{"op": "phase_out", "what": {"ref": "self"}}]
	m = _m("^(?:you may )?tap or untap (target .+)$", sen)
	if m and objects(m.get_string(1)) != null:
		return [{"op": "tap_or_untap", "what": objects(m.get_string(1))}]
	# "look at target player's hand" (Glasses of Urza)
	m = _m("^look at (target player|target opponent)'s hand$", sen)
	if m:
		return [{"op": "look_hand", "who": players(m.get_string(1))}]
	# looting: "draw a card, then discard a card"
	m = _m("^draw (a|one|two|three) cards?, then discard (a|one|two|three) cards?$", sen)
	if m:
		return [{"op": "draw", "amount": number(m.get_string(1)), "who": {"ref": "you"}}, {"op": "discard", "amount": number(m.get_string(2)), "who": {"ref": "you"}}]
	# "target player discards x cards at random", "that player discards their hand"
	m = _m("^(.+?) discards? (a|an|one|two|three|x|\\d+) cards? at random$", sen)
	if m and players(m.get_string(1)) != null:
		return [{"op": "discard", "amount": number(m.get_string(2)), "who": players(m.get_string(1)), "random": true}]
	m = _m("^(.+?) discards? (?:their|his or her) hand$", sen)
	if m and players(m.get_string(1)) != null:
		return [{"op": "discard", "amount": 0, "all": true, "who": players(m.get_string(1))}]
	# "that player draws an additional card" (Howling Mine)
	m = _m("^(.+?) draws? an additional card$", sen)
	if m and players(m.get_string(1)) != null:
		return [{"op": "draw", "amount": 1, "who": players(m.get_string(1))}]
	# "self deals damage to target creature equal to the number of mountains you control"
	m = _m("^(?:self|it) deals damage to (.+?) equal to the number of (.+?) (you|they) control$", sen)
	if m and objects(m.get_string(1)) != null and filter_phrase(m.get_string(2)) != null:
		return [{"op": "damage", "amount": {"count": filter_phrase(m.get_string(2)), "who": "you" if m.get_string(3) == "you" else "that_player"}, "to": objects(m.get_string(1))}]
	# "self deals 8 damage to you unless you pay {g}{g}{g}{g}" (Force of Nature)
	m = _m("^(.+) unless you pay ((?:\\{[0-9wubrgcx]+\\})+)$", sen)
	if m and not m.get_string(1).begins_with("sacrifice") and not m.get_string(1).begins_with("destroy"):
		var then_e = parse_sentence(m.get_string(1))
		if then_e != null and target_free(then_e):
			return [{"op": "unless", "cost": {"mana": m.get_string(2).to_upper(), "life": 0}, "payer": {"ref": "you"}, "else": then_e}]
	# Fog
	if sen == "prevent all combat damage that would be dealt this turn":
		return [{"op": "fog"}]
	# tutors and land searches
	m = _m("^search your library for (?:a|an) (.+?) card(?:s)?, (?:reveal it, )?put (?:that card|it) (onto the battlefield tapped|onto the battlefield|into your hand), then shuffle$", sen)
	if m:
		var f = {"types": []} if m.get_string(1) == "" else _card_filter(m.get_string(1))
		if f == null:
			return null
		return [{"op": "tutor", "filter": f, "to": {"onto the battlefield tapped": "battlefield_tapped", "onto the battlefield": "battlefield", "into your hand": "hand"}[m.get_string(2)]}]
	if sen == "search your library for a card, put that card into your hand, then shuffle":
		return [{"op": "tutor", "filter": {"types": []}, "to": "hand"}]
	# Land Tax: "search your library for up to three basic land cards, reveal them, put them into your hand, then shuffle"
	m = _m("^search your library for up to (\\w+) (.+?) cards, reveal them, put them into your hand, then shuffle$", sen)
	if m and number(m.get_string(1)) is int and _card_filter(m.get_string(2)) != null:
		return [{"op": "tutor", "filter": _card_filter(m.get_string(2)), "to": "hand", "n": number(m.get_string(1))}]
	# graveyard to hand
	m = _m("^return (?:target|a) (.*?)card from your graveyard to your hand$", sen)
	if m:
		var f = {"types": []} if m.get_string(1).strip_edges() == "" else _card_filter(m.get_string(1).strip_edges())
		return null if f == null else [{"op": "raise", "filter": f}]
	# tokens: "create a 1/1 green saproling creature token" (… "with flying")
	m = _m("^create (a|an|one|two|three|four|x) (\\d+)/(\\d+) ((?:(?:white|blue|black|red|green|colorless) (?:and )?)+)(.+?) (?:artifact )?creature tokens?(?: with (.+?))?(?: named \\w+)?$", sen)
	if m:
		var cols = []
		for w in m.get_string(4).split(" ", false):
			if COLOR_WORDS.has(w):
				cols.append(COLOR_WORDS[w])
		var kws = keyword_list(m.get_string(6)) if m.get_string(6) != "" else []
		if kws == null:
			return null
		return [{"op": "token", "amount": number(m.get_string(1)), "p": int(m.get_string(2)), "t": int(m.get_string(3)), "colors": cols, "subtype": m.get_string(5).capitalize(), "kw": kws}]
	# "target creature can't block this turn" / "can't be blocked this turn"
	m = _m("^(.+?) can't block this turn$", sen)
	if m and objects(m.get_string(1)) != null:
		return [{"op": "flag", "flag": "cant_block", "what": objects(m.get_string(1))}]
	m = _m("^(.+?) can't be blocked this turn$", sen)
	if m and objects(m.get_string(1)) != null:
		return [{"op": "flag", "flag": "unblockable", "what": objects(m.get_string(1))}]
	# "destroy that creature at end of combat"
	if sen == "destroy that creature at end of combat":
		return [{"op": "delayed", "when": "end_combat", "effects": [{"op": "destroy", "what": {"ref": "that_creature"}}]}]
	# "sacrifice self"
	if sen == "sacrifice self" or sen == "sacrifice it":
		return [{"op": "sacrifice_self"}]
	# damage
	m = _m("^(?:self|it) deals (\\w+) damage to (.+)$", sen)
	if m:
		var n = number(m.get_string(1))
		var who = objects(m.get_string(2))
		if n == null or who == null:
			return null
		return [{"op": "damage", "amount": n, "to": who}]
	# destroy
	m = _m("^destroy (.+)$", sen)
	if m:
		var who = objects(m.get_string(1))
		return null if who == null else [{"op": "destroy", "what": who}]
	# delayed draw (Ice Age cantrips)
	m = _m("^draw (\\w+) cards? at the beginning of the next turn's upkeep$", sen)
	if m and number(m.get_string(1)) is int:
		return [{"op": "delayed", "when": "next_upkeep", "effects": [{"op": "draw", "amount": number(m.get_string(1)), "who": {"ref": "you"}}]}]
	# draw
	m = _m("^draw (\\w+) cards?$", sen)
	if m and number(m.get_string(1)) != null:
		return [{"op": "draw", "amount": number(m.get_string(1)), "who": {"ref": "you"}}]
	m = _m("^(.+?) draws? (\\w+) cards?$", sen)
	if m:
		var who = players(m.get_string(1))
		var n = number(m.get_string(2))
		return null if who == null or n == null else [{"op": "draw", "amount": n, "who": who}]
	# life
	m = _m("^(.+?) (gains?|loses?) (\\w+) life$", sen)
	if m:
		var who = players(m.get_string(1))
		var n = number(m.get_string(3))
		if who == null or n == null:
			return null
		return [{"op": "gain_life" if m.get_string(2).begins_with("gain") else "lose_life", "amount": n, "who": who}]
	# "target creature loses flying until end of turn", "self gains flying and loses trample until end of turn"
	m = _m("^(.+?) gains? (.+?) and loses? (.+?) until end of turn$", sen)
	if m and objects(m.get_string(1)) != null and keyword_list(m.get_string(2)) != null and keyword_list(m.get_string(3)) != null:
		return [{"op": "pump", "what": objects(m.get_string(1)), "p": 0, "t": 0, "kw": keyword_list(m.get_string(2)), "lose": keyword_list(m.get_string(3))}]
	m = _m("^(.+?) loses? (.+?) until end of turn$", sen)
	if m and objects(m.get_string(1)) != null:
		var lk = keyword_list(m.get_string(2))
		if lk != null:
			return [{"op": "pump", "what": objects(m.get_string(1)), "p": 0, "t": 0, "kw": [], "lose": lk}]
		var ch = _m("^(.+) or (.+)$", m.get_string(2))
		if ch and keyword_list(ch.get_string(1)) != null and keyword_list(ch.get_string(2)) != null:
			return [{"op": "kw_choice", "what": objects(m.get_string(1)), "options": keyword_list(ch.get_string(1)) + keyword_list(ch.get_string(2)), "lose": true}]
	# "self gets -1/-1 and gains your choice of banding, flying, first strike, or trample until end of turn"
	m = _m("^(.+?) (?:gets? ([+-]\\d+)/([+-]\\d+) and )?gains? your choice of (.+?) until end of turn$", sen)
	if m and objects(m.get_string(1)) != null:
		var opts = keyword_list(m.get_string(4).replace(", or ", ", ").replace(" or ", ", "))
		if opts != null:
			var out_c = []
			if m.get_string(2) != "":
				out_c.append({"op": "pump", "what": objects(m.get_string(1)), "p": int(m.get_string(2)), "t": int(m.get_string(3)), "kw": []})
			out_c.append({"op": "kw_choice", "what": objects(m.get_string(1)), "options": opts, "lose": false})
			return out_c
	m = _m("^(.+?) gets? ([+-]\\d+)/([+-]\\d+) until end of turn and can attack this turn as though it didn't have defender$", sen)
	if m and objects(m.get_string(1)) != null:
		var w = objects(m.get_string(1))
		return [{"op": "pump", "what": w, "p": int(m.get_string(2)), "t": int(m.get_string(3)), "kw": []}, {"op": "flag", "flag": "attack_defender", "what": w}]
	m = _m("^(.+?) can attack this turn as though it didn't have defender$", sen)
	if m and objects(m.get_string(1)) != null:
		return [{"op": "flag", "flag": "attack_defender", "what": objects(m.get_string(1))}]
	# pump until end of turn
	m = _m("^(.+?) gets? ([+-]\\w+)/([+-]\\w+)(?: and gains? (.+?))? until end of turn$", sen)
	if m:
		var who = objects(m.get_string(1))
		var kws = keyword_list(m.get_string(4)) if m.get_string(4) != "" else []
		if who == null or kws == null:
			return null
		return [{"op": "pump", "what": who, "p": signed(m.get_string(2)), "t": signed(m.get_string(3)), "kw": kws}]
	m = _m("^(.+?) gains? (.+?) until end of turn$", sen)
	if m:
		var who = objects(m.get_string(1))
		var kws = keyword_list(m.get_string(2))
		if who == null or kws == null:
			return null
		return [{"op": "pump", "what": who, "p": 0, "t": 0, "kw": kws}]
	# counter
	m = _m("^counter target (creature |noncreature |artifact |instant |sorcery )?spell$", sen)
	if m:
		return [{"op": "counter", "what": {"target": true, "kind": "spell", "spell_type": m.get_string(1).strip_edges()}}]
	m = _m("^counter target (white|blue|black|red|green) spell$", sen)
	if m:
		return [{"op": "counter", "what": {"target": true, "kind": "spell", "spell_type": "", "color": COLOR_WORDS[m.get_string(1)]}}]
	m = _m("^(target player|each player|target opponent|that player) mills (a|one|two|three|\\w+) cards?$", sen)
	if m and players(m.get_string(1)) != null and number(m.get_string(2)) is int:
		return [{"op": "mill", "who": players(m.get_string(1)), "amount": number(m.get_string(2))}]
	m = _m("^return target (.*?)card from your graveyard to the battlefield$", sen)
	if m:
		var rf = {"types": []} if m.get_string(1).strip_edges() == "" else _card_filter(m.get_string(1).strip_edges())
		return null if rf == null else [{"op": "raise", "filter": rf, "to": "battlefield"}]
	# bounce
	m = _m("^return (.+?) to (?:its|their) owner'?s'? hands?$", sen)
	if m:
		var who = objects(m.get_string(1))
		return null if who == null else [{"op": "bounce", "what": who}]
	# tap / untap
	m = _m("^(tap|untap) (.+)$", sen)
	if m:
		var who = objects(m.get_string(2))
		return null if who == null else [{"op": m.get_string(1), "what": who}]
	# mana
	m = _m("^add ((?:\\{[wubrgc]\\})+)$", sen)
	if m:
		return [{"op": "add_mana", "options": [mana_letters(m.get_string(1))]}]
	m = _m("^add (\\{[wubrgc]\\}) or (\\{[wubrgc]\\})$", sen)
	if m:
		return [{"op": "add_mana", "options": [mana_letters(m.get_string(1)), mana_letters(m.get_string(2))]}]
	if sen == "add one mana of the chosen color":
		return [{"op": "add_mana", "options": [["chosen"]]}]
	if sen == "add one mana of any color":
		return [{"op": "add_mana", "options": [["W"], ["U"], ["B"], ["R"], ["G"]]}]
	# regenerate
	m = _m("^regenerate (.+)$", sen)
	if m:
		var who = objects(m.get_string(1))
		return null if who == null else [{"op": "regenerate", "what": who}]
	# discard
	m = _m("^(.+?) discards? (\\w+) cards?$", sen)
	if m:
		var who = players(m.get_string(1))
		var n = number(m.get_string(2))
		return null if who == null or n == null else [{"op": "discard", "amount": n, "who": who}]
	# prevention
	m = _m("^prevent the next (\\w+) damage that would be dealt to (.+?) this turn$", sen)
	if m:
		var n = number(m.get_string(1))
		var who = objects(m.get_string(2))
		return null if n == null or who == null else [{"op": "prevent", "amount": n, "to": who}]
	return null


# ---------------------------------------------------------------- phrase readers
static func number(w: String):
	if w.is_valid_int():
		return int(w)
	if NUMBERS.has(w):
		return NUMBERS[w]
	if w == "x":
		return "X"
	return null


static func signed(w: String):
	var sign = -1 if w.begins_with("-") else 1
	var n = number(w.substr(1))
	if n is int:
		return sign * n
	if n is String:
		return "-X" if sign < 0 else "X"
	return 0


static func mana_letters(s: String) -> Array:
	var out = []
	for m in _re("\\{([wubrgc])\\}").search_all(s):
		out.append(m.get_string(1).to_upper())
	return out


static func keyword_list(s: String):
	var out = []
	for part in s.replace(" and ", ", ").split(", "):
		var k = part.strip_edges()
		if k == "":
			continue
		var kw = _keyword(k)
		if kw == null or kw is Dictionary:
			return null
		out.append(kw)
	return out


# players: "you", "target player", "target opponent", "each player", "each opponent", "its controller"
static func players(s: String):
	match s:
		"you": return {"ref": "you"}
		"target player": return {"target": true, "kind": "player"}
		"target opponent": return {"target": true, "kind": "opponent"}
		"each player": return {"ref": "each_player"}
		"each opponent": return {"ref": "each_opponent"}
		"its controller": return {"ref": "target_controller"}
		"that player": return {"ref": "that_player"}
		"defending player": return {"ref": "defending"}
		"enchanted creature's controller": return {"ref": "enchanted_controller"}
		"that land's controller": return {"ref": "that_player"}
	return null


# objects and players an effect acts on.
# "any target", "target nonblack creature", "target creature an opponent controls", "self",
# "each creature without flying", "each creature and each player", "all creatures", "target player"...
static func objects(s: String):
	s = s.strip_edges()
	if s == "self":
		return {"ref": "self"}
	if s == "it":
		return {"ref": "it"}     # the card the effect before acted on, or else self
	if s == "that creature":
		return {"ref": "that_creature"}
	if s == "enchanted creature" or s == "enchanted permanent" or s == "enchanted land":
		return {"ref": "enchanted"}
	if s == "any target" or s == "target creature or player":
		return {"target": true, "kind": "any"}
	var pl = players(s)
	if pl != null:
		return pl
	if s == "each creature and each player":
		return {"ref": "each", "filter": {"types": ["creature"]}, "players": true}
	var ep = _m("^each (.+) and each player$", s)
	if ep and filter_phrase(ep.get_string(1)) != null:
		return {"ref": "each", "filter": filter_phrase(ep.get_string(1)), "players": true}
	var m = _m("^(each|all) (other )?(.+)$", s)
	if m:
		var f = filter_phrase(m.get_string(3))
		if f == null:
			return null
		if m.get_string(2) != "":
			f["other"] = true
		return {"ref": "each", "filter": f}
	m = _m("^target (.+)$", s)
	if m:
		var f = filter_phrase(m.get_string(1))
		if f == null:
			return null
		return {"target": true, "kind": "object", "filter": f}
	m = _m("^(.+) you control$", s)
	if m:
		var f = filter_phrase(m.get_string(1))
		if f == null:
			return null
		f["controller"] = "you"
		return {"ref": "each", "filter": f}
	# bare plurals: "attacking creatures", "white creatures", "blocking creatures"
	if s.ends_with("s") and not s.begins_with("target"):
		var f = filter_phrase(s)
		if f != null:
			return {"ref": "each", "filter": f}
	return null


# "basic land", "creature", "artifact or enchantment", "plains, island, swamp, mountain, or forest"
static func _card_filter(s: String):
	if s == "basic land":
		return {"types": ["land"], "basic": true}
	if _m("^(plains|island|swamp|mountain|forest)$", s):
		return {"types": ["land"], "subtype": s}
	var lm = _m("^(plains|island|swamp|mountain|forest) or (plains|island|swamp|mountain|forest)$", s)
	if lm:
		return {"types": ["land"], "subtypes": [lm.get_string(1), lm.get_string(2)]}
	var f = filter_phrase(s)
	return f


# "{1}{U}" or "2 life"
static func _pay_cost(s: String) -> Dictionary:
	var m = _m("^(\\w+) life$", s)
	if m:
		return {"mana": "", "life": int(number(m.get_string(1)) if number(m.get_string(1)) is int else 0)}
	return {"mana": s.to_upper(), "life": 0}


# what follows "unless you …"
static func _unless_cost(s: String):
	var m = _m("^pay ((?:\\{[0-9wubrgcx]+\\})+)$", s)
	if m:
		return {"mana": m.get_string(1).to_upper(), "life": 0}
	m = _m("^pay (\\w+) life$", s)
	if m and number(m.get_string(1)) is int:
		return {"mana": "", "life": number(m.get_string(1))}
	m = _m("^return (an untapped|a|an|two|two untapped) (plains|island|swamp|mountain|forest|land)s? you control to (?:its|their) owner'?s'? hands?$", s)
	if m:
		var q = m.get_string(1)
		return {"mana": "", "life": 0, "bounce": {"land": m.get_string(2), "n": 2 if q.begins_with("two") else 1, "untapped": q.contains("untapped")}}
	if s == "discard a card at random":
		return {"mana": "", "life": 0, "discard_random": 1}
	m = _m("^sacrifice (a|an|two) (.+)$", s)
	if m and filter_phrase(m.get_string(2)) != null:
		return {"mana": "", "life": 0, "sac": {"filter": filter_phrase(m.get_string(2)), "n": number(m.get_string(1))}}
	return null


# "[qualifiers] type[s] [with/without flying] [you control | an opponent controls | you don't control]"
static func filter_phrase(s: String):
	var f = {"types": [], "colors": [], "not_colors": [], "not_types": []}
	var m = _m("^(.+?) (you control|an opponent controls|you don't control|your opponents control)$", s)
	if m:
		s = m.get_string(1)
		f["controller"] = "you" if m.get_string(2) == "you control" else "opp"
	m = _m("^(.+?) (with|without) (flying)$", s)
	if m:
		s = m.get_string(1)
		f["flying"] = m.get_string(2) == "with"
	m = _m("^(.+?) with power (\\d+) or (less|greater)$", s)
	if m:
		s = m.get_string(1)
		f["power_le" if m.get_string(3) == "less" else "power_ge"] = int(m.get_string(2))
	m = _m("^(\\d+)/(\\d+) (.+)$", s)
	if m:
		s = m.get_string(3)
		f["pt_exact"] = [int(m.get_string(1)), int(m.get_string(2))]
	var words = s.replace(", and ", " | ").replace(" and/or ", " | ").replace(", or ", " | ").replace(", ", " ").replace(" or ", " | ").split(" ")
	var i = 0
	var types = []
	while i < words.size():
		var w = words[i]
		if w == "|":
			pass
		elif COLOR_WORDS.has(w):
			f.colors.append(COLOR_WORDS[w])
		elif w.begins_with("non") and COLOR_WORDS.has(w.substr(3)):
			f.not_colors.append(COLOR_WORDS[w.substr(3)])
		elif w.begins_with("non-") and w.length() > 4:
			f.not_types.append(w.substr(4))
		elif w.begins_with("non") and w.substr(3) in ["artifact", "creature", "land", "enchantment"]:
			f.not_types.append(w.substr(3))
		elif w in ["tapped", "untapped", "attacking", "blocking", "enchanted"]:
			f[w] = true
		elif w == "snow":
			f["snow"] = true
		elif w in ["legendary", "basic", "nonbasic"]:
			f[w] = true
		else:
			var t = w.trim_suffix("s") if w.ends_with("s") and w != "is" and w != "plains" else w
			if t == "wall" and i + 1 < words.size() and words[i + 1].begins_with("creature"):
				f["subtype"] = "wall"           # "wall creatures": walls, not "walls or creatures"
			elif t in ["creature", "artifact", "enchantment", "land", "permanent", "wall"]:
				types.append(t)
			elif t in LAND_TYPES:
				types.append("land")
				f["subtype"] = t
			elif creature_type(w) != "":
				f["subtype"] = creature_type(w)
				if i == words.size() - 1:
					types.append("creature")       # "target goblin", "other merfolk"
			else:
				return null
		i += 1
	if types.is_empty():
		return null
	f.types = types
	return f


# No target anywhere in these effects (a payment's "else" can't ask for one).
static func target_free(effects: Array) -> bool:
	for e in effects:
		for key in ["to", "what", "who"]:
			if e.has(key) and e[key] is Dictionary and e[key].get("target", false):
				return false
	return true


# "mountains" / "swamp" -> "Mountain" / "Swamp"
static func _land_type_word(w: String) -> String:
	var b = w if w == "plains" else w.trim_suffix("s")
	return b.capitalize()
