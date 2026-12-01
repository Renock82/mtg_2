# A simple computer player: picks one legal move for player p.
# Good enough to drive thousands of test games; the real opponent comes later.
extends RefCounted

const HARMFUL = ["damage", "destroy", "bounce", "tap", "counter", "lose_life", "discard"]


static func choose(g, p: int) -> Dictionary:
	match g.pending():
		"mulligan":
			return _mulligan(g, p)
		"question":
			return _answer(g, p)
		"attack":
			var ids = g.legal_attackers(_attackers(g, p))
			return {"t": "attack", "ids": ids, "bands": g.default_bands(ids)}
		"block":
			return {"t": "block", "blocks": g.legal_blocks(_blocks(g, p))}
		"discard":
			var hand: Array = g.s.players[p].hand.duplicate()
			hand.sort_custom(func(a, b): return _value(g, a) > _value(g, b))
			return {"t": "discard", "ids": hand.slice(0, hand.size() - g.hand_limit(p))}
	# priority
	var m = _respond(g, p)
	if m != null:
		return m
	if g.s.active == p and g.s.step in ["main1", "main2"] and g.s.stack.is_empty():
		m = _main_phase(g, p)
		if m != null:
			return m
	return {"t": "pass"}


static func _value(g, id: String) -> int:
	var c: Dictionary = g.card_of(id)
	return int(c.mv) * 2 + (1 if not g.is_land_card(c.name) else 0)


static func _creature_value(g, id: String) -> int:
	return g.power(id) * 2 + g.toughness(id) + g.keywords(id).size()


# Counter an opponent's spell when we can; raise a Circle of Protection against damage coming our way.
static func _respond(g, p: int):
	var sh = _shield_move(g, p)
	if sh != null:
		return sh
	if g.s.stack.is_empty():
		return null
	var top: Dictionary = g.s.stack[-1]
	if top.p == p or top.kind != "spell":
		return null
	for id in g.s.players[p].hand:
		var ab: Dictionary = g.abil_of(id)
		if ab.spell.size() == 1 and ab.spell[0].op == "counter" and g.is_fast(id):
			var m = {"t": "cast", "id": id, "targets": [{"kind": "obj", "id": top.id}]}
			if ab.spell[0].what.get("mv_x", false):
				m["x"] = int(g.card_of(top.id).get("mv", 0))     # Spell Blast
			if g.cast_problem(p, id, m) == "":
				return m
	return null


