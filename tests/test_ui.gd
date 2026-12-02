# UI smoke test (needs a display; run under xvfb-run on Linux, or normally on Windows):
# godot --path . --script res://tests/test_ui.gd
extends SceneTree
var fails = 0
func ok(c, m):
	print(("PASS " if c else "FAIL ") + m)
	if not c: fails += 1
func _init():
	var app = load("res://main.tscn").instantiate()
	app.data_prefix = "test_"
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_event.json"))
	var cd = ProjectSettings.globalize_path("user://test_collections")
	if DirAccess.dir_exists_absolute(cd):
		for f in DirAccess.get_files_at(cd):
			DirAccess.remove_absolute(cd.path_join(f))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_settings.cfg"))
	root.add_child(app)
	for i in 3: await process_frame
	app.images.online = false
	app.collection.owned = {}
	app.collection.history = []
	# store: the pack show, stepped through to the end, then a box with the show off
	app.show_screen("store")
	var st0 = app.screens.store
	app.set_setting("show", 0)
	st0._set_code = "ice"
	st0._open("Ice Age Booster Pack", 1)
	var cer = st0._ceremony
	ok(cer != null and cer.phase == "drop", "opening a pack starts the show")
	cer.set_process(false)
	cer.auto_open = true
	var phases = {}
	var clicks = 0
	for i in 60 * 45:
		if cer.phase == "reveal" and cer._flips.is_empty() and i % 20 == 0:
			cer._click()
			clicks += 1
		cer.advance(1.0 / 60.0)
		phases[cer.phase] = true
		if cer.phase == "done":
			break
	ok(phases.has("tear") and phases.has("deal") and phases.has("reveal") and phases.has("rumble") and phases.has("flourish") and cer.phase == "done", "the show goes drop, tear, deal, reveal, rumble, flourish, done (%s)" % str(phases.keys()))
	var all_up = true
	for sl in cer._slots:
		if not sl.front.visible:
			all_up = false
	ok(all_up, "every card ends face up")
	ok(clicks == 15, "one click per card: 14 cards, then one for the rare (%d clicks)" % clicks)
	var fin = cer._slots[cer._finale]
	ok(fin.rarity == "rare", "the finale card is the rare (%s, %s)" % [fin.pr.name, fin.rarity])
	# Z zoom on a revealed card
	app.zoom(cer._slots[0].front)
	await process_frame
	ok(app.zoom_open() and app._zoom._text.get_parsed_text().contains("Pulling it from a pack"), "Z zoom opens with the card's details")
	var z = app._zoom
	z._price = {"ok": true, "usd": "1.25", "cad": 1.78, "rate": 1.4247, "rate_date": "2026-11-27", "url": "https://scryfall.com/card/ice/193"}
	z._render()
	ok(z._text.get_parsed_text().contains("CA$1.78") and z._text.get_parsed_text().contains("Bank of Canada"), "price shown in Canadian dollars with its source")
	app.close_zoom()
	# keywords only when the card really has them
	var iv = app.packs.printing("ice:193")
	var v = app.card_view(iv.name, iv)
	app.add_child(v)
	app.zoom(v)
	var txt = app._zoom._text.get_parsed_text()
	ok(txt.contains("Menace") and not txt.contains("Ante —"), "Imposing Visage explains menace and not ante")
	app.close_zoom()
	v.queue_free()
	var nec = app.card_extra("Necropotence")
	ok(nec.has("rulings") and nec.has("bans"), "background data loaded (Necropotence rulings and bans)")
	cer._next()
	await process_frame
	app.collection.owned = {}
	app.set_setting("show", 2)
	var st = app.screens.store
	st._set_code = "4ed"
	st._open("Fourth Edition Booster Box", 1)
	ok(app.collection.total() == 36 * 15, "opening a 4th Edition box adds 540 cards (%d)" % app.collection.total())
	st._reveal_all()
	ok(st._summary.text.contains("Rares:"), "reveal everything lists the rares")
	# collection
	app.show_screen("collection")
	var co = app.screens.collection
	ok(co._grid.get_child_count() > 100, "collection shows owned cards (%d)" % co._grid.get_child_count())
	# several collections: save as, new, switch, empty, delete
	var before = app.collection.total()
	ok(app.save_collection_as("Backup"), "save as a new collection")
	ok(app.new_collection("Fresh") and app.collection.total() == 0, "a new collection starts empty")
	app.switch_collection("Backup")
	ok(app.collection.total() == before, "switching back loads its cards (%d)" % app.collection.total())
	app.purge_collection()
	ok(app.collection.total() == 0, "Empty removes every card")
	app.switch_collection("Fresh")
	app.switch_collection("Backup")
	ok(app.collection.total() == 0, "an emptied collection stays empty after switching")
	app.delete_collection("Backup")
	ok(not "Backup" in app.collection_names() and app.active_collection() != "Backup", "Delete removes the saved collection (%s left)" % str(app.collection_names()))
	app.delete_collection("Fresh")
	app.collection.add_opened(app.packs.open_product("4ed", "Fourth Edition Booster Box", RandomNumberGenerator.new()))
	app.save_collection()
	co.refresh()
	# decks: build from collection, save
	app.show_screen("decks")
	var dk = app.screens.decks
	dk._new_deck()
	dk._auto()
	dk._save()
	ok(app.decks.size() >= 1 and app.decks[-1].main.size() > 5, "auto-built deck saved (%d decks)" % app.decks.size())
	# sealed: create, build through the builder, start, report results
	app.show_screen("sealed")
	var se = app.screens.sealed
	se._show_setup()
	se._players.value = 4
	se._create()
	se._build_deck()
	ok(app.screen_name == "decks" and dk._done_btn.visible, "sealed pool opens in the deck builder")
	dk._auto()
	ok(not dk._done_btn.disabled, "auto-built sealed deck is legal")
	dk.on_done.call(dk.deck)
	ok(app.screen_name == "sealed" and not se.event.you().deck.is_empty(), "deck registered with the event")
	se.event.start()
	for r in 2:
		var m = se.event.my_match()
		se.event.record(m, 0, [2, 0])
		se._after_mine()
		se.event.advance()
	ok(se.event.ev.status == "done" and se.event.standings()[0].points >= 6, "two reported wins finish the 4-player event")
	se._show_event()
	var had = app.collection.total()
	se._keep_pool()
	ok(app.collection.total() == had + se.event.you().pool_keys.size(), "pool added to the collection")
	# Options: Esc opens it, a preset changes every setting, Esc closes it
	var GFX = preload("res://ui/graphics.gd")
	var esc = InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	app._unhandled_key_input(esc)
	ok(app.options_open(), "Esc opens Options")
	app._options._preset.select(0)
	app._options._preset.item_selected.emit(0)
	ok(GFX.matching_preset(app) == "low" and not app.CardViewScript.foil_on and app.images.mipmaps == false and Engine.max_fps == 60, "the Low preset switches off foil shimmer and mipmaps, caps at 60 fps")
	app._options._controls.cards.select(2)
	app._options._controls.cards.item_selected.emit(2)
	ok(GFX.matching_preset(app) == "custom" and app.CardViewScript.quality == "png", "changing one setting makes it Custom (highest card scans)")
	GFX.use_preset(app, "medium")
	GFX.apply(app)
	app.graphics_changed()
	app._unhandled_key_input(esc)
	await process_frame
	ok(not app.options_open(), "Esc closes Options")
	var ov = ConfigFile.new()
	ok(ov.load(GFX.override_path()) == OK, "the rendering engine choice is written to override.cfg")
	DirAccess.remove_absolute(GFX.override_path())

	# printed wording: MTGJSON's originalText / originalType, kept per collector number
	var Printed = preload("res://ui/printed.gd")
	var sample = JSON.stringify({"meta": {}, "data": {"code": "ICE", "cards": [
		{"name": "Tinder Wall", "number": "270", "originalText": "{0}: Sacrifice Tinder Wall to add {R}{R} to your mana pool. Play this ability as an interrupt.", "originalType": "Summon — Wall", "text": "Defender", "type": "Creature — Plant Wall"},
		{"name": "Plains", "number": "364", "type": "Basic Land — Plains"},
		{"name": "Front", "number": "5", "side": "a", "originalText": "front"}, {"name": "Back", "number": "5", "side": "b", "originalText": "back"}]}})
	var pex = Printed.extract(sample)
	ok(pex.get("270", {}).get("y", "") == "Summon — Wall" and String(pex["270"].t).contains("interrupt") and not pex.has("364") and pex["5"].t == "front" and pex["5b"].t == "back", "printed wording is read from an MTGJSON set file (%s)" % str(pex.keys()))

	# the set spreadsheet: every printing of Ice Age, owned or not, and a CSV export
	app.show_screen("collection")
	var col = app.screens["collection"]
	col._pick("ice")
	col._set_tab(true)
	await process_frame
	var sh = col._sheet
	ok(sh.visible and sh._rows.size() == 383 and sh._tree.get_root().get_child_count() == 383, "set spreadsheet lists all 383 Ice Age printings (%d)" % sh._rows.size())
	sh._show.select(1)
	sh._fill()
	var owned_rows = sh._tree.get_root().get_child_count()
	ok(owned_rows < 383, "…'Cards I own' narrows it (%d rows)" % owned_rows)
	sh._show.select(0)
	sh._sort_col = 2
	sh._fill()
	var first_r: String = app.packs.rarity(sh._tree.get_root().get_child(0).get_metadata(0))
	ok(first_r == "rare", "…sorting by rarity puts rares first (%s)" % first_r)
	var csv = sh.export_csv(false)
	var lines = FileAccess.get_file_as_string(csv).split("\n", false)
	ok(lines.size() == 384 and lines[0].contains("Number") and lines[1].begins_with("1,"), "…and exports a CSV with a header and 383 rows (%d lines)" % lines.size())
	col._set_tab(false)

	# the table: play whole games through the table's own click handlers
	var ex = JSON.parse_string(FileAccess.get_file_as_string("res://data/example_decks.json"))
	var Deck = preload("res://sealed/deck.gd")
	var finished = 0
	var actions = {}
	for gi in 3:
		var res = {}
		var t = app.open_table([Deck.to_list(ex[gi].main), Deck.to_list(ex[(gi + 1) % 5].main)], ["You", "Computer"], 100 + gi, func(r): res.merge(r))
		t.set_process(false)
		for step in 4000:
			if t.g.s.over:
				break
			if t.g.actor() == 1:
				t._process(1.0)
				continue
			var pe = t.g.pending()
			if pe == "attack":
				for id in t.g.s.players[0].battlefield:
					if t.g.can_attack(id) == "" and t.g.power(id) > 0:
						t._clicked_card(t._cards[id], MOUSE_BUTTON_LEFT)
				t._press_main()
				actions["attack"] = true
			elif pe == "block":
				t._press_main()
				actions["block"] = true
			elif t._mode == "target" or t._mode == "answer_target":
				var lg = t._legal[0]
				if lg.kind == "player":
					t._clicked_player(int(lg.p))
				else:
					t._clicked_card(t._cards[lg.id], MOUSE_BUTTON_LEFT)
				actions["target"] = true
			elif pe == "question" and t.g.s.question.kind == "choose":
				t._do({"t": "answer", "choice": t.g.s.question.options[0]}, 0)
				actions["choose"] = true
			elif pe == "question" and t.g.s.question.kind == "split":
				t._press_main()
				actions["split"] = true
			elif pe == "mulligan":
				t._press_main()
				actions["keep"] = true
			elif t._mode == "pick":
				var views: Array = t._pick_box.get_meta("views", []) if t._pick_box != null else []
				for pv in views.slice(0, int(t.g.s.question.min) if int(t.g.s.question.min) > 0 else 1):
					pv.clicked.emit(pv, MOUSE_BUTTON_LEFT)
				t._press_main()
				actions["pick"] = true
			elif t._mode == "discard":
				var need = t.g.s.players[0].hand.size() - t.g.hand_limit(0) if pe == "discard" else int(t.g.s.question.n)
				for id in t.g.s.players[0].hand.slice(0, need):
					t._clicked_card(t._cards[id], MOUSE_BUTTON_LEFT)
				t._press_main()
				actions["discard"] = true
			elif pe == "priority":
				var play = t._playable_ids().keys()
				if not play.is_empty() and step % 3 != 2:
					t._clicked_card(t._cards[play[0]], MOUSE_BUTTON_LEFT)
					actions["play"] = true
					# a mode or X dialog may have opened: take its first choice
					for c in t.get_children():
						if c is AcceptDialog:
							c.queue_free()
							if t._mode == "":
								t._press_main()
				else:
					t._press_main()
			else:
				t._press_main()
		if t.g.s.over:
			finished += 1
		t._leave()
		await process_frame
	ok(finished == 3, "3 games played to the end through the table (%d)" % finished)
	# choosing on the table: Natural Order asks which green creature to sacrifice, then which to fetch
	var Game = preload("res://engine/game.gd")
	var forty_f = []
	var forty_i = []
	for i in 40:
		forty_f.append("Forest")
		forty_i.append("Island")
	var tt = app.open_table([forty_f, forty_i], ["You", "Computer"], 5, func(r): pass)
	tt.set_process(false)
	var gg = tt.g
	gg.s.active = 0
	gg.s.step = "main1"
	gg.s.priority = 0
	gg.s.question = null
	gg.s.trig_queue = []
	gg.s.mull = null
	for i in 4:
		var f = gg._new_object("Forest", 0)
		gg.move(f, "battlefield", 0)
	var elf = gg._new_object("Llanowar Elves", 0)
	gg.move(elf, "battlefield", 0)
	gg.move(gg._new_object("Grizzly Bears", 0), "battlefield", 0)
	var wurm = gg._new_object("Craw Wurm", 0)
	gg.s.players[0].library.append(wurm)
	var nat = gg._new_object("Natural Order", 0)
	gg.move(nat, "hand", 0)
	tt._sync()
	tt._clicked_card(tt._cards[nat], MOUSE_BUTTON_LEFT)
	ok(tt._mode == "pick" and tt._pick_box != null and tt._pick_box.get_meta("views").size() == 2, "table: a pick box offers the two green creatures")
	for pv in tt._pick_box.get_meta("views"):
		if pv.get_meta("id") == elf:
			pv.clicked.emit(pv, MOUSE_BUTTON_LEFT)
	ok(not tt._button.disabled and tt._button.text.begins_with("Choose 1/1"), "table: choosing one enables the button")
	tt._press_main()
	ok(gg.obj(elf).zone == "graveyard" and gg.obj(nat).zone == "stack", "table: the Elves are sacrificed and Natural Order is on the stack")
	for i in 6:
		if gg.pending() == "question":
			break
		if gg.actor() == 1:
			tt._process(1.0)
		else:
			tt._press_main()
	ok(gg.pending() == "question" and gg.s.question.kind == "pick" and tt._pick_box != null, "table: the search opens a pick box of the library")
	for pv in tt._pick_box.get_meta("views"):
		if pv.get_meta("id") == wurm:
			pv.clicked.emit(pv, MOUSE_BUTTON_LEFT)
	tt._press_main()
	ok(gg.obj(wurm).zone == "battlefield" and tt._pick_box == null, "table: Craw Wurm is put onto the battlefield")
	# paying: Phantasmal Forces' upkeep question shows Pay / Don't pay
	var pf = gg._new_object("Phantasmal Forces", 0)
	gg.move(pf, "battlefield", 0)
	gg.s.question = {"kind": "pay", "p": 0, "cost": {"mana": "{U}", "life": 0}, "why": "Phantasmal Forces: pay {U}, or sacrifice it", "then": [], "else": [{"op": "sacrifice_self"}], "ctx": {"kind": "ability", "id": pf, "p": 0, "effects": [], "targets": [], "x": 0}}
	tt._sync()
	ok(tt._button2.visible and tt._button2.text == "Don't pay" and tt._button.disabled, "table: pay question with Pay disabled when you can't pay")
	tt._press_second()
	ok(gg.obj(pf).zone == "graveyard", "table: Don't pay sacrifices it")
	tt._leave()
	await process_frame
	# mulligans on the table (seed 8: you go first)
	var tm = app.open_table([forty_f, forty_i], ["You", "Computer"], 8, func(r): pass)
	tm.set_process(false)
	var gm = tm.g
	tm._sync()
	ok(gm.pending() == "mulligan" and gm.actor() == 0 and tm._button.text == "Keep" and tm._button2.text == "Mulligan", "table: the opening hand offers Keep or Mulligan")
	tm._press_second()
	ok(gm.mulligans_taken(0) == 1 and gm.s.players[0].hand.size() == 7, "table: Mulligan draws a fresh seven")
	tm._press_main()
	ok(tm._mode == "mull_bottom" and tm._button.disabled, "table: Keep asks for one card to put on the bottom")
	var hid: String = gm.s.players[0].hand[0]
	tm._clicked_card(tm._cards[hid], MOUSE_BUTTON_LEFT)
	tm._press_main()
	ok(gm.s.players[0].hand.size() == 6 and gm.s.players[0].library[-1] == hid, "table: the chosen card goes to the bottom and six are kept")
	# tapping a land by clicking it
	gm.s.mull = null
	gm.s.active = 0
	gm.s.step = "main1"
	gm.s.priority = 0
	var tf = gm._new_object("Forest", 0)
	gm.move(tf, "battlefield", 0)
	gm.obj(tf).sick = false
	tm._sync()
	tm._clicked_card(tm._cards[tf], MOUSE_BUTTON_LEFT)
	ok(gm.obj(tf).tapped and gm.s.players[0].pool.G == 1 and tm._portraits[0].sub.text.contains("Mana G"), "table: clicking your Forest taps it for {G}, shown by your portrait")
	# dividing banding damage: the split box
	var sa = gm._new_object("Grizzly Bears", 0)
	gm.move(sa, "battlefield", 0)
	var sb2 = gm._new_object("Kjeldoran Warrior", 0)
	gm.move(sb2, "battlefield", 0)
	gm.s.question = {"kind": "split", "p": 0, "src": tf, "n": 3, "ids": [sa, sb2], "default": {sa: 2, sb2: 1}, "why": "Hill Giant's 3 damage: divide it among your band"}
	tm._sync()
	ok(tm._mode == "split" and tm._split_box != null and tm._prompt.text.ends_with("3 of 3 placed") and not tm._button.disabled, "table: a split box shows the damage divided, ready to assign")
	tm._split[sa] = 1
	tm._sync()
	ok(tm._button.disabled and tm._prompt.text.ends_with("2 of 3 placed"), "table: Assign waits until all the damage is placed")
	gm.s.question = null
	tm._leave()
	# combat stops: attack with the Bears, and the table waits so Kjeldoran Guard can be used
	var tk = app.open_table([forty_f, forty_i], ["You", "Computer"], 5, func(r): pass)
	tk.set_process(false)
	var gk = tk.g
	gk.s.mull = null
	gk.s.question = null
	gk.s.trig_queue = []
	gk.s.active = 0
	gk.s.step = "main1"
	gk.s.priority = 0
	var kb = gk._new_object("Grizzly Bears", 0)
	gk.move(kb, "battlefield", 0)
	gk.obj(kb).sick = false
	var kg = gk._new_object("Kjeldoran Guard", 0)
	gk.move(kg, "battlefield", 0)
	gk.obj(kg).sick = false
	ok(tk._should_auto_pass() == false, "table: stops in your first main phase")
	for i in 6:
		if gk.pending() == "attack":
			break
		gk.act({"t": "pass"})
	gk.act({"t": "attack", "ids": [kb]})
	tk._sync()
	ok(gk.s.step == "attackers" and gk.actor() == 0 and gk.pending() == "priority" and not tk._should_auto_pass(),
		"table: after attacking you get priority to use Kjeldoran Guard (step %s)" % gk.s.step)
	var rk = gk.act({"t": "activate", "id": kg, "ab": 0, "targets": [{"kind": "obj", "id": kb}]})
	ok(rk.ok, "table: Kjeldoran Guard's ability is accepted after attackers are declared (%s)" % rk.get("why", ""))
	gk.obj(kg).tapped = true
	tk._sync()
	ok(gk.pending() != "priority" or gk.actor() != 0 or gk.s.stack.size() > 0 or tk._should_auto_pass(), "table: with nothing left to use, combat passes on its own")
	tk._leave()
	ok(actions.has("play") and actions.has("attack"), "the table cast spells, played lands and attacked (%s)" % str(actions.keys()))
	print("ALL PASSED" if fails == 0 else "%d FAILED" % fails)
	quit(fails)
