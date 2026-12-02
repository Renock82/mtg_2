# The game table: you (player 0, bottom) against the computer (player 1, top), on the oak table.
#
#   your hand        fanned along the bottom; a card lifts when you point at it
#   battlefields     creatures and other permanents in front, lands behind
#   middle band      the turn's steps, what's happening, what to do next
#   stack            spells and abilities waiting to resolve, at the right
#   big button       Pass / Next / Attack / Block / Discard, bottom right
#
# Playing: click a land to play it, a spell to cast it (then click its targets), a permanent to
# use its ability. To attack, click your creatures then the button; to block, click your creature
# then the attacker it blocks. Mana is paid automatically from your lands. Space presses the big
# button, Esc cancels, Z zooms the card under the mouse.
#
# You get priority only when there's a choice worth making (Arena-style stops); "Full control"
# stops at every step.
extends Control

signal finished(result: Dictionary)

const Kit = preload("res://ui/kit.gd")
const Game = preload("res://engine/game.gd")
const AI = preload("res://ai/simple_ai.gd")
const SmartAI = preload("res://ai/smart_ai.gd")
const TableCard = preload("res://ui/table_card.gd")
const Ceremony = preload("res://ui/pack_ceremony.gd")

const ME := 0
const OPP := 1
const STEP_NAMES := {"untap": "Untap", "upkeep": "Upkeep", "draw": "Draw", "main1": "Main 1", "begin_combat": "Combat",
	"attackers": "Attack", "blockers": "Block", "damage": "Damage", "end_combat": "End combat", "main2": "Main 2",
	"end": "End", "cleanup": "Cleanup"}

var app
var g                          # the engine
var names = ["You", "Computer"]
var _cards = {}               # object id -> TableCard
var _stage: Control
var _arrows: Control
var _ui: Control
var _steps: Label
var _prompt: Label
var _feed: VBoxContainer
var _button: Button
var _button2: Button
var _full: CheckBox
var _portraits = []
var _piles = []
var _stack_box: Control
var _log_panel: PanelContainer
var _log_text: RichTextLabel
var _full_control = false
# what the player is doing right now
var _mode = ""               # "", "target", "attack", "block", "discard", "answer_target"
var _pending_move = {}       # the cast / activate being built
var _specs = []              # target specs still to choose
var _legal = []              # legal targets for the current spec
var _attackers = {}
var _blocks = {}             # blocker -> attacker
var _block_pick = ""
var _discard = {}
var _hover_hand = ""
var _ai_wait = 0.0
var _auto_wait = 0.0
var _flash = ""
var _flash_t = 0.0
var _log_seen = 0
var _over_shown = false
var _mouse = Vector2.ZERO
var _source_for_arrow = ""
var _picked = {}             # cards chosen in a "pick" question
var _pick_box: PanelContainer = null
var _choose_box: PanelContainer = null
var _split = {}               # banding damage being divided: id -> amount
var _split_box: PanelContainer = null


# decks: [[my card names], [their card names]]
func start(application, decks: Array, player_names: Array, seed: int) -> void:
	app = application
	names = player_names
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	g = Game.new()
	g.setup(app.db, decks, names, seed, seed % 2)
	if app.setting("mulligans", true):
		g.begin_mulligans()
	g.s.players[ME]["manual_split"] = app.setting("split_by_hand", true)
	_build()
	_sync()
	_last_turn = g.s.turn      # the opening message stands in for turn 1's "Your turn"
	_banner("You go first" if g.s.active == ME else "%s goes first" % names[OPP])


# ---------------------------------------------------------------- building the scene
func _build() -> void:
	add_child(app.assets.make_table_bg(false))
	# a felt strip down the middle, like a playmat's centre line
	var band = ColorRect.new()
	band.color = Color(0, 0, 0, 0.28)
	band.position = Vector2(0, 372)
	band.size = Vector2(get_viewport_rect().size.x, 78)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	_arrows = Control.new()
	_arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrows.draw.connect(_draw_arrows)
	_arrows.z_index = 250
	add_child(_arrows)
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.z_index = 300          # text and buttons stay above the cards
	add_child(_ui)
	var vs = get_viewport_rect().size
	# portraits
	for p in 2:
		var box = PanelContainer.new()
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.05, 0.04, 0.82)
		sb.border_color = Kit.GOLD.darkened(0.5)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(10)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		box.add_theme_stylebox_override("panel", sb)
		box.position = Vector2(16, 16) if p == OPP else Vector2(16, vs.y - 112)
		box.custom_minimum_size = Vector2(236, 96)
		var v = Kit.vbox(0)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var row = Kit.hbox(10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var nm = Kit.label(names[p], 17, Kit.TEXT)
		Kit.expand(nm)
		row.add_child(nm)
		var life = Kit.label("20", 36, Kit.GOLD)
		life.add_theme_color_override("font_outline_color", Color.BLACK)
		life.add_theme_constant_override("outline_size", 5)
		row.add_child(life)
		v.add_child(row)
		var sub = Kit.label("", 13, Kit.DIM)
		v.add_child(sub)
		box.add_child(v)
		box.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: _clicked_player(p))
		box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_ui.add_child(box)
		_portraits.append({"box": box, "life": life, "sub": sub, "sb": sb})
	# libraries and graveyards
	for p in 2:
		var y = 116.0 if p == OPP else vs.y - 300.0
		var lib = TextureRect.new()
		lib.texture = app.assets.card_back
		lib.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		lib.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		lib.size = Vector2(72, 100)
		lib.position = Vector2(vs.x - 96, y)
		lib.tooltip_text = "Library"
		_ui.add_child(lib)
		var lc = Kit.label("", 15, Color.WHITE)
		lc.add_theme_color_override("font_outline_color", Color.BLACK)
		lc.add_theme_constant_override("outline_size", 5)
		lc.position = Vector2(vs.x - 96, y + 102)
		_ui.add_child(lc)
		var gy = Button.new()
		gy.text = "Graveyard 0"
		gy.position = Vector2(vs.x - 210, y + 34)
		gy.pressed.connect(func(): _show_zone(p, "graveyard"))
		_ui.add_child(gy)
		_piles.append({"lib": lib, "count": lc, "gy": gy})
	# middle band: steps, prompt, recent events
	_steps = Kit.label("", 15, Kit.DIM)
	_steps.position = Vector2(280, 378)
	_steps.size = Vector2(1000, 24)
	_ui.add_child(_steps)
	_prompt = Kit.label("", 20, Kit.TEXT)
	_prompt.position = Vector2(280, 404)
	_prompt.size = Vector2(1000, 40)
	_prompt.add_theme_color_override("font_outline_color", Color.BLACK)
	_prompt.add_theme_constant_override("outline_size", 5)
	_ui.add_child(_prompt)
	_feed = Kit.vbox(2)
	_feed.position = Vector2(16, 300)
	_feed.size = Vector2(250, 190)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_feed)
	_stack_box = Control.new()
	_stack_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_stack_box)
	# buttons
	_button = Kit.button("Pass", _press_main)
	_button.position = Vector2(vs.x - 250, vs.y - 74)
	_button.custom_minimum_size = Vector2(230, 56)
	_button.add_theme_font_size_override("font_size", 20)
	_ui.add_child(_button)
	_button2 = Kit.button("", _press_second)
	_button2.position = Vector2(vs.x - 250, vs.y - 120)
	_button2.custom_minimum_size = Vector2(230, 38)
	_button2.visible = false
	_ui.add_child(_button2)
	var small = Kit.hbox(6)
	small.position = Vector2(vs.x - 430, vs.y - 52)
	_full = CheckBox.new()
	_full.text = "Full control"
	_full.tooltip_text = "Stop at every step instead of only when there's a choice to make"
	_full.toggled.connect(func(on): _full_control = on)
	small.add_child(_full)
	_ui.add_child(small)
	var top = Kit.hbox(6)
	top.position = Vector2(vs.x - 330, 16)
	top.add_child(Kit.button("Log", func(): _log_panel.visible = not _log_panel.visible; _update_log()))
	top.add_child(Kit.button("Concede", func(): _confirm("Concede this game?", func(): _do({"t": "concede"}, ME))))
	top.add_child(Kit.button("Leave", func(): _leave()))
	_ui.add_child(top)
	# log
	_log_panel = PanelContainer.new()
	_log_panel.position = Vector2(280, 90)
	_log_panel.size = Vector2(520, 560)
	_log_panel.visible = false
	_log_text = RichTextLabel.new()
	_log_text.scroll_following = true
	_log_text.custom_minimum_size = Vector2(500, 540)
	_log_text.add_theme_font_size_override("normal_font_size", 14)
	_log_panel.add_child(_log_text)
	_ui.add_child(_log_panel)


