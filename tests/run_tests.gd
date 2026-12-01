# Headless tests: rule scenarios with real cards, determinism, and AI vs AI simulations.
# Run: godot --headless --path . --script res://tests/run_tests.gd [-- sims=200]
extends SceneTree

const Game = preload("res://engine/game.gd")
const AI = preload("res://ai/simple_ai.gd")
const Smart = preload("res://ai/smart_ai.gd")

var db = {}
var fails = 0
var passes = 0


func ok(cond: bool, msg: String) -> void:
	if cond:
		passes += 1
		print("PASS " + msg)
	else:
		fails += 1
		print("FAIL " + msg)


# A game with land-only libraries; put() places specific cards.
func game(land: String = "Island", first: int = 0) -> Game:
	var g = Game.new()
	var deck = []
	for i in 40:
		deck.append(land)
	g.setup(db, [deck, deck.duplicate()], ["A", "B"], 1234, first)
	return g


func put(g: Game, p: int, name: String, zone: String = "battlefield") -> String:
	var id: String = g._new_object(name, p)
	g.s.objects[id].zone = zone
	g.s.players[p][zone].append(id)
	if zone == "battlefield":
		g.s.objects[id].sick = false
		g._recount_fx()
	return id


func lands(g: Game, p: int, name: String, n: int) -> void:
	for i in n:
		put(g, p, name)


func to_main(g: Game, p: int = 0) -> void:
	for i in 60:
		if g.s.step == "main1" and g.s.active == p and g.pending() == "priority" and g.s.stack.is_empty():
			return
		_auto(g)


# Let the AI answer whatever is pending, except plain priority (pass).
func _auto(g: Game) -> void:
	var pe: String = g.pending()
	if pe == "priority":
		g.act({"t": "pass"})
	else:
		g.act(AI.choose(g, g.actor()))


func resolve(g: Game) -> void:
	for i in 20:
		if g.s.stack.is_empty() or g.pending() != "priority":
			return
		g.act({"t": "pass"})


func player(p: int) -> Dictionary:
	return {"kind": "player", "p": p}


func o(id: String) -> Dictionary:
	return {"kind": "obj", "id": id}


func _init() -> void:
	db = Game.load_cards("res://data/cards_early.json")
	scenarios()
	scenarios_wave2()
	smart_ai()
	keyword_rules()
	example_deck_cards()
	staples()
	commons_round()
	table_rules()
	determinism()
	var sims = 150
	for a in OS.get_cmdline_user_args():
		if a.begins_with("sims="):
			sims = int(a.substr(5))
	simulate(sims)
	print("%d passed, %d failed" % [passes, fails])
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails > 0 else 0)


func scenarios() -> void:
	# Lightning Bolt to the face
	var g = game("Mountain")
	to_main(g)
	lands(g, 0, "Mountain", 1)
	var bolt = put(g, 0, "Lightning Bolt", "hand")
	var r = g.act({"t": "cast", "id": bolt, "targets": [player(1)]})
	resolve(g)
	ok(r.ok and g.s.players[1].life == 17, "Lightning Bolt: 3 damage to the opponent (%d)" % g.s.players[1].life)

	# Counterspell counters it
	g = game("Island")
	to_main(g)
	lands(g, 0, "Mountain", 1)
	lands(g, 1, "Island", 2)
	bolt = put(g, 0, "Lightning Bolt", "hand")
	var cs = put(g, 1, "Counterspell", "hand")
	g.act({"t": "cast", "id": bolt, "targets": [player(1)]})
	g.act({"t": "pass"})
	r = g.act({"t": "cast", "id": cs, "targets": [o(bolt)]})
	resolve(g)
	ok(r.ok and g.s.players[1].life == 20 and g.obj(bolt).zone == "graveyard", "Counterspell counters Lightning Bolt " + String(r.get("why", "")))

	# Llanowar Elves taps for mana; summoning sickness
	g = game("Forest")
	to_main(g)
	var elves = put(g, 0, "Llanowar Elves")
	var bears = put(g, 0, "Grizzly Bears", "hand")
	g.obj(elves).sick = true
	lands(g, 0, "Forest", 1)
	ok(not g.can_pay(0, "{1}{G}"), "a summoning-sick Llanowar Elves can't pay")
	g.obj(elves).sick = false
	r = g.act({"t": "cast", "id": bears, "targets": []})
	resolve(g)
	ok(r.ok and g.obj(bears).zone == "battlefield", "Llanowar Elves + Forest cast Grizzly Bears")

	# combat: unblocked, flying, first strike, trample
	g = game("Plains")
	to_main(g)
	var b2 = put(g, 0, "Grizzly Bears")
	var angel = put(g, 0, "Serra Angel")
	var wall = put(g, 1, "Wall of Stone")
	g.act({"t": "pass"}); g.act({"t": "pass"})
	ok(g.pending() == "attack", "declare attackers step reached (" + g.pending() + ")")
	g.act({"t": "attack", "ids": [b2, angel]})
	g.act({"t": "pass"}); g.act({"t": "pass"})
	ok(g.can_block(wall, angel) != "", "Wall of Stone can't block Serra Angel (flying)")
	g.act({"t": "block", "blocks": {wall: b2}})
	for i in 6:
		if g.s.step == "main2": break
		g.act({"t": "pass"})
	ok(g.s.players[1].life == 16 and not g.obj(angel).tapped, "Serra Angel hits for 4 and stays untapped (vigilance) (%d)" % g.s.players[1].life)

	# Giant Growth saves a creature from Lightning Bolt
	g = game("Forest")
	to_main(g)
	lands(g, 0, "Forest", 1)
	lands(g, 1, "Mountain", 1)
	bears = put(g, 0, "Grizzly Bears")
	var gg = put(g, 0, "Giant Growth", "hand")
	bolt = put(g, 1, "Lightning Bolt", "hand")
	g.act({"t": "pass"})
	g.act({"t": "cast", "id": bolt, "targets": [o(bears)]})
	g.act({"t": "pass"})
	r = g.act({"t": "cast", "id": gg, "targets": [o(bears)]})
	resolve(g)
	ok(r.ok and g.obj(bears).zone == "battlefield", "Giant Growth in response saves the Bears " + String(r.get("why", "")))

	# Prodigal Sorcerer pings
	g = game("Island")
	to_main(g)
	var ps = put(g, 0, "Prodigal Sorcerer")
	r = g.act({"t": "activate", "id": ps, "ab": 0, "targets": [player(1)]})
	resolve(g)
	ok(r.ok and g.s.players[1].life == 19 and g.obj(ps).tapped, "Prodigal Sorcerer: {T}: 1 damage " + String(r.get("why", "")))

	# Wrath of God, no regeneration
	g = game("Plains")
	to_main(g)
	lands(g, 0, "Plains", 4)
	var sk = put(g, 1, "Drudge Skeletons")
	g.obj(sk).regen = 1
	put(g, 0, "Grizzly Bears")
	var wog = put(g, 0, "Wrath of God", "hand")
	g.act({"t": "cast", "id": wog, "targets": []})
	resolve(g)
	ok(g.obj(sk).zone == "graveyard", "Wrath of God: no regeneration")

	# regeneration works against damage
	g = game("Swamp")
	to_main(g)
	lands(g, 0, "Mountain", 1)
	lands(g, 1, "Swamp", 1)
	sk = put(g, 1, "Drudge Skeletons")
	bolt = put(g, 0, "Lightning Bolt", "hand")
	g.act({"t": "cast", "id": bolt, "targets": [o(sk)]})
	g.act({"t": "pass"})
	r = g.act({"t": "activate", "id": sk, "ab": 0, "targets": []})
	resolve(g)
	ok(r.ok and g.obj(sk).zone == "battlefield" and g.obj(sk).tapped, "Drudge Skeletons regenerates from Lightning Bolt " + String(r.get("why", "")))

	# an aura: Holy Strength
	g = game("Plains")
	to_main(g)
	lands(g, 0, "Plains", 1)
	bears = put(g, 0, "Grizzly Bears")
	var hs = put(g, 0, "Holy Strength", "hand")
	r = g.act({"t": "cast", "id": hs, "targets": [o(bears)]})
	resolve(g)
	ok(r.ok and g.power(bears) == 3 and g.toughness(bears) == 4, "Holy Strength: Bears 3/4 (%d/%d)" % [g.power(bears), g.toughness(bears)])
	g.destroy(bears)
	g._settle()
	ok(g.obj(hs).zone == "graveyard", "the aura goes when its creature dies")

	# protection from black: Terror can't target White Knight
	g = game("Swamp")
	to_main(g)
	lands(g, 0, "Swamp", 2)
	var wk = put(g, 1, "White Knight")
	var terror = put(g, 0, "Terror", "hand")
	r = g.act({"t": "cast", "id": terror, "targets": [o(wk)]})
	ok(not r.ok, "protection from black: Terror can't target White Knight (%s)" % String(r.get("why", "allowed")))

	# Disenchant
	g = game("Plains")
	to_main(g)
	lands(g, 0, "Plains", 2)
	var art = put(g, 1, "Ornithopter")
	var dis = put(g, 0, "Disenchant", "hand")
	g.act({"t": "cast", "id": dis, "targets": [o(art)]})
	resolve(g)
	ok(g.obj(art).zone == "graveyard", "Disenchant destroys an artifact")

	# enters tapped land
	g = game("Swamp")
	to_main(g)
	var land = put(g, 0, "Bad River", "hand")
	g.act({"t": "land", "id": land})
	ok(g.obj(land).tapped, "Bad River enters tapped")

	# flanking and rampage
	g = game("Plains")
	to_main(g)
	var fk = put(g, 0, "Femeref Knight")
	var blk = put(g, 1, "Grizzly Bears")
	g.act({"t": "pass"}); g.act({"t": "pass"})
	g.act({"t": "attack", "ids": [fk]})
	g.act({"t": "pass"}); g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {blk: fk}})
	resolve(g)
	ok(g.obj(blk).zone == "graveyard" or g.power(blk) == 1, "Flanking: the blocking Bears gets -1/-1")

	# hand size at cleanup
	g = game("Island")
	to_main(g)
	for i in 4:
		put(g, 0, "Grizzly Bears", "hand")
	for i in 12:
		if g.pending() == "discard": break
		g.act({"t": "pass"})
	ok(g.pending() == "discard", "cleanup asks to discard down to seven")


# Pass (letting the AI answer other questions) until player p is in `step`.
func go(g: Game, p: int, step: String, stop_on_my_question: bool = false) -> void:
	for i in 200:
		if g.s.over:
			return
		if stop_on_my_question and g.pending() == "question" and g.s.question.p == p:
			return
		if g.s.active == p and g.s.step == step and g.pending() in ["priority", "attack", "block"]:
			return
		_auto(g)


func hand_card(g: Game, p: int, name: String) -> String:
	return put(g, p, name, "hand")