static func _main_phase(g, p: int):
	var pl: Dictionary = g.s.players[p]
	# 1. a land
	if pl.lands_played == 0:
		for id in pl.hand:
			if g.is_land_card(g.cname(id)):
				return {"t": "land", "id": id}
	# 2. spells, most expensive first
	var hand: Array = pl.hand.duplicate()
	hand.sort_custom(func(a, b): return int(g.card_of(a).mv) > int(g.card_of(b).mv))
	for id in hand:
		if g.is_land_card(g.cname(id)):
			continue
		var ab: Dictionary = g.abil_of(id)
		if ab.spell.size() == 1 and ab.spell[0].op == "counter":
			continue
		if ab.spell.any(func(e): return e.op == "shield"):
			continue
		var mode = 0
		var specs: Array = g.spell_target_specs(id, mode)
		var effects: Array = ab.modes[0] if not ab.modes.is_empty() else ab.spell
		var tg = _pick_targets(g, p, id, specs, effects, ab)
		if tg == null:
			continue
		var x = 0
		if String(g.card_of(id).cost).contains("{X}"):
			x = g.max_x(p, id)
			if x < 1:
				continue
		for k in specs.size():
			if specs[k].get("mv_x", false) and tg[k] is Dictionary and tg[k].kind == "obj":
				x = int(g.card_of(tg[k].id).get("mv", 0))     # Detonate: X is the target's mana value
		if ab.spell.any(func(e): return e.get("balance", false)) and not _balance_helps(g, p):
			continue
		var m = {"t": "cast", "id": id, "targets": tg, "mode": mode, "x": x}
		if g.cast_problem(p, id, m) == "":
			return m
	# 2b. abilities that bring a card back from the graveyard (Ashen Ghoul)
	for id in pl.graveyard:
		var gabl: Array = g.abil_of(id).abilities
		for i in gabl.size():
			if gabl[i].kind == "activated" and gabl[i].get("zone", "") == "graveyard":
				var gm = {"t": "activate", "id": id, "ab": i, "targets": []}
				if g.ability_problem(p, id, i, gm) == "":
					return gm
	# 3. activated abilities that hurt the opponent (pingers, Prodigal Sorcerer)
	for id in pl.battlefield:
		var abl: Array = g.abil_of(id).abilities
		for i in abl.size():
			var ab: Dictionary = abl[i]
			if ab.kind != "activated" or ab.mana or ab.cost.sac_self:
				continue
			var harm = false
			for e in ab.effects:
				# "return this to its owner's hand" (Blinking Spirit) hurts only ourselves
				var aim = e.get("what", e.get("to", {}))
				if e.op in HARMFUL and not (aim is Dictionary and String(aim.get("ref", "")) == "self"):
					harm = true
			if not harm:
				continue
			var tg = _pick_targets(g, p, id, g.target_specs(ab.effects), ab.effects, {})
			if tg == null:
				continue
			var m = {"t": "activate", "id": id, "ab": i, "targets": tg}
			if g.ability_problem(p, id, i, m) == "":
				return m
	return null


# Balance is worth it when the opponent has more lands, creatures and cards than we do.
static func _balance_helps(g, p: int) -> bool:
	var count = func(q):
		var bf: Array = g.s.players[q].battlefield
		return bf.filter(func(x): return g.is_type(x, "Land")).size() + bf.filter(func(x): return g.is_creature(x)).size() * 2 + g.s.players[q].hand.size()
	return count.call(g.opp(p)) > count.call(p) + 2


static func _max_x(g, p: int, cost: String) -> int:
	for x in range(10, 0, -1):
		if g.can_pay(p, cost, x):
			return x
	return 0


# Targets for each spec, or null when the spell isn't worth casting now.
static func _pick_targets(g, p: int, src: String, specs: Array, effects: Array, ab: Dictionary):
	var out = []
	var aura_good = true
	if ab.has("enchant") and ab.enchant != null:
		for st in ab.statics:
			if st.kind in ["aura_pacify", "aura_cant_attack", "aura_cant_block", "aura_no_untap", "control_enchanted", "land_type_enchanted", "aura_no_combat_dmg"] or (st.kind == "aura_pump" and st.p < 0):
				aura_good = false
		# auras whose triggers hurt what they enchant (Earthbind, Creature Bond, Psychic Venom)
		for a2 in ab.abilities:
			if a2.kind == "triggered" and (a2.event in ["enchanted_tapped", "enchanted_dies"] or a2.effects.any(func(e): return e.op == "earthbind")):
				aura_good = false
	var harmful_specs = []
	for e in effects:
		for key in ["to", "what", "who"]:
			if e.has(key) and e[key] is Dictionary and e[key].get("target", false):
				harmful_specs.append(e.op in HARMFUL)
	if specs.size() > harmful_specs.size():   # an aura
		harmful_specs = [not aura_good]
	for i in specs.size():
		var opts: Array = g.legal_targets(specs[i], p, src)
		if opts.is_empty():
			return null
		var harm: bool = harmful_specs[i]
		var best = null
		var best_score = -999
		for t in opts:
			var score = 0
			if t.kind == "player":
				score = 3 if (harm and t.p != p) else (2 if (not harm and t.p == p) else -100)
			else:
				var mine: bool = g.obj(t.id).ctl == p
				if g.obj(t.id).zone == "stack":
					score = -100
				elif harm == mine:
					score = -100
				else:
					score = 5 + (_creature_value(g, t.id) if g.is_creature(t.id) else int(g.card_of(t.id).mv))
					if harm and effects.size() > 0 and effects[0].op == "damage" and g.is_creature(t.id):
						var n = effects[0].amount
						if n is int and g.toughness(t.id) - g.obj(t.id).dmg > n:
							score = -50   # won't kill it
			if score > best_score:
				best_score = score
				best = t
		if best == null or best_score < 0:
			return null
		out.append(best)
	if specs.is_empty():
		# untargeted: don't wipe our own board or pump nothing
		for e in effects:
			if e.op in ["destroy", "damage"] and e.get("what", e.get("to", {})).get("ref", "") == "each":
				var mine = 0
				var theirs = 0
				for id in g.battlefield():
					if g.is_creature(id):
						if g.obj(id).ctl == p: mine += 1
						else: theirs += 1
				if theirs <= mine:
					return null
			if e.op == "pump" and e.what.get("ref", "") == "self":
				return null
	return out