# ---------------------------------------------------------------- layout: put every card where it belongs
const BF := Vector2(96, 134)      # creatures and other permanents
const LAND := Vector2(76, 106)
const HAND := Vector2(124, 173)
const OPP_HAND := Vector2(70, 98)
const STACK := Vector2(110, 154)


func _sync() -> void:
	_infer_mode()
	var vs = get_viewport_rect().size
	var s: Dictionary = g.s
	var alive = {}
	# hands
	_layout_hand(ME, vs, alive)
	_layout_hand(OPP, vs, alive)
	# battlefields
	for p in 2:
		var lands = []
		var others = []
		var attached = []
		for id in s.players[p].battlefield:
			if String(g.obj(id).attached) != "":
				attached.append(id)
			elif g.is_type(id, "Land") and not g.is_creature(id):
				lands.append(id)
			else:
				others.append(id)
		var y_other = 214.0 if p == OPP else 462.0
		var y_land = 104.0 if p == OPP else 600.0
		_row(others, y_other, BF, alive, p)
		_row(lands, y_land, LAND, alive, p)
		for id in attached:
			var host: String = g.obj(id).attached
			var tc = _card(id, BF)
			alive[id] = true
			if _cards.has(host):
				tc.target_pos = _cards[host].target_pos + Vector2(14, -18 if p == ME else 18)
				tc.z_index = _cards[host].z_index - 1
			tc.target_rot = 0.0
	# the stack, top at the bottom of the cascade
	var i = 0
	for e in s.stack:
		var id: String = e.id
		if e.kind == "spell":
			var tc = _card(id, STACK)
			tc.set_face_down(false)
			tc.target_pos = Vector2(vs.x - 380 + i * 14, 236 + i * 34)
			tc.target_rot = 0.0
			tc.target_scale = 1.0
			tc.z_index = 50 + i
			alive[id] = true
		i += 1
	_layout_stack_labels(vs)
	# anything that left (graveyard, exile, library) disappears
	for id in _cards.keys():
		if not alive.has(id):
			_cards[id].queue_free()
			_cards.erase(id)
	_update_marks()
	_update_hud()
	_arrows.queue_redraw()


func _card(id: String, sz: Vector2) -> Control:
	if not _cards.has(id):
		if g.obj(id).get("token", false):
			app.token_cards[g.cname(id)] = g.card_of(id)
		var tc = TableCard.new()
		tc.setup(app, g.cname(id), sz, false)
		tc.oid = id
		tc.clicked.connect(_clicked_card)
		tc.mouse_entered.connect(func(): if g.obj(id).zone == "hand" and g.obj(id).owner == ME: _hover_hand = id; _sync_hand_only())
		tc.mouse_exited.connect(func(): if _hover_hand == id: _hover_hand = ""; _sync_hand_only())
		var o = g.obj(id)
		var vs = get_viewport_rect().size
		# new cards come from their owner's library
		tc.position = Vector2(vs.x - 96, 116 if o.owner == OPP else vs.y - 300)
		tc.scale = Vector2(0.6, 0.6)
		_stage.add_child(tc)
		_cards[id] = tc
	var t = _cards[id]
	t.resize(sz)
	return t


func _row(ids: Array, y: float, sz: Vector2, alive: Dictionary, p: int) -> void:
	var left = 280.0
	var right = 1180.0
	var gap = 10.0
	var n = ids.size()
	if n == 0:
		return
	# a tapped card takes its height in width; squeeze everything if the row is too long
	var widths = []
	var total = 0.0
	for id in ids:
		var wdt = sz.y if g.obj(id).tapped else sz.x
		widths.append(wdt)
		total += wdt + gap
	total -= gap
	var squeeze = min(1.0, (right - left) / max(1.0, total))
	var x = left + (right - left - total * squeeze) / 2.0
	for i in n:
		var id: String = ids[i]
		var tc = _card(id, sz)
		tc.set_face_down(false)
		alive[id] = true
		var o = g.obj(id)
		# the card's box sits at x; a tapped card is turned about its centre, so shift it
		var cx = x + widths[i] * squeeze / 2.0
		var pos = Vector2(cx - sz.x / 2.0, y)
		x += (widths[i] + gap) * squeeze
		# attackers step forward toward the middle
		if not g.s.combat.is_empty() and id in g.s.combat.get("attackers", []):
			pos.y += -22 if p == ME else 22
		elif _mode == "attack" and _attackers.has(id):
			pos.y += -22
		tc.target_pos = pos
		tc.target_rot = PI / 2.0 if o.tapped else 0.0
		tc.target_scale = 1.0
		tc.z_index = 10 + i


func _layout_hand(p: int, vs: Vector2, alive: Dictionary) -> void:
	var hand: Array = g.s.players[p].hand
	var n = hand.size()
	var sz = HAND if p == ME else OPP_HAND
	var span = min(760.0, max(0.0, (n - 1)) * (sz.x * 0.72))
	var cx = vs.x / 2.0
	for i in n:
		var id: String = hand[i]
		var tc = _card(id, sz)
		tc.set_face_down(p == OPP)
		alive[id] = true
		var f = 0.0 if n <= 1 else (float(i) / (n - 1) - 0.5)
		var x = cx + f * span - sz.x / 2.0
		if p == ME:
			var lift = 0.0
			var sc = 1.0
			if id == _hover_hand:
				lift = -80.0
				sc = 1.22
			tc.target_pos = Vector2(x, vs.y - 150 + abs(f) * 26.0 + lift)
			tc.target_rot = f * 0.22 if id != _hover_hand else 0.0
			tc.target_scale = sc
			tc.z_index = 100 + i + (50 if id == _hover_hand else 0)
		else:
			tc.target_pos = Vector2(x, -48 - abs(f) * 12.0)
			tc.target_rot = -f * 0.2 + PI
			tc.target_scale = 1.0
			tc.z_index = 100 + i


func _sync_hand_only() -> void:
	_layout_hand(ME, get_viewport_rect().size, {})


