# Z on a card you're pointing at: the card large, next to where it sits, with a reading panel on
# the side that has room. The panel scrolls (mouse wheel) when there's more than fits:
#   the card: cost and text with real mana symbols, P/T, flavour text, keywords explained
#   pulling it: rarity, print-sheet copies, odds per pack
#   value: today's market price in Canadian dollars
#   from the records: first printing, reprints, art versions, Reserved List, banned/restricted
#   official rulings, cards that mention it
# Only facts present in the data are shown; nothing is made up.
# Z again, Esc or a click outside the panel closes it.
extends Control

const Kit = preload("res://ui/kit.gd")
const CardView = preload("res://ui/card_view.gd")
const Deck = preload("res://sealed/deck.gd")

const GLOSSARY := {
	"flying": "Can be blocked only by creatures with flying (or reach).",
	"first strike": "Deals combat damage before creatures without first strike.",
	"double strike": "Deals both first-strike and regular combat damage.",
	"trample": "Damage beyond what's needed to kill its blockers goes to the player.",
	"vigilance": "Attacking doesn't cause it to tap.",
	"haste": "Can attack and use {T} abilities the turn it comes under your control.",
	"reach": "Can block creatures with flying.",
	"defender": "Can't attack.",
	"menace": "Can't be blocked except by two or more creatures.",
	"fear": "Can't be blocked except by artifact and/or black creatures.",
	"lifelink": "Damage it deals also makes its controller gain that much life.",
	"deathtouch": "Any amount of damage it deals to a creature is enough to destroy it.",
	"hexproof": "Can't be the target of spells or abilities your opponents control.",
	"indestructible": "Damage and effects that say \"destroy\" don't destroy it.",
	"flash": "You may cast it any time you could cast an instant.",
	"banding": "Any creatures with banding, plus up to one without, can attack as a band; you divide combat damage dealt to the band.",
	"flanking": "Whenever a creature without flanking blocks this, the blocker gets -1/-1 until end of turn.",
	"rampage": "Whenever this becomes blocked, it gets +N/+N for each creature blocking it beyond the first.",
	"protection": "Can't be blocked, targeted, dealt damage or enchanted by anything with that quality.",
	"landwalk": "Can't be blocked as long as the defending player controls a land of that type.",
	"cumulative upkeep": "At the start of your upkeep, add an age counter, then pay the cost once per counter or sacrifice it.",
	"phasing": "Phases in or out before you untap; while phased out it's treated as though it doesn't exist.",
	"regenerate": "The next time it would be destroyed this turn, instead tap it, remove it from combat and heal it.",
	"echo": "At the start of your next upkeep after it arrives, pay its echo cost or sacrifice it.",
	"shroud": "Can't be the target of spells or abilities.",
	"ante": "An ante card: remove it from your deck if you're not playing for ante.",
	"snow": "A supertype (Snow-Covered lands, snow creatures). Snow-Covered lands are still basic lands of their type, so they count for islandwalk, Kird Ape and so on; cards that care about \"snow\" only count snow ones.",
}
# Old rules words that appear in the wording printed on early cards
const OLD_TERMS := {
	"interrupt": ["\\binterrupts?\\b", "An old card type and speed: faster than an instant, played in response to a spell. Today interrupts are instants; \"play this ability as an interrupt\" on a mana ability means it can be used at any time, even while paying for something."],
	"mana source": ["\\bmana sources?\\b", "An old card type for spells and abilities that add mana (Dark Ritual, Mana Vault). Today they're instants or mana abilities."],
	"summon": ["^summon\\b", "\"Summon Wall\", \"Summon Elf\" … is how old cards wrote the type line: it's a creature of that kind."],
	"bury": ["\\bbury\\b|\\bburied\\b", "Old word: put it into its owner's graveyard; it can't be regenerated. Today's cards say \"destroy … it can't be regenerated\" or \"sacrifice\"."],
	"remove from the game": ["\\bremove[ds]? .{0,60}\\bfrom the game\\b", "Old wording for exile."],
	"mana pool": ["\\bmana pool\\b", "Where mana waits until it's spent. It empties at the end of each step (older rules: each phase, and unused mana burned you for 1 life per mana)."],
	"fast effect": ["\\bfast effects?\\b", "Old term for anything played at instant speed: instants, interrupts and most abilities."],
	"mana burn": ["\\bmana burn\\b", "Old rule: unused mana in your pool at the end of a phase made you lose that much life. Removed in 2010."],
}
const PATTERN := {
	"landwalk": "\\b(plains|island|swamp|mountain|forest|desert|snow \\w+|legendary land|nonbasic land)walk\\b",
	"protection": "\\bprotection from\\b",
	"regenerate": "\\bregenerat",
	"rampage": "\\brampage \\d",
	"cumulative upkeep": "\\bcumulative upkeep\\b",
	"ante": "\\bante\\b",
	"snow": "\\bsnow\\b",
}