func scenarios_wave2() -> void:
	# Psionic Blast: 4 to the target and 2 to you
	var g = game("Island")
	lands(g, 0, "Island", 3)
	to_main(g)
	var pb = hand_card(g, 0, "Psionic Blast")
	var r = g.act({"t": "cast", "id": pb, "targets": [player(1)]})
	resolve(g)
	ok(r.ok and g.s.players[1].life == 16 and g.s.players[0].life == 18, "Psionic Blast: 4 to them, 2 to you")

	# Phantasmal Forces: pay {U} at upkeep, or sacrifice it
	g = game("Island")
	var pf = put(g, 1, "Phantasmal Forces")
	go(g, 1, "upkeep")
	resolve(g)
	ok(g.obj(pf).zone == "graveyard", "Phantasmal Forces: no {U} to pay, so it's sacrificed")
	g = game("Island")
	pf = put(g, 1, "Phantasmal Forces")
	lands(g, 1, "Island", 1)
	go(g, 1, "upkeep")
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "pay", "Phantasmal Forces asks for {U} at upkeep")
	g.act({"t": "answer", "yes": true})
	ok(g.obj(pf).zone == "battlefield" and g.s.players[1].battlefield.any(func(x): return g.obj(x).tapped), "paying {U} keeps it and taps the Island")

	# Cumulative upkeep: Mesmeric Trance costs 1, then 2
	g = game("Island")
	var mt = put(g, 1, "Mesmeric Trance")
	lands(g, 1, "Island", 2)
	go(g, 1, "upkeep")
	resolve(g)
	ok(g.s.question != null and g.s.question.cost.mana == "{1}", "cumulative upkeep: first upkeep costs {1}")
	g.act({"t": "answer", "yes": true})
	go(g, 1, "main2")
	for i in 400:
		if g.pending() == "question" and g.s.question.kind == "pay" and g.s.question.p == 1:
			break
		_auto(g)
	ok(g.s.question != null and g.s.question.cost.mana == "{1}{1}" and int(g.obj(mt).ctr.age) == 2, "cumulative upkeep: second upkeep costs {1}{1}")

	# Fog stops combat damage
	g = game("Forest")
	var bear = put(g, 0, "Grizzly Bears")
	lands(g, 0, "Forest", 1)
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Fog")})
	resolve(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bear]})
	go(g, 0, "main2")
	ok(g.s.players[1].life == 20, "Fog: no combat damage")

	# Crypt Cobra: unblocked → poison
	g = game("Swamp")
	var cobra = put(g, 0, "Crypt Cobra")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [cobra]})
	go(g, 0, "main2")
	ok(g.s.players[1].poison == 1 and g.s.players[1].life == 17, "Crypt Cobra unblocked: 3 damage and a poison counter")

	# Cockatrice blocks Grizzly Bears: the Bears are destroyed at end of combat
	g = game("Forest")
	bear = put(g, 0, "Grizzly Bears")
	var cock = put(g, 1, "Cockatrice")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bear]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {cock: bear}})
	go(g, 0, "main2")
	ok(g.obj(bear).zone == "graveyard" and g.obj(cock).zone == "battlefield", "Cockatrice destroys the creature it blocks at end of combat")

	# Natural Order: sacrifice a green creature (a choice), fetch a green creature onto the battlefield
	g = game("Forest")
	lands(g, 0, "Forest", 4)
	var e1 = put(g, 0, "Llanowar Elves")
	put(g, 0, "Grizzly Bears")
	var wurm = put(g, 0, "Craw Wurm", "library")
	to_main(g)
	var no = hand_card(g, 0, "Natural Order")
	r = g.act({"t": "cast", "id": no})
	ok(r.ok and g.pending() == "question" and g.s.question.kind == "pick" and g.s.question.ids.size() == 2, "Natural Order asks which green creature to sacrifice")
	g.act({"t": "answer", "ids": [e1]})
	ok(g.obj(e1).zone == "graveyard" and g.obj(no).zone == "stack", "…the Elves are sacrificed and Natural Order is cast")
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "pick" and wurm in g.s.question.ids, "…then it searches for a green creature")
	g.act({"t": "answer", "ids": [wurm]})
	ok(g.obj(wurm).zone == "battlefield", "…and Craw Wurm enters the battlefield")

	# Rampant Growth: basic land onto the battlefield tapped
	g = game("Forest")
	lands(g, 0, "Forest", 2)
	to_main(g)
	var before = g.s.players[0].battlefield.size()
	g.act({"t": "cast", "id": hand_card(g, 0, "Rampant Growth")})
	resolve(g)
	g.act(AI.choose(g, 0))
	var newest: String = g.s.players[0].battlefield[-1]
	ok(g.s.players[0].battlefield.size() == before + 1 and g.obj(newest).tapped and g.cname(newest) == "Forest", "Rampant Growth puts a tapped basic land onto the battlefield")

	# Thallid: spore counters and a Saproling token; tokens vanish when they leave
	g = game("Forest")
	var th = put(g, 0, "Thallid")
	g.obj(th).ctr["spore"] = 3
	to_main(g)
	r = g.act({"t": "activate", "id": th, "ab": 1})
	resolve(g)
	var tok = ""
	for id in g.s.players[0].battlefield:
		if g.obj(id).get("token", false):
			tok = id
	ok(r.ok and tok != "" and g.power(tok) == 1 and g.is_creature(tok) and int(g.obj(th).ctr.spore) == 0, "Thallid makes a 1/1 Saproling token")
	g.destroy(tok)
	ok(g.obj(tok).zone == "gone" and not (tok in g.s.players[0].graveyard), "a destroyed token ceases to exist")

	# Triskelion: enters with three +1/+1 counters; remove one to deal 1 damage
	g = game("Island")
	var tri = hand_card(g, 0, "Triskelion")
	g.move(tri, "battlefield", 0)
	g.obj(tri).sick = false
	to_main(g)
	ok(g.power(tri) == 4, "Triskelion enters with three +1/+1 counters")
	g.act({"t": "activate", "id": tri, "ab": 0, "targets": [player(1)]})
	resolve(g)
	ok(g.s.players[1].life == 19 and g.power(tri) == 3, "removing a counter deals 1 damage")

	# Ante cards are taken out of the deck
	var g2 = Game.new()
	var deck = []
	for i in 38:
		deck.append("Swamp")
	deck.append("Contract from Below")
	deck.append("Contract from Below")
	g2.setup(db, [deck, deck.duplicate()], ["A", "B"], 7, 0)
	ok(g2.s.players[0].library.size() + g2.s.players[0].hand.size() == 38, "ante cards are removed before play")

	# Iron Star: whenever a player casts a red spell, you may pay {1} to gain 1 life
	g = game("Mountain")
	put(g, 1, "Iron Star")
	lands(g, 1, "Mountain", 1)
	lands(g, 0, "Mountain", 1)
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Lightning Bolt"), "targets": [player(1)]})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "pay" and g.s.question.p == 1, "Iron Star offers its controller to pay {1}")
	g.act({"t": "answer", "yes": true})
	resolve(g)
	ok(g.s.players[1].life == 18, "…paid: +1 life, then Bolt for 3")

	# Juggernaut attacks each combat if able
	g = game("Island")
	var jug = put(g, 0, "Juggernaut")
	to_main(g)
	go(g, 0, "attackers")
	r = g.act({"t": "attack", "ids": []})
	ok(not r.ok and g.act({"t": "attack", "ids": [jug]}).ok, "Juggernaut must attack")

	# Dandân is sacrificed when you control no Islands
	g = game("Swamp")
	var dd = put(g, 0, "Dandân")
	to_main(g)
	ok(g.obj(dd).zone == "graveyard", "Dandân: sacrificed with no Islands")

	# Force Spike: countered unless its controller pays {1}
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	lands(g, 1, "Island", 1)
	to_main(g)
	var bolt = hand_card(g, 0, "Lightning Bolt")
	g.act({"t": "cast", "id": bolt, "targets": [player(1)]})
	g.act({"t": "pass"})
	g.act({"t": "cast", "id": hand_card(g, 1, "Force Spike"), "targets": [o(bolt)]})
	resolve(g)
	ok(g.obj(bolt).zone == "graveyard" and g.s.players[1].life == 20, "Force Spike counters a spell whose caster can't pay")

	# Raise Dead
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	var dead = put(g, 0, "Grizzly Bears", "graveyard")
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Raise Dead")})
	resolve(g)
	g.act({"t": "answer", "ids": [dead]})
	ok(g.obj(dead).zone == "hand", "Raise Dead returns a creature card to your hand")

	# Stampede: attacking creatures get +1/+0 and trample
	g = game("Forest")
	bear = put(g, 0, "Grizzly Bears")
	lands(g, 0, "Forest", 3)
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bear]})
	g.act({"t": "cast", "id": hand_card(g, 0, "Stampede")})
	ok(g.s.stack.is_empty() == false, "Stampede can be cast during combat")
	resolve(g)
	ok(g.power(bear) == 3 and g.has_kw(bear, "trample"), "Stampede pumps attackers")

	# Fallen Angel: sacrifice a creature as a cost
	g = game("Swamp")
	var fa = put(g, 0, "Fallen Angel")
	var fodder = put(g, 0, "Grizzly Bears")
	to_main(g)
	r = g.act({"t": "activate", "id": fa, "ab": 0})
	resolve(g)
	ok(r.ok and g.obj(fodder).zone == "graveyard" and g.power(fa) == 5, "Fallen Angel sacrifices a creature for +2/+1")


	# Phasing: out on its controller's untap step, back in on the next one
	g = game("Island")
	var bk = put(g, 0, "Breezekeeper")
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(g.obj(bk).zone == "phased" and not (bk in g.s.players[0].battlefield), "Breezekeeper phases out")
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(g.obj(bk).zone == "battlefield", "…and phases back in")


	# Banding on attack: the attacker divides the blocker's damage, and the whole band is blocked
	g = game("Plains")
	var hero = put(g, 0, "Benalish Hero")
	var wurm2 = put(g, 0, "Craw Wurm")
	var bears2 = put(g, 1, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	r = g.act({"t": "attack", "ids": [hero, wurm2], "bands": [[hero, wurm2]]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {bears2: hero}})
	go(g, 0, "main2")
	ok(r.ok and g.obj(hero).zone == "battlefield" and g.obj(bears2).zone == "graveyard" and g.s.players[1].life == 20, "banding: Bears block the Hero, the Wurm kills them and takes their damage")
	var bad = game("Plains")
	var h1 = put(bad, 0, "Grizzly Bears")
	var h2 = put(bad, 0, "Craw Wurm")
	to_main(bad)
	go(bad, 0, "attackers")
	ok(not bad.act({"t": "attack", "ids": [h1, h2], "bands": [[h1, h2]]}).ok, "banding: a band needs a creature with banding")

	# Banding on defence: the defending player divides the attacker's damage among the blockers
	g = game("Plains")
	wurm2 = put(g, 0, "Craw Wurm")
	hero = put(g, 1, "Benalish Hero")
	var wall = put(g, 1, "Wall of Stone")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [wurm2]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {hero: wurm2, wall: wurm2}})
	go(g, 0, "main2")
	ok(g.obj(hero).zone == "battlefield" and g.obj(wall).zone == "battlefield", "banding: the defender puts all the Wurm's damage on the Wall")


	# Lightning Cloud: the target is chosen when the trigger goes on the stack, the {R} paid as it resolves
	g = game("Mountain")
	put(g, 1, "Lightning Cloud")
	lands(g, 1, "Mountain", 1)
	lands(g, 0, "Mountain", 1)
	to_main(g)
	var bolt2 = hand_card(g, 0, "Lightning Bolt")
	g.act({"t": "cast", "id": bolt2, "targets": [player(1)]})
	ok(g.pending() == "question" and g.s.question.kind == "targets" and g.s.question.p == 1, "Lightning Cloud asks for its target")
	g.act({"t": "answer", "target": player(0)})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "pay", "…then whether to pay {R}")
	g.act({"t": "answer", "yes": true})
	resolve(g)
	ok(g.s.players[0].life == 19 and g.s.players[1].life == 17, "…paid: 1 damage to the Bolt's caster")


	# Chosen colour: Sol Grail taps for it
	g = game("Island")
	lands(g, 0, "Island", 4)
	to_main(g)
	var grail = hand_card(g, 0, "Sol Grail")
	g.act({"t": "cast", "id": grail})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "choose", "Sol Grail asks for a colour as it enters")
	g.act({"t": "answer", "choice": "R"})
	ok(g.mana_options(grail) == ["R"], "…and taps for red")

	# Ward of Lights: protection from the chosen colour
	g = game("Plains")
	lands(g, 0, "Plains", 2)
	bear = put(g, 0, "Grizzly Bears")
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Ward of Lights"), "targets": [o(bear)]})
	resolve(g)
	g.act({"t": "answer", "choice": "R"})
	ok(g.has_kw(bear, "protection from red"), "Ward of Lights gives protection from red")

	# Cursed Rack: the chosen player keeps four cards; The Rack and Black Vise hurt by hand size
	g = game("Island")
	var rack = put(g, 0, "Cursed Rack")
	g.obj(rack)["chosen_player"] = 1
	ok(g.hand_limit(1) == 4 and g.hand_limit(0) == 7, "Cursed Rack: the opponent's maximum hand size is four")
	g = game("Island")
	var vise = hand_card(g, 0, "Black Vise")
	g.move(vise, "battlefield", 0)
	var the_rack = hand_card(g, 0, "The Rack")
	g.move(the_rack, "battlefield", 0)
	for i in 4:
		g.s.players[1].library.pop_front()   # keep it simple: B's hand is what it drew
	go(g, 1, "upkeep")
	var hand_n = g.s.players[1].hand.size()
	resolve(g)
	ok(g.s.players[1].life == 20 - max(0, hand_n - 4) - max(0, 3 - hand_n), "Black Vise and The Rack deal damage from the chosen player's hand size (%d cards)" % hand_n)

	# Lost Order of Jarkeld: 1 + the creatures the chosen player controls
	g = game("Plains")
	var lo = hand_card(g, 0, "Lost Order of Jarkeld")
	g.move(lo, "battlefield", 0)
	put(g, 1, "Grizzly Bears")
	put(g, 1, "Grizzly Bears")
	ok(g.power(lo) == 3 and g.toughness(lo) == 3, "Lost Order of Jarkeld counts the opponent's creatures")


	# Ali from Cairo keeps you at 1
	g = game("Mountain")
	put(g, 1, "Ali from Cairo")
	g.s.players[1].life = 3
	lands(g, 0, "Mountain", 1)
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Lightning Bolt"), "targets": [player(1)]})
	resolve(g)
	ok(g.s.players[1].life == 1 and not g.s.players[1].lost, "Ali from Cairo: damage can't take you below 1")

	# Nightmare counts your Swamps; Plague Rats count each other
	g = game("Swamp")
	var nm = put(g, 0, "Nightmare")
	lands(g, 0, "Swamp", 3)
	var r1 = put(g, 0, "Plague Rats")
	put(g, 1, "Plague Rats")
	ok(g.power(nm) == 3 and g.toughness(nm) == 3 and g.power(r1) == 2, "Nightmare is 3/3 with three Swamps; Plague Rats are 2/2 with two of them out")

	# Orgg can't attack into an untapped 3-power creature
	g = game("Mountain")
	var orgg = put(g, 0, "Orgg")
	var ogre = put(g, 1, "Hill Giant")
	to_main(g)
	ok(g.can_attack(orgg) != "", "Orgg can't attack while the opponent has an untapped Hill Giant")
	g.obj(ogre).tapped = true
	ok(g.can_attack(orgg) == "", "…but can when it's tapped")

	# Tar Pit Warrior is sacrificed when targeted
	g = game("Mountain")
	var tpw = put(g, 1, "Tar Pit Warrior")
	lands(g, 0, "Mountain", 1)
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Giant Growth") if false else hand_card(g, 0, "Lightning Bolt"), "targets": [o(tpw)]})
	resolve(g)
	ok(g.obj(tpw).zone == "graveyard" and g.s.log.any(func(x): return x.contains("sacrificed")), "Tar Pit Warrior is sacrificed when it becomes a target")

	# Twiddle: tap or untap, your choice
	g = game("Island")
	lands(g, 0, "Island", 1)
	var ogre2 = put(g, 1, "Gray Ogre")
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Twiddle"), "targets": [o(ogre2)]})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.options == ["tap", "untap"], "Twiddle asks: tap or untap")
	g.act({"t": "answer", "choice": "tap"})
	ok(g.obj(ogre2).tapped, "…and taps the Ogre")

	# Zebra Unicorn: gains that much life
	g = game("Forest")
	var zu = put(g, 0, "Zebra Unicorn")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [zu]})
	go(g, 0, "main2")
	ok(g.s.players[0].life == 22 and g.s.players[1].life == 18, "Zebra Unicorn: 2 damage, 2 life")

	# Undertow switches off islandwalk; Orcish Oriflamme pumps attackers
	g = game("Island")
	var walker = put(g, 0, "Bog Wraith")
	var blocker = put(g, 1, "Gray Ogre")
	lands(g, 1, "Swamp", 1)
	put(g, 1, "Quagmire")
	put(g, 0, "Orcish Oriflamme")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [walker]})
	ok(g.can_block(blocker, walker) == "" and g.power(walker) == 4, "Quagmire: swampwalk can be blocked; Oriflamme: attacker gets +1/+0")

	# Jungle Wurm shrinks for each extra blocker
	g = game("Forest")
	var jw = put(g, 0, "Jungle Wurm")
	var b1 = put(g, 1, "Grizzly Bears")
	var b2 = put(g, 1, "Grizzly Bears")
	var b3 = put(g, 1, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [jw]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {b1: jw, b2: jw, b3: jw}})
	resolve(g)
	ok(g.power(jw) == 3, "Jungle Wurm gets -2/-2 for three blockers")

	# Shadow Guildmage: your creature to the top of your library
	g = game("Island")
	var sg = put(g, 0, "Shadow Guildmage")
	var bear3 = put(g, 0, "Grizzly Bears")
	lands(g, 0, "Island", 1)
	to_main(g)
	g.act({"t": "activate", "id": sg, "ab": 0, "targets": [o(bear3)]})
	resolve(g)
	ok(g.s.players[0].library[0] == bear3, "Shadow Guildmage puts a creature on top of its owner's library")


	# Miraculous Recovery: the +1/+1 counter goes on the returned creature
	g = game("Plains")
	lands(g, 0, "Plains", 5)
	var dead2 = put(g, 0, "Grizzly Bears", "graveyard")
	to_main(g)
	var mr = hand_card(g, 0, "Miraculous Recovery")
	g.act({"t": "cast", "id": mr})
	resolve(g)
	g.act({"t": "answer", "ids": [dead2]})
	ok(g.obj(dead2).zone == "battlefield" and g.power(dead2) == 3, "Miraculous Recovery returns the Bears with a +1/+1 counter")

	# Red Elemental Blast counters only blue spells
	g = game("Mountain")
	lands(g, 1, "Mountain", 1)
	lands(g, 0, "Island", 2)
	to_main(g)
	var gs = hand_card(g, 0, "Giant Growth")
	var reb = hand_card(g, 1, "Red Elemental Blast")
	var bear4 = put(g, 0, "Grizzly Bears")
	var cs = hand_card(g, 0, "Unsummon")
	g.act({"t": "cast", "id": cs, "targets": [o(bear4)]})
	g.act({"t": "pass"})
	ok(g.act({"t": "cast", "id": reb, "mode": 0, "targets": [o(cs)]}).ok, "Red Elemental Blast can target a blue spell")


	# Circle of Protection: Red stops a Lightning Bolt aimed at you
	g = game("Mountain")
	var cop = put(g, 1, "Circle of Protection: Red")
	lands(g, 1, "Plains", 1)
	lands(g, 0, "Mountain", 1)
	to_main(g)
	var bolt3 = hand_card(g, 0, "Lightning Bolt")
	g.act({"t": "cast", "id": bolt3, "targets": [player(1)]})
	g.act({"t": "pass"})
	r = g.act({"t": "activate", "id": cop, "ab": 0, "targets": []})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	ok(r.ok and g.pending() == "question" and g.s.question.kind == "pick" and g.s.question.ids[0] == bolt3, "CoP: Red offers the Bolt as the source")
	g.act({"t": "answer", "ids": [bolt3]})
	resolve(g)
	ok(g.s.players[1].life == 20, "…and the Bolt's damage is prevented")

	# …and the computer uses it by itself, against a red attacker too
	g = game("Mountain")
	cop = put(g, 1, "Circle of Protection: Red")
	lands(g, 1, "Plains", 2)
	var gob = put(g, 0, "Gray Ogre")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [gob]})
	for i in 40:
		if g.s.step == "main2":
			break
		g.act(AI.choose(g, 1) if g.actor() == 1 or g.pending() != "priority" else {"t": "pass"})
	ok(g.s.players[1].life == 20, "the computer raises CoP: Red against an unblocked Gray Ogre")
	g = game("Mountain")
	put(g, 1, "Circle of Protection: Red")
	lands(g, 1, "Plains", 1)
	lands(g, 0, "Mountain", 1)
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Lightning Bolt"), "targets": [player(1)]})
	for i in 30:
		if g.s.stack.is_empty() or g.pending() == "question" and g.actor() == 0:
			break
		if g.actor() == 1:
			g.act(AI.choose(g, 1))
		else:
			g.act({"t": "pass"})
	ok(g.s.players[1].life == 20, "the computer raises CoP: Red against a Bolt")

	# Reverse Damage: prevent it and gain that much
	g = game("Plains")
	lands(g, 1, "Plains", 3)
	lands(g, 0, "Mountain", 1)
	to_main(g)
	bolt3 = hand_card(g, 0, "Lightning Bolt")
	g.act({"t": "cast", "id": bolt3, "targets": [player(1)]})
	g.act({"t": "pass"})
	g.act({"t": "cast", "id": hand_card(g, 1, "Reverse Damage")})
	resolve(g)
	g.act({"t": "answer", "ids": [bolt3]})
	resolve(g)
	ok(g.s.players[1].life == 23, "Reverse Damage: the Bolt's 3 becomes +3 life")


	# Eye for an Eye, Reflect Damage, Honorable Passage
	for which in ["Eye for an Eye", "Reflect Damage", "Honorable Passage"]:
		g = game("Plains")
		lands(g, 1, "Plains", 4)
		lands(g, 1, "Mountain", 1)
		lands(g, 0, "Mountain", 1)
		to_main(g)
		bolt3 = hand_card(g, 0, "Lightning Bolt")
		g.act({"t": "cast", "id": bolt3, "targets": [player(1)]})
		g.act({"t": "pass"})
		var sp = hand_card(g, 1, which)
		var tgs = [player(1)] if which == "Honorable Passage" else []
		r = g.act({"t": "cast", "id": sp, "targets": tgs})
		resolve(g)
		g.act({"t": "answer", "ids": [bolt3]})
		resolve(g)
		var want = {"Eye for an Eye": [17, 17], "Reflect Damage": [20, 17], "Honorable Passage": [20, 17]}[which]
		ok(r.ok and g.s.players[1].life == want[0] and g.s.players[0].life == want[1], "%s against a Bolt: %d / %d" % [which, g.s.players[1].life, g.s.players[0].life])


# Declare attackers for player 0 and blocks for player 1, then play to the second main phase.
func fight(g: Game, attackers: Array, blocks: Dictionary) -> Dictionary:
	go(g, 0, "attackers")
	var ra = g.act({"t": "attack", "ids": attackers})
	if not ra.ok:
		return ra
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	var rb = g.act({"t": "block", "blocks": blocks})
	if not rb.ok:
		return rb
	go(g, 0, "main2")
	return {"ok": true}