var _stack_labels = []


func _layout_stack_labels(vs: Vector2) -> void:
	for l in _stack_labels:
		l.queue_free()
	_stack_labels = []
	var i = 0
	for e in g.s.stack:
		var text = ""
		if e.kind == "spell":
			text = "%s: %s" % [names[int(e.p)], g.cname(e.id)]
		else:
			text = "%s's %s: ability%s" % [names[int(e.p)], g.cname(e.id), (" (%s)" % e.trigger) if e.has("trigger") else ""]
		if not e.get("targets", []).is_empty():
			var tn = []
			for t in e.targets:
				tn.append(g.target_name(t) if (t.kind == "player" or g.s.objects.has(t.id)) else "?")
			text += " → " + ", ".join(tn)
		var l = Kit.label(text, 14, Kit.TEXT)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 4)
		l.position = Vector2(vs.x - 250, 240 + i * 34)
		l.size = Vector2(240, 30)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_ui.add_child(l)
		_stack_labels.append(l)
		i += 1
	if not g.s.stack.is_empty():
		var h = Kit.label("Stack — the last one resolves first", 13, Kit.GOLD)
		h.position = Vector2(vs.x - 380, 206)
		_ui.add_child(h)
		_stack_labels.append(h)


# What the engine is waiting for from you decides the mode (attack, block, discard, a trigger's target).
func _infer_mode() -> void:
	var pe = g.pending()
	if g.s.over or g.actor() != ME:
		if _mode in ["attack", "block", "discard", "answer_target", "pick", "split", "mull_bottom"]:
			_mode = ""
		_show_pick_box()
		return
	match pe:
		"mulligan":
			if _mode != "mull_bottom":
				_mode = ""
		"attack":
			if _mode != "attack":
				_mode = "attack"
				_attackers = {}
		"block":
			if _mode != "block":
				_mode = "block"
				_blocks = {}
				_block_pick = ""
		"discard":
			if _mode != "discard":
				_mode = "discard"
				_discard = {}
		"question":
			var q = g.s.question
			if q.kind == "targets" and _mode != "answer_target":
				_mode = "answer_target"
				_specs = [q.spec]
				_legal = g.legal_targets(q.spec, ME, g.s.trig_queue[0].id)
				_source_for_arrow = g.s.trig_queue[0].id
			elif q.kind == "discard" and _mode != "discard":
				_mode = "discard"
				_discard = {}
			elif q.kind == "may" or q.kind == "pay":
				_mode = ""
			elif q.kind == "pick" and _mode != "pick":
				_mode = "pick"
				_picked = {}
			elif q.kind == "split" and _mode != "split":
				_mode = "split"
				_split = {}
				for id in q.default:
					_split[id] = int(q.default[id])
		"priority":
			if _mode in ["attack", "block", "discard", "answer_target", "pick", "split", "mull_bottom"]:
				_mode = ""
	_show_pick_box()


# Glows and badges: what you can click, combat roles, damage, P/T changes.
func _update_marks() -> void:
	var playable = _playable_ids()
	for id in _cards:
		var tc = _cards[id]
		var o = g.obj(id)
		tc.highlight = ""
		if _mode == "target" or _mode == "answer_target":
			for t in _legal:
				if t.kind == "obj" and t.id == id:
					tc.highlight = "target"
		elif _mode == "attack":
			if _attackers.has(id):
				tc.highlight = "attacking"
			elif o.ctl == ME and o.zone == "battlefield" and g.can_attack(id) == "":
				tc.highlight = "attacker"
		elif _mode == "block":
			if _blocks.has(id) or id == _block_pick:
				tc.highlight = "blocker"
			elif o.ctl == ME and o.zone == "battlefield" and g.is_creature(id) and not o.tapped:
				tc.highlight = "playable"
			elif id in g.s.combat.get("attackers", []):
				tc.highlight = "attacker" if _block_pick != "" else "attacking"
		elif _mode == "discard" or _mode == "mull_bottom":
			if _discard.has(id):
				tc.highlight = "selected"
		else:
			if playable.has(id):
				tc.highlight = "playable"
			elif not g.s.combat.is_empty() and id in g.s.combat.get("attackers", []):
				tc.highlight = "attacking"
		if o.zone == "battlefield" and g.is_creature(id):
			var c: Dictionary = g.card_of(id)
			var pw = g.power(id)
			var th = g.toughness(id)
			var printed = "%s/%s" % [c.power, c.toughness]
			var now = "%d/%d" % [pw, th]
			tc.badge_pt = now if now != printed else ""
			tc.pt_buff = sign((pw + th) - (g._int(c.power) + g._int(c.toughness)))
			tc.damage = int(o.dmg)
			tc.sick = bool(o.sick) and o.ctl == g.s.active and not g.has_kw(id, "haste")
		else:
			tc.badge_pt = ""
			tc.damage = 0
			tc.sick = false
		var cs = []
		for k in o.ctr:
			if int(o.ctr[k]) > 0:
				cs.append("%s ×%d" % [k, o.ctr[k]])
		tc.counters = ", ".join(cs)
		tc.refresh_fx()


# Cards you could use right now (only when it's your priority and nothing else is going on).
func _playable_ids() -> Dictionary:
	var out = {}
	if g.s.over or g.actor() != ME or g.pending() != "priority" or _mode != "":
		return out
	for id in g.s.players[ME].hand:
		if g.is_land_card(g.cname(id)):
			if g.s.priority == ME and g.s.active == ME and g.s.step in ["main1", "main2"] and g.s.stack.is_empty() and g.s.players[ME].lands_played == 0:
				out[id] = true
		elif _castable(id):
			out[id] = true
	for id in g.s.players[ME].battlefield:
		if not _usable_abilities(id).is_empty():
			out[id] = true
	return out


func _castable(id: String) -> bool:
	var ab = g.abil_of(id)
	var modes = max(1, ab.modes.size())
	for mode in modes:
		var specs = g.spell_target_specs(id, mode)
		var tg = []
		var ok = true
		for sp in specs:
			var opts = g.legal_targets(sp, ME, id)
			if opts.is_empty():
				ok = false
				break
			tg.append(opts[0])
		if not ok:
			continue
		var x = 1 if String(g.card_of(id).cost).contains("{X}") else 0
		for k in specs.size():
			if specs[k].get("mv_x", false):
				# Spell Blast, Detonate: castable if any target's mana value can be paid as X
				for t in g.legal_targets(specs[k], ME, id):
					var tg2 = tg.duplicate()
					tg2[k] = t
					if t.kind == "obj" and g.cast_problem(ME, id, {"t": "cast", "id": id, "targets": tg2, "mode": mode, "x": int(g.card_of(t.id).get("mv", 0))}) == "":
						return true
				return false
		if g.cast_problem(ME, id, {"t": "cast", "id": id, "targets": tg, "mode": mode, "x": x}) == "":
			return true
	return false


func _usable_abilities(id: String) -> Array:
	var out = []
	var abl: Array = g.abil_of(id).abilities
	for i in abl.size():
		var ab: Dictionary = abl[i]
		if ab.kind != "activated" or ab.mana:
			continue
		var tg = []
		var ok = true
		for sp in g.target_specs(ab.effects):
			var opts = g.legal_targets(sp, ME, id)
			if opts.is_empty():
				ok = false
				break
			tg.append(opts[0])
		if ok and g.ability_problem(ME, id, i, {"t": "activate", "id": id, "ab": i, "targets": tg, "x": 1 if String(ab.cost.mana).contains("{X}") else 0}) == "":
			out.append(i)
	return out