var app
var _card: Control
var _panel: PanelContainer
var _text: RichTextLabel
var _from = Rect2()
var _to_pos = Vector2.ZERO
var _t = 0.0
var _name = ""
var _pr = {}
var _price = null        # null = looking up; Dictionary when known
var _printed = null      # {t, y} as printed on this card; null while fetching


func open(application, name: String, pr: Dictionary, anchor: Rect2) -> void:
	app = application
	_name = name
	_pr = pr
	if not pr.is_empty():
		_printed = app.printed.lookup(String(pr.set), String(pr.number))
		if _printed == null:
			app.printed.set_ready.connect(_on_printed)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var vs = get_viewport_rect().size
	var h = vs.y * 0.86
	var w = round(h * 63.0 / 88.0)
	var pw = min(470.0, vs.x - w - 60.0)
	var on_left = anchor.get_center().x < vs.x / 2.0
	var x: float
	if on_left:
		x = clampf(anchor.get_center().x - w / 2.0, 20.0, vs.x - w - pw - 40.0)
	else:
		x = clampf(anchor.get_center().x - w / 2.0, pw + 40.0, vs.x - w - 20.0)
	var y = (vs.y - h) / 2.0
	_card = CardView.new()
	_card.setup(app.db.get(name, {"name": name}), pr, app.images, Vector2(w, h))
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)
	_to_pos = Vector2(x, y)
	_from = anchor
	_panel = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.065, 0.06, 0.97)
	sb.border_color = Kit.GOLD.darkened(0.35)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 18
	sb.content_margin_right = 10
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 14
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.custom_minimum_size = Vector2(pw, h)
	_panel.size = Vector2(pw, h)
	_panel.position = Vector2(x + w + 20 if on_left else x - pw - 20, y)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP     # wheel scrolls the panel; clicks here don't close
	add_child(_panel)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = true
	_text.scroll_active = true
	_text.scroll_following = false
	_text.selection_enabled = true
	_text.custom_minimum_size = Vector2(pw - 28, h - 28)
	_text.add_theme_color_override("default_color", Kit.TEXT)
	for k in ["normal_font_size", "italics_font_size", "bold_font_size", "bold_italics_font_size"]:
		_text.add_theme_font_size_override(k, 16)
	_text.meta_clicked.connect(func(meta): OS.shell_open(str(meta)))
	_panel.add_child(_text)
	_render()
	_panel.modulate.a = 0.0
	_animate(0.0)
	if app.sfx:
		app.sfx.play("flip", 0.35)
	if not pr.is_empty() and app.prices:
		# A method, not a lambda: if the panel closes before the price arrives, Godot 4.3 can
		# tell a freed method's object but not a freed lambda's, so prices.gd skips the call.
		app.prices.lookup(pr.set, pr.number, _on_price)


func _on_price(info: Dictionary) -> void:
	_price = info
	var sc = _text.get_v_scroll_bar().value
	_render()
	_text.get_v_scroll_bar().value = sc


func _process(delta: float) -> void:
	if _t < 1.0:
		_t = min(1.0, _t + delta / 0.16)
		_animate(_t)


