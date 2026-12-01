# The stronger computer player. It looks ahead: for each sensible choice it plays the game forward
# on a copy (Game.clone) until the effect has settled, and keeps the choice whose position scores best.
#   main phase   every castable spell (each target and mode) and ability, against passing
#   responses    counterspells, burn and tricks while something is on the stack
#   attacks      every group of attackers (up to 6 creatures; more are tried one by one), with the
#                opponent blocking, then a look at what the opponent can hit back with next turn
#   blocks       blocks are added one at a time while they make the result better (chump blocks only
#                when the damage would otherwise be too much)
#   combat       tricks after blockers are declared (Giant Growth, regeneration, Circles of Protection)
#   questions    trigger targets, "pay or …" and "you may" are tried both ways
# The opponent inside a look-ahead is the simple player (ai/simple_ai.gd), which keeps it fast.
extends RefCounted

const Simple = preload("res://ai/simple_ai.gd")

const MAX_TRIES = 40          # candidate moves looked at per decision
const STEP_CAP = 260          # moves per look-ahead
const BUDGET_MS = 600         # thinking time per decision; the best choice so far is kept when it runs out
static var _deadline = 0


static func _out_of_time() -> bool:
	return Time.get_ticks_msec() > _deadline


static func choose(g, p: int) -> Dictionary:
	_deadline = Time.get_ticks_msec() + BUDGET_MS
	match g.pending():
		"question":
			return _answer(g, p)
		"attack":
			return _attack(g, p)
		"block":
			return {"t": "block", "blocks": g.legal_blocks(_blocks(g, p))}
		"discard", "mulligan":
			return Simple.choose(g, p)
	return _priority(g, p)


# ================================================================ judging a position
# How good the position is for p (bigger is better); a won game is +1000, a lost one -1000.
static func score(g, p: int) -> float:
	if g.s.over:
		return 0.0 if g.s.winner < 0 else (1000.0 if g.s.winner == p else -1000.0)
	var o = g.opp(p)
	var v = _side(g, p) - _side(g, o)
	# next turn's attack: whoever is active now gets hit back by the other side's creatures
	var a: int = g.s.active
	var hurt = _crack_back(g, a)
	var life_a: int = g.s.players[a].life
	var pen = hurt * 0.45 + (40.0 if hurt >= life_a else 0.0)
	v += -pen if a == p else pen
	# on our own turn, mana left untapped for the opponent's turn is worth something when we hold a use for it
	if a == p and RESERVE_ON:
		v += _reserve_value(g, p)
	return v


static var RESERVE_ON = true
const RESERVE_OPS = ["pump", "regenerate", "shield", "prevent", "kw_choice", "counter", "counter_unless", "damage", "destroy", "bounce", "tap"]


# What the untapped mana sources could still pay for at instant speed on the opponent's turn:
# an instant in hand (up to 1.2) and abilities such as first strike, pumps, regeneration or a
# Circle of Protection (0.6 each, up to two). Only things the untapped mana can actually pay count.
static func _reserve_value(g, p: int) -> float:
	var pl: Dictionary = g.s.players[p]
	var v = 0.0
	var best_instant = 0.0
	for id in pl.hand:
		if g.is_land_card(g.cname(id)) or not g.is_fast(id):
			continue
		if g.can_pay(p, g.card_of(id).cost, 1 if String(g.card_of(id).cost).contains("{X}") else 0):
			best_instant = max(best_instant, 1.2)
	v += best_instant
	var abil = 0
	for id in pl.battlefield:
		if abil >= 2:
			break
		var abl: Array = g.abil_of(id).abilities
		for ab in abl:
			if ab.kind != "activated" or ab.mana or ab.sorcery or ab.cost.mana == "" or ab.get("zone", "") == "graveyard":
				continue
			if ab.cost.tap and g.obj(id).tapped:
				continue
			if not ab.effects.any(func(e): return String(e.get("op", "")) in RESERVE_OPS):
				continue
			if g.can_pay(p, ab.cost.mana, 1 if String(ab.cost.mana).contains("{X}") else 0, id if ab.cost.tap else ""):
				abil += 1
				v += 0.6
				break
	return v


static func _life_value(l: int) -> float:
	if l <= 0:
		return -60.0
	# a point of life matters more the lower you are: 0.6 above 10, 1.2 from 6 to 10, 2.5 from 1 to 5
	var x = float(l)
	return 0.6 * max(0.0, x - 10.0) + 1.2 * clampf(x - 5.0, 0.0, 5.0) + 2.5 * min(x, 5.0)