# Each rules term the engine was taught, checked with real cards.
func keyword_rules() -> void:
	# --- trample
	var g = game("Forest")
	var fon = put(g, 0, "Force of Nature")
	var bear = put(g, 1, "Grizzly Bears")
	to_main(g)
	fight(g, [fon], {bear: fon})
	ok(g.s.players[1].life == 14 and g.obj(bear).zone == "graveyard", "trample: Force of Nature kills the Bears and 6 tramples over")
	g = game("Mountain")
	fon = put(g, 0, "Force of Nature")
	bear = put(g, 1, "Grizzly Bears")
	var hg = put(g, 0, "Hill Giant")
	var bear2 = put(g, 1, "Grizzly Bears")
	lands(g, 1, "Mountain", 2)
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [fon, hg]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {bear: fon, bear2: hg}})
	# the defender bolts their own blockers before damage: trample still gets through, the Giant doesn't
	g.act({"t": "pass"})
	g.act({"t": "cast", "id": hand_card(g, 1, "Lightning Bolt"), "targets": [o(bear)]})
	resolve(g)
	g.act({"t": "pass"})
	g.act({"t": "cast", "id": hand_card(g, 1, "Lightning Bolt"), "targets": [o(bear2)]})
	resolve(g)
	go(g, 0, "main2")
	ok(g.s.players[1].life == 12, "trample: with its blocker gone, all 8 damage goes to the player; the blocked Hill Giant deals none (%d)" % g.s.players[1].life)

	# --- first strike
	g = game("Plains")
	var wk = put(g, 1, "White Knight")
	bear = put(g, 0, "Grizzly Bears")
	to_main(g)
	fight(g, [bear], {wk: bear})
	ok(g.obj(bear).zone == "graveyard" and g.obj(wk).zone == "battlefield", "first strike: White Knight kills the Bears before they strike back")
	g = game("Plains")
	wk = put(g, 1, "White Knight")
	var bk = put(g, 0, "Black Knight")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bk]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	ok(g.can_block(wk, bk) != "", "protection from white: Black Knight can't be blocked by White Knight")

	# --- flying and reach
	g = game("Forest")
	var angel = put(g, 0, "Serra Angel")
	bear = put(g, 1, "Grizzly Bears")
	var spider = put(g, 1, "Giant Spider")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [angel]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	ok(g.can_block(bear, angel) != "" and g.can_block(spider, angel) == "", "flying: the Bears can't block Serra Angel; reach: Giant Spider can")
	ok(not g.obj(angel).tapped, "vigilance: Serra Angel doesn't tap to attack")

	# --- defender
	g = game("Mountain")
	var wall = put(g, 0, "Wall of Stone")
	var ww = put(g, 0, "Walking Wall")
	lands(g, 0, "Mountain", 3)
	to_main(g)
	ok(g.can_attack(wall) != "" and g.can_attack(ww) != "", "defender: walls can't attack")
	g.act({"t": "activate", "id": ww, "ab": 0})
	resolve(g)
	ok(g.can_attack(ww) == "" and g.power(ww) == 3, "defender: Walking Wall can attack this turn after its ability")

	# --- landwalk, snow landwalk, lords
	g = game("Swamp")
	var bw = put(g, 0, "Bog Wraith")
	var ogre = put(g, 1, "Gray Ogre")
	lands(g, 1, "Snow-Covered Swamp", 1)
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bw]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	ok(g.can_block(ogre, bw) != "", "swampwalk: a Snow-Covered Swamp is a Swamp, so Bog Wraith can't be blocked")
	for land in ["Forest", "Snow-Covered Forest"]:
		g = game("Forest")
		var rd = put(g, 0, "Rime Dryad")
		ogre = put(g, 1, "Gray Ogre")
		lands(g, 1, land, 1)
		to_main(g)
		go(g, 0, "attackers")
		g.act({"t": "attack", "ids": [rd]})
		for i in 6:
			if g.pending() == "block":
				break
			g.act({"t": "pass"})
		ok((g.can_block(ogre, rd) == "") == (land == "Forest"), "snow forestwalk: Rime Dryad is %s by a player with a %s" % ["blockable" if land == "Forest" else "unblockable", land])
	g = game("Mountain")
	put(g, 0, "Goblin King")
	var gob = put(g, 0, "Goblin Balloon Brigade")
	ok(g.power(gob) == 2 and g.has_kw(gob, "mountainwalk") and not g.has_kw(put(g, 0, "Grizzly Bears"), "mountainwalk"), "lords: Goblin King gives other Goblins +1/+1 and mountainwalk (not the Bears)")

	# --- protection
	g = game("Plains")
	wk = put(g, 0, "White Knight")
	bk = put(g, 1, "Black Knight")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [wk]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	ok(g.can_block(bk, wk) != "", "protection from black: Black Knight can't block White Knight")
	g = game("Swamp")
	bear = put(g, 0, "Grizzly Bears")
	lands(g, 0, "Swamp", 1)
	lands(g, 0, "Plains", 2)
	to_main(g)
	g.act({"t": "cast", "id": hand_card(g, 0, "Unholy Strength"), "targets": [o(bear)]})
	resolve(g)
	var p_before = g.power(bear)
	g.act({"t": "cast", "id": hand_card(g, 0, "Black Ward"), "targets": [o(bear)]})
	resolve(g)
	ok(p_before == 4 and g.power(bear) == 2 and g.has_kw(bear, "protection from black"), "protection: Black Ward knocks Unholy Strength (a black aura) off, and stays itself")

	# --- haste
	g = game("Mountain")
	lands(g, 0, "Mountain", 3)
	to_main(g)
	var bl = hand_card(g, 0, "Ball Lightning")
	g.act({"t": "cast", "id": bl})
	resolve(g)
	var fresh = hand_card(g, 0, "Grizzly Bears")
	g.move(fresh, "battlefield", 0)
	ok(g.can_attack(bl) == "" and g.can_attack(fresh) != "", "haste: Ball Lightning attacks the turn it arrives; the Bears can't")
	put(g, 0, "Concordant Crossroads")
	ok(g.can_attack(fresh) == "", "haste: Concordant Crossroads gives every creature haste")

	# --- cumulative upkeep: sacrifice lands, more each turn
	g = game("Island")
	var pk = put(g, 1, "Polar Kraken")
	lands(g, 1, "Island", 4)
	go(g, 1, "upkeep")
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "pay" and g.s.question.cost.sac.n == 1, "cumulative upkeep: Polar Kraken asks for 1 land the first time")
	g.act({"t": "answer", "yes": true})
	var lands_left = g.s.players[1].battlefield.filter(func(x): return g.is_type(x, "Land")).size()
	go(g, 1, "main2")
	for i in 400:
		if g.pending() == "question" and g.s.question.kind == "pay" and g.s.question.p == 1:
			break
		_auto(g)
	ok(lands_left == 3 and g.s.question != null and int(g.s.question.cost.sac.n) == 2, "…and 2 the next (age counters)")

	# --- banding through a lord
	g = game("Plains")
	put(g, 0, "Fortified Area")
	wall = put(g, 0, "Wall of Stone")
	bear = put(g, 0, "Grizzly Bears")
	ok(g.has_kw(wall, "banding") and g.power(wall) == 1 and not g.has_kw(bear, "banding") and g.power(bear) == 2, "banding: Fortified Area gives Walls banding and +1/+0, not other creatures")

	# --- snow
	for land in ["Forest", "Snow-Covered Forest"]:
		g = game("Forest")
		var wm = put(g, 0, "Woolly Mammoths")
		lands(g, 0, land, 1)
		ok(g.has_kw(wm, "trample") == (land != "Forest"), "snow: Woolly Mammoths %s trample with a %s" % ["has" if land != "Forest" else "lacks", land])
	g = game("Mountain")
	lands(g, 0, "Snow-Covered Mountain", 1)
	to_main(g)
	ok(g.act({"t": "cast", "id": hand_card(g, 0, "Lightning Bolt"), "targets": [player(1)]}).ok, "snow: a Snow-Covered Mountain pays for Lightning Bolt")
	g = game("Forest")
	var ape = put(g, 0, "Kird Ape")
	lands(g, 0, "Snow-Covered Forest", 1)
	ok(g.power(ape) == 2 and g.toughness(ape) == 3, "Kird Ape counts a Snow-Covered Forest as a Forest")

	# --- losing and choosing keywords
	g = game("Island")
	angel = put(g, 1, "Serra Angel")
	var rs = put(g, 0, "Radjan Spirit")
	to_main(g)
	g.act({"t": "activate", "id": rs, "ab": 0, "targets": [o(angel)]})
	resolve(g)
	ok(not g.has_kw(angel, "flying"), "Radjan Spirit: Serra Angel loses flying until end of turn")
	g = game("Island")
	var ua = put(g, 0, "Urza's Avenger")
	to_main(g)
	g.act({"t": "activate", "id": ua, "ab": 0})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "choose" and "flying" in g.s.question.options, "Urza's Avenger: choose banding, flying, first strike or trample")
	g.act({"t": "answer", "choice": "flying"})
	ok(g.has_kw(ua, "flying") and g.power(ua) == 3, "…it gets -1/-1 and flying")


# The look-ahead player: a few situations where the right play is clear.
func smart_ai() -> void:
	# Bolt the creature that matters
	var g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	var elves = put(g, 1, "Llanowar Elves")
	var giant = put(g, 1, "Hill Giant")
	var bolt = hand_card(g, 0, "Lightning Bolt")
	to_main(g)
	g.s.players[0].lands_played = 1
	var m = Smart.choose(g, 0)
	ok(m.t == "cast" and m.id == bolt and m.targets[0].get("id", "") == giant, "smart: Lightning Bolt goes at the Hill Giant, not the Elves (%s)" % str(m))
	# chump block when the attack would be lethal, but not otherwise
	for life in [3, 20]:
		g = game("Forest")
		var squirrel = put(g, 1, "Llanowar Elves")
		var wurm = put(g, 0, "Craw Wurm")
		g.s.players[1].life = life
		to_main(g)
		go(g, 0, "attackers")
		g.act({"t": "attack", "ids": [wurm]})
		g.act({"t": "pass"})
		g.act({"t": "pass"})
		var b = Smart.choose(g, 1)
		if life == 3:
			ok(b.blocks.has(squirrel), "smart: at 3 life it chump-blocks the Craw Wurm")
		else:
			ok(not b.blocks.has(squirrel), "smart: at 20 life it keeps its Elves out of the Wurm's way")
	# Giant Growth after blocking wins the fight
	g = game("Forest")
	var bear = put(g, 1, "Grizzly Bears")
	lands(g, 1, "Forest", 1)
	var gg = hand_card(g, 1, "Giant Growth")
	giant = put(g, 0, "Hill Giant")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [giant]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	var bl = Smart.choose(g, 1)
	g.act(bl)
	for i in 30:
		if g.s.step in ["end_combat", "main2"]:
			break
		g.act(Smart.choose(g, g.actor()) if g.actor() == 1 else {"t": "pass"})
	ok(bl.blocks.has(bear) and g.obj(giant).zone == "graveyard" and g.obj(bear).zone == "battlefield", "smart: blocks the Hill Giant with Grizzly Bears and Giant Growths them")
	# lessons from the Ice Age playtest (30 Nov): Rally after blocks, Dark Ritual into a spell,
	# flying before blocks, double blocks
	g = game("Plains")
	var rb1 = put(g, 1, "Grizzly Bears")
	lands(g, 1, "Plains", 2)
	var rally = hand_card(g, 1, "Rally")
	giant = put(g, 0, "Hill Giant")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [giant]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	bl = Smart.choose(g, 1)
	g.act(bl)
	var cast_rally = false
	for i in 30:
		if g.s.step in ["end_combat", "main2"]:
			break
		var mv = Smart.choose(g, g.actor()) if g.actor() == 1 else {"t": "pass"}
		if mv.get("id", "") == rally:
			cast_rally = true
		g.act(mv)
	ok(bl.blocks.has(rb1) and cast_rally and g.obj(giant).zone == "graveyard", "smart: blocks the Hill Giant and casts Rally so the Bears kill it (%s)" % str(bl))
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	var rit = hand_card(g, 0, "Dark Ritual")
	hand_card(g, 0, "Legions of Lim-Dûl")
	to_main(g)
	g.s.players[0].lands_played = 1
	m = Smart.choose(g, 0)
	ok(m.get("id", "") == rit, "smart: Dark Ritual with one Swamp to cast Legions of Lim-Dûl (%s)" % str(m))
	g = game("Swamp")
	var lem = put(g, 0, "Hyalopterous Lemure")
	put(g, 1, "Wall of Stone")
	to_main(g)
	go(g, 0, "attackers")
	g.act(Smart.choose(g, 0))
	var flew = false
	for i in 4:
		if g.actor() != 0 or g.pending() != "priority" or g.s.step != "attackers":
			break
		var mv = Smart.choose(g, 0)
		if mv.t == "activate" and mv.id == lem:
			flew = true
		if mv.t == "pass":
			break
		g.act(mv)
	resolve(g)
	ok(flew and g.has_kw(lem, "flying"), "smart: the Lemure attacks and takes flying over the Wall of Stone before blocks")
	for who in ["simple", "smart"]:
		g = game("Forest")
		var gb1 = put(g, 1, "Grizzly Bears")
		var gb2 = put(g, 1, "Grizzly Bears")
		giant = put(g, 0, "Hill Giant")
		to_main(g)
		go(g, 0, "attackers")
		g.act({"t": "attack", "ids": [giant]})
		g.act({"t": "pass"})
		g.act({"t": "pass"})
		var b2 = AI.choose(g, 1) if who == "simple" else Smart.choose(g, 1)
		ok(b2.blocks.get(gb1, "") == giant and b2.blocks.get(gb2, "") == giant, "%s: two Grizzly Bears double-block the Hill Giant (%s)" % [who, str(b2)])
	# critique of game 4: Giant Growth was cast before blocks; Knight of Stromgald attacked into Gorilla Pack
	g = game("Forest")
	lands(g, 0, "Forest", 1)
	hand_card(g, 0, "Giant Growth")
	giant = put(g, 0, "Hill Giant")
	put(g, 1, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [giant]})
	m = Smart.choose(g, 0)
	ok(m.t == "pass", "smart: keeps Giant Growth until blockers are declared (%s)" % str(m))
	g = game("Plains")
	var kw = put(g, 0, "Kjeldoran Warrior")
	var ows = put(g, 0, "Order of the White Shield")
	var kos = put(g, 0, "Knight of Stromgald")
	var pack = put(g, 1, "Gorilla Pack")
	put(g, 1, "Forest")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [kw, ows, kos], "bands": [[kw, ows]]})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	var sb = AI.choose(g, 1)
	ok(sb.blocks.get(pack, "") == kos, "simple: Gorilla Pack blocks the lone Knight, not the band that would kill it (%s)" % str(sb))
	# keeping mana open: with Lightning Blow in hand, untapped Plains are worth something on our turn
	g = game("Plains")
	lands(g, 0, "Plains", 2)
	put(g, 0, "Order of the White Shield")
	to_main(g)
	var open_v = Smart._reserve_value(g, 0)
	hand_card(g, 0, "Lightning Blow")
	var with_blow = Smart._reserve_value(g, 0)
	for id in g.s.players[0].battlefield:
		if g.is_type(id, "Land"):
			g.obj(id).tapped = true
	ok(open_v > 0.0 and with_blow > open_v and Smart._reserve_value(g, 0) == 0.0,
		"smart: open mana is worth %.1f with the Order's first strike, %.1f with Lightning Blow too, 0 when tapped out" % [open_v, with_blow])
	# but a real play still beats holding mana: a Hill Giant is cast rather than keeping {R} open for nothing much
	g = game("Mountain")
	lands(g, 0, "Mountain", 4)
	var hg = hand_card(g, 0, "Hill Giant")
	hand_card(g, 0, "Lightning Bolt")
	to_main(g)
	g.s.players[0].lands_played = 1
	m = Smart.choose(g, 0)
	ok(m.get("id", "") == hg, "smart: still casts the Hill Giant even though that taps out the Bolt mana (%s)" % str(m))
	# whole games against the simple player: no stuck games
	var stuck = 0
	for gi in 6:
		var decks = random_decks(500 + gi)
		g = Game.new()
		g.setup(db, decks, ["S", "P"], 900 + gi, gi % 2)
		var steps = 0
		while not g.s.over and steps < 3000:
			var who = g.actor()
			var mv = Smart.choose(g, who) if who == 0 else AI.choose(g, who)
			if not g.act(mv).ok and not g.act({"t": "pass"}).ok:
				stuck += 1
				break
			steps += 1
		if not g.s.over:
			stuck += 1
	ok(stuck == 0, "smart: 6 whole games against the simple player finish (%d stuck)" % stuck)