static func _attackers(g, p: int) -> Array:
	var out = []
	var blockers = []
	for id in g.s.players[g.opp(p)].battlefield:
		if g.is_creature(id) and not g.obj(id).tapped:
			blockers.append(id)
	for id in g.s.players[p].battlefield:
		if g.can_attack(id) != "":
			continue
		if g.power(id) <= 0:
			continue
		var safe = true
		for b in blockers:
			if g.power(b) >= g.toughness(id) and g.power(id) < g.toughness(b):
				safe = false
		if safe or blockers.is_empty():
			out.append(id)
	return out


static func _blocks(g, p: int) -> Dictionary:
	var blocks = {}
	var attackers: Array = g.s.combat.attackers.duplicate()
	attackers.sort_custom(func(a, b): return g.power(a) > g.power(b))
	var used = {}
	var incoming = 0
	for a in attackers:
		incoming += g.power(a)
	# every sensible block, best first: safe blocks that kill, then safe blocks, then fair trades.
	# Blocking one member of a band blocks the band, and the blocker takes all of the band's damage.
	var options = []
	for a in attackers:
		var band: Array = g.band_mates(a)
		var band_power = 0
		var spread = 0      # damage the band can soak without losing anyone
		var cheapest = 999
		for m in band:
			band_power += max(0, g.power(m))
			spread += g.toughness(m) - 1
			cheapest = min(cheapest, _creature_value(g, m))
		for b in g.s.players[p].battlefield:
			if g.can_block(b, a) != "":
				continue
			var first = band.size() == 1 and _strikes_first(g, b, a) and g.power(b) >= g.toughness(a)
			var survives: bool = g.toughness(b) > band_power or first
			var kills: bool
			var gain: int
			if band.size() == 1:
				kills = g.power(b) >= g.toughness(a) and not (_strikes_first(g, a, b) and g.power(a) >= g.toughness(b))
				gain = _creature_value(g, a)
			else:
				kills = g.power(b) > spread
				gain = cheapest
			var v = -1
			if survives and kills:
				v = 200 + gain
			elif survives:
				v = 100 + band_power
			elif kills and gain >= _creature_value(g, b):
				v = 10 + gain - _creature_value(g, b)
			if v >= 0:
				options.append([v, b, a])
	options.sort_custom(func(x, y): return x[0] > y[0])
	var covered = {}
	for o in options:
		var b: String = o[1]
		var a: String = o[2]
		if used.has(b) or covered.has(a):
			continue
		blocks[b] = a
		used[b] = true
		for m in g.band_mates(a):
			covered[m] = true
			incoming -= g.power(m)
	# facing lethal: chump the biggest unblocked attackers
	for a in attackers:
		if covered.has(a) or incoming < g.s.players[p].life:
			continue
		for b in g.s.players[p].battlefield:
			if not used.has(b) and g.can_block(b, a) == "":
				blocks[b] = a
				used[b] = true
				for m in g.band_mates(a):
					covered[m] = true
					incoming -= g.power(m)
				break
	# gang blocks: two creatures that together kill an attacker worth more than the one it can take down
	for a in attackers:
		if blocks.values().has(a) or g.band_mates(a).size() > 1:
			continue
		var pair = _gang_block(g, p, a, used)
		if not pair.is_empty():
			for b in pair:
				blocks[b] = a
				used[b] = true
	return blocks