static func _side(g, p: int) -> float:
	var pl: Dictionary = g.s.players[p]
	var v = _life_value(int(pl.life)) - 1.6 * int(pl.poison)
	if int(pl.poison) >= 7:
		v -= 8.0
	var lands = 0
	for id in pl.battlefield:
		if g.is_creature(id):
			v += _creature_value(g, id)
		elif g.is_type(id, "Land"):
			lands += 1
		else:
			v += 1.0 + 0.6 * int(g.card_of(id).get("mv", 0))
	v += min(lands, 6) * 1.1 + max(0, lands - 6) * 0.25
	v += pl.hand.size() * 1.3
	# cards still to come from delayed draws ("draw a card at the beginning of the next upkeep")
	for d in g.s.delayed:
		if int(d.p) == p:
			for e in d.effects:
				if e.op == "draw" and e.amount is int:
					v += 1.1 * int(e.amount)
	# cards exiled with Necropotence come to hand at the end step (worth less beyond a full hand)
	var pending = 0
	for nc in g.s.get("necro", []):
		if int(nc.p) == p:
			pending += 1
	if pending > 0:
		# the first cards matter most when the hand is nearly empty; past a full hand they're discarded
		var room: int = max(0, 8 - pl.hand.size())
		for k in min(pending, room):
			v += 2.0 if pl.hand.size() + k < 2 else (1.5 if pl.hand.size() + k < 4 else 1.0)
		v += 0.2 * max(0, pending - room)
	if pl.library.size() < 3:
		v -= (3 - pl.library.size()) * 4.0
	return v


# Worth of a creature, leaving out "until end of turn" boosts (they're gone by the next turn).
static func _creature_value(g, id: String) -> float:
	var o = g.obj(id)
	var pw = max(0, g.power(id) - int(o.temp.p))
	var th = max(0, g.toughness(id) - int(o.temp.t))     # damage wears off at end of turn too
	var v = 1.0 + pw * 1.5 + th * 0.9
	var kw: Array = g.keywords(id).filter(func(k): return not (k in o.temp.kw))
	for k in kw:
		match String(k):
			"flying": v += 0.5 + pw * 0.6
			"first strike", "double strike": v += 0.4 + pw * 0.4
			"trample", "vigilance", "haste", "lifelink": v += 0.4 + pw * 0.15
			"deathtouch": v += 1.5
			"defender": v -= pw * 1.0
			_:
				if String(k).begins_with("protection") or String(k).ends_with("walk"):
					v += 0.8
	if not g.abil_of(id).abilities.is_empty():
		v += 0.8
	return v


# Damage the other side could swing in with next turn, if p blocks its biggest creatures
# with the creatures p will have untapped.
static func _crack_back(g, p: int) -> int:
	var o = g.opp(p)
	var theirs = []
	for id in g.s.players[o].battlefield:
		if g.is_creature(id) and not g.has_kw(id, "defender") and g.power(id) > 0:
			theirs.append(g.power(id))
	theirs.sort()
	theirs.reverse()
	var guards = 0
	for id in g.s.players[p].battlefield:
		if g.is_creature(id) and not g.obj(id).tapped:
			guards += 1
	var total = 0
	for i in range(guards, theirs.size()):
		total += theirs[i]
	return total


# ================================================================ look-ahead
# Play on (both sides played by the simple player) until `done` says the moment has passed.
static func _run(g, done: Callable) -> void:
	for i in STEP_CAP:
		if g.s.over or done.call(g):
			return
		var who = g.actor()
		var m = Simple.choose(g, who)
		if not g.act(m).ok:
			if not g.act({"t": "pass"}).ok:
				return


static func _settled(g) -> bool:
	return g.s.stack.is_empty() and g.s.question == null and g.s.trig_queue.is_empty() and g.pending() == "priority"


# When a choice made now has had its effect: the stack has emptied; in combat, combat is over.
static func _horizon(g) -> Callable:
	var turn: int = g.s.turn
	if g.s.step in ["begin_combat", "attackers", "blockers", "damage"] and not g.s.combat.is_empty():
		return func(x): return x.s.turn != turn or x.s.step in ["end_combat", "main2", "end", "cleanup"]
	var step: String = g.s.step
	return func(x): return x.s.turn != turn or x.s.step != step or _settled(x)


static func _try(g, p: int, m: Dictionary, done: Callable) -> float:
	var g2 = g.clone()
	if not g2.act(m).ok:
		return -INF
	_run(g2, done)
	return score(g2, p)