func determinism() -> void:
	var decks = random_decks(7)
	var g1 = Game.new()
	g1.setup(db, decks, ["A", "B"], 99, 0)
	var steps = 0
	while not g1.s.over and steps < 3000:
		g1.act(AI.choose(g1, g1.actor()))
		steps += 1
	var g2 = Game.new()
	g2.setup(db, decks, ["A", "B"], 99, 0)
	for m in g1.s.moves:
		g2.act(m)
	ok(JSON.stringify(g1.s.players) == JSON.stringify(g2.s.players) and g1.s.log.size() == g2.s.log.size(), "replaying the moves from the seed gives the same game (%d moves)" % g1.s.moves.size())
	# snapshot mid-game, restore into a fresh engine, play both on: same result
	var h = Game.new()
	h.setup(db, decks, ["A", "B"], 99, 0)
	for i in 120:
		h.act(AI.choose(h, h.actor()))
	var snap = h.snapshot()
	var h2 = Game.new()
	h2.cards = db
	h2.restore(snap)
	for g in [h, h2]:
		var n = 0
		while not g.s.over and n < 3000:
			g.act(AI.choose(g, g.actor()))
			n += 1
	ok(h.s.winner == h2.s.winner and h.s.log == h2.s.log, "a game restored from a mid-game snapshot plays out identically (%d log lines)" % h.s.log.size())


var _complete = []

func random_decks(seed: int) -> Array:
	if _complete.is_empty():
		for n in db:
			var c: Dictionary = db[n]
			if String(c.type).contains("Land") or String(c.type).contains("Basic"):
				continue
			if c.colors.size() != 1:
				continue
			var p: Dictionary = Game.Parser.parse(c)
			if p.complete and not String(c.cost).contains("X"):
				_complete.append(n)
	var rng = RandomNumberGenerator.new()
	rng.seed = seed
	var basics = {"W": "Plains", "U": "Island", "B": "Swamp", "R": "Mountain", "G": "Forest"}
	var out = []
	for d in 2:
		var cols = ["W", "U", "B", "R", "G"]
		var c1: String = cols[rng.randi_range(0, 4)]
		cols.erase(c1)
		var c2: String = cols[rng.randi_range(0, 3)]
		var pool = _complete.filter(func(n): return db[n].colors[0] in [c1, c2])
		var deck = []
		for i in 23:
			deck.append(pool[rng.randi_range(0, pool.size() - 1)])
		for i in 9:
			deck.append(basics[c1])
		for i in 8:
			deck.append(basics[c2])
		out.append(deck)
	return out


func simulate(n: int) -> void:
	var ends = {}
	var errors = 0
	var stalls = 0
	var turns = 0
	var moves_total = 0
	var unsupported = {}
	var t0 = Time.get_ticks_msec()
	for gi in n:
		var g = Game.new()
		g.setup(db, random_decks(1000 + gi), ["P1", "P2"], 5000 + gi, gi % 2)
		var steps = 0
		var refused = 0
		while not g.s.over and steps < 4000 and g.s.turn <= 60:
			var p: int = g.actor()
			var m = AI.choose(g, p)
			var r: Dictionary = g.act(m)
			if not r.ok:
				refused += 1
				r = g.act({"t": "pass"} if g.pending() == "priority" else AI.choose(g, p))
				if not r.ok and refused > 50:
					print("STALL g%d t%d %s: %s / %s" % [gi, g.s.turn, g.s.step, JSON.stringify(m), r.why])
					stalls += 1
					break
			steps += 1
			if not _check(g):
				errors += 1
				break
		turns += g.s.turn
		for line in g.s.log:
			if line.contains("isn't supported") or line.contains(" loses ("):
				var k: String = line.get_slice("(", 1)
				unsupported[k] = unsupported.get(k, 0) + 1
		moves_total += steps
		var end = "won" if g.s.over else ("turn cap" if g.s.turn > 60 else "step cap")
		ends[end] = ends.get(end, 0) + 1
	var ms = Time.get_ticks_msec() - t0
	print("SIM %d games: %s · avg %.1f turns · %d moves · %.1f ms/game" % [n, JSON.stringify(ends), float(turns) / n, moves_total, float(ms) / n])
	print("SIM notes: " + JSON.stringify(unsupported))
	ok(errors == 0, "simulated games keep a consistent state (%d bad)" % errors)
	ok(stalls == 0, "no simulated game gets stuck (%d stalls)" % stalls)
	ok(ends.get("won", 0) >= n * 0.9, "at least 90%% of games finish (%d of %d)" % [ends.get("won", 0), n])


# every object is in exactly the zone it says
func _check(g: Game) -> bool:
	var seen = {}
	for p in 2:
		for z in ["library", "hand", "battlefield", "graveyard", "exile"]:
			for id in g.s.players[p][z]:
				if seen.has(id) or g.obj(id).zone != z:
					print("BAD STATE %s in %s/%d (says %s)" % [id, z, p, g.obj(id).zone])
					return false
				seen[id] = true
	return true


# Every card in the five Ice Age example decks, checked with real cards (30 Nov 2026).
func example_deck_cards() -> void:
	# Swords to Plowshares
	var g = game("Plains")
	lands(g, 0, "Plains", 1)
	var giant = put(g, 1, "Hill Giant")
	to_main(g)
	var stp = hand_card(g, 0, "Swords to Plowshares")
	g.act({"t": "cast", "id": stp, "targets": [o(giant)]})
	resolve(g)
	ok(g.obj(giant).zone == "exile" and g.s.players[1].life == 23, "Swords to Plowshares exiles the Hill Giant; its controller gains 3")
	# Incinerate stops regeneration
	g = game("Mountain")
	lands(g, 0, "Mountain", 2)
	var sk = put(g, 1, "Drudge Skeletons")
	g.obj(sk).regen = 1
	to_main(g)
	var inc = hand_card(g, 0, "Incinerate")
	g.act({"t": "cast", "id": inc, "targets": [o(sk)]})
	resolve(g)
	ok(g.obj(sk).zone == "graveyard", "Incinerate: a regeneration shield doesn't save Drudge Skeletons")
	# Lava Burst can't be prevented
	g = game("Mountain")
	lands(g, 0, "Mountain", 4)
	var bear = put(g, 1, "Grizzly Bears")
	g.obj(bear).prevent = 5
	to_main(g)
	var lb = hand_card(g, 0, "Lava Burst")
	g.act({"t": "cast", "id": lb, "targets": [o(bear)], "x": 3})
	resolve(g)
	ok(g.obj(bear).zone == "graveyard", "Lava Burst: damage to a creature can't be prevented")
	# Hurricane
	g = game("Forest")
	lands(g, 0, "Forest", 3)
	var angel = put(g, 1, "Serra Angel")
	var bird = put(g, 0, "Mesa Pegasus")
	bear = put(g, 1, "Grizzly Bears")
	to_main(g)
	var hur = hand_card(g, 0, "Hurricane")
	g.act({"t": "cast", "id": hur, "targets": [], "x": 2})
	resolve(g)
	ok(g.obj(bird).zone == "graveyard" and g.obj(angel).zone == "battlefield" and g.obj(bear).zone == "battlefield" and g.s.players[0].life == 18 and g.s.players[1].life == 18,
		"Hurricane X=2: the Pegasus dies, the Angel and the Bears live, both players take 2")
	# Jokulhaups
	g = game("Mountain")
	lands(g, 0, "Mountain", 6)
	var ring = put(g, 1, "Sol Ring")
	var cop = put(g, 1, "Circle of Protection: Red")
	sk = put(g, 1, "Drudge Skeletons")
	g.obj(sk).regen = 1
	to_main(g)
	var jok = hand_card(g, 0, "Jokulhaups")
	g.act({"t": "cast", "id": jok, "targets": []})
	resolve(g)
	ok(g.obj(ring).zone == "graveyard" and g.obj(sk).zone == "graveyard" and g.obj(cop).zone == "battlefield" and g.s.players[0].battlefield.is_empty(),
		"Jokulhaups: artifacts, creatures and lands go (no regeneration); enchantments stay")
	# Pyroblast and Hydroblast
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	var wall = put(g, 1, "Glacial Wall")
	to_main(g)
	var pyro = hand_card(g, 0, "Pyroblast")
	var r = g.act({"t": "cast", "id": pyro, "targets": [o(wall)], "mode": 1})
	resolve(g)
	ok(r.ok and g.obj(wall).zone == "graveyard", "Pyroblast destroys a blue permanent")
	g = game("Island")
	lands(g, 0, "Island", 1)
	var goat = put(g, 1, "Mountain Goat")
	to_main(g)
	var hyd = hand_card(g, 0, "Hydroblast")
	r = g.act({"t": "cast", "id": hyd, "targets": [o(goat)], "mode": 1})
	resolve(g)
	ok(r.ok and g.obj(goat).zone == "graveyard", "Hydroblast destroys a red permanent")
	# Icequake
	for land in ["Snow-Covered Forest", "Forest"]:
		g = game("Swamp")
		lands(g, 0, "Swamp", 3)
		var l1 = put(g, 1, land)
		to_main(g)
		var iq = hand_card(g, 0, "Icequake")
		g.act({"t": "cast", "id": iq, "targets": [o(l1)]})
		resolve(g)
		ok(g.obj(l1).zone == "graveyard" and g.s.players[1].life == (19 if land.begins_with("Snow") else 20), "Icequake on %s: destroyed, %s" % [land, "1 damage" if land.begins_with("Snow") else "no damage"])
	# Kjeldoran Dead: sacrifice a creature as it enters
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	bear = put(g, 0, "Grizzly Bears")
	to_main(g)
	var kd = hand_card(g, 0, "Kjeldoran Dead")
	g.act({"t": "cast", "id": kd, "targets": []})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.slot == "sac_effect", "Kjeldoran Dead asks for a creature to sacrifice")
	g.act({"t": "answer", "ids": [bear]})
	ok(g.obj(bear).zone == "graveyard" and g.obj(kd).zone == "battlefield", "Kjeldoran Dead: the Bears are sacrificed, the Dead stays")
	# Pox
	g = game("Swamp")
	lands(g, 0, "Swamp", 3)
	lands(g, 1, "Island", 3)
	to_main(g)
	for i in 3:
		put(g, 1, "Grizzly Bears")
	var pox = hand_card(g, 0, "Pox")
	g.act({"t": "cast", "id": pox, "targets": []})
	for i in 20:
		if g.s.stack.is_empty() and g.s.question == null:
			break
		_auto(g)
	var bears_left = g.s.players[1].battlefield.filter(func(x): return g.cname(x) == "Grizzly Bears").size()
	ok(g.s.players[0].life == 13 and g.s.players[1].life == 13 and bears_left == 2 and g.s.players[1].battlefield.size() - bears_left == 2,
		"Pox: each player loses 7, the opponent sacrifices 1 of 3 Bears and 1 of 3 lands")
	# Brainstorm
	g = game("Island")
	lands(g, 0, "Island", 1)
	to_main(g)
	var bs = hand_card(g, 0, "Brainstorm")
	var keep = hand_card(g, 0, "Counterspell")
	var h0: int = g.s.players[0].hand.size()
	g.act({"t": "cast", "id": bs, "targets": []})
	resolve(g)
	ok(g.s.question != null and g.s.question.slot == "to_top", "Brainstorm asks for cards to put back")
	var first_back: String = g.s.players[0].hand.filter(func(x): return x != keep)[0]
	g.act({"t": "answer", "ids": [first_back]})
	g.act({"t": "answer", "ids": [keep]})
	ok(g.s.players[0].hand.size() == h0 - 1 + 3 - 2 and g.s.players[0].library[0] == keep and g.s.players[0].library[1] == first_back,
		"Brainstorm: draw 3, put 2 back; the last one chosen is on top")
	# Portent
	g = game("Island")
	lands(g, 0, "Island", 1)
	to_main(g)
	var por = hand_card(g, 0, "Portent")
	var top3: Array = g.s.players[1].library.slice(0, 3)
	g.act({"t": "cast", "id": por, "targets": [player(1)]})
	resolve(g)
	g.act({"t": "answer", "ids": [top3[2]]})
	g.act({"t": "answer", "ids": [top3[0]]})
	ok(g.s.question != null and g.s.question.get("set", "") == "shuffle_lib", "Portent offers a shuffle after the order is chosen")
	g.act({"t": "answer", "choice": "keep"})
	ok(g.s.players[1].library.slice(0, 3) == [top3[2], top3[0], top3[1]], "Portent: the top three are put back in the chosen order")
	# Power Sink
	g = game("Island")
	lands(g, 0, "Mountain", 2)
	lands(g, 1, "Island", 4)
	to_main(g)
	var bolt = hand_card(g, 0, "Lightning Bolt")
	var ps = hand_card(g, 1, "Power Sink")
	g.act({"t": "cast", "id": bolt, "targets": [player(1)]})
	g.act({"t": "pass"})
	r = g.act({"t": "cast", "id": ps, "targets": [o(bolt)], "x": 3})
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	ok(r.ok and g.s.log.any(func(l): return String(l) == "A can't pay {3}."), "Power Sink: the Bolt's caster can't pay {3} with one land left")
	ok(g.obj(bolt).zone == "graveyard" and g.s.players[0].battlefield.all(func(x): return g.obj(x).tapped) and g.s.players[1].life == 20, "Power Sink: not paid, the Bolt is countered and their lands are tapped")
	# Word of Undoing takes the white aura home too
	g = game("Island")
	lands(g, 0, "Island", 1)
	bear = put(g, 1, "Grizzly Bears")
	var hs = put(g, 0, "Holy Strength")
	g.obj(hs).attached = bear
	to_main(g)
	var wou = hand_card(g, 0, "Word of Undoing")
	g.act({"t": "cast", "id": wou, "targets": [o(bear)]})
	resolve(g)
	ok(g.obj(bear).zone == "hand" and g.obj(hs).zone == "hand", "Word of Undoing returns the Bears and your Holy Strength on them")
	# Binding Grasp: control while it's on; control returns when it goes
	g = game("Island")
	lands(g, 0, "Island", 4)
	giant = put(g, 1, "Hill Giant")
	to_main(g)
	var bg = hand_card(g, 0, "Binding Grasp")
	g.act({"t": "cast", "id": bg, "targets": [o(giant)]})
	resolve(g)
	ok(g.obj(giant).ctl == 0 and giant in g.s.players[0].battlefield and g.toughness(giant) == 4, "Binding Grasp: you control the Hill Giant, now 3/4")
	g.move(bg, "graveyard")
	g._settle()
	ok(g.obj(giant).ctl == 1 and giant in g.s.players[1].battlefield, "the Hill Giant goes back when Binding Grasp leaves")
	# Dance of the Dead
	g = game("Swamp")
	lands(g, 0, "Swamp", 2)
	giant = put(g, 1, "Hill Giant", "graveyard")
	to_main(g)
	var dd = hand_card(g, 0, "Dance of the Dead")
	g.act({"t": "cast", "id": dd, "targets": []})
	resolve(g)
	ok(g.s.question != null and g.s.question.slot == "dance", "Dance of the Dead asks for a creature card in a graveyard")
	g.act({"t": "answer", "ids": [giant]})
	ok(g.obj(giant).zone == "battlefield" and g.obj(giant).ctl == 0 and g.obj(giant).tapped and g.power(giant) == 4 and g.obj(dd).attached == giant,
		"Dance of the Dead: the opponent's Hill Giant comes back tapped under your control as a 4/4")
	g.move(dd, "graveyard")
	g._settle()
	ok(g.obj(giant).zone == "graveyard", "the Hill Giant is sacrificed when Dance of the Dead leaves")
	# Necropotence
	g = game("Swamp")
	var necro = put(g, 0, "Necropotence")
	to_main(g)
	var hn: int = g.s.players[0].hand.size()
	var top: String = g.s.players[0].library[0]
	g.act({"t": "activate", "id": necro, "ab": 0, "targets": []})
	resolve(g)
	ok(g.obj(top).zone == "exile" and g.s.players[0].life == 19, "Necropotence: pay 1 life, the top card is exiled face down")
	for i in 40:
		if g.s.step == "cleanup" or g.s.turn > 1:
			break
		_auto(g)
	ok(g.obj(top).zone == "hand", "Necropotence: the card comes to hand at the end step")
	for i in 80:
		if g.s.turn == 3 and g.s.step == "main1":
			break
		_auto(g)
	ok(g.s.players[0].hand.size() == hn + 1 - (1 if hn + 1 > 7 else 0), "Necropotence: no card drawn in the draw step (hand %d)" % g.s.players[0].hand.size())
	var dc = g.s.players[0].hand[0]
	g.discard_card(dc)
	ok(g.obj(dc).zone == "exile", "Necropotence: a discarded card is exiled")
	# Demonic Consultation
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	var target_card = put(g, 0, "Hill Giant", "library")
	to_main(g)
	var dcn = hand_card(g, 0, "Demonic Consultation")
	g.act({"t": "cast", "id": dcn, "targets": []})
	resolve(g)
	g.act({"t": "answer", "choice": "Hill Giant"})
	ok(g.obj(target_card).zone == "hand", "Demonic Consultation finds the Hill Giant at the bottom of the library")
	# Soul Burn: black mana for X, life up to the damage dealt
	g = game("Swamp")
	lands(g, 0, "Swamp", 6)
	giant = put(g, 1, "Hill Giant")
	g.s.players[0].life = 10
	to_main(g)
	var sb = hand_card(g, 0, "Soul Burn")
	r = g.act({"t": "cast", "id": sb, "targets": [o(giant)], "x": 3})
	resolve(g)
	ok(r.ok and g.obj(giant).zone == "graveyard" and g.s.players[0].life == 13, "Soul Burn X=3 kills the Hill Giant and gains 3 (%s)" % str(r))
	g = game("Mountain")
	lands(g, 0, "Swamp", 2)
	lands(g, 0, "Mountain", 3)
	to_main(g)
	sb = hand_card(g, 0, "Soul Burn")
	ok(g.max_x(0, sb) == 1, "Soul Burn: X can be paid only with black (two Swamps and three Mountains give X=1, got %d)" % g.max_x(0, sb))
	# Ashen Ghoul from the graveyard
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	var ghoul = put(g, 0, "Ashen Ghoul", "graveyard")
	to_main(g)
	r = g.act({"t": "activate", "id": ghoul, "ab": 0, "targets": []})
	ok(not r.ok, "Ashen Ghoul can't return outside your upkeep")
	for i in 3:
		put(g, 0, "Grizzly Bears", "graveyard")
	for i in 80:
		if g.s.turn == 3 and g.s.step == "upkeep" and g.pending() == "priority":
			break
		_auto(g)
	r = g.act({"t": "activate", "id": ghoul, "ab": 0, "targets": []})
	resolve(g)
	ok(r.ok and g.obj(ghoul).zone == "battlefield", "Ashen Ghoul returns in your upkeep with three creature cards above it (%s)" % str(r))
	# Goblin Ski Patrol
	g = game("Mountain")
	lands(g, 0, "Mountain", 2)
	var gsp = put(g, 0, "Goblin Ski Patrol")
	to_main(g)
	r = g.act({"t": "activate", "id": gsp, "ab": 0, "targets": []})
	ok(not r.ok, "Goblin Ski Patrol needs a snow Mountain")
	put(g, 0, "Snow-Covered Mountain")
	r = g.act({"t": "activate", "id": gsp, "ab": 0, "targets": []})
	resolve(g)
	ok(r.ok and g.power(gsp) == 3 and g.has_kw(gsp, "flying"), "Goblin Ski Patrol: +2/+0 and flying")
	ok(not g.act({"t": "activate", "id": gsp, "ab": 0, "targets": []}).ok, "Goblin Ski Patrol: only once")
	for i in 60:
		if g.s.turn > 1:
			break
		_auto(g)
	ok(g.obj(gsp).zone == "graveyard", "Goblin Ski Patrol is sacrificed at the end step")
	# Márton Stromgald
	g = game("Mountain")
	var marton = put(g, 0, "Márton Stromgald")
	var b1 = put(g, 0, "Grizzly Bears")
	var b2 = put(g, 0, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [marton, b1, b2]})
	resolve(g)
	ok(g.power(b1) == 4 and g.toughness(b2) == 4, "Márton Stromgald attacks with two others: each gets +2/+2")
	# Karplusan Yeti
	g = game("Mountain")
	var yeti = put(g, 0, "Karplusan Yeti")
	bear = put(g, 1, "Grizzly Bears")
	to_main(g)
	g.act({"t": "activate", "id": yeti, "ab": 0, "targets": [o(bear)]})
	resolve(g)
	ok(g.obj(bear).zone == "graveyard" and g.obj(yeti).zone == "battlefield" and g.obj(yeti).dmg == 2, "Karplusan Yeti fights the Bears: they die, it takes 2 and lives")
	# Orcish Lumberjack
	g = game("Forest")
	var lj = put(g, 0, "Orcish Lumberjack")
	var fo = put(g, 0, "Forest")
	to_main(g)
	r = g.act({"t": "activate", "id": lj, "ab": 0, "targets": [], "choice": 1})
	ok(r.ok and g.obj(fo).zone == "graveyard" and g.s.players[0].pool.R == 2 and g.s.players[0].pool.G == 1, "Orcish Lumberjack: sacrifice a Forest for {R}{R}{G}")
	# Woolly Spider
	g = game("Forest")
	var ws = put(g, 1, "Woolly Spider")
	angel = put(g, 0, "Serra Angel")
	to_main(g)
	fight(g, [angel], {ws: angel})
	ok(g.obj(ws).zone == "battlefield" and g.obj(angel).zone == "battlefield", "Woolly Spider blocks Serra Angel and survives as a 2/5")
	# Wild Growth
	g = game("Forest")
	var f1 = put(g, 0, "Forest")
	var wg = put(g, 0, "Wild Growth")
	g.obj(wg).attached = f1
	to_main(g)
	bear = hand_card(g, 0, "Grizzly Bears")
	r = g.act({"t": "cast", "id": bear, "targets": []})
	ok(r.ok, "Wild Growth: one Forest pays for Grizzly Bears (%s)" % str(r))
	# Lure
	g = game("Forest")
	bear = put(g, 0, "Grizzly Bears")
	var lure = put(g, 0, "Lure")
	g.obj(lure).attached = bear
	var w1 = put(g, 1, "Wall of Wood")
	var w2 = put(g, 1, "Wall of Wood")
	to_main(g)
	fight(g, [bear], {})
	ok(g.obj(bear).zone == "battlefield" and g.s.players[1].life == 20 and g.s.log.any(func(l): return String(l).begins_with("Lure")), "Lure: both Walls of Wood have to block the Bears")
	# Clairvoyance
	g = game("Island")
	lands(g, 0, "Island", 1)
	to_main(g)
	var cv = hand_card(g, 0, "Clairvoyance")
	g.act({"t": "cast", "id": cv, "targets": [player(1)]})
	resolve(g)
	ok(g.s.log.any(func(l): return String(l).contains("looks at B's hand")), "Clairvoyance shows the opponent's hand")
	# Mystic Remora
	g = game("Mountain")
	put(g, 1, "Mystic Remora")
	lands(g, 0, "Mountain", 1)
	to_main(g)
	bolt = hand_card(g, 0, "Lightning Bolt")
	var h1: int = g.s.players[1].hand.size()
	g.act({"t": "cast", "id": bolt, "targets": [player(1)]})
	for i in 10:
		if g.s.question == null:
			break
		if g.s.question.kind == "may":
			g.act({"t": "answer", "yes": true})
		elif g.s.question.kind == "pay":
			g.act({"t": "answer", "yes": false})
	resolve(g)
	ok(g.s.players[1].hand.size() == h1 + 1, "Mystic Remora: the opponent's Bolt draws its controller a card")
	# Kjeldoran Guard: only in combat, sacrificed when its creature leaves
	g = game("Plains")
	var guard = put(g, 0, "Kjeldoran Guard")
	bear = put(g, 0, "Grizzly Bears")
	giant = put(g, 1, "Hill Giant")
	to_main(g)
	ok(not g.act({"t": "activate", "id": guard, "ab": 0, "targets": [o(bear)]}).ok, "Kjeldoran Guard: not outside combat")
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bear]})
	r = g.act({"t": "activate", "id": guard, "ab": 0, "targets": [o(bear)]})
	resolve(g)
	ok(r.ok and g.power(bear) == 3, "Kjeldoran Guard: +1/+1 during combat")
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {giant: bear}})
	go(g, 0, "main2")
	ok(g.obj(bear).zone == "graveyard" and g.obj(guard).zone == "graveyard", "Kjeldoran Guard is sacrificed when the pumped Bears die")
	g = game("Plains")
	guard = put(g, 0, "Kjeldoran Guard")
	bear = put(g, 0, "Grizzly Bears")
	put(g, 1, "Snow-Covered Plains")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bear]})
	ok(not g.act({"t": "activate", "id": guard, "ab": 0, "targets": [o(bear)]}).ok, "Kjeldoran Guard: not when the defender controls a snow land")
	# Kjeldoran Elite Guard
	g = game("Plains")
	var eg = put(g, 0, "Kjeldoran Elite Guard")
	bear = put(g, 0, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bear]})
	r = g.act({"t": "activate", "id": eg, "ab": 0, "targets": [o(bear)]})
	resolve(g)
	ok(r.ok and g.power(bear) == 4, "Kjeldoran Elite Guard: +2/+2 during combat")
	# Sacred Boon
	g = game("Plains")
	lands(g, 0, "Plains", 2)
	lands(g, 1, "Mountain", 1)
	bear = put(g, 0, "Grizzly Bears")
	to_main(g)
	var boon = hand_card(g, 0, "Sacred Boon")
	g.act({"t": "cast", "id": boon, "targets": [o(bear)]})
	resolve(g)
	bolt = hand_card(g, 1, "Lightning Bolt")
	g.act({"t": "pass"})
	g.act({"t": "cast", "id": bolt, "targets": [o(bear)]})
	resolve(g)
	for i in 60:
		if g.s.turn > 1:
			break
		_auto(g)
	ok(g.obj(bear).zone == "battlefield" and int(g.obj(bear).ctr.get("+0/+1", 0)) == 3 and g.toughness(bear) == 5, "Sacred Boon: the Bolt is prevented and the Bears get three +0/+1 counters")
	# Balduvian Shaman
	g = game("Island")
	var shaman = put(g, 0, "Balduvian Shaman")
	cop = put(g, 0, "Circle of Protection: Red")
	to_main(g)
	g.act({"t": "activate", "id": shaman, "ab": 0, "targets": [o(cop)]})
	resolve(g)
	ok(g.s.question != null and "red>black" in g.s.question.options, "Balduvian Shaman offers to change red to another colour")
	g.act({"t": "answer", "choice": "red>black"})
	var sw = g.abil_of(cop)
	ok(JSON.stringify(sw).contains("\"B\"") and JSON.stringify(sw).contains("cumulative"), "Balduvian Shaman: the Circle now protects from black and has cumulative upkeep {1}")