# x deals its combat damage before y can (first strike against a creature without it).
static func _strikes_first(g, x: String, y: String) -> bool:
	var fx = g.has_kw(x, "first strike") or g.has_kw(x, "double strike")
	var fy = g.has_kw(y, "first strike") or g.has_kw(y, "double strike")
	return fx and not fy


# The best pair of untapped blockers that kills attacker a while losing at most one creature worth less than a.
static func _gang_block(g, p: int, a: String, used: Dictionary) -> Array:
	if g.has_kw(a, "trample"):
		return []
	var cands = []
	for b in g.s.players[p].battlefield:
		if not used.has(b) and g.is_creature(b) and not g.obj(b).tapped and g.can_block(b, a) == "":
			cands.append(b)
	var best = []
	var best_loss = _creature_value(g, a)
	for i in cands.size():
		for j in range(i + 1, cands.size()):
			var b1: String = cands[i]
			var b2: String = cands[j]
			# the attacker kills the most valuable blocker it can; first strike stops that one hitting back
			var lost = ""
			for b in [b1, b2]:
				if g.power(a) >= g.toughness(b) and (lost == "" or _creature_value(g, b) > _creature_value(g, lost)):
					lost = b
			var dmg = 0
			for b in [b1, b2]:
				if b == lost and _strikes_first(g, a, b):
					continue
				dmg += g.power(b)
			if dmg < g.toughness(a):
				continue
			var loss = 0 if lost == "" else _creature_value(g, lost)
			if loss < best_loss:
				best_loss = loss
				best = [b1, b2]
	return best


# Keep 2–5 lands in seven (2–4 after a mulligan); stop mulliganing at five cards. On keeping, the
# cards put on the bottom are the extra lands when flooded, otherwise the most expensive spells.
static func _mulligan(g, p: int) -> Dictionary:
	var hand: Array = g.s.players[p].hand
	var n: int = g.mulligans_taken(p)
	var lands = hand.filter(func(x): return g.is_land_card(g.cname(x))).size()
	var good = lands >= 2 and lands <= (5 if n == 0 else 4)
	if not good and n < 2:
		return {"t": "mulligan"}
	var order: Array = hand.duplicate()
	var flooded = lands > 3
	order.sort_custom(func(a, b):
		var la = g.is_land_card(g.cname(a))
		var lb = g.is_land_card(g.cname(b))
		if la != lb:
			return la if flooded else lb
		return int(g.card_of(a).get("mv", 0)) > int(g.card_of(b).get("mv", 0)))
	return {"t": "keep", "bottom": order.slice(0, n)}


