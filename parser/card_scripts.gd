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
		if k in ["tap", "life", "sac", "sac_self"]:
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
		# ================================================================ staples round
		"{t}: add one mana of any color that a land an opponent controls could produce.":
			return {"abilities": [_act("", [{"op": "add_mana", "options": [["W"], ["U"], ["B"], ["R"], ["G"]], "restrict": "opp_lands"}], {"tap": true, "mana": true})]}
		"{r}: self gets +1/+0 until end of turn. if this ability has been activated four or more times this turn, sacrifice self at the beginning of the next end step.":
			return {"abilities": [_act("{R}", [{"op": "pump", "p": 1, "t": 0, "kw": [], "what": {"ref": "self"}}, {"op": "whelp"}])]}
		"you may have self enter as a copy of any creature on the battlefield.":
			return {"set": {"clone": "Creature"}}
		"you may have self enter as a copy of any artifact on the battlefield, except it's an enchantment in addition to its other types.":
			return {"set": {"clone": "Artifact"}}
		"when self enters, if it's on the battlefield, it loses \"enchant creature card in a graveyard\" and gains \"enchant creature put onto the battlefield with self.\" return enchanted creature card to the battlefield under your control and attach self to it. when self leaves the battlefield, that creature's controller sacrifices it.":
			return {"set": {"reanimate_untapped": true}}
		"counter target spell. its controller may draw up to two cards at the beginning of the next turn's upkeep.":
			return {"spell": [{"op": "counter", "denial": true, "what": {"kind": "spell", "spell_type": "", "target": true}}]}
		"you draw a card at the beginning of the next turn's upkeep.":
			return {}      # part of Arcane Denial's counter
		"each player chooses a number of lands they control equal to the number of lands controlled by the player who controls the fewest, then sacrifices the rest. players discard cards and sacrifice creatures the same way.":
			var them = {"ref": "each_opponent"}
			return {"spell": [
				{"op": "sac_pick", "who": _you(), "filter": _f(["land"]), "balance": true}, {"op": "sac_pick", "who": them, "filter": _f(["land"]), "balance": true},
				{"op": "discard", "who": _you(), "amount": 0, "balance": true}, {"op": "discard", "who": them, "amount": 0, "balance": true},
				{"op": "sac_pick", "who": _you(), "filter": _f(["creature"]), "balance": true}, {"op": "sac_pick", "who": them, "filter": _f(["creature"]), "balance": true}]}
		"counter target spell with mana value x.":
			return {"spell": [{"op": "counter", "what": {"kind": "spell", "spell_type": "", "target": true, "mv_x": true}}]}
		"as long as self is untapped, players can't untap more than one land during their untap steps.":
			return {"statics": [{"kind": "untap_limit", "type": "land", "n": 1, "if_untapped": true}]}
		"players can't untap more than one creature during their untap steps.":
			return {"statics": [{"kind": "untap_limit", "type": "creature", "n": 1}]}
		"players skip their untap steps.":
			return {"statics": [{"kind": "skip_untap"}]}
		"at the beginning of your upkeep, sacrifice a creature other than self. if you can't, self deals 7 damage to you.":
			return {"abilities": [_trig("your_upkeep", [{"op": "sac_pick", "who": _you(), "filter": _f(["creature"]), "n": 1, "other": true,
				"else": [{"op": "damage", "amount": 7, "to": _you()}]}])]}
		"self deals x damage to any target. if it's a creature, it can't be regenerated this turn, and if it would die this turn, exile it instead.":
			return {"spell": [{"op": "damage", "amount": "X", "to": _any(), "no_regen": true, "exile_if_dies": true}]}
		"untap all creatures that attacked this turn. after this main phase, there is an additional combat phase followed by an additional main phase.":
			return {"spell": [{"op": "extra_combat"}]}
		"{t}: target creature you control with toughness less than self's power gains flying until end of turn. destroy that creature at the beginning of the next end step.":
			return {"abilities": [_act("", [{"op": "pump", "p": 0, "t": 0, "kw": ["flying"], "what": _tgt(["creature"], {"controller": "you", "tough_lt_src_power": true})},
				{"op": "delayed", "when": "next_end", "that_target": true, "effects": [{"op": "destroy", "what": {"ref": "that_creature"}}]}], {"tap": true})]}
		"{x}, {t}: put up to x +1/+0 counters on self. this ability can't cause the total number of +1/+0 counters on self to be greater than seven. activate only during your upkeep.":
			return {"abilities": [_act("{X}", [{"op": "wind_up", "kind": "+1/+0", "max": 7}], {"tap": true, "needs": ["your_upkeep"]})]}
		"{x}, {t}: put up to x +1/+0 counters on self. this ability can't cause the total number of +1/+0 counters on self to be greater than four. activate only during your upkeep.":
			return {"abilities": [_act("{X}", [{"op": "wind_up", "kind": "+1/+0", "max": 4}], {"tap": true, "needs": ["your_upkeep"]})]}
		"{1}: self becomes a 2/2 assembly-worker artifact creature until end of turn. it's still a land.":
			return {"abilities": [_act("{1}", [{"op": "animate_self", "p": 2, "t": 2, "sub": "Assembly-Worker", "artifact": true}])]}
		"as self enters, choose a basic land type.":
			return {"set": {"choose": "land_type"}}
		"spend only black mana on x.":
			return {"set": {"x_colors": ["B"]}}
		"self deals x damage to any target. you gain life equal to the damage dealt, but not more life than the player's life total before the damage was dealt, the planeswalker's loyalty before the damage was dealt, or the creature's toughness.":
			return {"spell": [{"op": "damage", "amount": "X", "to": _any(), "drain": true}]}
		"whenever a player taps a land for mana, that player adds one mana of any type that land produced.":
			return {"statics": [{"kind": "mana_flare"}]}
		"you control enchanted artifact.":
			return {"statics": [{"kind": "control_enchanted"}]}
		"tap all lands target player controls and that player loses all unspent mana.":
			return {"spell": [{"op": "tap_all_lands", "who": {"kind": "player", "target": true}}]}
		"counter target spell. if that spell is countered this way, put it on top of its owner's library instead of into that player's graveyard.":
			return {"spell": [{"op": "counter", "to": "top", "what": {"kind": "spell", "spell_type": "", "target": true}}]}
		"counter target spell. if that spell is countered this way, exile it instead of putting it into its owner's graveyard.":
			return {"spell": [{"op": "counter", "to": "exile", "what": {"kind": "spell", "spell_type": "", "target": true}}]}
		"at the beginning of the upkeep of enchanted creature's controller, that player may pay {4}. if the player does, untap the creature.":
			return {"abilities": [_trig("enchanted_upkeep", [{"op": "may_pay", "payer": {"ref": "that_player"}, "cost": {"life": 0, "mana": "{4}"},
				"then": [{"op": "untap", "what": {"ref": "enchanted"}}]}])]}
		"enchanted wall can attack as though it didn't have defender.":
			return {"statics": [{"kind": "aura_attack_defender"}]}
		"you have no maximum hand size.":
			return {"statics": [{"kind": "no_max_hand"}]}
		"if an effect causes you to discard a card, discard it, but you may put it on top of your library instead of into your graveyard.":
			return {"statics": [{"kind": "leng"}]}
		"all forests are 1/1 creatures that are still lands.":
			return {"statics": [{"kind": "animate_all", "subtype": "Forest", "p": 1, "t": 1}]}
		"all swamps are 1/1 black creatures that are still lands.":
			return {"statics": [{"kind": "animate_all", "subtype": "Swamp", "p": 1, "t": 1, "color": "B"}]}
		"as long as enchanted artifact isn't a creature, it's an artifact creature with power and toughness each equal to its mana value.":
			return {"statics": [{"kind": "animate_enchanted"}]}
		"target creature gains trample and gets +x/+0 until end of turn, where x is its power. at the beginning of the next end step, destroy that creature if it attacked this turn.":
			return {"spell": [{"op": "berserk", "what": _tgt(["creature"])}]}
		"change the text of target spell or permanent by replacing all instances of one basic land type with another.":
			return {"spell": [{"op": "text_swap", "words": "land", "what": {"kind": "spell_or_perm", "target": true}}]}
		"change the text of target spell or permanent by replacing all instances of one color word with another.":
			return {"spell": [{"op": "text_swap", "words": "color", "what": {"kind": "spell_or_perm", "target": true}}]}
		"look at the top four cards of your library. put one of them into your hand and the rest on the bottom of your library in any order.":
			return {"spell": [{"op": "impulse", "n": 4}]}
		"white spells cost {3} more to cast.":
			return {"statics": [{"kind": "cost_tax", "what": "spell", "color": "W", "n": 3}]}
		"activated abilities of white enchantments cost {3} more to activate.":
			return {"statics": [{"kind": "cost_tax", "what": "ability", "color": "W", "n": 3, "type": "Enchantment"}]}
		"whenever you're dealt damage, put that many vitality counters on self.":
			return {"abilities": [_trig("you_dealt", [{"op": "add_counter", "kind": "vitality", "amount": {"that_much": true}, "what": {"ref": "self"}}])]}
		"at the beginning of your upkeep, you may remove a vitality counter from self. if you do, you gain 1 life.":
			return {"abilities": [_trig("your_upkeep", [{"op": "remove_counter", "kind": "vitality", "amount": 1, "what": {"ref": "self"}},
				{"op": "gain_life", "amount": 1, "who": _you()}], true, {"if": {"kind": "has_counter", "counter": "vitality"}})]}
		"enchanted creature gets +x/+y, where x is half the number of forests you control, rounded down, and y is half the number of forests you control, rounded up.":
			return {"statics": [{"kind": "aura_wolf"}]}
		"at the beginning of each end step, put a corpse counter on self for each creature that died this turn.":
			return {"abilities": [_trig("each_end", [{"op": "add_counter", "kind": "corpse", "amount": {"died_turn": true}, "what": {"ref": "self"}}])]}
		"you may play any number of lands on each of your turns.":
			return {"statics": [{"kind": "any_lands"}]}
		"whenever you play a land, if it wasn't the first land you played this turn, self deals 1 damage to you.":
			return {"abilities": [_trig("extra_land", [{"op": "damage", "amount": 1, "to": _you()}])]}
		"self can't be blocked except by walls and/or creatures with flying.":
			return {"statics": [{"kind": "block_only", "walls": true, "flyers": true}]}
		"enchanted creature can't be blocked except by walls.":
			return {"statics": [{"kind": "aura_block_only", "walls": true}]}
		"{t}, sacrifice self: exile target player's graveyard.":
			return {"abilities": [_act("", [{"op": "exile_gy", "who": {"kind": "player", "target": true}}], {"tap": true, "sac_self": true})]}
		"{t}: add {c}. if you control an urza's power-plant and an urza's tower, add {c}{c} instead.":
			return {"abilities": [_act("", [{"op": "add_mana", "options": [["C"]], "tron": 1}], {"tap": true, "mana": true})]}
		"{t}: add {c}. if you control an urza's mine and an urza's tower, add {c}{c} instead.":
			return {"abilities": [_act("", [{"op": "add_mana", "options": [["C"]], "tron": 1}], {"tap": true, "mana": true})]}
		"{t}: add {c}. if you control an urza's mine and an urza's power-plant, add {c}{c}{c} instead.":
			return {"abilities": [_act("", [{"op": "add_mana", "options": [["C"]], "tron": 2}], {"tap": true, "mana": true})]}
		"each player discards their hand, then draws seven cards.":
			return {"spell": [{"op": "wheel"}]}
		"each player shuffles the cards from their hand into their library, then draws that many cards.":
			return {"spell": [{"op": "winds"}]}
		"target opponent reveals their hand. you choose a card from it. that player discards that card.":
			return {"spell": [{"op": "coerce", "who": {"kind": "opponent", "target": true}}]}
		"search your library for an instant or sorcery card, reveal it, then shuffle and put that card on top.":
			return {"spell": [{"op": "tutor", "filter": {"types": ["instant", "sorcery"]}, "to": "top"}]}
		"search your library for a card, then shuffle and put that card on top. you lose 2 life.":
			return {"spell": [{"op": "tutor", "filter": {"types": []}, "to": "top"}, {"op": "lose_life", "amount": 2, "who": _you()}]}
		"target spell or permanent becomes white.":
			return {"spell": [{"op": "set_color", "color": "W", "what": {"kind": "spell_or_perm", "target": true}}]}
		"target spell or permanent becomes blue.":
			return {"spell": [{"op": "set_color", "color": "U", "what": {"kind": "spell_or_perm", "target": true}}]}
		"target spell or permanent becomes black.":
			return {"spell": [{"op": "set_color", "color": "B", "what": {"kind": "spell_or_perm", "target": true}}]}
		"target spell or permanent becomes red.":
			return {"spell": [{"op": "set_color", "color": "R", "what": {"kind": "spell_or_perm", "target": true}}]}
		"target spell or permanent becomes green.":
			return {"spell": [{"op": "set_color", "color": "G", "what": {"kind": "spell_or_perm", "target": true}}]}
		"self's power is equal to the number of creature cards in all graveyards and its toughness is equal to that number plus 1.":
			return {"statics": [{"kind": "pt_special", "what": "gy_creatures", "t_plus": 1}]}
		"self's power and toughness are each equal to the number of cards in your hand.":
			return {"statics": [{"kind": "pt_special", "what": "hand"}]}
		"at the beginning of your upkeep, you gain x life, where x is the number of cards in your hand minus 4.":
			return {"abilities": [_trig("your_upkeep", [{"op": "gain_life", "amount": {"hand_you": 4}, "who": _you()}])]}
		"prevent all combat damage that would be dealt to and dealt by enchanted creature.":
			return {"statics": [{"kind": "aura_no_combat_dmg"}]}
		"destroy target artifact with mana value x. it can't be regenerated. self deals x damage to that artifact's controller.":
			return {"spell": [{"op": "destroy", "no_regen": true, "mv_x": true, "what": _tgt(["artifact"], {}).merged({"mv_x": true})},
				{"op": "damage", "amount": "X", "to": {"ref": "target_controller"}}]}
		"at the beginning of your upkeep, unless you pay {b}{b}{b}, tap self and sacrifice a land of an opponent's choice.":
			return {"abilities": [_trig("your_upkeep", [{"op": "unless", "payer": _you(), "cost": {"life": 0, "mana": "{B}{B}{B}"},
				"else": [{"op": "tap", "what": {"ref": "self"}}, {"op": "sac_pick", "who": _you(), "filter": _f(["land"]), "n": 1, "chooser": "opp"}]}])]}
		"add an amount of {b} equal to the sacrificed creature's mana value.":
			return {"spell": [{"op": "add_mana_sac", "color": "B"}]}
		"when enchanted creature dies, self deals damage equal to that creature's toughness to the creature's controller.":
			return {"abilities": [_trig("enchanted_dies", [{"op": "damage", "amount": {"that_much": true}, "to": {"ref": "that_player"}}])]}
		"at the beginning of your end step, if self didn't attack this turn, it deals 2 damage to you unless it came under your control this turn.":
			return {"abilities": [_trig("your_end", [{"op": "damage", "amount": 2, "to": _you()}], false, {"if": {"kind": "didnt_attack"}})]}
		"at the beginning of each player's upkeep, self deals x damage to that player, where x is the number of untapped lands they controlled at the beginning of this turn.":
			return {"abilities": [_trig("each_upkeep", [{"op": "damage", "amount": {"untapped_start": true}, "to": {"ref": "that_player"}}])]}
		"at the beginning of each player's draw step, that player puts the cards in their hand on the bottom of their library in any order, then draws that many cards.":
			return {"abilities": [_trig("each_draw", [{"op": "puzzle", "who": {"ref": "that_player"}}])]}
		"when self enters, if enchanted creature has flying, self deals 2 damage to that creature and self gains \"enchanted creature loses flying.\"":
			return {"abilities": [_trig("enters", [{"op": "earthbind"}])]}
		"{2}{r}{r}{r}: return self from your graveyard to your hand. activate only during your upkeep.":
			return {"abilities": [_act("{2}{R}{R}{R}", [{"op": "return_self_hand"}], {"zone": "graveyard", "needs": ["your_upkeep"]})]}
		"at the beginning of your upkeep, target non-wall creature an opponent controls gains forestwalk until your next upkeep.":
			return {"abilities": [_trig("your_upkeep", [{"op": "kw_until", "kw": "forestwalk", "what": _tgt(["creature"], {"not_types": ["wall"], "controller": "opp"})}])]}
		"return all artifacts target player owns to their hand.":
			return {"spell": [{"op": "bounce_owned", "type": "Artifact", "who": {"kind": "player", "target": true}}]}
		# ================================================================ Ice Age / Mirage commons
		"self can't be blocked by more than one creature.":
			return {"statics": [{"kind": "max_one_blocker"}]}
		"self can't block black creatures.":
			return {"statics": [{"kind": "cant_block_color", "color": "B"}]}
		"self can't be blocked by creatures with power 2 or greater as long as defending player controls a snow land.":
			return {"statics": [{"kind": "cant_be_blocked_by", "filter": _f(["creature"], {"power_ge": 2}), "if_def_snow": true}]}
		"enchanted creature gets +3/+0 and can only attack alone.":
			return {"statics": [{"kind": "aura_pump", "p": 3, "t": 0, "kw": []}, {"kind": "aura_attack_alone"}]}
		"enchanted creature gets +3/-1 and is black.":
			return {"statics": [{"kind": "aura_pump", "p": 3, "t": -1, "kw": []}, {"kind": "aura_color", "color": "B"}]}
		"prevent all combat damage that would be dealt by target attacking creature this turn.":
			return {"spell": [{"op": "flag", "flag": "no_combat_dmg_by", "what": _tgt(["creature"], {"attacking": true})}]}
		"untap target attacking creature. prevent all combat damage that would be dealt to and dealt by that creature this turn.":
			return {"spell": [{"op": "untap", "what": _tgt(["creature"], {"attacking": true})},
				{"op": "flag", "flag": "no_combat_dmg", "what": {"ref": "target_obj"}}]}
		"untap target nonattacking creature. it gets +1/+3 until end of turn.":
			return {"spell": [{"op": "untap", "what": _tgt(["creature"], {"not_attacking": true})},
				{"op": "pump", "p": 1, "t": 3, "kw": [], "what": {"ref": "target_obj"}}]}
		"self deals 1 damage to target player or planeswalker. you gain 1 life.":
			return {"spell": [{"op": "damage", "amount": 1, "to": {"kind": "player", "target": true}}, {"op": "gain_life", "amount": 1, "who": _you()}]}
		"destroy all enchantments or all nonwhite enchantments.":
			return {"set": {"modes": [[{"op": "destroy", "what": {"ref": "each", "filter": _f(["enchantment"])}}],
				[{"op": "destroy", "what": {"ref": "each", "filter": _f(["enchantment"], {"not_colors": ["W"]})}}]]}}
		"{3}{u}{u}: counter target enchantment spell.":
			return {"abilities": [_act("{3}{U}{U}", [{"op": "counter", "what": {"kind": "spell", "spell_type": "Enchantment", "target": true}}])]}
		"{r}, sacrifice self: it deals 2 damage to target creature it's blocking.":
			return {"abilities": [_act("{R}", [{"op": "damage", "amount": 2, "to": _tgt(["creature"], {"blocked_by_src": true})}], {"sac_self": true})]}
		"{b}, sacrifice self: destroy target creature self is blocking.":
			return {"abilities": [_act("{B}", [{"op": "destroy", "what": _tgt(["creature"], {"blocked_by_src": true})}], {"sac_self": true})]}
		"{b}, sacrifice self: destroy target creature blocking it.":
			return {"abilities": [_act("{B}", [{"op": "destroy", "what": _tgt(["creature"], {"blocking_src": true})}], {"sac_self": true})]}
		"destroy target artifact. you gain life equal to its mana value.":
			return {"spell": [{"op": "destroy", "what": _tgt(["artifact"])}, {"op": "gain_life", "amount": {"target_mv": true}, "who": _you()}]}
		"{r}: self gets +1/+0 until end of turn. sacrifice self at the beginning of the next end step.":
			return {"abilities": [_act("{R}", [{"op": "pump", "p": 1, "t": 0, "kw": [], "what": {"ref": "self"}},
				{"op": "delayed", "when": "next_end", "effects": [{"op": "sacrifice_self"}]}])]}
		"{2}: self becomes colorless until end of turn.":
			return {"abilities": [_act("{2}", [{"op": "color_until", "color": "", "what": {"ref": "self"}}])]}
		"target artifact, creature, or land phases out.":
			return {"spell": [{"op": "phase_out", "what": _tgt(["artifact", "creature", "land"])}]}
		"• return target aura attached to a creature to its owner's hand.":
			return {"mode": [{"op": "bounce", "what": _tgt(["aura"], {"on_creature": true})}]}
		"whenever self blocks or becomes blocked by a creature, that creature can't be regenerated this turn.":
			return {"abilities": [_trig("block_pair", [{"op": "no_regen", "what": {"ref": "that_creature"}}], false, {"filter": _f(["creature"])})]}
		"{r}{r}, {t}: target creature can't be regenerated this turn.":
			return {"abilities": [_act("{R}{R}", [{"op": "no_regen", "what": _tgt(["creature"])}], {"tap": true})]}
		"{t}: prevent the next 1 damage that would be dealt to any target this turn. if it's a green creature, prevent the next 2 damage instead.":
			return {"abilities": [_act("", [{"op": "prevent", "amount": 1, "bonus_color": "G", "bonus_amount": 2, "to": _any()}], {"tap": true})]}
		"{r}, {t}: destroy target artifact. that artifact deals damage equal to its mana value to self.":
			return {"abilities": [_act("{R}", [{"op": "tinker", "what": _tgt(["artifact"])}], {"tap": true})]}
		"destroy target non-swamp land. if that land was nonbasic, self deals 2 damage to the land's controller.":
			return {"spell": [{"op": "destroy", "what": _tgt(["land"], {"not_types": ["swamp"]})},
				{"op": "damage", "amount": 2, "to": {"ref": "target_controller"}, "if_target_nonbasic": true}]}
		"whenever enchanted creature is dealt damage, self deals that much damage to that creature's controller.":
			return {"abilities": [_trig("enchanted_dealt", [{"op": "damage", "amount": {"that_much": true}, "to": {"ref": "that_player"}}])]}
		"whenever enchanted creature becomes tapped, self deals 3 damage to that creature's controller unless that player pays {3}.":
			return {"abilities": [_trig("enchanted_tapped", [{"op": "unless", "payer": {"ref": "that_player"}, "cost": {"mana": "{3}", "life": 0},
				"else": [{"op": "damage", "amount": 3, "to": {"ref": "that_player"}}]}])]}
		"{t}, sacrifice self: self deals 1 damage to each creature and each player. if you control a snow swamp, self deals 2 damage to each creature and each player instead.":
			return {"abilities": [_act("", [{"op": "damage", "amount": {"if_snow_swamp": [1, 2]}, "to": {"ref": "each", "filter": _f(["creature"]), "players": true}}], {"tap": true, "sac_self": true})]}
		"whenever self attacks, it gets +1/+0 until end of turn for each other attacking self.":
			return {"abilities": [_trig("attacks", [{"op": "pump", "p": {"other_attacking_named": 1}, "t": 0, "kw": [], "what": {"ref": "self"}}])]}
	return null