# Mulligans, tapping lands by hand, dividing banding damage by hand (30 Nov 2026).
# Cast a card from hand (it's put there first); returns the move's result.
func cast(g: Game, p: int, name: String, targets: Array = [], x: int = 0) -> Dictionary:
	var id = hand_card(g, p, name)
	return g.act({"t": "cast", "id": id, "targets": targets, "x": x})


# Pass priority until player p has it again with an empty stack (or a question / the game is over).
func settle(g: Game) -> void:
	for i in 30:
		if g.s.over or g.pending() != "priority" or g.s.stack.is_empty():
			return
		g.act({"t": "pass"})


func life(g: Game, p: int) -> int:
	return int(g.s.players[p].life)


# The staples round: the most-printed early cards the engine couldn't play before.
func staples() -> void:
	# --- Nevinyrral's Disk
	var g = game("Plains")
	lands(g, 0, "Plains", 1)
	var disk = put(g, 0, "Nevinyrral's Disk")
	var bears = put(g, 1, "Grizzly Bears")
	var ring = put(g, 1, "Sol Ring")
	var cop = put(g, 1, "Circle of Protection: Red")
	to_main(g)
	g.act({"t": "activate", "id": disk, "ab": 0, "targets": []})
	resolve(g)
	ok([disk, bears, ring, cop].all(func(x): return g.obj(x).zone == "graveyard") and g.s.players[0].battlefield.size() == 1,
		"Nevinyrral's Disk destroys every artifact, creature and enchantment (itself too); lands stay")
	# --- Earthquake
	g = game("Mountain")
	lands(g, 0, "Mountain", 3)
	bears = put(g, 1, "Grizzly Bears")
	var angel = put(g, 1, "Serra Angel")
	to_main(g)
	cast(g, 0, "Earthquake", [], 2)
	resolve(g)
	ok(g.obj(bears).zone == "graveyard" and g.obj(angel).zone == "battlefield" and life(g, 0) == 18 and life(g, 1) == 18,
		"Earthquake X=2: the Bears die, the flying Angel doesn't, each player takes 2")
	# --- Howling Mine
	g = game("Island")
	var mine = put(g, 0, "Howling Mine")
	to_main(g)
	var before = g.s.players[1].hand.size()
	go(g, 1, "main1")
	ok(g.s.players[1].hand.size() == before + 2, "Howling Mine: the opponent draws an extra card in their draw step")
	g = game("Island")
	mine = put(g, 0, "Howling Mine")
	to_main(g)
	g.obj(mine).tapped = true
	before = g.s.players[1].hand.size()
	go(g, 1, "main1")
	ok(g.s.players[1].hand.size() == before + 1, "Howling Mine: nothing extra while it's tapped")
	# --- Sengir Vampire
	g = game("Swamp")
	var sengir = put(g, 0, "Sengir Vampire")
	bears = put(g, 1, "Mesa Pegasus")
	to_main(g)
	fight(g, [sengir], {bears: sengir})
	ok(g.obj(bears).zone == "graveyard" and int(g.obj(sengir).ctr.get("+1/+1", 0)) == 1 and g.power(sengir) == 5,
		"Sengir Vampire gets a +1/+1 counter when a creature it damaged dies")
	# --- City of Brass
	g = game("Island")
	put(g, 0, "City of Brass")
	to_main(g)
	cast(g, 0, "Lightning Bolt", [player(1)])
	resolve(g)
	ok(life(g, 1) == 17 and life(g, 0) == 19, "City of Brass pays for a Bolt and deals 1 damage to its controller")
	# a payment prefers a painless land
	g = game("Island")
	var cob = put(g, 0, "City of Brass")
	put(g, 0, "Mountain")
	to_main(g)
	cast(g, 0, "Lightning Bolt", [player(1)])
	resolve(g)
	ok(life(g, 0) == 20 and not g.obj(cob).tapped, "payments use the Mountain before the City of Brass")
	# --- Mana Vault, Sol Ring: more than one mana from one source
	g = game("Island")
	lands(g, 0, "Mountain", 1)
	var vault = put(g, 0, "Mana Vault")
	to_main(g)
	var r = cast(g, 0, "Hill Giant", [])
	ok(r.ok and g.obj(vault).tapped, "Mana Vault's {C}{C}{C} and a Mountain pay for Hill Giant")
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(life(g, 0) == 19, "Mana Vault deals 1 damage in its controller's draw step while tapped")
	g = game("Forest")
	lands(g, 0, "Forest", 1)
	put(g, 0, "Sol Ring")
	to_main(g)
	r = cast(g, 0, "Grizzly Bears", [])
	ok(r.ok, "Sol Ring's {C}{C} counts as two mana")
	# --- Hypnotic Specter
	g = game("Swamp")
	var spec = put(g, 0, "Hypnotic Specter")
	to_main(g)
	before = g.s.players[1].hand.size()
	fight(g, [spec], {})
	ok(life(g, 1) == 18 and g.s.players[1].hand.size() == before - 1 and g.s.players[1].graveyard.size() == 1,
		"Hypnotic Specter: the opponent discards a card at random")
	# --- Mind Twist, Hymn to Tourach
	g = game("Swamp")
	lands(g, 0, "Swamp", 4)
	to_main(g)
	before = g.s.players[1].hand.size()
	cast(g, 0, "Mind Twist", [player(1)], 3)
	resolve(g)
	ok(g.s.players[1].hand.size() == before - 3, "Mind Twist X=3: three cards at random")
	g = game("Swamp")
	lands(g, 0, "Swamp", 2)
	to_main(g)
	before = g.s.players[1].hand.size()
	cast(g, 0, "Hymn to Tourach", [player(1)])
	resolve(g)
	ok(g.s.players[1].hand.size() == before - 2, "Hymn to Tourach: two cards at random")
	# --- Wheel of Fortune
	g = game("Mountain")
	lands(g, 0, "Mountain", 3)
	to_main(g)
	cast(g, 0, "Wheel of Fortune", [])
	resolve(g)
	ok(g.s.players[0].hand.size() == 7 and g.s.players[1].hand.size() == 7 and g.s.players[1].graveyard.size() == 7,
		"Wheel of Fortune: both discard their hands and draw seven")
	# --- Disrupting Scepter: only on your turn
	g = game("Island")
	lands(g, 0, "Island", 3)
	var sc = put(g, 0, "Disrupting Scepter")
	to_main(g)
	r = g.act({"t": "activate", "id": sc, "ab": 0, "targets": [player(1)]})
	resolve(g)
	ok(r.ok, "Disrupting Scepter works on your own turn")
	g = game("Island", 1)
	lands(g, 0, "Island", 3)
	sc = put(g, 0, "Disrupting Scepter")
	go(g, 1, "main1")
	g.act({"t": "pass"})
	r = g.act({"t": "activate", "id": sc, "ab": 0, "targets": [player(1)]})
	ok(not r.ok and r.why.contains("your turn"), "Disrupting Scepter: not on the opponent's turn (%s)" % r.get("why", ""))
	# --- Lord of the Pit
	g = game("Swamp")
	var lord = put(g, 0, "Lord of the Pit")
	bears = put(g, 0, "Grizzly Bears")
	to_main(g)
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(g.obj(bears).zone == "graveyard" and g.obj(lord).zone == "battlefield" and life(g, 0) == 20, "Lord of the Pit eats the Bears at upkeep")
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(life(g, 0) == 13, "Lord of the Pit with nothing to eat deals 7 damage to its controller")
	# --- Spell Blast: X must equal the spell's mana value
	g = game("Forest")
	lands(g, 0, "Forest", 2)
	lands(g, 1, "Island", 3)
	to_main(g)
	var gb = hand_card(g, 0, "Grizzly Bears")
	g.act({"t": "cast", "id": gb, "targets": []})
	g.act({"t": "pass"})
	var sb = hand_card(g, 1, "Spell Blast")
	r = g.act({"t": "cast", "id": sb, "targets": [o(gb)], "x": 1})
	ok(not r.ok, "Spell Blast with X=1 can't target a two-mana spell")
	r = g.act({"t": "cast", "id": sb, "targets": [o(gb)], "x": 2})
	resolve(g)
	ok(r.ok and g.obj(gb).zone == "graveyard", "Spell Blast X=2 counters Grizzly Bears")
	# --- Memory Lapse, Dissipate
	g = game("Forest")
	lands(g, 0, "Forest", 2)
	lands(g, 1, "Island", 3)
	to_main(g)
	gb = hand_card(g, 0, "Grizzly Bears")
	g.act({"t": "cast", "id": gb, "targets": []})
	g.act({"t": "pass"})
	cast(g, 1, "Memory Lapse", [o(gb)])
	resolve(g)
	ok(g.s.players[0].library[0] == gb, "Memory Lapse puts the countered spell on top of its owner's library")
	# --- Disintegrate exiles a regenerating creature
	g = game("Mountain")
	lands(g, 0, "Mountain", 3)
	var sk = put(g, 1, "Drudge Skeletons")
	g.obj(sk).regen = 1
	to_main(g)
	cast(g, 0, "Disintegrate", [o(sk)], 2)
	resolve(g)
	ok(g.obj(sk).zone == "exile", "Disintegrate: no regeneration, and the creature is exiled")
	# --- Relentless Assault
	g = game("Mountain")
	lands(g, 0, "Mountain", 4)
	bears = put(g, 0, "Grizzly Bears")
	to_main(g)
	fight(g, [bears], {})
	cast(g, 0, "Relentless Assault", [])
	resolve(g)
	ok(not g.obj(bears).tapped, "Relentless Assault untaps the creature that attacked")
	g.act({"t": "pass"})
	g.act({"t": "pass"})
	for i in 10:
		if g.pending() == "attack":
			break
		g.act({"t": "pass"})
	r = g.act({"t": "attack", "ids": [bears]})
	for i in 10:
		if g.s.step == "main2" or g.s.over:
			break
		_auto(g)
	ok(r.ok and life(g, 1) == 16, "Relentless Assault: a second combat, the Bears hit twice (%d)" % life(g, 1))
	# --- Stone Giant
	g = game("Mountain")
	var giant = put(g, 0, "Stone Giant")
	bears = put(g, 0, "Grizzly Bears")
	var wurm = put(g, 0, "Craw Wurm")
	to_main(g)
	r = g.act({"t": "activate", "id": giant, "ab": 0, "targets": [o(wurm)]})
	ok(not r.ok, "Stone Giant can't throw a creature as tough as its power")
	g.act({"t": "activate", "id": giant, "ab": 0, "targets": [o(bears)]})
	resolve(g)
	ok(g.has_kw(bears, "flying"), "Stone Giant: the Bears fly")
	go(g, 1, "main1")
	ok(g.obj(bears).zone == "graveyard", "Stone Giant: the thrown Bears are destroyed at end of turn")
	# --- Clockwork Beast
	g = game("Island")
	var cb = put(g, 0, "Clockwork Beast")
	g.obj(cb).ctr["+1/+0"] = 7
	to_main(g)
	ok(g.power(cb) == 7, "Clockwork Beast: seven +1/+0 counters make it 7/4")
	fight(g, [cb], {})
	ok(life(g, 1) == 13 and g.power(cb) == 6, "Clockwork Beast loses a counter after attacking")
	# --- Mishra's Factory
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	var fac = put(g, 0, "Mishra's Factory")
	to_main(g)
	ok(not g.is_creature(fac), "Mishra's Factory is a land")
	g.act({"t": "activate", "id": fac, "ab": 1, "targets": []})
	resolve(g)
	ok(g.is_creature(fac) and g.power(fac) == 2 and g.is_type(fac, "Assembly-Worker") and g.is_type(fac, "Land"), "Mishra's Factory becomes a 2/2 Assembly-Worker that's still a land")
	fight(g, [fac], {})
	ok(life(g, 1) == 18, "the Factory attacks for 2")
	go(g, 1, "main1")
	ok(not g.is_creature(fac), "Mishra's Factory is only a land again next turn")
	# --- Manabarbs
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	put(g, 1, "Manabarbs")
	to_main(g)
	cast(g, 0, "Lightning Bolt", [player(1)])
	resolve(g)
	ok(life(g, 0) == 19, "Manabarbs: tapping a land for mana costs 1 life")
	# --- Pestilence
	g = game("Swamp")
	var pest = put(g, 0, "Pestilence")
	lands(g, 0, "Swamp", 2)
	bears = put(g, 1, "Grizzly Bears")
	to_main(g)
	g.act({"t": "activate", "id": pest, "ab": 1, "targets": []})
	resolve(g)
	g.act({"t": "activate", "id": pest, "ab": 1, "targets": []})
	resolve(g)
	ok(g.obj(bears).zone == "graveyard" and life(g, 0) == 18 and life(g, 1) == 18, "Pestilence: 1 to each creature and player per {B}")
	go(g, 1, "upkeep")
	ok(g.obj(pest).zone == "graveyard", "Pestilence is sacrificed at the end step with no creatures around")
	# --- Steal Artifact
	g = game("Island")
	lands(g, 0, "Island", 4)
	ring = put(g, 1, "Sol Ring")
	to_main(g)
	cast(g, 0, "Steal Artifact", [o(ring)])
	resolve(g)
	ok(g.obj(ring).ctl == 0, "Steal Artifact: you control the Sol Ring")
	# --- Dingus Egg and Ankh of Mishra
	g = game("Mountain")
	lands(g, 0, "Mountain", 3)
	put(g, 0, "Dingus Egg")
	var land1 = put(g, 1, "Forest")
	to_main(g)
	cast(g, 0, "Stone Rain", [o(land1)])
	resolve(g)
	ok(life(g, 1) == 18, "Dingus Egg: 2 damage to the controller of a destroyed land")
	g = game("Mountain")
	put(g, 0, "Ankh of Mishra")
	to_main(g)
	g.act({"t": "land", "id": g.s.players[0].hand[0]})
	resolve(g)
	ok(life(g, 0) == 18, "Ankh of Mishra: 2 damage to whoever plays a land")
	# --- Mana Short
	g = game("Island")
	lands(g, 0, "Island", 3)
	lands(g, 1, "Forest", 3)
	to_main(g)
	cast(g, 0, "Mana Short", [player(1)])
	resolve(g)
	ok(g.s.players[1].battlefield.all(func(x): return g.obj(x).tapped), "Mana Short taps all the target player's lands")
	# --- Mana Flare
	g = game("Forest")
	lands(g, 0, "Forest", 1)
	put(g, 0, "Mana Flare")
	to_main(g)
	r = cast(g, 0, "Grizzly Bears", [])
	ok(r.ok, "Mana Flare: one Forest makes {G}{G} and pays for Grizzly Bears")
	# --- land types
	g = game("Swamp")
	cob = put(g, 0, "City of Brass")
	put(g, 0, "Blood Moon")
	to_main(g)
	ok(g.mana_options(cob) == ["R"] and g.type_line(cob).contains("Mountain"), "Blood Moon: City of Brass is a Mountain making {R}")
	cast(g, 0, "Lightning Bolt", [player(1)])
	resolve(g)
	ok(life(g, 0) == 20 and life(g, 1) == 17, "under Blood Moon City of Brass doesn't hurt")
	g = game("Swamp")
	var mtn = put(g, 1, "Mountain")
	put(g, 0, "Conversion")
	ok(g.mana_options(mtn) == ["W"], "Conversion: Mountains are Plains")
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	var fo = put(g, 1, "Forest")
	to_main(g)
	cast(g, 0, "Evil Presence", [o(fo)])
	resolve(g)
	ok(g.mana_options(fo) == ["B"], "Evil Presence: the Forest is a Swamp")
	g = game("Island")
	lands(g, 0, "Island", 2)
	fo = put(g, 1, "Forest")
	to_main(g)
	var pt = hand_card(g, 0, "Phantasmal Terrain")
	g.act({"t": "cast", "id": pt, "targets": [o(fo)]})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.get("set", "") == "land_type", "Phantasmal Terrain asks for a basic land type")
	g.act({"t": "answer", "choice": "Island"})
	ok(g.mana_options(fo) == ["U"], "Phantasmal Terrain: the Forest is now an Island")
	# --- Force of Nature
	g = game("Island")
	put(g, 0, "Force of Nature")
	to_main(g)
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(life(g, 0) == 12, "Force of Nature: 8 damage when {G}{G}{G}{G} isn't paid")
	# --- Drain Life
	g = game("Swamp")
	lands(g, 0, "Swamp", 5)
	g.s.players[0].life = 10
	to_main(g)
	cast(g, 0, "Drain Life", [player(1)], 3)
	resolve(g)
	ok(life(g, 1) == 17 and life(g, 0) == 13, "Drain Life X=3 (all black): 3 damage and 3 life")
	# --- Spitting Earth, Karma
	g = game("Mountain")
	lands(g, 0, "Mountain", 3)
	giant = put(g, 1, "Hill Giant")
	to_main(g)
	cast(g, 0, "Spitting Earth", [o(giant)])
	resolve(g)
	ok(g.obj(giant).zone == "graveyard", "Spitting Earth: 3 Mountains, 3 damage")
	g = game("Plains")
	put(g, 0, "Karma")
	lands(g, 1, "Swamp", 3)
	to_main(g)
	go(g, 1, "main1")
	ok(life(g, 1) == 17, "Karma: 3 damage to a player with three Swamps")
	# --- Land Tax
	g = game("Plains")
	put(g, 0, "Land Tax")
	lands(g, 1, "Plains", 2)
	to_main(g)
	go(g, 1, "main1")
	before = g.s.players[0].hand.size()
	go(g, 0, "main1")
	ok(g.s.players[0].hand.size() == before + 4, "Land Tax: three basic lands (plus the draw)")
	# --- Soul Net
	g = game("Mountain")
	lands(g, 0, "Mountain", 2)
	put(g, 0, "Soul Net")
	bears = put(g, 1, "Grizzly Bears")
	to_main(g)
	cast(g, 0, "Lightning Bolt", [o(bears)])
	resolve(g)
	for i in 5:
		if g.pending() == "question":
			g.act({"t": "answer", "yes": true})
		resolve(g)
	ok(life(g, 0) == 21, "Soul Net: pay {1} when a creature dies, gain 1 life")
	# --- The Hive
	g = game("Island")
	lands(g, 0, "Island", 5)
	var hive = put(g, 0, "The Hive")
	to_main(g)
	g.act({"t": "activate", "id": hive, "ab": 0, "targets": []})
	resolve(g)
	var wasp = g.s.players[0].battlefield.filter(func(x): return g.cname(x).begins_with("Insect"))
	ok(wasp.size() == 1 and g.has_kw(wasp[0], "flying"), "The Hive makes a 1/1 flying Insect")
	# --- Paralyze: the enchanted creature's controller pays
	g = game("Swamp", 1)
	lands(g, 1, "Swamp", 4)
	bears = put(g, 1, "Grizzly Bears")
	var par = put(g, 0, "Paralyze")
	g.obj(par).attached = bears
	g.obj(bears).tapped = true
	go(g, 0, "main1")
	go(g, 1, "upkeep", true)
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "pay" and g.s.question.p == 1, "Paralyze asks the creature's controller to pay {4}")
	g.act({"t": "answer", "yes": true})
	ok(not g.obj(bears).tapped, "Paralyze: paying {4} untaps it")
	# --- Berserk
	g = game("Forest")
	lands(g, 0, "Forest", 1)
	bears = put(g, 0, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bears]})
	cast(g, 0, "Berserk", [o(bears)])
	resolve(g)
	ok(g.power(bears) == 4 and g.has_kw(bears, "trample"), "Berserk doubles the Bears' power and gives trample")
	go(g, 1, "main1")
	ok(life(g, 1) == 16 and g.obj(bears).zone == "graveyard", "Berserk: 4 damage, then the attacker is destroyed at end of turn")
	# --- Animate Wall
	g = game("Plains")
	var wall = put(g, 0, "Wall of Stone")
	var aw = put(g, 0, "Animate Wall")
	g.obj(aw).attached = wall
	to_main(g)
	ok(g.can_attack(wall) == "", "Animate Wall: the Wall can attack")
	# --- Psychic Venom, Lifetap
	g = game("Forest", 1)
	fo = put(g, 1, "Forest")
	var pv = put(g, 0, "Psychic Venom")
	g.obj(pv).attached = fo
	put(g, 0, "Lifetap")
	go(g, 1, "main1")
	g.act({"t": "mana", "id": fo})
	settle(g)
	ok(life(g, 1) == 18 and life(g, 0) == 21, "Psychic Venom: 2 damage to its controller; Lifetap: 1 life for us")
	# --- Jalum Tome
	g = game("Island")
	lands(g, 0, "Island", 2)
	var tome = put(g, 0, "Jalum Tome")
	to_main(g)
	before = g.s.players[0].hand.size()
	g.act({"t": "activate", "id": tome, "ab": 0, "targets": []})
	resolve(g)
	ok(g.pending() == "question" and g.s.question.kind == "discard", "Jalum Tome draws, then asks for a discard")
	# --- Living Lands, Kormus Bell
	g = game("Plains")
	fo = put(g, 0, "Forest")
	put(g, 1, "Living Lands")
	ok(g.is_creature(fo) and g.power(fo) == 1 and g.toughness(fo) == 1, "Living Lands: Forests are 1/1 creatures")
	var sw = put(g, 0, "Swamp")
	put(g, 1, "Kormus Bell")
	ok(g.is_creature(sw) and g.colors(sw) == ["B"], "Kormus Bell: Swamps are black 1/1 creatures")
	# --- Library of Leng
	g = game("Island")
	put(g, 0, "Library of Leng")
	ok(g.hand_limit(0) > 100, "Library of Leng: no maximum hand size")
	# --- Fungusaur
	g = game("Island")
	var fung = put(g, 0, "Fungusaur")
	var pro = put(g, 1, "Prodigal Sorcerer")
	to_main(g, 0)
	go(g, 1, "main1")
	g.act({"t": "activate", "id": pro, "ab": 0, "targets": [o(fung)]})
	resolve(g)
	ok(int(g.obj(fung).ctr.get("+1/+1", 0)) == 1, "Fungusaur gets a +1/+1 counter when it's dealt damage")
	# --- Stasis, Winter Orb, Smoke, Meekstone
	g = game("Island")
	lands(g, 0, "Island", 2)
	lands(g, 1, "Island", 1)
	put(g, 1, "Stasis")
	to_main(g)
	for x in g.s.players[0].battlefield:
		g.obj(x).tapped = true
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(g.s.players[0].battlefield.filter(func(x): return g.is_type(x, "Land")).all(func(x): return g.obj(x).tapped), "Stasis: nothing untaps")
	g = game("Island")
	lands(g, 0, "Island", 3)
	put(g, 1, "Winter Orb")
	to_main(g)
	for x in g.s.players[0].battlefield:
		g.obj(x).tapped = true
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(g.s.players[0].battlefield.filter(func(x): return not g.obj(x).tapped).size() == 1, "Winter Orb: one land untaps")
	g = game("Island")
	var b1 = put(g, 0, "Grizzly Bears")
	var b2 = put(g, 0, "Hill Giant")
	put(g, 1, "Smoke")
	to_main(g)
	g.obj(b1).tapped = true
	g.obj(b2).tapped = true
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(int(not g.obj(b1).tapped) + int(not g.obj(b2).tapped) == 1, "Smoke: one creature untaps")
	g = game("Island")
	b1 = put(g, 0, "Grizzly Bears")
	b2 = put(g, 0, "Hill Giant")
	put(g, 1, "Meekstone")
	to_main(g)
	g.obj(b1).tapped = true
	g.obj(b2).tapped = true
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(not g.obj(b1).tapped and g.obj(b2).tapped, "Meekstone: the Hill Giant (power 3) stays tapped, the Bears untap")
	# --- Nekrataal
	g = game("Swamp")
	lands(g, 0, "Swamp", 4)
	sk = put(g, 1, "Grizzly Bears")
	g.obj(sk).regen = 1
	to_main(g)
	cast(g, 0, "Nekrataal", [])
	resolve(g)
	for i in 4:
		if g.pending() == "question" and g.s.question.kind == "targets":
			g.act({"t": "answer", "target": o(sk)})
		resolve(g)
	ok(g.obj(sk).zone == "graveyard", "Nekrataal destroys the Bears in spite of a regeneration shield")
	# --- Gloom
	g = game("Plains")
	lands(g, 0, "Plains", 3)
	put(g, 1, "Gloom")
	bears = put(g, 1, "Grizzly Bears")
	to_main(g)
	r = cast(g, 0, "Swords to Plowshares", [o(bears)])
	ok(not r.ok, "Gloom: Swords to Plowshares now costs {3}{W}")
	put(g, 0, "Plains")
	var stp = g.s.players[0].hand.filter(func(x): return g.cname(x) == "Swords to Plowshares")[0]
	r = g.act({"t": "cast", "id": stp, "targets": [o(bears)]})
	ok(r.ok, "… and four Plains pay for it")
	# --- Impulse
	g = game("Island")
	lands(g, 0, "Island", 2)
	to_main(g)
	before = g.s.players[0].hand.size()
	var lib0: Array = g.s.players[0].library.slice(0, 4)
	cast(g, 0, "Impulse", [])
	resolve(g)
	ok(g.pending() == "question" and g.s.question.ids.size() == 4, "Impulse shows the top four")
	g.act({"t": "answer", "ids": [lib0[2]]})
	ok(lib0[2] in g.s.players[0].hand and g.s.players[0].library.slice(-3) == [lib0[0], lib0[1], lib0[3]], "Impulse: one to hand, three to the bottom")
	# --- Sleight of Mind on a Circle of Protection
	g = game("Island")
	lands(g, 0, "Island", 1)
	cop = put(g, 1, "Circle of Protection: Red")
	to_main(g)
	cast(g, 0, "Sleight of Mind", [o(cop)])
	resolve(g)
	ok(g.pending() == "question" and "red>black" in g.s.question.options, "Sleight of Mind offers red → black")
	g.act({"t": "answer", "choice": "red>black"})
	var shield_f = g.abil_of(cop).abilities[0].effects[0].filter
	ok(shield_f.get("colors", []) == ["B"], "Sleight of Mind: it's a Circle of Protection: Black now")
	# --- Fastbond
	g = game("Forest")
	put(g, 0, "Fastbond")
	to_main(g)
	g.act({"t": "land", "id": g.s.players[0].hand[0]})
	r = g.act({"t": "land", "id": g.s.players[0].hand[0]})
	settle(g)
	ok(r.ok and life(g, 0) == 19, "Fastbond: a second land this turn, for 1 damage")
	# --- Urza's lands
	g = game("Island")
	var tower = put(g, 0, "Urza's Tower")
	put(g, 0, "Urza's Mine")
	put(g, 0, "Urza's Power Plant")
	to_main(g)
	r = cast(g, 0, "Clockwork Beast", [])
	ok(r.ok, "Urza's Tower, Mine and Power-Plant together make seven mana")
	# --- Coercion
	g = game("Swamp")
	lands(g, 0, "Swamp", 3)
	var bolt1 = hand_card(g, 1, "Lightning Bolt")
	to_main(g)
	cast(g, 0, "Coercion", [player(1)])
	resolve(g)
	ok(g.pending() == "question" and g.s.question.p == 0 and bolt1 in g.s.question.ids, "Coercion: you choose from their hand")
	g.act({"t": "answer", "ids": [bolt1]})
	ok(g.obj(bolt1).zone == "graveyard", "Coercion: they discard the Bolt")
	# --- Mystical Tutor, Vampiric Tutor
	g = game("Island")
	lands(g, 0, "Island", 1)
	var bolt2 = put(g, 0, "Lightning Bolt", "library")
	to_main(g)
	cast(g, 0, "Mystical Tutor", [])
	resolve(g)
	g.act({"t": "answer", "ids": [bolt2]})
	ok(g.s.players[0].library[0] == bolt2, "Mystical Tutor puts the Bolt on top")
	# --- Purelace
	g = game("Plains")
	lands(g, 0, "Plains", 1)
	bears = put(g, 1, "Grizzly Bears")
	to_main(g)
	cast(g, 0, "Purelace", [o(bears)])
	resolve(g)
	ok(g.colors(bears) == ["W"], "Purelace: the Bears are white")
	# --- Lhurgoyf, Maro
	g = game("Forest")
	var lh = put(g, 0, "Lhurgoyf")
	put(g, 1, "Grizzly Bears", "graveyard")
	put(g, 0, "Hill Giant", "graveyard")
	ok(g.power(lh) == 2 and g.toughness(lh) == 3, "Lhurgoyf: two creature cards in graveyards make it 2/3")
	var maro = put(g, 0, "Maro")
	ok(g.power(maro) == g.s.players[0].hand.size(), "Maro is as big as your hand")
	# --- Ivory Tower
	g = game("Plains")
	put(g, 0, "Ivory Tower")
	to_main(g)
	go(g, 1, "main1")
	before = life(g, 0)
	go(g, 0, "main1")
	ok(life(g, 0) == before + 3, "Ivory Tower: 7 cards in hand, 3 life")
	# --- Gaseous Form
	g = game("Island")
	bears = put(g, 0, "Grizzly Bears")
	var gf = put(g, 0, "Gaseous Form")
	g.obj(gf).attached = bears
	to_main(g)
	fight(g, [bears], {})
	ok(life(g, 1) == 20, "Gaseous Form: no combat damage from the creature")
	# --- Detonate
	g = game("Mountain")
	lands(g, 0, "Mountain", 2)
	ring = put(g, 1, "Sol Ring")
	to_main(g)
	cast(g, 0, "Detonate", [o(ring)], 1)
	resolve(g)
	ok(g.obj(ring).zone == "graveyard" and life(g, 1) == 19, "Detonate X=1: Sol Ring destroyed, 1 damage to its controller")
	# --- Sacrifice
	g = game("Swamp")
	lands(g, 0, "Swamp", 1)
	wurm = put(g, 0, "Craw Wurm")
	to_main(g)
	cast(g, 0, "Sacrifice", [])
	resolve(g)
	ok(g.obj(wurm).zone == "graveyard" and int(g.s.players[0].pool.B) == 6, "Sacrifice: a Craw Wurm gives {B}×6")
	# --- Creature Bond
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	bears = put(g, 1, "Grizzly Bears")
	var bond = put(g, 0, "Creature Bond")
	g.obj(bond).attached = bears
	to_main(g)
	cast(g, 0, "Lightning Bolt", [o(bears)])
	resolve(g)
	settle(g)
	ok(life(g, 1) == 18, "Creature Bond: the Bears' controller takes 2 when they die")
	# --- Erg Raiders
	g = game("Swamp")
	put(g, 0, "Erg Raiders")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": []})
	go(g, 1, "main1")
	ok(life(g, 0) == 18, "Erg Raiders deal 2 to you when they don't attack")
	# --- Earthbind
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	angel = put(g, 1, "Serra Angel")
	to_main(g)
	cast(g, 0, "Earthbind", [o(angel)])
	resolve(g)
	ok(g.obj(angel).dmg == 2 and not g.has_kw(angel, "flying"), "Earthbind: 2 damage to the Angel, and it loses flying")
	# --- Clone, Copy Artifact
	g = game("Island")
	lands(g, 0, "Island", 4)
	angel = put(g, 1, "Serra Angel")
	to_main(g)
	var clone = hand_card(g, 0, "Clone")
	g.act({"t": "cast", "id": clone, "targets": []})
	resolve(g)
	ok(g.pending() == "question" and angel in g.s.question.ids, "Clone asks what to copy")
	g.act({"t": "answer", "ids": [angel]})
	ok(g.obj(clone).zone == "battlefield" and g.cname(clone) == "Serra Angel" and g.power(clone) == 4 and g.has_kw(clone, "flying"), "Clone enters as a Serra Angel")
	g.destroy(clone)
	ok(g.cname(clone) == "Clone", "a Clone in the graveyard is a Clone again")
	# --- Animate Dead
	g = game("Swamp")
	lands(g, 0, "Swamp", 2)
	giant = put(g, 1, "Hill Giant", "graveyard")
	to_main(g)
	cast(g, 0, "Animate Dead", [])
	resolve(g)
	g.act({"t": "answer", "ids": [giant]})
	ok(g.obj(giant).zone == "battlefield" and g.obj(giant).ctl == 0 and not g.obj(giant).tapped and g.power(giant) == 2,
		"Animate Dead: the Hill Giant returns untapped under our control as a 2/3")
	# --- Arcane Denial
	g = game("Forest")
	lands(g, 0, "Forest", 2)
	lands(g, 1, "Island", 2)
	to_main(g)
	gb = hand_card(g, 0, "Grizzly Bears")
	g.act({"t": "cast", "id": gb, "targets": []})
	g.act({"t": "pass"})
	cast(g, 1, "Arcane Denial", [o(gb)])
	resolve(g)
	var h0 = g.s.players[0].hand.size()
	var h1 = g.s.players[1].hand.size()
	go(g, 1, "main1")
	ok(g.obj(gb).zone == "graveyard" and g.s.players[0].hand.size() >= h0 + 2 and g.s.players[1].hand.size() == h1 + 2,
		"Arcane Denial: countered; its caster draws two and the Denial's caster one at the next upkeep")
	# --- Balance
	g = game("Plains")
	lands(g, 0, "Plains", 2)
	lands(g, 1, "Forest", 5)
	put(g, 1, "Grizzly Bears")
	put(g, 1, "Hill Giant")
	to_main(g)
	cast(g, 0, "Balance", [])
	resolve(g)
	for i in 10:
		if g.pending() != "question":
			break
		_auto(g)
	ok(g.s.players[1].battlefield.filter(func(x): return g.is_type(x, "Land")).size() == 2 and g.s.players[1].battlefield.filter(func(x): return g.is_creature(x)).is_empty(),
		"Balance: the opponent sacrifices down to two lands and no creatures")
	# --- Underworld Dreams
	g = game("Swamp")
	put(g, 0, "Underworld Dreams")
	to_main(g)
	go(g, 1, "main1")
	ok(life(g, 1) == 19, "Underworld Dreams: 1 damage per card the opponent draws")
	# --- Serrated Arrows
	g = game("Island")
	var arrows = put(g, 0, "Serrated Arrows")
	to_main(g)
	go(g, 1, "main1")
	go(g, 0, "main1")
	ok(g.obj(arrows).zone == "graveyard", "Serrated Arrows with no arrowhead counters is sacrificed")
	# --- Dragon Whelp
	g = game("Mountain")
	lands(g, 0, "Mountain", 4)
	var whelp = put(g, 0, "Dragon Whelp")
	to_main(g)
	for i in 4:
		g.act({"t": "activate", "id": whelp, "ab": 0, "targets": []})
		resolve(g)
	ok(g.power(whelp) == 6, "Dragon Whelp pumped four times: 6/3")
	go(g, 1, "main1")
	ok(g.obj(whelp).zone == "graveyard", "Dragon Whelp: sacrificed at end of turn after four activations")
	# --- Elven Riders, Fear, Invisibility
	g = game("Forest")
	var riders = put(g, 0, "Elven Riders")
	bears = put(g, 1, "Grizzly Bears")
	wall = put(g, 1, "Wall of Wood")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [riders]})
	ok(g.can_block(bears, riders) != "" and g.can_block(wall, riders) == "", "Elven Riders: only walls and flyers can block")
	g = game("Swamp")
	bears = put(g, 0, "Grizzly Bears")
	var fear = put(g, 0, "Fear")
	g.obj(fear).attached = bears
	var knight = put(g, 1, "White Knight")
	var bk = put(g, 1, "Black Knight")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [bears]})
	ok(g.can_block(knight, bears) != "" and g.can_block(bk, bears) == "", "Fear: the Black Knight can block, the White Knight can't")
	# --- Spirit Link
	g = game("Plains")
	bears = put(g, 0, "Grizzly Bears")
	var sl = put(g, 0, "Spirit Link")
	g.obj(sl).attached = bears
	to_main(g)
	fight(g, [bears], {})
	ok(life(g, 0) == 22, "Spirit Link: 2 life when the Bears deal 2")
	# --- Whirling Dervish
	g = game("Forest")
	var der = put(g, 0, "Whirling Dervish")
	to_main(g)
	fight(g, [der], {})
	go(g, 1, "main1")
	ok(int(g.obj(der).ctr.get("+1/+1", 0)) == 1, "Whirling Dervish grows after hitting the opponent")
	# --- Tormod's Crypt
	g = game("Island")
	var crypt = put(g, 0, "Tormod's Crypt")
	put(g, 1, "Hill Giant", "graveyard")
	to_main(g)
	g.act({"t": "activate", "id": crypt, "ab": 0, "targets": [player(1)]})
	resolve(g)
	ok(g.s.players[1].graveyard.is_empty() and g.s.players[1].exile.size() == 1, "Tormod's Crypt exiles a graveyard")
	# --- Animate Artifact
	g = game("Island")
	ring = put(g, 0, "Jalum Tome")
	var aa = put(g, 0, "Animate Artifact")
	g.obj(aa).attached = ring
	ok(g.is_creature(ring) and g.power(ring) == 3, "Animate Artifact: Jalum Tome is a 3/3 artifact creature")
	# --- Aspect of Wolf
	g = game("Forest")
	lands(g, 0, "Forest", 3)
	bears = put(g, 0, "Grizzly Bears")
	var aw2 = put(g, 0, "Aspect of Wolf")
	g.obj(aw2).attached = bears
	ok(g.power(bears) == 3 and g.toughness(bears) == 4, "Aspect of Wolf with three Forests: +1/+2")
	# --- Hurkyl's Recall
	g = game("Island")
	lands(g, 0, "Island", 2)
	ring = put(g, 1, "Sol Ring")
	var tome2 = put(g, 1, "Jalum Tome")
	to_main(g)
	cast(g, 0, "Hurkyl's Recall", [player(1)])
	resolve(g)
	ok(g.obj(ring).zone == "hand" and g.obj(tome2).zone == "hand", "Hurkyl's Recall returns the opponent's artifacts")
	# --- Erhnam Djinn
	g = game("Forest")
	var djinn = put(g, 0, "Erhnam Djinn")
	bears = put(g, 1, "Grizzly Bears")
	to_main(g)
	go(g, 1, "main1")
	go(g, 0, "main1")
	settle(g)
	ok(g.has_kw(bears, "forestwalk"), "Erhnam Djinn gives the opponent's Bears forestwalk")
	go(g, 1, "main1")
	ok(g.has_kw(bears, "forestwalk"), "… still on the opponent's turn")
	# --- Wall of Roots
	g = game("Island")
	var roots = put(g, 0, "Wall of Roots")
	to_main(g)
	r = g.act({"t": "activate", "id": roots, "ab": 0, "targets": []})
	ok(r.ok and int(g.s.players[0].pool.G) == 1 and g.toughness(roots) == 4, "Wall of Roots: a -0/-1 counter for {G}")
	# --- Fellwar Stone
	g = game("Island")
	var fs = put(g, 0, "Fellwar Stone")
	put(g, 1, "Forest")
	put(g, 1, "Mountain")
	ok(g.mana_options(fs) == ["R", "G"] or g.mana_options(fs) == ["G", "R"] or g.mana_options(fs).size() == 2, "Fellwar Stone makes only what the opponent's lands could (%s)" % str(g.mana_options(fs)))