static func _answer(g, p: int) -> Dictionary:
	var q: Dictionary = g.s.question
	match String(q.kind):
		"split":
			var sp = {}
			for id in q.default:
				sp[id] = int(q.default[id])
			return {"t": "answer", "split": sp}
		"may":
			return {"t": "answer", "yes": true}
		"targets":
			var opts: Array = g.legal_targets(q.spec, p, g.s.trig_queue[0].id)
			var effects: Array = g.s.trig_queue[0].effects
			var harm = false
			for e in effects:
				if e.op in HARMFUL:
					harm = true
			var pick = opts[0]
			for t in opts:
				var mine: bool = (t.kind == "player" and t.p == p) or (t.kind == "obj" and g.obj(t.id).ctl == p)
				if mine != harm:
					pick = t
					break
			return {"t": "answer", "target": pick}
		"discard":
			var hand: Array = g.s.players[p].hand.duplicate()
			hand.sort_custom(func(a, b): return _value(g, a) < _value(g, b))
			return {"t": "answer", "ids": hand.slice(0, int(q.n))}
		"choose":
			if q.get("set", "") == "tapped":
				return {"t": "answer", "choice": "untap" if g.obj(q.id).ctl == p else "tap"}
			if q.get("set", "") == "shuffle_lib":
				return {"t": "answer", "choice": "keep"}
			if q.get("set", "") == "consult":
				# name the best card still in the library, preferring one with several copies left
				var best_n = q.options[0]
				var best_v = -INF
				for nm in q.options:
					var copies = g.s.players[p].library.filter(func(x): return g.cname(x) == nm)
					if copies.is_empty() or g.is_land_card(nm):
						continue
					var v = _value(g, copies[0]) + copies.size() * 0.5
					if v > best_v:
						best_v = v
						best_n = nm
				return {"t": "answer", "choice": best_n}
			if q.get("set", "") == "land_type":
				# on the opponent's land: a type whose colour they don't play; on ours: the colour our hand needs
				var land: String = g.obj(q.id).attached if g.s.objects.has(q.id) else ""
				var theirs = land != "" and g.obj(land).ctl != p
				var who: int = g.opp(p) if theirs else p
				var cnt = {"W": 0, "U": 0, "B": 0, "R": 0, "G": 0}
				for id in g.s.players[who].hand + g.s.players[who].battlefield:
					for c in g.card_of(id).colors:
						if cnt.has(c):
							cnt[c] += 1
				var col_of = {"Plains": "W", "Island": "U", "Swamp": "B", "Mountain": "R", "Forest": "G"}
				var best_t = q.options[0]
				for t in q.options:
					var better = cnt[col_of[t]] < cnt[col_of[best_t]] if theirs else cnt[col_of[t]] > cnt[col_of[best_t]]
					if better:
						best_t = t
				return {"t": "answer", "choice": best_t}
			if q.get("set", "") == "swap":
				# our permanent: turn its words toward the opponent's main colour; theirs: away from it
				var mine2 = g.s.objects.has(q.id) and g.obj(q.id).ctl == p
				var opp_cols2 = {}
				for id in g.s.players[g.opp(p)].battlefield + g.s.players[g.opp(p)].graveyard:
					for c in g.card_of(id).colors:
						opp_cols2[g.COLOR_NAME[c]] = int(opp_cols2.get(g.COLOR_NAME[c], 0)) + 1
				var pick2 = q.options[0]
				for o in q.options:
					var to_n = int(opp_cols2.get(o.split(">")[1], 0))
					var cur_n = int(opp_cols2.get(pick2.split(">")[1], 0))
					if (mine2 and to_n > cur_n) or (not mine2 and to_n < cur_n):
						pick2 = o
				return {"t": "answer", "choice": pick2}
			if q.get("set", "") == "recolor":
				# turn the enchantment against the opponent's main colour
				var opp_cols = {}
				for id in g.s.players[g.opp(p)].battlefield + g.s.players[g.opp(p)].graveyard:
					for c in g.card_of(id).colors:
						opp_cols[g.COLOR_NAME[c]] = int(opp_cols.get(g.COLOR_NAME[c], 0)) + 1
				var pick = q.options[0]
				for o in q.options:
					if int(opp_cols.get(o.split(">")[1], 0)) > int(opp_cols.get(pick.split(">")[1], 0)):
						pick = o
				return {"t": "answer", "choice": pick}
			if q.id == "" or not g.s.objects.has(q.id):
				return {"t": "answer", "choice": q.options[0]}
			# a mana source picks the colour our hand needs most; anything else the opponent's main colour
			var mana = false
			for ab in g.abil_of(q.id).abilities:
				if ab.kind == "activated" and ab.mana:
					mana = true
			var count = {"W": 0, "U": 0, "B": 0, "R": 0, "G": 0}
			var where: Array = g.s.players[p].hand if mana else g.s.players[g.opp(p)].battlefield + g.s.players[g.opp(p)].graveyard
			for id in where:
				for c in g.card_of(id).colors:
					if count.has(c):
						count[c] += 1
			var best = q.options[0]
			for c in q.options:
				if count.get(c, 0) > count.get(best, 0):
					best = c
			return {"t": "answer", "choice": best}
		"pay":
			return {"t": "answer", "yes": g.can_pay_cost(p, q.cost, q.ctx.id)}
		"pick":
			if q.get("slot", "") == "shield":
				for id in q.ids:     # the engine lists the likeliest threat first
					if not g.s.shields.any(func(x): return x.src == id and int(x.owner) == p):
						return {"t": "answer", "ids": [id]}
				return {"t": "answer", "ids": [q.ids[0]]}
			var ids: Array = q.ids.duplicate()
			var val = func(id):
				return _creature_value(g, id) if g.is_creature(id) and g.obj(id).zone == "battlefield" else _value(g, id)
			ids.sort_custom(func(a, b): return val.call(a) > val.call(b) if q.best else val.call(a) < val.call(b))
			# a land search: prefer a land type we have the fewest of
			if q.get("slot", "") == "tutor" and not ids.is_empty() and g.is_land_card(g.cname(ids[0])):
				var have = {}
				for id in g.s.players[p].battlefield:
					have[g.cname(id)] = int(have.get(g.cname(id), 0)) + 1
				ids.sort_custom(func(a, b): return int(have.get(g.cname(a), 0)) < int(have.get(g.cname(b), 0)))
			var n = int(q.n) if q.best else int(q.min)
			return {"t": "answer", "ids": ids.slice(0, max(n, int(q.min)))}
	return {"t": "answer"}