# Like _try, but when p next gets priority during this combat it may use a trick (Giant Growth,
# regeneration, a Circle of Protection): the best of passing and each trick counts.
static func _try_combat(g, p: int, m: Dictionary, done: Callable) -> float:
	var g2 = g.clone()
	if not g2.act(m).ok:
		return -INF
	return _combat_rest(g2, p, done, String(m.t) == "attack")


static func _try_then_combat(g, p: int, m: Dictionary, done: Callable) -> float:
	var g2 = g.clone()
	if not g2.act(m).ok:
		return -INF
	return _combat_rest(g2, p, done, false)


# Plays combat on from here; p gets one chance at a trick before blocks (when attacking: an ability
# that gives an attacker flying, say) and one after blocks.
static func _combat_rest(g2, p: int, done: Callable, before_blocks: bool) -> float:
	for i in STEP_CAP:
		if g2.s.over or done.call(g2):
			return score(g2, p)
		if g2.actor() == p and g2.pending() == "priority" and g2.s.stack.is_empty():
			if g2.s.step in ["blockers", "damage"]:
				break
			if before_blocks and g2.s.step == "attackers":
				var early = _candidates(g2, p).filter(func(c): return _gives_keyword(g2, c))
				if not early.is_empty():
					var g3 = g2.clone()
					g3.act({"t": "pass"})
					var best_early = _combat_rest(g3, p, done, false)
					for c in early.slice(0, 4):
						if _out_of_time():
							break
						var g4 = g2.clone()
						if g4.act(c).ok:
							best_early = max(best_early, _combat_rest(g4, p, done, false))
					return best_early
				before_blocks = false
		var who = g2.actor()
		if not g2.act(Simple.choose(g2, who)).ok and not g2.act({"t": "pass"}).ok:
			return score(g2, p)
	if g2.s.over or done.call(g2):
		return score(g2, p)
	var best = _try(g2, p, {"t": "pass"}, done)
	for c in _candidates(g2, p).slice(0, 8):
		if _out_of_time():
			break
		best = max(best, _try(g2, p, c, done))
	return best


# ================================================================ priority: spells and abilities
static func _priority(g, p: int) -> Dictionary:
	var pl: Dictionary = g.s.players[p]
	var main = g.s.active == p and g.s.step in ["main1", "main2"] and g.s.stack.is_empty()
	# a land first, the one that best matches the colours in hand
	if main and pl.lands_played == 0:
		var land = _best_land(g, p)
		if land != "":
			return {"t": "land", "id": land}
	var cands = _candidates(g, p)
	if cands.is_empty():
		return {"t": "pass"}
	var done = _horizon(g)
	var base: float
	var in_combat = g.s.step in ["begin_combat", "attackers", "blockers", "damage"] and not g.s.combat.is_empty()
	# With nothing on the stack outside combat, passing only moves the game on (the opponent's next draw,
	# say), which an action that settles in this step never reaches: judge against the board as it stands.
	# Before blocks, passing keeps the trick for after blocks (Giant Growth on an unblocked attacker or
	# to win a fight), so both passing and acting now are played on with that chance still open.
	var pre_blocks = in_combat and g.s.step in ["begin_combat", "attackers"] and g.s.stack.is_empty()
	if main or (not in_combat and _settled(g)):
		base = score(g, p)
	elif pre_blocks:
		base = _try_then_combat(g, p, {"t": "pass"}, done)
	else:
		base = _try(g, p, {"t": "pass"}, done)
	var best = {"t": "pass"}
	var best_v = base + 0.6      # a card or mana spent must buy something
	for m in cands.slice(0, MAX_TRIES):
		if _out_of_time():
			break
		var v: float
		if _is_ritual(g, m):
			v = _try_ritual(g, p, m, done)
		elif pre_blocks:
			v = _try_then_combat(g, p, m, done)
		else:
			v = _try(g, p, m, done)
		if v > best_v:
			best_v = v
			best = m
	return best


static func _best_land(g, p: int) -> String:
	var need = {}
	for id in g.s.players[p].hand:
		for c in g.card_of(id).get("colors", []):
			need[c] = int(need.get(c, 0)) + 1
	var have = {}
	for id in g.s.players[p].battlefield:
		for c in g.mana_options(id):
			have[c] = int(have.get(c, 0)) + 1
	var best = ""
	var best_v = -999
	for id in g.s.players[p].hand:
		if not g.is_land_card(g.cname(id)):
			continue
		var v = 0
		var tl = g.type_line(id)
		for t in g.LAND_COLORS:
			if tl.contains(t):
				var c = g.LAND_COLORS[t]
				v += int(need.get(c, 0)) * 3 - int(have.get(c, 0))
		if g.abil_of(id).etb_tapped:
			v -= 2
		if v > best_v:
			best_v = v
			best = id
	return best


