# Pack, collection, deck and sealed-event tests.
# Run: godot --headless --path . --script res://tests/test_sealed.gd [-- n=20000]
extends SceneTree

const Packs = preload("res://sealed/packs.gd")

var P
var fails := 0
var passes := 0
var N := 20000


func ok(cond: bool, msg: String) -> void:
	if cond:
		passes += 1
		print("PASS " + msg)
	else:
		fails += 1
		print("FAIL " + msg)


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("n="):
			N = int(a.substr(2))
	P = Packs.new()
	P.load_file()
	structure()
	odds()
	if has_method("more_tests"):
		call("more_tests")
	print("%d passed, %d failed" % [passes, fails])
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)


# Every pack of every set opens with the right number of cards from the right sheets.
func structure() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var bad := []
	var checked := 0
	for s in P.sets():
		for pk in s.packs:
			var d: Dictionary = P.pack_def(pk)
			for t in (60 if s.released < "1998" else 3):
				var cards: Array = P.open_pack(pk, rng)
				var sizes := []
				for l in d.layouts:
					var n := 0
					for sh in l[0]:
						n += int(l[0][sh])
					sizes.append(n)
				if not (cards.size() in sizes):
					bad.append("%s: %d cards" % [pk, cards.size()])
					break
				for k in cards:
					if not P.has_printing(k):
						bad.append("%s: unknown %s" % [pk, k])
				checked += 1
	ok(bad.is_empty(), "every booster of all %d sets opens with the right number of known cards (%d packs) %s" % [P.sets().size(), checked, str(bad.slice(0, 3))])

	# never two of the same card from one sheet in a booster (starters may repeat)
	var dup := 0
	var nocolor := 0
	for pk in ["lea", "arn", "leg", "4ed", "ice", "mir-draft", "5ed-draft", "all", "hml"]:
		var d: Dictionary = P.pack_def(pk)
		for t in 2000:
			for sh in d.layouts[0][0]:
				var got: Array = P.draw_sheet(pk, sh, int(d.layouts[0][0][sh]), rng)
				var names := {}
				for k in got:
					if names.has(P.card_name(k)) and P.printing(k).rarity != "basic":
						dup += 1
					names[P.card_name(k)] = true
				if d.sheets[sh].kind == "balanced":
					var cols := {}
					for k in got:
						for g in ["w", "u", "b", "r", "g"]:
							for c in d.sheets[sh].colors[g]:
								if c[0] == k:
									cols[g] = true
					if cols.size() < 5:
						nocolor += 1
	ok(dup == 0, "boosters never repeat a nonbasic card from the same sheet (%d repeats)" % dup)
	ok(nocolor == 0, "colour-balanced commons always include all five colours (%d misses)" % nocolor)

	# products
	rng.seed = 7
	var box: Dictionary = P.open_product("ice", "Ice Age Booster Box", rng)
	ok(box.packs.size() == 36 and box.packs[0].cards.size() == 15, "Ice Age booster box: 36 packs of 15 (%d)" % box.packs.size())
	var case_: Dictionary = P.open_product("arn", "Arabian Nights Booster Box Case", rng)
	ok(case_.packs.size() == 360 and case_.packs[0].cards.size() == 8, "Arabian Nights case: 6 boxes × 60 packs of 8 (%d)" % case_.packs.size())
	var st: Dictionary = P.open_product("ice", "Ice Age Starter Deck", rng)
	var nb := 0
	var rares := 0
	for k in st.packs[0].cards:
		if P.printing(k).rarity == "basic": nb += 1
		if P.printing(k).rarity == "rare": rares += 1
	ok(st.packs[0].cards.size() == 60 and nb == 22 and rares == 3, "Ice Age starter: 60 cards, 22 basic lands, 3 rares (%d/%d/%d)" % [st.packs[0].cards.size(), nb, rares])
	var rv: Dictionary = P.open_product("3ed", "Revised Edition Starter Deck", rng)
	ok(rv.packs[0].cards.size() == 60 and rv.extras.size() == 1, "Revised starter: 60 cards and a rulebook (%s)" % str(rv.extras))