# Damage about to hit us that a "source of your choice" shield can stop: the opponent's damage spell
# on top of the stack, or an unblocked attacker once blocks are in. One activation per threat.
static func _shield_move(g, p: int):
	var threats = []
	if not g.s.stack.is_empty():
		var top: Dictionary = g.s.stack[-1]
		if int(top.p) != p:
			var effects: Array = top.get("effects", []) if top.kind == "ability" else g.abil_of(top.id).spell
			for e in effects:
				if e.op == "damage":
					var hits_me = false
					for t in top.targets:
						if t is Dictionary and t.kind == "player" and int(t.p) == p:
							hits_me = true
					if e.to.get("ref", "") in ["each_player", "each_opponent"]:
						hits_me = true
					if hits_me:
						threats.append(top.id)
	elif g.s.active != p and g.s.step == "blockers" and g.s.combat.get("blocked", false):
		for a in g.s.combat.attackers:
			if not g.s.combat.was_blocked.get(a, false) and g.power(a) > 0:
				threats.append(a)
	for t in threats:
		if g.s.shields.any(func(x): return x.src == t and int(x.owner) == p):
			continue
		for id in g.s.players[p].battlefield:
			var abl: Array = g.abil_of(id).abilities
			for i in abl.size():
				var ab: Dictionary = abl[i]
				if ab.kind != "activated" or ab.effects.is_empty() or ab.effects[0].op != "shield":
					continue
				if ab.effects[0].to.get("ref", "") != "you":
					continue
				if not (t in g.shield_sources(ab.effects[0].filter, id)):
					continue
				# don't stack two shields on the same threat while the first is still on the stack
				if g.s.stack.any(func(e): return e.kind == "ability" and e.id == id):
					continue
				var m = {"t": "activate", "id": id, "ab": i, "targets": []}
				if g.ability_problem(p, id, i, m) == "":
					return m
	return null