# Every legal cast and activation, with each sensible target choice.
static func _candidates(g, p: int) -> Array:
	var out = []
	var pl: Dictionary = g.s.players[p]
	for id in pl.hand:
		if g.is_land_card(g.cname(id)):
			continue
		var ab: Dictionary = g.abil_of(id)
		var modes = range(max(1, ab.modes.size()))
		for mode in modes:
			var specs: Array = g.spell_target_specs(id, mode)
			var x = 0
			if String(g.card_of(id).cost).contains("{X}"):
				x = g.max_x(p, id)
				if x < 1:
					continue
			for tg in _target_sets(g, p, id, specs):
				var m = {"t": "cast", "id": id, "targets": tg, "mode": mode, "x": x}
				for k in specs.size():
					if specs[k].get("mv_x", false) and tg[k] is Dictionary and tg[k].kind == "obj":
						m.x = int(g.card_of(tg[k].id).get("mv", 0))     # Spell Blast, Detonate
				if g.cast_problem(p, id, m) == "":
					out.append(m)
	for id in pl.battlefield + pl.graveyard:
		var abl: Array = g.abil_of(id).abilities
		for i in abl.size():
			var ab: Dictionary = abl[i]
			if ab.kind != "activated":
				continue
			if (g.obj(id).zone == "graveyard") != (ab.get("zone", "") == "graveyard"):
				continue
			if ab.mana:
				# plain mana abilities are tapped by the payment; ones with a sacrifice are tried like a ritual
				if ab.cost.has("sac") and ab.cost.sac != null:
					for ch in ab.effects[0].options.size():
						var mm = {"t": "activate", "id": id, "ab": i, "targets": [], "x": 0, "choice": ch}
						if g.ability_problem(p, id, i, mm) == "":
							out.append(mm)
				continue
			var specs = g.target_specs(ab.effects)
			var x = Simple._max_x(g, p, ab.cost.mana) if String(ab.cost.mana).contains("{X}") else 0
			for tg in _target_sets(g, p, id, specs):
				var m = {"t": "activate", "id": id, "ab": i, "targets": tg, "x": x}
				if g.ability_problem(p, id, i, m) == "":
					out.append(m)
	return out


# Target lists to try: every legal target for one target; for two or more, the first few of each.
static func _target_sets(g, p: int, src: String, specs: Array) -> Array:
	if specs.is_empty():
		return [[]]
	var lists = []
	for sp in specs:
		var opts: Array = g.legal_targets(sp, p, src)
		if opts.is_empty():
			return []
		lists.append(opts if specs.size() == 1 else opts.slice(0, 4))
	var out = [[]]
	for opts in lists:
		var nxt = []
		for partial in out:
			for t in opts:
				var q = partial.duplicate()
				q.append(t)
				nxt.append(q)
		out = nxt.slice(0, 16)
	return out


# ================================================================ attacking
static func _attack(g, p: int) -> Dictionary:
	var can = []
	var forced = []
	for id in g.s.players[p].battlefield:
		if g.can_attack(id) == "":
			if g._has_static(id, "must_attack"):
				forced.append(id)
			elif g.power(id) > 0 or g.abil_of(id).abilities.any(func(a): return a.kind == "triggered" and String(a.event) in ["attacks", "unblocked", "attacks_or_blocks"]):
				can.append(id)
	var done = func(x): return x.s.turn != g.s.turn or x.s.step in ["main2", "end", "cleanup"]
	var sets = []
	if can.size() <= 5:
		for mask in range(1 << can.size()):
			var ids = forced.duplicate()
			for i in can.size():
				if mask & (1 << i):
					ids.append(can[i])
			sets.append(ids)
	else:
		# too many to try every group: start from all, then the simple player's choice, then drop one at a time
		var all_ids = forced + can
		sets.append(all_ids)
		sets.append(forced + Simple._attackers(g, p).filter(func(x): return x in can))
		for id in can:
			sets.append(all_ids.filter(func(x): return x != id))
		sets.append(forced.duplicate())
	var best = forced.duplicate()
	var best_v = -INF
	for ids in sets:
		if _out_of_time() and best_v > -INF:
			break
		var m = {"t": "attack", "ids": ids, "bands": g.default_bands(ids)}
		var v = _try_combat(g, p, m, done)
		if v > best_v + 0.01:
			best_v = v
			best = ids
	best = g.legal_attackers(best)
	return {"t": "attack", "ids": best, "bands": g.default_bands(best)}