# Opened frequencies match the print-sheet odds.
func odds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	# 1. one slot of a sheet: every printing turns up in proportion to its copies on the sheet
	for case in [["arn", "common"], ["atq", "uncommon"], ["lea", "rare"], ["leg", "uncommon"], ["hml", "common"], ["fem", "uncommon"]]:
		var pk: String = case[0]
		var sh: String = case[1]
		var cards: Array = P.pack_def(pk).sheets[sh].cards
		var total := 0
		for c in cards:
			total += int(c[1])
		var seen := {}
		for i in N:
			var k: String = P.draw_sheet(pk, sh, 1, rng)[0]
			seen[k] = seen.get(k, 0) + 1
		# chi-square against the sheet
		var chi := 0.0
		for c in cards:
			var e: float = N * float(c[1]) / total
			chi += pow(seen.get(c[0], 0) - e, 2) / e
		var df: int = cards.size() - 1
		var limit: float = df + 4.0 * sqrt(2.0 * df)   # ~ p < 0.001
		var by_w := {}
		for c in cards:
			var w := int(c[1])
			if not by_w.has(w):
				by_w[w] = [0, 0]
			by_w[w][0] += seen.get(c[0], 0)
			by_w[w][1] += 1
		var rates := []
		for w in by_w.keys():
			rates.append("%s%d=%.2f%%" % [sh.left(1).to_upper(), w, 100.0 * by_w[w][0] / by_w[w][1] / N])
		ok(chi < limit, "%s %s slot matches the print sheet (chi² %.0f < %.0f): %s" % [pk, sh, chi, limit, ", ".join(rates)])

	# 1b. sheets whose weights pass 32 bits (Final Fantasy's wildcard sheet totals 1.8e14): the first cards
	#     on the sheet must not turn up more than their share (an overflow once gave a Bahamut in every pack)
	for case in [["fin-play", "wildcard"], ["fin-play", "rare_mythic"], ["fin-play", "foil"], ["fin-collector", "non_foil_boosterfun_rare_mythic"]]:
		var cards2: Array = P.pack_def(case[0]).sheets[case[1]].cards
		var tot2 := 0
		for c in cards2:
			tot2 += int(c[1])
		var firsts := {}
		var share := 0.0
		for c in cards2.slice(0, 8):
			firsts[c[0]] = true
			share += float(c[1]) / tot2
		var hits := 0
		var n2 := 20000
		for i in n2:
			if firsts.has(P.draw_sheet(case[0], case[1], 1, rng)[0]):
				hits += 1
		var se := sqrt(share * (1.0 - share) / n2)
		ok(absf(float(hits) / n2 - share) < 4.0 * se + 0.001, "%s %s: the first 8 cards turn up %.2f%% of the time, as the sheet says (%.2f%%)" % [case[0], case[1], 100.0 * hits / n2, 100.0 * share])

	# 2. whole packs: expected copies of each colour among balanced commons, and rares per pack
	for pk in ["ice", "4ed", "mir-draft"]:
		var d: Dictionary = P.pack_def(pk)
		var sh: Dictionary = d.sheets.common
		var w := {}
		var tot := 0
		for g in sh.colors:
			var s := 0
			for c in sh.colors[g]:
				s += int(c[1])
			w[g] = s
			tot += s
		var got := {}
		var key_col := {}
		for g in sh.colors:
			for c in sh.colors[g]:
				key_col[c[0]] = g
		var M: int = N / 4
		for i in M:
			for k in P.draw_sheet(pk, "common", 11, rng):
				got[key_col[k]] = got.get(key_col[k], 0) + 1
		var worst := 0.0
		var parts := []
		for g in w:
			var e: float = 11.0 * w[g] / tot
			var o: float = float(got.get(g, 0)) / M
			# within 4 standard errors of the sheet's expectation
			worst = max(worst, abs(o - e) / (4.0 * sqrt(e / M) + 0.005))
			parts.append("%s %.2f/%.2f" % [g.to_upper(), o, e])
		ok(worst < 1.0, "%s commons per colour match the sheet (observed/expected per pack: %s)" % [pk, ", ".join(parts)])

	# 3. Alpha: basic lands come from the common, uncommon and rare sheets
	var lands := 0
	var M2 := 4000
	for i in M2:
		for k in P.open_pack("lea", rng):
			if P.printing(k).rarity == "basic":
				lands += 1
	var ev: Dictionary = P.expected_per_pack("lea")
	var e_lands := 0.0
	for k in ev:
		if P.printing(k).rarity == "basic":
			e_lands += ev[k]
	var obs: float = float(lands) / M2
	ok(abs(obs - e_lands) / e_lands < 0.05, "Alpha basic lands per pack: %.2f (print sheets say %.2f)" % [obs, e_lands])


const Collection = preload("res://sealed/collection.gd")
const Deck = preload("res://sealed/deck.gd")
const Event = preload("res://sealed/event.gd")
const Game = preload("res://engine/game.gd")