func _animate(k: float) -> void:
	var e = k * k * (3.0 - 2.0 * k)
	var target = Rect2(_to_pos, _card.size)
	var r = Rect2(_from.position.lerp(target.position, e), _from.size.lerp(target.size, e))
	_card.position = r.position
	_card.scale = r.size / _card.size
	_panel.modulate.a = clampf((k - 0.4) / 0.6, 0.0, 1.0)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		app.close_zoom()
		accept_event()


# ---------------------------------------------------------------- the reading panel
# for comparing wordings: lower case, the card's name and "this creature" treated alike, no reminder text
func _plain(s: String) -> String:
	var t = RegEx.create_from_string("\\([^)]*\\)").sub(s, "", true)
	t = t.replace(_name, "~").to_lower()
	t = RegEx.create_from_string("\\bthis (creature|artifact|enchantment|land|permanent|spell|card)\\b").sub(t, "~", true)
	return RegEx.create_from_string("[^a-z0-9{}~]+").sub(t, " ", true).strip_edges()


func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _h(title: String) -> void:
	_text.append_text("\n[color=#%s][b]%s[/b][/color]\n" % [Kit.GOLD.to_html(false), title])


func _line(bb: String) -> void:
	app.symbols.append(_text, bb + "\n", 17)


func _on_printed(code: String) -> void:
	if _pr.is_empty() or code != String(_pr.set).to_lower():
		return
	_printed = app.printed.lookup(String(_pr.set), String(_pr.number))
	if _printed != null:
		_render()