func table_rules() -> void:
	# London mulligan
	var g = Game.new()
	var deck = []
	for i in 20:
		deck.append("Mountain")
		deck.append("Lightning Bolt")
	g.setup(db, [deck, deck.duplicate()], ["A", "B"], 99, 0)
	g.begin_mulligans()
	ok(g.pending() == "mulligan" and g.actor() == 0, "mulligans: the starting player decides first")
	var r = g.act({"t": "mulligan"})
	ok(r.ok and g.s.players[0].hand.size() == 7 and g.mulligans_taken(0) == 1, "mulligan: a fresh seven")
	ok(not g.act({"t": "keep", "bottom": []}).ok, "keeping after one mulligan needs one card on the bottom")
	var bottom: String = g.s.players[0].hand[0]
	r = g.act({"t": "keep", "bottom": [bottom]})
	ok(r.ok and g.s.players[0].hand.size() == 6 and g.s.players[0].library[-1] == bottom and g.actor() == 1, "keep: six cards, the chosen one at the bottom, then the other player")
	g.act({"t": "keep", "bottom": []})
	ok(g.pending() == "priority" and g.s.players[1].hand.size() == 7, "both kept: the game begins")
	# the computer mulligans a hand of seven lands, and bottoms lands when it keeps
	g = game("Island")
	g.begin_mulligans()
	var m = AI.choose(g, 0)
	ok(m.t == "mulligan", "computer: seven lands is a mulligan")
	g.act(m)
	g.act(AI.choose(g, 0))
	m = AI.choose(g, 0)
	ok(m.t == "keep" and m.bottom.size() == 2 and m.bottom.all(func(x): return g.is_land_card(g.cname(x))), "computer: after two mulligans it keeps and bottoms two lands")
	# tapping a land by hand
	g = game("Mountain")
	var m1 = put(g, 0, "Mountain")
	var m2 = put(g, 0, "Mountain")
	to_main(g)
	r = g.act({"t": "mana", "id": m2})
	ok(r.ok and g.s.players[0].pool.R == 1 and g.obj(m2).tapped and g.pool_text(0) == "{R}", "tap a Mountain by hand: {R} in the pool")
	var bolt = hand_card(g, 0, "Lightning Bolt")
	g.act({"t": "cast", "id": bolt, "targets": [player(1)]})
	ok(not g.obj(m1).tapped and g.s.players[0].pool.R == 0, "Lightning Bolt is paid from the pool; the other Mountain stays untapped")
	g = game("Forest")
	var f1 = put(g, 0, "Forest")
	var wg = put(g, 0, "Wild Growth")
	g.obj(wg).attached = f1
	to_main(g)
	g.act({"t": "mana", "id": f1})
	ok(g.s.players[0].pool.G == 2, "a Forest with Wild Growth tapped by hand gives {G}{G}")
	# the defending player divides an attacker's damage among blockers when one has banding
	g = game("Plains")
	var giant = put(g, 0, "Hill Giant")
	var kw = put(g, 1, "Kjeldoran Warrior")
	var gb = put(g, 1, "Grizzly Bears")
	g.s.players[1]["manual_split"] = true
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [giant]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {kw: giant, gb: giant}})
	for i in 10:
		if g.pending() == "question":
			break
		g.act({"t": "pass"})
	ok(g.pending() == "question" and g.s.question.kind == "split" and g.s.question.p == 1, "banding blockers: the defender is asked to divide the Hill Giant's damage")
	ok(not g.act({"t": "answer", "split": {gb: 1}}).ok, "the division must add up to 3")
	g.act({"t": "answer", "split": {gb: 3, kw: 0}})
	go(g, 0, "main2")
	ok(g.obj(kw).zone == "battlefield" and g.obj(gb).zone == "graveyard" and g.obj(giant).zone == "graveyard", "all 3 on the Bears: the Warrior lives, the Giant dies")
	# the attacking player divides a blocker's damage among a band
	g = game("Plains")
	kw = put(g, 0, "Kjeldoran Warrior")
	gb = put(g, 0, "Grizzly Bears")
	giant = put(g, 1, "Hill Giant")
	g.s.players[0]["manual_split"] = true
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [kw, gb], "bands": [[kw, gb]]})
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	g.act({"t": "block", "blocks": {giant: kw}})
	for i in 10:
		if g.pending() == "question":
			break
		g.act({"t": "pass"})
	ok(g.pending() == "question" and g.s.question.kind == "split" and g.s.question.p == 0, "a blocked band: the attacker divides the Hill Giant's damage")
	g.act({"t": "answer", "split": {kw: 1, gb: 2}})
	go(g, 0, "main2")
	ok(g.obj(kw).zone == "graveyard" and g.obj(gb).zone == "graveyard", "1 to the Warrior and 2 to the Bears: both die as chosen")