# ---------------------------------------------------------------- the heads-up display
func _update_hud() -> void:
	var s: Dictionary = g.s
	for p in 2:
		var pl: Dictionary = s.players[p]
		_portraits[p].life.text = str(pl.life)
		_portraits[p].life.add_theme_color_override("font_color", Kit.GOLD if pl.life > 5 else Kit.BAD)
		var floating = g.pool_text(p).replace("{", "").replace("}", "")
		_portraits[p].sub.text = "Hand %d · Library %d%s%s" % [pl.hand.size(), pl.library.size(), (" · Poison %d" % pl.poison) if pl.poison > 0 else "",
			(" · Mana %s" % floating) if floating != "" else ""]
		var turn_glow = s.active == p and not s.over
		_portraits[p].sb.border_color = Kit.GOLD if turn_glow else Kit.GOLD.darkened(0.55)
		_portraits[p].sb.set_border_width_all(3 if turn_glow else 2)
		var target_glow = false
		if _mode == "target" or _mode == "answer_target":
			for t in _legal:
				if t.kind == "player" and int(t.p) == p:
					target_glow = true
		_portraits[p].sb.bg_color = Color(0.35, 0.28, 0.05, 0.9) if target_glow else Color(0.06, 0.05, 0.04, 0.82)
		_piles[p].count.text = str(pl.library.size())
		_piles[p].gy.text = "Graveyard %d" % pl.graveyard.size()
		_piles[p].lib.visible = pl.library.size() > 0
	# steps
	var parts = []
	for st in Game.STEPS:
		var nm = STEP_NAMES[st]
		parts.append("[%s]" % nm if st == s.step else nm)
	_steps.text = ("Turn %d · %s   " % [s.turn, "your turn" if s.active == ME else names[OPP] + "'s turn"]) + "  ›  ".join(parts)
	# prompt and buttons
	_prompt.add_theme_color_override("font_color", Kit.TEXT)
	_button2.visible = false
	_button.disabled = false
	var who = g.actor()
	var pe = g.pending()
	if s.over:
		_prompt.text = "Game over"
		_button.text = "Continue"
	elif _flash != "":
		_prompt.text = _flash
		_prompt.add_theme_color_override("font_color", Kit.BAD)
	elif who != ME:
		_prompt.text = "%s is thinking…" % names[OPP]
		_button.text = "Waiting…"
		_button.disabled = true
	elif _mode == "target" or _mode == "answer_target":
		_prompt.text = "Choose %s  ·  Esc to cancel" % _spec_text(_specs[0] if not _specs.is_empty() else {})
		_button.text = "Cancel"
	elif pe == "mulligan":
		var nm = g.mulligans_taken(ME)
		if _mode == "mull_bottom":
			_prompt.text = "Click %d card%s to put on the bottom of your library" % [nm, "" if nm == 1 else "s"]
			_button.text = "Keep (%d/%d chosen)" % [_discard.size(), nm]
			_button.disabled = _discard.size() != nm
			_button2.text = "Back"
			_button2.visible = true
		else:
			_prompt.text = ("Your opening hand: keep it, or mulligan (shuffle it away and draw seven)" if nm == 0 else
				"Mulligan %d: keep these seven and put %d on the bottom, or mulligan again" % [nm, nm])
			_button.text = "Keep"
			_button2.text = "Mulligan"
			_button2.visible = nm < 6
	elif pe == "attack":
		_prompt.text = "Declare attackers: click the creatures that attack"
		var bands = g.default_bands(_attackers.keys())
		if not bands.is_empty():
			_prompt.text = "Attacking as a band (banding): " + ", ".join(bands[0].map(func(x): return g.cname(x)))
		_button.text = "Attack with %d" % _attackers.size() if not _attackers.is_empty() else "No attack"
		_button2.text = "All attack"
		_button2.visible = true
	elif pe == "block":
		_prompt.text = "Declare blockers: click your creature, then the attacker it blocks" if _block_pick == "" else "Now click the attacker %s blocks" % g.cname(_block_pick)
		_button.text = "Block (%d)" % _blocks.size() if not _blocks.is_empty() else "No blocks"
	elif pe == "discard":
		var n = s.players[ME].hand.size() - g.hand_limit(ME)
		_prompt.text = "Hand size: choose %d card%s to discard" % [n, "" if n == 1 else "s"]
		_button.text = "Discard %d/%d" % [_discard.size(), n]
		_button.disabled = _discard.size() != n
	elif pe == "question":
		var q = s.question
		match String(q.kind):
			"may":
				_prompt.text = q.why
				_button.text = "Yes"
				_button2.text = "No"
				_button2.visible = true
			"targets":
				_prompt.text = "%s  ·  choose %s" % [q.why, _spec_text(q.spec)]
				_button.text = "Choose a target"
				_button.disabled = true
			"discard":
				_prompt.text = q.why
				_button.text = "Discard %d/%d" % [_discard.size(), q.n]
				_button.disabled = _discard.size() != int(q.n)
			"pay":
				_prompt.text = q.why
				_button.text = "Pay %s" % g.cost_text(q.cost)
				_button.disabled = not g.can_pay_cost(ME, q.cost, q.ctx.id)
				_button2.text = "Don't pay"
				_button2.visible = true
			"choose":
				_prompt.text = q.why
				_button.text = "Choose above"
				_button.disabled = true
			"split":
				var placed = 0
				for id in _split:
					placed += int(_split[id])
				_prompt.text = "%s  ·  %d of %d placed" % [q.why, placed, int(q.n)]
				_button.text = "Assign damage"
				_button.disabled = placed != int(q.n)
			"pick":
				_prompt.text = q.why
				_button.text = "Choose %d/%d" % [_picked.size(), q.n]
				_button.disabled = _picked.size() < int(q.min) or _picked.size() > int(q.n)
				if q.get("cancel", false) or int(q.min) == 0:
					_button2.text = "Cancel" if q.get("cancel", false) else "Choose none"
					_button2.visible = true
	else:
		# priority
		if not s.stack.is_empty():
			var top = s.stack[-1]
			_prompt.text = "%s on the stack. Respond with an instant or ability, or let it resolve." % g.cname(top.id)
			_button.text = "Resolve"
		elif s.active == ME and s.step in ["main1", "main2"]:
			_prompt.text = "Your main phase: play a land, cast spells (green glow = you can), then move on"
			_button.text = "To combat" if s.step == "main1" else "End turn"
		else:
			_prompt.text = "%s · you have priority" % STEP_NAMES[s.step]
			_button.text = "Pass"
	_update_feed()


func _spec_text(spec: Dictionary) -> String:
	match String(spec.get("kind", "")):
		"any":
			return "a target: any creature or player"
		"player":
			return "a target player"
		"opponent":
			return "a target opponent"
		"spell":
			return "a target spell on the stack"
	return "a target"