func _render() -> void:
	_text.clear()
	var c: Dictionary = app.db.get(_name, {})
	var ex: Dictionary = app.card_extra(_name)
	var dim = Kit.DIM.to_html(false)
	# ---- the card
	_text.append_text("[font_size=26][color=#%s]%s[/color][/font_size]  " % [Kit.GOLD.to_html(false), _esc(_name)])
	app.symbols.append(_text, String(c.get("cost", "")), 22)
	# the wording printed on this card (it matches the picture); today's Oracle wording below it
	var oracle = String(c.get("text", ""))
	var otype = String(c.get("type", ""))
	var p_text = ""
	var p_type = ""
	if _printed is Dictionary:
		# MTGJSON writes the old-style tap symbol as "ocT"
		p_text = RegEx.create_from_string("(?<![A-Za-z])ocT(?![a-z])").sub(String(_printed.get("t", "")), "{T}", true)
		p_type = String(_printed.get("y", ""))
	var tx = p_text if p_text != "" else oracle
	var ty = p_type if p_type != "" else otype
	_text.append_text("\n[color=#%s]%s[/color]\n\n" % [dim, _esc(ty)])
	if tx != "":
		_line(_esc(tx))
	if _printed == null and not _pr.is_empty():
		_text.append_text("[color=#%s][font_size=13](Getting the wording printed on this card… shown here is today's Oracle wording.)[/font_size][/color]\n" % dim)
	if String(c.get("power", "")) != "":
		_text.append_text("\n[b]%s/%s[/b]\n" % [c.power, c.toughness])
	var fl = String(_pr.get("flavor", ""))
	if fl != "":
		_text.append_text("\n[i][color=#cfc6b3]%s[/color][/i]\n" % _esc(fl))
	# ---- today's wording, when it differs from what's printed
	var differs = (p_text != "" and _plain(p_text) != _plain(oracle)) or (p_type != "" and _plain(p_type) != _plain(otype))
	if differs:
		_h("Today's wording (Oracle)")
		_text.append_text("[color=#%s]%s[/color]\n" % [dim, _esc(otype)])
		if oracle != "":
			_text.push_color(Color("b8b0a0"))
			_line(_esc(oracle))
			_text.pop()
	# ---- keywords and old rules words on this card, explained (whole words only)
	var low = tx.to_lower()
	var notes = []
	var seen = {}
	for k in GLOSSARY:
		var pat = PATTERN.get(k, "\\b" + k + "\\b")
		if RegEx.create_from_string(pat).search(low) != null:
			notes.append("[b]%s[/b] — %s" % [k.capitalize(), _esc(GLOSSARY[k])])
			seen[k] = true
	for k in OLD_TERMS:
		var where = ty.to_lower() if k == "summon" else low
		if RegEx.create_from_string(OLD_TERMS[k][0]).search(where) != null:
			notes.append("[b]%s[/b]%s — %s" % [k.capitalize(), "" if k == "mana pool" else " (old wording)", _esc(OLD_TERMS[k][1])])
	if not notes.is_empty():
		_h("Keywords" if differs == false else "Keywords on the card")
		for n in notes:
			_line(n)
	# keywords today's rules give it that the printed card doesn't spell out (walls → defender …)
	if differs:
		var extra = []
		var olow = oracle.to_lower()
		for k in GLOSSARY:
			if seen.has(k):
				continue
			var pat = PATTERN.get(k, "\\b" + k + "\\b")
			if RegEx.create_from_string(pat).search(olow) != null:
				extra.append("[b]%s[/b] — %s" % [k.capitalize(), _esc(GLOSSARY[k])])
		if not extra.is_empty():
			_h("Keywords in today's wording")
			for n in extra:
				_line(n)
	# ---- pulling it from a pack
	if not _pr.is_empty():
		var si: Dictionary = app.packs.set_info(_pr.set)
		_h("Pulling it from a pack")
		_line("%s · %s (%s) · #%s" % [String(_pr.rarity).capitalize(), si.name, String(si.released).left(4), _pr.number])
		var ps = String(_pr.get("ps", ""))
		if ps != "":
			var parts = []
			for code in ps.split(" "):
				var sheet = {"C": "common", "U": "uncommon", "R": "rare"}.get(code.left(1), code.left(1))
				var n = int(code.substr(1)) if code.substr(1).is_valid_int() else 1
				parts.append("%s on the %s sheet" % ["once" if n == 1 else ("twice" if n == 2 else "%d times" % n), sheet])
			_line("Printed %s (sheet code %s)." % [" and ".join(parts), ps])
		for o in _odds():
			_line(o)
		var have: int = app.collection.copies_of(_name)
		_line("You own %d." % have if have > 0 else "Not in your collection yet.")
	# ---- value
	_h("Value (Canadian dollars)")
	if _pr.is_empty():
		_line("[color=#%s]No printing to look up.[/color]" % dim)
	elif _price == null:
		_line("[color=#%s]Looking up today's price…[/color]" % dim)
	elif not _price.get("ok", false):
		_line("[color=#%s]Price not available right now (%s).[/color]" % [dim, _price.get("why", "no market price listed")])
	else:
		var any = false
		if _price.has("cad"):
			_line("[font_size=22][b]≈ CA$%.2f[/b][/font_size]  near-mint, this printing" % _price.cad)
			any = true
		if _price.has("cad_foil"):
			_line("≈ CA$%.2f foil" % _price.cad_foil)
			any = true
		if not any:
			_line("No current market price is listed for this printing.")
		else:
			_line("[color=#%s]US$%s TCGplayer market price via Scryfall, at %.4f CAD per USD (Bank of Canada, %s). Updated daily.[/color]" % [dim, _price.get("usd", "—") if _price.get("usd") != null else "—", _price.rate, _price.rate_date])
		if String(_price.get("url", "")) != "":
			_text.append_text("[url=%s]See it on Scryfall ↗[/url]\n" % _price.url)
	# ---- from the records
	var facts = _facts(ex)
	if not facts.is_empty():
		_h("From the records")
		for f in facts:
			_line("• " + f)
	# ---- rulings
	var rulings: Array = ex.get("rulings", [])
	if not rulings.is_empty():
		_h("Official rulings")
		for r in rulings:
			_line("[color=#%s]%s[/color]  %s" % [dim, r[0], _esc(r[1])])
	var rel: Array = ex.get("related", [])
	if not rel.is_empty():
		_h("Cards that mention it")
		_line(_esc(", ".join(rel)))
	_text.append_text("\n\n[color=#%s]Scroll for more · Z, Esc or click outside to close[/color]" % dim)