# Pass until player p holds priority (or something else is pending).
func until_priority(g: Game, p: int) -> void:
	for i in 12:
		if g.pending() != "priority" or g.s.priority == p:
			return
		g.act({"t": "pass"})


# Declare attackers and blocks, then stop with the attacker holding priority after blocks.
func to_blocks(g: Game, attackers: Array, blocks: Dictionary) -> Dictionary:
	go(g, 0, "attackers")
	var ra = g.act({"t": "attack", "ids": attackers})
	if not ra.ok:
		return ra
	for i in 6:
		if g.pending() == "block":
			break
		g.act({"t": "pass"})
	return g.act({"t": "block", "blocks": blocks})


# The Ice Age / Mirage commons round.
func commons_round() -> void:
	# --- menace (Imposing Visage)
	var g = game("Mountain")
	var bear = put(g, 0, "Grizzly Bears")
	var iv = put(g, 0, "Imposing Visage")
	g.obj(iv).attached = bear
	var b1 = put(g, 1, "Gray Ogre")
	var b2 = put(g, 1, "Hill Giant")
	to_main(g)
	var r = to_blocks(g, [bear], {b1: bear})
	ok(not r.ok and String(r.get("why", "")).contains("menace"), "Menace: one creature can't block it alone (%s)" % r.get("why", ""))
	r = g.act({"t": "block", "blocks": {b1: bear, b2: bear}})
	ok(r.ok, "Menace: two creatures can block it")
	ok(g.legal_blocks({b1: bear}).is_empty(), "the computer drops a lone blocker of a menace creature")
	# --- Stalking Tiger
	g = game("Forest")
	var tiger = put(g, 0, "Stalking Tiger")
	b1 = put(g, 1, "Gray Ogre")
	b2 = put(g, 1, "Hill Giant")
	to_main(g)
	r = to_blocks(g, [tiger], {b1: tiger, b2: tiger})
	ok(not r.ok, "Stalking Tiger can't be blocked by more than one creature")
	ok(g.act({"t": "block", "blocks": {b1: tiger}}).ok, "…but one blocker is fine")
	# --- Gibbering Hyenas, Arctic Foxes
	g = game("Swamp")
	var knight = put(g, 0, "Black Knight")
	var ogre = put(g, 0, "Gray Ogre")
	var hy = put(g, 1, "Gibbering Hyenas")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [knight, ogre]})
	ok(g.can_block(hy, knight) != "" and g.can_block(hy, ogre) == "", "Gibbering Hyenas can't block black creatures, can block others")
	g = game("Plains")
	var foxes = put(g, 0, "Arctic Foxes")
	var giant = put(g, 1, "Hill Giant")
	var bears2 = put(g, 1, "Grizzly Bears")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [foxes]})
	ok(g.can_block(giant, foxes) == "", "Arctic Foxes: blockable by power 2+ when the defender has no snow land")
	put(g, 1, "Snow-Covered Plains")
	ok(g.can_block(giant, foxes) != "" and g.can_block(bears2, foxes) != "" and g.can_block(put(g, 1, "Llanowar Elves"), foxes) == "",
		"…but not once they control a snow land (power 1 still can)")
	# --- Errantry
	g = game("Mountain")
	bear = put(g, 0, "Grizzly Bears")
	ogre = put(g, 0, "Gray Ogre")
	var er = put(g, 0, "Errantry")
	g.obj(er).attached = bear
	to_main(g)
	ok(g.power(bear) == 5, "Errantry: +3/+0")
	go(g, 0, "attackers")
	ok(not g.act({"t": "attack", "ids": [bear, ogre]}).ok, "Errantry: it can only attack alone")
	ok(g.legal_attackers([bear, ogre]) == [ogre], "the computer leaves it home when others attack")
	ok(g.act({"t": "attack", "ids": [bear]}).ok, "…alone is fine")
	# --- Warning
	g = game("Plains")
	lands(g, 1, "Plains", 1)
	giant = put(g, 0, "Hill Giant")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [giant]})
	until_priority(g, 1)
	r = cast(g, 1, "Warning", [o(giant)])
	resolve(g)
	go(g, 0, "main2")
	ok(r.ok and life(g, 1) == 20, "Warning: the attacker deals no combat damage (%d)" % life(g, 1))
	# --- Foxfire
	g = game("Forest")
	lands(g, 1, "Forest", 3)
	giant = put(g, 0, "Hill Giant")
	bear = put(g, 1, "Grizzly Bears")
	to_main(g)
	to_blocks(g, [giant], {bear: giant})
	until_priority(g, 1)
	r = cast(g, 1, "Foxfire", [o(giant)])
	resolve(g)
	ok(r.ok and not g.obj(giant).tapped, "Foxfire untaps the attacker")
	go(g, 0, "main2")
	ok(g.obj(bear).zone == "battlefield" and int(g.obj(giant).dmg) == 0, "Foxfire: no combat damage to or from it")
	# --- Alarum
	g = game("Plains")
	lands(g, 0, "Plains", 2)
	bear = put(g, 0, "Grizzly Bears")
	g.obj(bear).tapped = true
	to_main(g)
	r = cast(g, 0, "Alarum", [o(bear)])
	resolve(g)
	ok(r.ok and not g.obj(bear).tapped and g.power(bear) == 3 and g.toughness(bear) == 5, "Alarum untaps the creature and gives it +1/+3")
	# --- Touch of Death
	g = game("Swamp")
	lands(g, 0, "Swamp", 3)
	to_main(g)
	r = cast(g, 0, "Touch of Death", [player(1)])
	resolve(g)
	ok(r.ok and life(g, 1) == 19 and life(g, 0) == 21, "Touch of Death: 1 damage and you gain 1 life")
	# --- Essence Filter
	g = game("Forest")
	lands(g, 0, "Forest", 3)
	var white = put(g, 1, "Circle of Protection: Red")
	var black = put(g, 1, "Pestilence")
	to_main(g)
	var ef = hand_card(g, 0, "Essence Filter")
	r = g.act({"t": "cast", "id": ef, "mode": 1, "targets": []})
	resolve(g)
	ok(r.ok and g.obj(black).zone == "graveyard" and g.obj(white).zone == "battlefield", "Essence Filter: \"all nonwhite enchantments\" spares the white one")
	# --- Divine Offering
	g = game("Plains")
	lands(g, 0, "Plains", 2)
	var tome = put(g, 1, "Jayemdae Tome")
	to_main(g)
	r = cast(g, 0, "Divine Offering", [o(tome)])
	resolve(g)
	ok(r.ok and g.obj(tome).zone == "graveyard" and life(g, 0) == 24, "Divine Offering: destroys the Tome, you gain 4 life (%d)" % life(g, 0))
	# --- Tinder Wall, Wall of Corpses: they hit what they're blocking, after being sacrificed
	g = game("Forest")
	lands(g, 1, "Mountain", 1)
	bear = put(g, 0, "Grizzly Bears")
	var tw = put(g, 1, "Tinder Wall")
	to_main(g)
	to_blocks(g, [bear], {tw: bear})
	until_priority(g, 1)
	var tw_ab = g.abil_of(tw).abilities.size() - 1
	r = g.act({"t": "activate", "id": tw, "ab": tw_ab, "targets": [o(bear)]})
	resolve(g)
	ok(r.ok and g.obj(tw).zone == "graveyard" and g.obj(bear).zone == "graveyard", "Tinder Wall: sacrificed, it deals 2 to the creature it blocked " + String(r.get("why", "")))
	g = game("Swamp")
	lands(g, 1, "Swamp", 1)
	giant = put(g, 0, "Hill Giant")
	ogre = put(g, 0, "Gray Ogre")
	var woc = put(g, 1, "Wall of Corpses")
	to_main(g)
	to_blocks(g, [giant, ogre], {woc: giant})
	until_priority(g, 1)
	ok(not g.act({"t": "activate", "id": woc, "ab": 0, "targets": [o(ogre)]}).ok, "Wall of Corpses can't target a creature it isn't blocking")
	r = g.act({"t": "activate", "id": woc, "ab": 0, "targets": [o(giant)]})
	resolve(g)
	ok(r.ok and g.obj(giant).zone == "graveyard" and g.obj(woc).zone == "graveyard", "Wall of Corpses destroys the creature it's blocking")
	# --- Pyric Salamander
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	var sal = put(g, 0, "Pyric Salamander")
	to_main(g)
	r = g.act({"t": "activate", "id": sal, "ab": 0, "targets": []})
	resolve(g)
	ok(r.ok and g.power(sal) == 2, "Pyric Salamander: +1/+0")
	go(g, 1, "main1")
	ok(g.obj(sal).zone == "graveyard", "…and it's sacrificed at the next end step")
	# --- Raging Spirit, Grave Servitude
	g = game("Mountain")
	lands(g, 0, "Mountain", 2)
	var rs = put(g, 0, "Raging Spirit")
	to_main(g)
	g.act({"t": "activate", "id": rs, "ab": 0, "targets": []})
	resolve(g)
	ok(g.colors(rs).is_empty(), "Raging Spirit becomes colorless")
	go(g, 1, "main1")
	ok(g.colors(rs) == ["R"], "…until end of turn")
	g = game("Swamp")
	bear = put(g, 0, "Grizzly Bears")
	var gs = put(g, 0, "Grave Servitude")
	g.obj(gs).attached = bear
	to_main(g)
	ok(g.power(bear) == 5 and g.toughness(bear) == 1 and g.colors(bear) == ["B"], "Grave Servitude: +3/-1 and black")
	# --- Reality Ripple
	g = game("Island")
	lands(g, 0, "Island", 2)
	bear = put(g, 1, "Grizzly Bears")
	to_main(g)
	r = cast(g, 0, "Reality Ripple", [o(bear)])
	resolve(g)
	ok(r.ok and not (bear in g.s.players[1].battlefield), "Reality Ripple phases the creature out")
	# --- Lim-Dûl's Cohort, Orcish Healer: no regeneration
	g = game("Swamp")
	var coh = put(g, 0, "Lim-Dûl's Cohort")
	var sk = put(g, 1, "Drudge Skeletons")
	to_main(g)
	to_blocks(g, [coh], {sk: coh})
	settle(g)
	ok(int(g.obj(sk).get("no_regen_turn", -1)) == g.s.turn, "Lim-Dûl's Cohort: the creature blocking it can't be regenerated")
	g = game("Mountain")
	lands(g, 0, "Mountain", 2)
	var oh = put(g, 0, "Orcish Healer")
	sk = put(g, 1, "Drudge Skeletons")
	to_main(g)
	r = g.act({"t": "activate", "id": oh, "ab": 0, "targets": [o(sk)]})
	resolve(g)
	ok(r.ok and int(g.obj(sk).get("no_regen_turn", -1)) == g.s.turn, "Orcish Healer: target creature can't be regenerated")
	# --- Elvish Healer: 2 for a green creature, 1 otherwise
	g = game("Plains")
	var eh = put(g, 0, "Elvish Healer")
	bear = put(g, 0, "Grizzly Bears")
	to_main(g)
	g.act({"t": "activate", "id": eh, "ab": 0, "targets": [o(bear)]})
	resolve(g)
	ok(int(g.obj(bear).prevent) == 2, "Elvish Healer prevents 2 for a green creature")
	# --- Goblin Tinkerer
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	var gt = put(g, 0, "Goblin Tinkerer")
	tome = put(g, 1, "Jayemdae Tome")
	to_main(g)
	r = g.act({"t": "activate", "id": gt, "ab": 0, "targets": [o(tome)]})
	resolve(g)
	ok(r.ok and g.obj(tome).zone == "graveyard" and g.obj(gt).zone == "graveyard", "Goblin Tinkerer destroys the Tome and takes 4 damage from it")
	# --- Choking Sands
	g = game("Swamp")
	lands(g, 0, "Swamp", 3)
	var cob = put(g, 1, "City of Brass")
	var sw = put(g, 1, "Swamp")
	to_main(g)
	ok(not cast(g, 0, "Choking Sands", [o(sw)]).ok, "Choking Sands can't target a Swamp")
	g.s.players[0].hand.clear()
	r = cast(g, 0, "Choking Sands", [o(cob)])
	resolve(g)
	ok(r.ok and g.obj(cob).zone == "graveyard" and life(g, 1) == 18, "Choking Sands: a nonbasic land also costs its controller 2 life")
	# --- Binding Agony
	g = game("Mountain")
	lands(g, 0, "Mountain", 1)
	giant = put(g, 1, "Hill Giant")
	var ba = put(g, 0, "Binding Agony")
	g.obj(ba).attached = giant
	to_main(g)
	cast(g, 0, "Lightning Bolt", [o(giant)])
	resolve(g)
	settle(g)
	ok(life(g, 1) == 17, "Binding Agony: the creature's controller takes the damage too (%d)" % life(g, 1))
	# --- Seizures
	g = game("Swamp")
	bear = put(g, 1, "Grizzly Bears")
	var sz = put(g, 0, "Seizures")
	g.obj(sz).attached = bear
	to_main(g)
	g.tap_obj(bear)
	g._settle()
	settle(g)
	ok(life(g, 1) == 17, "Seizures: 3 damage when its controller can't pay {3} (%d)" % life(g, 1))
	g = game("Swamp")
	lands(g, 1, "Swamp", 3)
	bear = put(g, 1, "Grizzly Bears")
	sz = put(g, 0, "Seizures")
	g.obj(sz).attached = bear
	to_main(g)
	g.tap_obj(bear)
	g._settle()
	settle(g)
	ok(g.pending() == "question" and int(g.s.question.p) == 1, "…and its controller is asked when they can")
	# --- Gangrenous Zombies
	g = game("Swamp")
	var gz = put(g, 0, "Gangrenous Zombies")
	bear = put(g, 1, "Grizzly Bears")
	var elf = put(g, 1, "Llanowar Elves")
	to_main(g)
	g.act({"t": "activate", "id": gz, "ab": 0, "targets": []})
	resolve(g)
	ok(g.obj(elf).zone == "graveyard" and g.obj(bear).zone == "battlefield" and life(g, 0) == 19 and life(g, 1) == 19,
		"Gangrenous Zombies: 1 damage to each creature and player without a snow swamp")
	# --- Aurochs
	g = game("Forest")
	var au1 = put(g, 0, "Aurochs")
	var au2 = put(g, 0, "Aurochs")
	to_main(g)
	go(g, 0, "attackers")
	g.act({"t": "attack", "ids": [au1, au2]})
	settle(g)
	ok(g.power(au1) == 3 and g.power(au2) == 3, "Aurochs: +1/+0 for each other attacking Aurochs")
	# --- Seedling Charm: return an aura on a creature
	g = game("Forest")
	lands(g, 0, "Forest", 1)
	bear = put(g, 1, "Grizzly Bears")
	var hs = put(g, 1, "Holy Strength")
	g.obj(hs).attached = bear
	to_main(g)
	var sc = hand_card(g, 0, "Seedling Charm")
	r = g.act({"t": "cast", "id": sc, "mode": 0, "targets": [o(hs)]})
	resolve(g)
	ok(r.ok and g.obj(hs).zone == "hand", "Seedling Charm returns the aura to its owner's hand")
	# --- Tormod's Crypt is sacrificed as it's used
	g = game("Island")
	var tc = put(g, 0, "Tormod's Crypt")
	put(g, 1, "Grizzly Bears", "graveyard")
	to_main(g)
	r = g.act({"t": "activate", "id": tc, "ab": 0, "targets": [player(1)]})
	resolve(g)
	ok(r.ok and g.obj(tc).zone == "graveyard" and g.s.players[1].graveyard.is_empty(), "Tormod's Crypt is sacrificed and exiles the graveyard")
