# Hand-written readings of Oracle lines too particular for the general parser rules (the way Forge
# scripts its cards). Keys are lines exactly as normalize() leaves them (lower case, the card's own
# name as "self"). lookup() returns a fragment to merge into the parse, or null:
#   {"spell": [...], "abilities": [...], "statics": [...], "set": {key: value}, "mode": [...]}
extends RefCounted


static func _f(types: Array, extra: Dictionary = {}) -> Dictionary:
	var f = {"types": types, "colors": [], "not_colors": [], "not_types": []}
	f.merge(extra, true)
	return f


static func _tgt(types: Array, extra: Dictionary = {}) -> Dictionary:
	return {"kind": "object", "target": true, "filter": _f(types, extra)}


static func _act(mana: String, effects: Array, more: Dictionary = {}) -> Dictionary:
	var ab = {"kind": "activated", "cost": {"life": 0, "mana": mana, "sac_self": false, "tap": false},
		"effects": effects, "limit": 0, "mana": false, "sorcery": false}
	for k in more:
		if k in ["tap", "life", "sac"]:
			ab.cost[k] = more[k]
		else:
			ab[k] = more[k]
	return ab


static func _trig(event: String, effects: Array, optional: bool = false, more: Dictionary = {}) -> Dictionary:
	var ab = {"kind": "triggered", "event": event, "effects": effects, "optional": optional}
	ab.merge(more, true)
	return ab


static func _any() -> Dictionary:
	return {"kind": "any", "target": true}


static func _you() -> Dictionary:
	return {"ref": "you"}