# The engine writes "<name> casts …"; with "You" that should read "You cast …".
static func _you(line: String) -> String:
	var re = RegEx.create_from_string("\\bYou (casts|plays|attacks|blocks|activates|discards|draws|gains|loses|chooses|concedes|doesn't|skips|keeps|mulligans|divides|puts|pays|sacrifices|exiles|looks|names|changes|returns|taps|can't pay|has)\\b")
	var fix = {"casts": "cast", "plays": "play", "attacks": "attack", "blocks": "block", "activates": "activate",
		"discards": "discard", "draws": "draw", "gains": "gain", "loses": "lose", "chooses": "choose", "concedes": "concede", "doesn't": "don't", "skips": "skip",
		"keeps": "keep", "mulligans": "mulligan", "divides": "divide", "puts": "put", "pays": "pay", "sacrifices": "sacrifice", "exiles": "exile",
		"looks": "look", "names": "name", "changes": "change", "returns": "return", "taps": "tap", "can't pay": "can't pay", "has": "have"}
	var out = line
	for m in re.search_all(line):
		out = out.replace(m.get_string(0), "You " + fix[m.get_string(1)])
	if out.begins_with("You ") or out.contains(": You "):
		out = out.replace(" their ", " your ")
	return out


func _update_feed() -> void:
	var log: Array = g.s.log
	if log.size() == _log_seen:
		return
	_log_seen = log.size()
	Kit.clear(_feed)
	for line in log.slice(max(0, log.size() - 6)):
		var l = Kit.label(_you(String(line)), 13, Color(0.95, 0.92, 0.85))
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 250
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 4)
		_feed.add_child(l)
	if _log_panel.visible:
		_update_log()


func _update_log() -> void:
	_log_text.text = "\n".join(g.s.log.map(func(x): return _you(String(x))))


# ---------------------------------------------------------------- clicks
func _clicked_card(tc, btn: int) -> void:
	if btn == MOUSE_BUTTON_RIGHT:
		_cancel()
		return
	if btn != MOUSE_BUTTON_LEFT or g.s.over:
		return
	var id: String = tc.oid
	var o = g.obj(id)
	match _mode:
		"target", "answer_target":
			for t in _legal:
				if t.kind == "obj" and t.id == id:
					_choose_target(t)
					return
			_say("That isn't a legal target.")
			return
		"attack":
			if o.ctl == ME and o.zone == "battlefield":
				if _attackers.has(id):
					_attackers.erase(id)
				else:
					var why = g.can_attack(id)
					if why != "":
						_say(why)
						return
					_attackers[id] = true
				if app.sfx:
					app.sfx.play("deal", 0.5)
				_sync()
			return
		"block":
			if o.ctl == ME and o.zone == "battlefield" and g.is_creature(id):
				if _blocks.has(id):
					_blocks.erase(id)
					_block_pick = ""
				else:
					_block_pick = id
				_sync()
			elif _block_pick != "" and id in g.s.combat.get("attackers", []):
				var why = g.can_block(_block_pick, id)
				if why != "":
					_say(why)
					return
				_blocks[_block_pick] = id
				_block_pick = ""
				if app.sfx:
					app.sfx.play("deal", 0.5)
				_sync()
			return
		"discard", "mull_bottom":
			if o.zone == "hand" and o.owner == ME:
				if _discard.has(id):
					_discard.erase(id)
				else:
					_discard[id] = true
				_sync()
			return
	# normal play
	if g.actor() != ME or g.pending() != "priority":
		return
	if o.zone == "hand" and o.owner == ME:
		if g.is_land_card(g.cname(id)):
			_do({"t": "land", "id": id}, ME)
		else:
			_begin_cast(id)
	elif o.zone == "battlefield" and o.ctl == ME:
		var abl = _usable_abilities(id)
		# a land with nothing else to do: tap it for mana (it waits in your pool for the next spell)
		if abl.is_empty() and g.is_type(id, "Land") and not g.mana_options(id).is_empty():
			var cols: Array = g.mana_options(id)
			if cols.size() == 1:
				_do({"t": "mana", "id": id, "color": cols[0]}, ME)
			else:
				_choose_from("Tap for which colour?", cols.map(func(c): return Game.COLOR_NAME.get(c, c).capitalize()), func(k): _do({"t": "mana", "id": id, "color": cols[k]}, ME))
			if app.sfx:
				app.sfx.play("deal", 0.4)
			return
		if abl.is_empty():
			var all: Array = g.abil_of(id).abilities
			for i in all.size():
				if all[i].kind == "activated" and not all[i].mana:
					var why = g.ability_problem(ME, id, i, {"t": "activate", "id": id, "ab": i, "targets": [{"kind": "player", "p": 1}]})
					_say(why)
					return
			return
		if abl.size() == 1:
			_begin_activate(id, abl[0])
		else:
			_choose_from("Which ability?", abl.map(func(i): return _ability_text(id, i)), func(k): _begin_activate(id, abl[k]))


func _clicked_player(p: int) -> void:
	if _mode == "target" or _mode == "answer_target":
		for t in _legal:
			if t.kind == "player" and int(t.p) == p:
				_choose_target(t)
				return
		_say("That player isn't a legal target.")


func _ability_text(id: String, i: int) -> String:
	var ab = g.abil_of(id).abilities[i]
	var cost = []
	if ab.cost.mana != "":
		cost.append(ab.cost.mana)
	if ab.cost.tap:
		cost.append("{T}")
	if ab.cost.life > 0:
		cost.append("pay %d life" % ab.cost.life)
	var effects = []
	for e in ab.effects:
		effects.append(String(e.op).replace("_", " "))
	return "%s: %s" % [", ".join(cost), ", ".join(effects)]


func _begin_cast(id: String) -> void:
	var ab = g.abil_of(id)
	var cost: String = g.card_of(id).cost
	var go = func(mode: int, x: int):
		_pending_move = {"t": "cast", "id": id, "targets": [], "mode": mode, "x": x}
		_specs = g.spell_target_specs(id, mode)
		_source_for_arrow = id
		_next_target()
	var after_mode = func(mode: int):
		if g.spell_target_specs(id, mode).any(func(sp): return sp.get("mv_x", false)):
			go.call(mode, -1)      # X is the target's mana value, filled in once it's chosen
			return
		if cost.contains("{X}"):
			var mx = g.max_x(ME, id)
			if mx == 0:
				_say("Not enough mana for X of at least 1.")
				return
			_ask_x(mx, func(xv): go.call(mode, xv))
		else:
			go.call(mode, 0)
	if not ab.modes.is_empty():
		var labels = []
		for k in ab.modes.size():
			labels.append(_mode_text(g.card_of(id).text, k))
		_choose_from("Choose one", labels, after_mode)
	else:
		after_mode.call(0)


static func _mode_text(text: String, k: int) -> String:
	var bullets = []
	for line in text.split("\n"):
		if line.strip_edges().begins_with("•"):
			bullets.append(line.strip_edges().trim_prefix("•").strip_edges())
	return bullets[k] if k < bullets.size() else "Mode %d" % (k + 1)


func _begin_activate(id: String, i: int) -> void:
	var ab = g.abil_of(id).abilities[i]
	var go = func(x: int):
		_pending_move = {"t": "activate", "id": id, "ab": i, "targets": [], "x": x}
		_specs = g.target_specs(ab.effects)
		_source_for_arrow = id
		_next_target()
	if String(ab.cost.mana).contains("{X}"):
		var mx = 0
		for xv in range(20, 0, -1):
			if g.can_pay(ME, ab.cost.mana, xv, id if ab.cost.tap else ""):
				mx = xv
				break
		_ask_x(max(1, mx), go)
	else:
		go.call(0)