func more_tests() -> void:
	var db: Dictionary = Game.load_cards("res://data/cards_early.json")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3

	# collection
	var col = Collection.new(P)
	col.path = "user://test_collection.json"
	var box: Dictionary = P.open_product("ice", "Ice Age Booster Box", rng)
	col.add_opened(box)
	ok(col.total() == 540, "a box adds 540 cards to the collection (%d)" % col.total())
	var comp: Dictionary = col.completion("ice")
	ok(comp.total == 363 and comp.have > 150, "Ice Age completion after one box: %d of %d (%.0f%%), rares %s" % [comp.have, comp.total, comp.percent, str(comp.by_rarity.get("rare"))])
	col.save()
	var col2 = Collection.new(P)
	col2.load_file("user://test_collection.json")
	ok(col2.total() == 540 and col2.history.size() == 1 and col2.history[0].what == "Ice Age Booster Box", "collection saves and loads with its history")

	# deck tools
	var dk = Deck.new(db)
	var d: Dictionary = Deck.new_deck("Test", "constructed")
	Deck.add(d, "Lightning Bolt", 5)
	Deck.add(d, "Mountain", 20)
	var probs: Array = dk.problems(d)
	ok(probs.size() == 2, "constructed checks: under 60 cards and five Lightning Bolts (%s)" % str(probs))
	var p7: float = Deck.odds_at_least(40, 17, 7, 1)
	ok(abs(p7 - 0.98685) < 0.0005, "hypergeometric: at least one of 17 lands in 7 from 40 = %.4f" % p7)
	var txt := Deck.to_text(d)
	var back: Dictionary = Deck.from_text(txt + "\n\nSideboard\n2 Pyroblast", "x")
	ok(back.main.get("Lightning Bolt") == 5 and back.side.get("Pyroblast") == 2, "deck text export and import")

	# auto-built sealed deck from a real pool
	var pool := {}
	var opened := [P.open_product("ice", "Ice Age Starter Deck", rng), P.open_product("ice", "Ice Age Booster Pack", rng), P.open_product("ice", "Ice Age Booster Pack", rng)]
	for o in opened:
		for p in o.packs:
			for k in p.cards:
				pool[P.card_name(k)] = int(pool.get(P.card_name(k), 0)) + 1
	var auto: Dictionary = dk.auto_build(pool, "Auto")
	var st: Dictionary = dk.stats(auto)
	var aprobs: Array = dk.problems(auto, pool)
	ok(aprobs.is_empty() and st.cards == 40 and st.lands == 17 and st.colors.size() <= 2, "auto-build: 40 cards, 17 lands, %s, curve %s, %d automated (%s)" % ["".join(st.colors), str(st.curve), st.automated, str(aprobs)])
	var od: Dictionary = dk.odds(auto)
	ok(od.keepable > 0.7 and od.keepable < 0.95, "opening hand with 2–5 lands: %.0f%%" % (od.keepable * 100))

	# a whole sealed event: 8 players, starter + 2 boosters, 3 Swiss rounds
	var e = Event.new(P, db)
	var fmts: Array = e.formats("ice")
	ok(fmts.size() == 2 and fmts[0].name == "Starter deck + 2 boosters", "Ice Age sealed formats: %s" % str(fmts.map(func(f): return f.name)))
	var t0 := Time.get_ticks_msec()
	e.create("Ice Age sealed", fmts[0].products, 8, 77)
	ok(e.ev.players.size() == 8 and e.you().pool_keys.size() == 90, "8 players, each with a 90-card pool (%d)" % e.you().pool_keys.size())
	var mine: Dictionary = dk.auto_build(e.you().pool, "Mine")
	var why: Array = e.set_my_deck(mine)
	why.append_array(e.start())
	ok(why.is_empty() and e.current_round().size() == 4, "deck accepted and round 1 paired (%s)" % str(why))
	var rounds := 0
	while true:
		e.play_cpu_matches()
		var m: Dictionary = e.my_match()
		if not m.is_empty() and not m.done:
			e.play_match(m)     # auto-play mine until the table exists
		rounds += 1
		if not e.advance():
			break
	var stand: Array = e.standings()
	var tp := 0
	for r in stand:
		tp += r.points
	ok(e.ev.status == "done" and rounds == 3 and tp >= 3 * 4 * 3 - 12, "3 Swiss rounds played in %.1f s; winner %s %s" % [(Time.get_ticks_msec() - t0) / 1000.0, stand[0].name, stand[0].record])
	var repeat := false
	for p in e.ev.players:
		var seen := {}
		for o in p.opponents:
			if seen.has(o):
				repeat = true
			seen[o] = true
	ok(not repeat, "nobody plays the same opponent twice")
	e.save("user://test_event.json")
	var e2 = Event.new(P, db)
	e2.load_file("user://test_event.json")
	ok(e2.standings()[0].name == stand[0].name, "event saves and loads")
	print("STANDINGS " + str(stand.map(func(r): return "%s %d (%s)" % [r.name, r.points, r.record])))