static func lookup(line: String):
	var l = line.strip_edges()
	match l:
		# ---------------------------------------------------------------- Kjeldoran Protectors
		"{t}: target creature gets +1/+1 until end of turn. when that creature leaves the battlefield this turn, sacrifice self. activate only during combat and only if defending player controls no snow lands.":
			return {"abilities": [_act("", [{"op": "pump", "p": 1, "t": 1, "kw": [], "what": _tgt(["creature"])}, {"op": "link_sac"}],
				{"tap": true, "needs": ["combat", "def_no_snow"]})]}
		"{t}: target creature gets +2/+2 until end of turn. when that creature leaves the battlefield this turn, sacrifice self. activate only during combat.":
			return {"abilities": [_act("", [{"op": "pump", "p": 2, "t": 2, "kw": [], "what": _tgt(["creature"])}, {"op": "link_sac"}],
				{"tap": true, "needs": ["combat"]})]}
		"exile target creature. its controller gains life equal to its power.":
			return {"spell": [{"op": "plow", "what": _tgt(["creature"])}]}
		"prevent the next 3 damage that would be dealt to target creature this turn. at the beginning of the next end step, put a +0/+1 counter on that creature for each 1 damage prevented this way.":
			return {"spell": [{"op": "boon", "amount": 3, "what": _tgt(["creature"])}]}
		# ---------------------------------------------------------------- Snow Control
		"{t}: change the text of target white enchantment you control that doesn't have cumulative upkeep by replacing all instances of one color word with another.  that enchantment gains \"cumulative upkeep {1}.\"", \
		"{t}: change the text of target white enchantment you control that doesn't have cumulative upkeep by replacing all instances of one color word with another. that enchantment gains \"cumulative upkeep {1}.\"":
			return {"abilities": [_act("", [{"op": "recolor_text", "what": _tgt(["enchantment"], {"colors": ["W"], "controller": "you", "no_cu": true})}], {"tap": true})]}
		"draw three cards, then put two cards from your hand on top of your library in any order.":
			return {"spell": [{"op": "draw", "amount": 3, "who": _you()}, {"op": "hand_to_top", "n": 2}]}
		"whenever an opponent casts a noncreature spell, you may draw a card unless that player pays {4}.":
			return {"abilities": [_trig("cast", [{"op": "unless", "payer": {"ref": "that_player"}, "cost": {"mana": "{4}", "life": 0},
				"else": [{"op": "draw", "amount": 1, "who": _you()}]}], true, {"caster": "opp", "spell_type": "noncreature"})]}
		"• counter target spell if it's red.":
			return {"mode": [{"op": "counter", "what": {"kind": "spell", "color": "R", "spell_type": "", "target": true}}]}
		"• destroy target permanent if it's red.":
			return {"mode": [{"op": "destroy", "what": _tgt(["permanent"], {"colors": ["R"]})}]}
		"• counter target spell if it's blue.":
			return {"mode": [{"op": "counter", "what": {"kind": "spell", "color": "U", "spell_type": "", "target": true}}]}
		"• destroy target permanent if it's blue.":
			return {"mode": [{"op": "destroy", "what": _tgt(["permanent"], {"colors": ["U"]})}]}
		"look at the top three cards of target player's library, then put them back in any order. you may have that player shuffle.":
			return {"spell": [{"op": "arrange_top", "n": 3, "who": {"kind": "player", "target": true}}]}
		"you control enchanted creature.":
			return {"statics": [{"kind": "control_enchanted"}]}
		"return target creature and all white auras you own attached to it to their owners' hands.":
			return {"spell": [{"op": "bounce", "with_auras": "W", "what": _tgt(["creature"])}]}
		"counter target spell unless its controller pays {x}. if that player doesn't, they tap all lands with mana abilities they control and lose all unspent mana.":
			return {"spell": [{"op": "counter_unless", "cost": {"life": 0, "mana": "{X}"}, "x_cost": true, "tap_lands": true,
				"what": {"kind": "spell", "spell_type": "", "target": true}}]}
		"look at target player's hand.":
			return {"spell": [{"op": "look_hand", "who": {"kind": "player", "target": true}}]}
		# ---------------------------------------------------------------- Necro Knights
		"{b}: return self from your graveyard to the battlefield. activate only during your upkeep and only if three or more creature cards are above self.":
			return {"abilities": [_act("{B}", [{"op": "return_self"}], {"zone": "graveyard", "needs": ["your_upkeep", "above3"]})]}
		"when self enters, sacrifice a creature.":
			return {"abilities": [_trig("enters", [{"op": "sac_pick", "who": _you(), "filter": _f(["creature"]), "n": 1}])]}
		"skip your draw step.":
			return {"statics": [{"kind": "skip_draw"}]}
		"whenever you discard a card, exile that card from your graveyard.":
			return {"statics": [{"kind": "discard_exile"}]}
		"pay 1 life: exile the top card of your library face down. put that card into your hand at the beginning of your next end step.":
			return {"abilities": [_act("", [{"op": "necro"}], {"life": 1})]}
		"choose a card name. exile the top six cards of your library, then reveal cards from the top of your library until you reveal a card with the chosen name. put that card into your hand and exile all other cards revealed this way.":
			return {"spell": [{"op": "consult"}]}
		"enchant creature card in a graveyard":
			return {"set": {"reanimate": true}, "statics": [{"kind": "control_enchanted"}, {"kind": "bound"}]}
		"when self enters, if it's on the battlefield, it loses \"enchant creature card in a graveyard\" and gains \"enchant creature put onto the battlefield with self.\" put enchanted creature card onto the battlefield tapped under your control and attach self to it. when self leaves the battlefield, that creature's controller sacrifices it.":
			return {}
		"enchanted creature gets +1/+1 and doesn't untap during its controller's untap step.":
			return {"statics": [{"kind": "aura_pump", "p": 1, "t": 1, "kw": []}, {"kind": "aura_no_untap"}]}
		"at the beginning of the upkeep of enchanted creature's controller, that player may pay {1}{b}. if the player does, untap that creature.":
			return {"abilities": [_trig("enchanted_upkeep", [{"op": "may_pay", "cost": {"life": 0, "mana": "{1}{B}"},
				"then": [{"op": "untap", "what": {"ref": "enchanted"}}]}])]}
		"spend only black and/or red mana on x.":
			return {"set": {"x_colors": ["B", "R"]}}
		"self deals x damage to any target. you gain life equal to the damage dealt, but not more than the amount of {b} spent on x, the player's life total before the damage was dealt, the planeswalker's loyalty before the damage was dealt, or the creature's toughness.":
			return {"spell": [{"op": "damage", "amount": "X", "to": _any(), "drain": true}]}
		"destroy target land. if that land was a snow land, self deals 1 damage to that land's controller.":
			return {"spell": [{"op": "destroy", "what": _tgt(["land"])}, {"op": "damage", "amount": 1, "to": {"ref": "target_controller"}, "if_target_snow": true}]}
		"each player loses a third of their life, then discards a third of the cards in their hand, then sacrifices a third of the creatures they control of their choice, then sacrifices a third of the lands they control of their choice. round up each time.":
			var opp = {"ref": "each_opponent"}
			return {"spell": [{"op": "pox_life"},
				{"op": "discard", "who": _you(), "amount": 0, "third": true}, {"op": "discard", "who": opp, "amount": 0, "third": true},
				{"op": "sac_pick", "who": _you(), "filter": _f(["creature"]), "third": true}, {"op": "sac_pick", "who": opp, "filter": _f(["creature"]), "third": true},
				{"op": "sac_pick", "who": _you(), "filter": _f(["land"]), "third": true}, {"op": "sac_pick", "who": opp, "filter": _f(["land"]), "third": true}]}
		# ---------------------------------------------------------------- Incinerate Burn
		"{1}{r}: self gets +2/+0 and gains flying. its controller sacrifices it at the beginning of the next end step. activate only once and only if you control a snow mountain.":
			return {"abilities": [_act("{1}{R}", [{"op": "pump", "p": 2, "t": 0, "kw": ["flying"], "what": {"ref": "self"}},
				{"op": "delayed", "when": "next_end", "effects": [{"op": "sacrifice_self"}]}], {"once": true, "needs": ["snow_mountain"]})]}
		"whenever self attacks, other attacking creatures get +1/+1 until end of turn for each attacking creature other than self.":
			return {"abilities": [_trig("attacks", [{"op": "marton", "mode": "attacking"}])]}
		"whenever self blocks, other blocking creatures get +1/+1 until end of turn for each blocking creature other than self.":
			return {"abilities": [_trig("blocks", [{"op": "marton", "mode": "blocking"}])]}
		"{t}: self deals damage equal to its power to target creature. that creature deals damage equal to its power to self.":
			return {"abilities": [_act("", [{"op": "fight1", "what": _tgt(["creature"])}], {"tap": true})]}
		"{t}, sacrifice a forest: add three mana in any combination of {r} and/or {g}.":
			return {"abilities": [_act("", [{"op": "add_mana", "options": [["R", "R", "R"], ["R", "R", "G"], ["R", "G", "G"], ["G", "G", "G"]]}],
				{"tap": true, "sac": {"filter": _f(["land"], {"subtype": "forest"}), "n": 1}, "mana": true})]}
		"self deals 3 damage to any target. a creature dealt damage this way can't be regenerated this turn.":
			return {"spell": [{"op": "damage", "amount": 3, "to": _any(), "no_regen": true}]}
		"self deals x damage to any target. if self would deal damage to a creature, that damage can't be prevented or dealt instead to another permanent or player.":
			return {"spell": [{"op": "damage", "amount": "X", "to": _any(), "no_prevent": true}]}
		"destroy all artifacts, creatures, and lands. they can't be regenerated.":
			return {"spell": [{"op": "destroy", "no_regen": true, "what": {"ref": "each", "filter": _f(["artifact", "creature", "land"])}}]}
		# ---------------------------------------------------------------- Fyndhorn Ramp
		"whenever self blocks a creature with flying, self gets +0/+2 until end of turn.":
			return {"abilities": [_trig("blocks_flyer", [{"op": "pump", "p": 0, "t": 2, "kw": [], "what": {"ref": "self"}}])]}
		"whenever enchanted land is tapped for mana, its controller adds an additional {g}.":
			return {"statics": [{"kind": "aura_extra_mana", "color": "G"}]}
		"self deals x damage to each creature with flying and each player.":
			return {"spell": [{"op": "damage", "amount": "X", "to": {"ref": "each", "filter": _f(["creature"], {"flying": true}), "players": true}}]}
		"all creatures able to block enchanted creature do so.":
			return {"statics": [{"kind": "aura_lure"}]}
	return null