func _next_target() -> void:
	if _specs.is_empty():
		_mode = ""
		var m = _pending_move
		if int(m.get("x", 0)) == -1:
			m.x = 0
			for t in m.targets:
				if t.kind == "obj":
					m.x = int(g.card_of(t.id).get("mv", 0))
		_pending_move = {}
		_source_for_arrow = ""
		_do(m, ME)
		return
	var src: String = _pending_move.id
	_legal = g.legal_targets(_specs[0], ME, src)
	if _legal.is_empty():
		_say("There's no legal target.")
		_cancel()
		return
	_mode = "target"
	_sync()


func _choose_target(t: Dictionary) -> void:
	if _mode == "answer_target":
		_mode = ""
		_source_for_arrow = ""
		_legal = []
		_do({"t": "answer", "target": t}, ME)
		return
	_pending_move.targets.append(t)
	_specs.pop_front()
	_next_target()


func _cancel() -> void:
	if _mode == "target":
		_mode = ""
		_pending_move = {}
		_specs = []
		_legal = []
		_source_for_arrow = ""
		_sync()
	elif _mode == "block" and _block_pick != "":
		_block_pick = ""
		_sync()


func _press_main() -> void:
	if g.s.over:
		_end_screen()
		return
	if g.actor() != ME:
		return
	if g.pending() == "mulligan":
		var nm = g.mulligans_taken(ME)
		if nm == 0:
			_do({"t": "keep", "bottom": []}, ME)
		elif _mode != "mull_bottom":
			_mode = "mull_bottom"
			_discard = {}
			_sync()
		elif _discard.size() == nm:
			var ids = _discard.keys()
			_mode = ""
			_discard = {}
			_do({"t": "keep", "bottom": ids}, ME)
		return
	match _mode:
		"target":
			_cancel()
			return
		"split":
			var sp = _split.duplicate()
			_mode = ""
			_split = {}
			_do({"t": "answer", "split": sp}, ME)
			return
		"attack":
			var ids = _attackers.keys()
			_mode = ""
			_attackers = {}
			_do({"t": "attack", "ids": ids, "bands": g.default_bands(ids)}, ME)
			if not ids.is_empty() and app.sfx:
				app.sfx.play("whoosh", 0.6)
			return
		"block":
			var b = _blocks.duplicate()
			_mode = ""
			_blocks = {}
			_block_pick = ""
			_do({"t": "block", "blocks": b}, ME)
			return
		"discard":
			var ids = _discard.keys()
			_mode = ""
			_discard = {}
			if g.pending() == "question":
				_do({"t": "answer", "ids": ids}, ME)
			else:
				_do({"t": "discard", "ids": ids}, ME)
			return
	if g.pending() == "question" and g.s.question.kind == "may":
		_do({"t": "answer", "yes": true}, ME)
		return
	if g.pending() == "question" and g.s.question.kind == "pay":
		_do({"t": "answer", "yes": true}, ME)
		return
	if g.pending() == "question" and g.s.question.kind == "pick":
		var ids = _picked.keys()
		_picked = {}
		_do({"t": "answer", "ids": ids}, ME)
		return
	if g.pending() == "priority":
		_do({"t": "pass"}, ME)


func _press_second() -> void:
	if g.pending() == "mulligan" and g.actor() == ME:
		if _mode == "mull_bottom":
			_mode = ""
			_discard = {}
			_sync()
		else:
			_do({"t": "mulligan"}, ME)
		return
	if _mode == "attack":
		for id in g.s.players[ME].battlefield:
			if g.can_attack(id) == "":
				_attackers[id] = true
		_sync()
	elif g.pending() == "question" and g.s.question.kind in ["may", "pay"]:
		_do({"t": "answer", "yes": false}, ME)
	elif g.pending() == "question" and g.s.question.kind == "pick":
		_picked = {}
		_do({"t": "answer", "ids": []}, ME)


func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed) or e.echo:
		return
	if e.keycode == KEY_SPACE or e.keycode == KEY_ENTER:
		if not _button.disabled:
			_press_main()
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_ESCAPE:
		if app.zoom_open():
			return
		if _mode == "target" or _block_pick != "":
			_cancel()
			get_viewport().set_input_as_handled()    # otherwise Esc goes on to open Options


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse = e.position
		if _mode == "target" or _mode == "answer_target" or _block_pick != "":
			_arrows.queue_redraw()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
		_cancel()


# ---------------------------------------------------------------- doing things
func _do(m: Dictionary, p: int) -> void:
	var before_stack = g.s.stack.size()
	var r: Dictionary = g.act(m)
	if not r.ok:
		if p == ME:
			_say(r.why)
		return
	if app.sfx:
		match String(m.t):
			"cast", "activate":
				app.sfx.play("flip", 0.7)
			"land":
				app.sfx.play("deal", 0.8)
	_sync()


func _say(text: String) -> void:
	if text == "":
		return
	_flash = text
	_flash_t = 2.6
	_update_hud()


var _banner_label: Label = null