# Odds of this card in one booster of its set, from the print sheets.
func _odds() -> Array:
	var out = []
	var si: Dictionary = app.packs.set_info(_pr.set)
	var key = "%s:%s" % [_pr.set, _pr.number]
	for pk in si.packs:
		var ev: Dictionary = app.packs.expected_per_pack(pk)
		var e = float(ev.get(key, 0.0))
		var ef = float(ev.get(key + "#f", 0.0)) + float(ev.get(key + "#e", 0.0))
		if e <= 0.0 and ef <= 0.0:
			continue
		var any = 0.0
		for k in ev:
			if app.packs.card_name(k) == _name:
				any += ev[k]
		var what = app.packs.pack_def(pk).name
		var unit = " decks" if pk.ends_with("starter") else " packs"
		var s = "%s: " % what
		if e > 0.0:
			s += "about %s for this printing" % (Kit.one_in(e) + unit)
		if ef > 0.0:
			s += ("; " if e > 0.0 else "") + "about %s for a foil one" % (Kit.one_in(ef) + unit)
		if any > e * 1.01:
			s += ", %s for any version" % Kit.one_in(any)
		var box = 36
		for p in app.packs.products(_pr.set):
			if p.kind == "Booster box":
				for cc in p.contents:
					if cc.has("product"):
						pass
					elif cc.has("pack") and cc.pack == pk:
						box = int(cc.n)
		if not pk.ends_with("starter") and e > 0.0:
			s += ". In a box of %d: %.1f expected" % [box, e * box] if e * box >= 0.95 else ". In a box of %d: %s chance of at least one" % [box, Kit.pct(1.0 - pow(1.0 - min(e, 1.0), box))]
		out.append(s + ".")
	return out


# Background facts, only when the data has them.
func _facts(ex: Dictionary) -> Array:
	var out = []
	var prints: Array = ex.get("printings", [])
	if not prints.is_empty():
		var first: Dictionary = prints[0]
		out.append("First printed in %s (%s)." % [first.name, String(first.date).left(4)])
		var sets = []
		for p in prints:
			if not p.name in sets:
				sets.append(p.name)
		var total_prints = int(ex.get("printing_count", prints.size()))
		if total_prints > prints.size() and ex.has("last_printing"):
			out.append("Printed %d times in all; most recently in %s (%s)." % [total_prints, ex.last_printing.name, String(ex.last_printing.date).left(4)])
		if sets.size() > 1:
			var shown = sets.slice(0, 12)
			out.append("Printed in %s%d sets: %s%s." % ["at least " if total_prints > prints.size() else "", sets.size(), ", ".join(shown), "…" if sets.size() > 12 else ""])
		else:
			out.append("Only ever printed in %s." % sets[0])
		var by_set = {}
		var artists = {}
		for p in prints:
			by_set[p.name] = int(by_set.get(p.name, 0)) + 1
			if String(p.a) != "":
				artists[p.a] = true
		for s in by_set:
			if by_set[s] > 1 and s == app.packs.set_info(_pr.get("set", "ice")).name:
				out.append("%s has %d versions of it in %s." % [_name, by_set[s], s])
		if artists.size() > 1:
			var al = artists.keys()
			out.append("Illustrated by %d different artists over the years: %s." % [al.size(), ", ".join(al.slice(0, 6)) + ("…" if al.size() > 6 else "")])
		elif artists.size() == 1:
			out.append("Illustrated by %s." % artists.keys()[0])
	if ex.get("reserved", false):
		out.append("On the Reserved List: Wizards of the Coast has promised never to reprint it in a regular set, which helps keep its value.")
	for b in ex.get("bans", []):
		out.append("%s in %s%s." % [String(b[1]).capitalize(), b[0], (" since %s" % b[2]) if String(b[2]) != "" else ""])
	if RegEx.create_from_string("\\bante\\b").search(String(app.db.get(_name, {}).get("text", "")).to_lower()):
		out.append("An ante card: banned in every sanctioned format since ante play was dropped.")
	return out