# ================================================================ blocking
static func _blocks(g, p: int) -> Dictionary:
	var attackers: Array = g.s.combat.attackers
	var mine = []
	for id in g.s.players[p].battlefield:
		if g.is_creature(id) and not g.obj(id).tapped:
			mine.append(id)
	var pairs = []
	for b in mine:
		for a in attackers:
			if g.can_block(b, a) == "":
				pairs.append([b, a])
	var done = func(x): return x.s.turn != g.s.turn or x.s.step in ["main2", "end", "cleanup"]
	var blocks = {}
	var cur = _try_combat(g, p, {"t": "block", "blocks": blocks}, done)
	# add the block that helps most, again and again, while one still helps
	for round in mine.size():
		var best_pair = null
		var best_v = cur + 0.2
		for pr in pairs:
			if _out_of_time():
				break
			if blocks.has(pr[0]):
				continue
			var trial = blocks.duplicate()
			trial[pr[0]] = pr[1]
			var v = _try_combat(g, p, {"t": "block", "blocks": trial}, done)
			if v > best_v:
				best_v = v
				best_pair = pr
		if best_pair == null:
			break
		blocks[best_pair[0]] = best_pair[1]
		cur = best_v
	# two blockers on one attacker: neither alone may look worth it, together they kill it
	for round in 3:
		var best_gang = null
		var best_v = cur + 0.2
		for a in attackers:
			if blocks.values().has(a):
				continue
			var free = mine.filter(func(b): return not blocks.has(b) and g.can_block(b, a) == "")
			for i in free.size():
				for j in range(i + 1, free.size()):
					if _out_of_time():
						break
					if g.power(free[i]) + g.power(free[j]) < g.toughness(a):
						continue
					var trial = blocks.duplicate()
					trial[free[i]] = a
					trial[free[j]] = a
					var v = _try_combat(g, p, {"t": "block", "blocks": trial}, done)
					if v > best_v:
						best_v = v
						best_gang = [free[i], free[j], a]
		if best_gang == null:
			break
		blocks[best_gang[0]] = best_gang[2]
		blocks[best_gang[1]] = best_gang[2]
		cur = best_v
	return blocks


# ================================================================ questions
static func _answer(g, p: int) -> Dictionary:
	var q: Dictionary = g.s.question
	var done = func(x): return _settled(x) or x.s.turn != g.s.turn
	match String(q.kind):
		"targets":
			var opts: Array = g.legal_targets(q.spec, p, g.s.trig_queue[0].id)
			var best = opts[0] if not opts.is_empty() else null
			var best_v = -INF
			for t in opts.slice(0, 12):
				var v = _try(g, p, {"t": "answer", "target": t}, done)
				if v > best_v:
					best_v = v
					best = t
			return {"t": "answer", "target": best}
		"may", "pay":
			var yes = _try(g, p, {"t": "answer", "yes": true}, done)
			var no = _try(g, p, {"t": "answer", "yes": false}, done)
			return {"t": "answer", "yes": yes >= no}
	return Simple.choose(g, p)


# An ability or spell that gives a creature a keyword (flying, first strike …) for the turn.
static func _gives_keyword(g, m: Dictionary) -> bool:
	var effects: Array
	if String(m.t) == "activate":
		effects = g.abil_of(m.id).abilities[int(m.ab)].effects
	else:
		effects = g.abil_of(m.id).spell
	return effects.any(func(e): return String(e.get("op", "")) == "pump" and not (e.get("kw", []) as Array).is_empty())


# A spell whose only effect is adding mana (Dark Ritual).
static func _is_ritual(g, m: Dictionary) -> bool:
	if String(m.t) == "activate":
		var ab: Dictionary = g.abil_of(m.id).abilities[int(m.ab)]
		return ab.mana
	if String(m.t) != "cast":
		return false
	var sp: Array = g.abil_of(m.id).spell
	return not sp.is_empty() and sp.all(func(e): return String(e.get("op", "")) == "add_mana")


# Cast the ritual, let it resolve, then score the best spell the extra mana pays for.
static func _try_ritual(g, p: int, m: Dictionary, done: Callable) -> float:
	var g2 = g.clone()
	if not g2.act(m).ok:
		return -INF
	for i in 12:
		if g2.s.stack.is_empty() or g2.s.over:
			break
		if not g2.act({"t": "pass"}).ok:
			break
	if not g2.s.stack.is_empty() or g2.actor() != p:
		return -INF
	var best = -INF
	for c in _candidates(g2, p).slice(0, 16):
		if _is_ritual(g2, c) or _out_of_time():
			continue
		best = max(best, _try(g2, p, c, done))
	return best