# One message at a time in the middle of the table: a new one replaces any still fading.
func _banner(text: String) -> void:
	if is_instance_valid(_banner_label):
		_banner_label.queue_free()
	var l = Kit.label(text, 44, Kit.GOLD)
	_banner_label = l
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var back = StyleBoxFlat.new()       # a dark strip so the step bar and hint behind don't show through
	back.bg_color = Color(0.04, 0.03, 0.02, 0.82)
	back.set_corner_radius_all(14)
	l.add_theme_stylebox_override("normal", back)
	var vs = get_viewport_rect().size
	var w = min(vs.x - 80.0, 760.0)
	l.position = Vector2((vs.x - w) / 2.0, vs.y / 2.0 - 12)
	l.size = Vector2(w, 76)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(l)
	var tw = create_tween()
	tw.tween_interval(1.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


var _last_turn = 0


func _process(delta: float) -> void:
	if g == null:
		return
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_flash = ""
			_update_hud()
	if g.s.turn != _last_turn and not g.s.over:
		_last_turn = g.s.turn
		_banner("Your turn" if g.s.active == ME else "%s's turn" % names[OPP])
	if g.s.over:
		if not _over_shown:
			_over_shown = true
			_update_hud()
			_end_screen()
		return
	var who = g.actor()
	if who == OPP:
		_ai_wait += delta
		var pause = 0.35 if g.pending() == "priority" and g.s.stack.is_empty() else 0.7
		if _ai_wait >= pause:
			_ai_wait = 0.0
			# Options → Game → Opponent: Strong (looks ahead) or Casual (the simple player)
			var m = SmartAI.choose(g, OPP) if String(app.setting("opponent", "strong")) == "strong" else AI.choose(g, OPP)
			var r = g.act(m)
			if not r.ok:
				g.act({"t": "pass"} if g.pending() == "priority" else {"t": "concede"})
			elif app.sfx and String(m.t) in ["cast", "activate", "land"]:
				app.sfx.play("flip" if m.t != "land" else "deal", 0.6)
			elif app.sfx and String(m.t) == "attack" and not m.ids.is_empty():
				app.sfx.play("whoosh", 0.6)
			_sync()
	elif who == ME and _mode == "" and g.pending() == "priority" and _should_auto_pass():
		_auto_wait += delta
		if _auto_wait >= 0.18:
			_auto_wait = 0.0
			g.act({"t": "pass"})
			_sync()
	else:
		_auto_wait = 0.0


# Pass priority for you when there's nothing worth stopping for (Arena-style stops).
func _should_auto_pass() -> bool:
	if _full_control:
		return false
	var s: Dictionary = g.s
	if not s.stack.is_empty():
		var top = s.stack[-1]
		if int(top.p) == ME:
			return true                      # your own spell: let it resolve
		return not _can_respond()            # theirs: stop only if you can answer it
	var attacking = not s.combat.is_empty() and not s.combat.get("attackers", []).is_empty()
	if s.active == ME:
		if s.step == "main1":
			return false
		if s.step == "main2":
			return _playable_ids().is_empty()
		# your combat: stop once attackers are declared and again after blocks, when you have a trick or an
		# ability to use (Kjeldoran Guard, Giant Growth, a Lemure's flying)
		if attacking and (s.step == "attackers" or (s.step == "blockers" and s.combat.get("blocked", false))):
			return not _can_respond()
		return true
	# their turn, empty stack: stop when they've declared attackers (before you block), after blocks
	# (a Circle of Protection, a combat trick) and at their end step, only if you can do something
	if attacking and s.step == "attackers":
		return not _can_respond()
	if s.step == "blockers" and attacking and s.combat.get("blocked", false):
		return not _can_respond()
	if s.step == "end":
		return not _can_respond()
	return true


func _can_respond() -> bool:
	for id in g.s.players[ME].hand:
		if not g.is_land_card(g.cname(id)) and g.is_fast(id) and _castable(id):
			return true
	for id in g.s.players[ME].battlefield:
		if not _usable_abilities(id).is_empty():
			return true
	return false


# ---------------------------------------------------------------- arrows
func _center(id: String) -> Vector2:
	if _cards.has(id):
		var tc = _cards[id]
		return tc.position + tc.size * tc.scale / 2.0
	return Vector2.ZERO


func _player_center(p: int) -> Vector2:
	var b = _portraits[p].box
	return b.position + b.size / 2.0


func _draw_arrows() -> void:
	# blocks
	var blocks: Dictionary = g.s.combat.get("blocks", {}) if not g.s.combat.is_empty() else {}
	for b in blocks:
		_arrow(_center(b), _center(blocks[b]), Color(0.45, 0.8, 1.0, 0.9))
	for b in _blocks:
		_arrow(_center(b), _center(_blocks[b]), Color(0.45, 0.8, 1.0, 0.9))
	# targets of things on the stack
	for e in g.s.stack:
		for t in e.get("targets", []):
			var to = _player_center(int(t.p)) if t.kind == "player" else _center(t.id)
			if to != Vector2.ZERO:
				_arrow(_center(e.id) if _cards.has(e.id) else Vector2(get_viewport_rect().size.x - 300, 260), to, Color(1.0, 0.8, 0.3, 0.9))
	# choosing
	if (_mode == "target" or _mode == "answer_target") and _source_for_arrow != "":
		_arrow(_center(_source_for_arrow), _mouse, Color(1.0, 0.85, 0.3, 0.8))
	if _block_pick != "":
		_arrow(_center(_block_pick), _mouse, Color(0.45, 0.8, 1.0, 0.7))


func _arrow(a: Vector2, b: Vector2, c: Color) -> void:
	if a == Vector2.ZERO or b == Vector2.ZERO or a.distance_to(b) < 10:
		return
	var mid = (a + b) / 2.0 + (b - a).orthogonal().normalized() * min(80.0, a.distance_to(b) * 0.15)
	var pts = PackedVector2Array()
	for i in 21:
		var t = i / 20.0
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	_arrows.draw_polyline(pts, Color(0, 0, 0, 0.5), 9.0, true)
	_arrows.draw_polyline(pts, c, 5.0, true)
	var dir = (pts[20] - pts[18]).normalized()
	var head = PackedVector2Array([b, b - dir * 22 + dir.orthogonal() * 12, b - dir * 22 - dir.orthogonal() * 12])
	_arrows.draw_colored_polygon(head, c)


# ---------------------------------------------------------------- small dialogs
func _choose_from(title: String, labels: Array, done: Callable) -> void:
	var dlg = AcceptDialog.new()
	dlg.title = title
	dlg.ok_button_text = "Cancel"
	var v = Kit.vbox(6)
	for k in labels.size():
		var b = Kit.button(String(labels[k]), func(): dlg.queue_free(); done.call(k))
		b.custom_minimum_size.x = 420
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(b)
	dlg.add_child(v)
	add_child(dlg)
	dlg.popup_centered()


func _ask_x(mx: int, done: Callable) -> void:
	var dlg = ConfirmationDialog.new()
	dlg.title = "Choose X (up to %d)" % mx
	var sb = SpinBox.new()
	sb.min_value = 1
	sb.max_value = mx
	sb.value = mx
	dlg.add_child(sb)
	dlg.confirmed.connect(func(): done.call(int(sb.value)); dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


func _confirm(text: String, done: Callable) -> void:
	var dlg = ConfirmationDialog.new()
	dlg.dialog_text = text
	dlg.confirmed.connect(func(): done.call(); dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


func _show_zone(p: int, zone: String) -> void:
	var dlg = AcceptDialog.new()
	dlg.title = "%s's %s" % [names[p], zone]
	dlg.ok_button_text = "Close"
	var flow = HFlowContainer.new()
	flow.custom_minimum_size = Vector2(900, 0)
	for id in g.s.players[p][zone]:
		flow.add_child(app.card_view(g.cname(id), app.printing_for(g.cname(id)), Vector2(110, 154)))
	if g.s.players[p][zone].is_empty():
		flow.add_child(Kit.label("Empty.", 15, Kit.DIM))
	var sc = ScrollContainer.new()
	sc.custom_minimum_size = Vector2(920, 420)
	sc.add_child(flow)
	dlg.add_child(sc)
	add_child(dlg)
	dlg.popup_centered()


# ---------------------------------------------------------------- the end
func _end_screen() -> void:
	var won = g.s.winner == ME
	var vs = get_viewport_rect().size
	var shade = ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var v = Kit.vbox(14)
	v.position = Vector2(vs.x / 2.0 - 250, vs.y / 2.0 - 110)
	v.custom_minimum_size = Vector2(500, 0)
	var t = Kit.label("You win!" if won else ("Draw" if g.s.winner < 0 else "%s wins" % names[OPP]), 56, Kit.GOLD if won else Kit.TEXT)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var sub = Kit.label("Turn %d · %s" % [g.s.turn, String(g.s.log[-1]) if not g.s.log.is_empty() else ""], 16, Kit.DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	var b = Kit.button("Continue ▶", func(): _leave())
	b.custom_minimum_size = Vector2(220, 52)
	var row = Kit.hbox(10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(b)
	v.add_child(row)
	add_child(v)
	if app.sfx:
		app.sfx.play("crash" if won else "whoosh", 0.7)


func _leave() -> void:
	var r = {"winner": g.s.winner if g.s.over else -2, "turns": g.s.turn, "over": g.s.over}
	finished.emit(r)
	queue_free()


# ---------------------------------------------------------------- for screenshots and tests
# Plays the computer's moves for both sides until turn n (or the game ends), then shows the table.
func demo_advance(turns: int, want: String = "") -> void:
	var steps = 0
	while not g.s.over and g.s.turn < turns and steps < 3000:
		g.act(AI.choose(g, g.actor()))
		steps += 1
	# stop where the screenshot wants: in your main phase, or when you must block
	steps = 0
	while not g.s.over and steps < 400 and not (want == "" and g.s.active == ME and g.s.step == "main1" and g.pending() == "priority" and g.actor() == ME) and not (want == "block" and g.pending() == "block" and g.actor() == ME):
		g.act(AI.choose(g, g.actor()) if g.actor() == OPP or g.pending() != "priority" else {"t": "pass"})
		steps += 1
	_last_turn = g.s.turn
	_sync()
	for id in _cards:
		var tc = _cards[id]
		tc.position = tc.target_pos
		tc.scale = Vector2.ONE * tc.target_scale
		tc.rotation = tc.target_rot


# ---------------------------------------------------------------- choosing cards (sacrifice, search, return)
# A row of the cards on offer; click to choose, then the main button.
func _show_pick_box() -> void:
	_show_choose_box()
	_show_split_box()
	var want = _mode == "pick" and g.pending() == "question" and g.s.question.kind == "pick"
	if not want:
		if _pick_box != null:
			_pick_box.queue_free()
			_pick_box = null
		return
	var q: Dictionary = g.s.question
	if _pick_box != null and _pick_box.get_meta("ids", []) == q.ids:
		for v in _pick_box.get_meta("views", []):
			v.modulate = Color(1, 1, 1) if _picked.has(v.get_meta("id")) else Color(0.62, 0.62, 0.62)
		return
	if _pick_box != null:
		_pick_box.queue_free()
	_pick_box = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.04, 0.03, 0.93)
	sb.border_color = Kit.GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	_pick_box.add_theme_stylebox_override("panel", sb)
	var col = VBoxContainer.new()
	_pick_box.add_child(col)
	col.add_child(Kit.label(String(q.why) + "  ·  click to choose", 16, Kit.GOLD))
	var scroll = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(min(980, 126 * q.ids.size() + 10), 190)
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)
	var views = []
	for id in q.ids:
		var nm: String = g.cname(id)
		if g.obj(id).get("token", false):
			app.token_cards[nm] = g.card_of(id)
		var v = app.card_view(nm, app.printing_for(nm), Vector2(118, 165))
		v.set_meta("id", id)
		v.modulate = Color(0.62, 0.62, 0.62)
		v.clicked.connect(func(_v, _b):
			if _picked.has(id):
				_picked.erase(id)
			elif _picked.size() < int(g.s.question.n):
				_picked[id] = true
			elif int(g.s.question.n) == 1:
				_picked = {id: true}
			_sync())
		row.add_child(v)
		views.append(v)
	_pick_box.set_meta("ids", q.ids.duplicate())
	_pick_box.set_meta("views", views)
	_ui.add_child(_pick_box)
	var vs = get_viewport_rect().size
	_pick_box.reset_size()
	_pick_box.position = Vector2((vs.x - _pick_box.size.x) / 2.0, 250)


# A colour (or other named option) to choose: one button each.
func _show_choose_box() -> void:
	var want = g.pending() == "question" and g.s.question.kind == "choose" and g.actor() == ME and not g.s.over
	if not want:
		if _choose_box != null:
			_choose_box.queue_free()
			_choose_box = null
		return
	if _choose_box != null:
		return
	var q: Dictionary = g.s.question
	_choose_box = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.04, 0.03, 0.93)
	sb.border_color = Kit.GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(14)
	_choose_box.add_theme_stylebox_override("panel", sb)
	var col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_choose_box.add_child(col)
	col.add_child(Kit.label(String(q.why), 16, Kit.GOLD))
	var row = HFlowContainer.new() if q.options.size() > 6 else HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	if q.options.size() > 6:
		row.custom_minimum_size = Vector2(900, 0)
		row.add_theme_constant_override("h_separation", 8)
		row.add_theme_constant_override("v_separation", 8)
	col.add_child(row)
	var tint = {"W": Color(0.93, 0.9, 0.78), "U": Color(0.35, 0.55, 0.85), "B": Color(0.78, 0.72, 0.82), "R": Color(0.85, 0.35, 0.25), "G": Color(0.35, 0.65, 0.35)}
	for opt in q.options:
		var o = String(opt)
		var label = Game.COLOR_NAME.get(o, o).capitalize() if q.get("set", "") != "consult" else o
		if o.contains(">"):
			label = o.replace(">", " → ")
		var b = Kit.button(label, func(): _do({"t": "answer", "choice": o}, ME))
		b.custom_minimum_size = Vector2(110, 44)
		if tint.has(o):
			b.add_theme_color_override("font_color", tint[o])
		row.add_child(b)
	_ui.add_child(_choose_box)
	var vs = get_viewport_rect().size
	_choose_box.reset_size()
	_choose_box.position = Vector2((vs.x - _choose_box.size.x) / 2.0, 280)



# Banding: divide a creature's combat damage among several creatures with − and + buttons.
func _show_split_box() -> void:
	var want = _mode == "split" and g.pending() == "question" and g.s.question.kind == "split" and g.actor() == ME and not g.s.over
	if not want:
		if _split_box != null:
			_split_box.queue_free()
			_split_box = null
		return
	var q: Dictionary = g.s.question
	if _split_box != null:
		for lab in _split_box.get_meta("labels", []):
			lab.text = str(int(_split.get(lab.get_meta("id"), 0)))
		return
	_split_box = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.04, 0.03, 0.93)
	sb.border_color = Kit.GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(14)
	_split_box.add_theme_stylebox_override("panel", sb)
	var col = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_split_box.add_child(col)
	col.add_child(Kit.label(String(q.why), 16, Kit.GOLD))
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	var labels = []
	for id in q.ids:
		var cell = VBoxContainer.new()
		cell.add_theme_constant_override("separation", 4)
		var nm: String = g.cname(id)
		var v = app.card_view(nm, app.printing_for(nm), Vector2(110, 154))
		cell.add_child(v)
		cell.add_child(Kit.label("%d/%d, %d damage already" % [g.power(id), g.toughness(id), int(g.obj(id).dmg)], 12, Kit.DIM))
		var line = HBoxContainer.new()
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		var lab = Kit.label(str(int(_split.get(id, 0))), 22, Kit.GOLD)
		lab.set_meta("id", id)
		lab.custom_minimum_size = Vector2(36, 0)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var minus = Kit.button("−", func():
			_split[id] = max(0, int(_split.get(id, 0)) - 1)
			_sync())
		var plus = Kit.button("+", func():
			var placed = 0
			for k in _split:
				placed += int(_split[k])
			if placed < int(g.s.question.n):
				_split[id] = int(_split.get(id, 0)) + 1
			_sync())
		line.add_child(minus)
		line.add_child(lab)
		line.add_child(plus)
		cell.add_child(line)
		row.add_child(cell)
		labels.append(lab)
	_split_box.set_meta("labels", labels)
	_ui.add_child(_split_box)
	var vs = get_viewport_rect().size
	_split_box.reset_size()
	_split_box.position = Vector2((vs.x - _split_box.size.x) / 2.0, max(70.0, vs.y / 2.0 - 70.0 - _split_box.size.y))
