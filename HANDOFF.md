# mtg_2 — handoff notes

mtg_2 is the native rebuild of Spellbench (mtg_1). It uses Godot 4.3 and GDScript.
Design doc: "mtg_2 — Design and Roadmap" (https://claude.ai/artifact/TPjLSrDgmttr7NEu3oF8Pv).

## Status
- **Stage 1 (engine core): done.** Plain logic, tested headless.
- **Packs, collection, deck building and sealed events (30 Nov 2026): done.** This is the first part with screens: Open packs, Collection, Decks, Sealed event. Screenshots are in `docs/screens/`.
- **Not yet:** the table for playing games yourself (stage 2). Until then, "Auto-play my match" lets the computer pilot your deck, or you can enter a result.

**Starting it on Windows:** put `Godot_v4.3-stable_win64.exe` (standard build, not .NET) in `C:\MTG\Godot` and double-click `Start mtg_2.bat`. Saves (collection, decks, the current event) go to `%APPDATA%\Godot\app_userdata\mtg_2\`.

| Path | What it is |
|---|---|
| `engine/game.gd` | Rules engine (state, zones, turns, priority, stack, mana, combat, state-based actions, triggers) |
| `engine/mana.gd` | Mana-cost parsing and arithmetic |
| `parser/oracle_parser.gd` | Turns Oracle card text into structured abilities (Arena-style) |
| `ai/simple_ai.gd` | Simple computer player that drives simulations |
| `tests/run_tests.gd` | Rule scenarios with real cards, determinism checks, AI vs AI games |
| `tools/coverage.gd` | Parser coverage report by set |
| `data/cards_early.json` | 2,070 cards from Alpha through 5th Edition, plus Ice Age, Mirage and Visions (Oracle text) |
| `data/sets/index.json`, `data/sets/<code>.json` | **Every set with something to open, Alpha to today (350 sets, 4,096 products, 1,018 booster types; English only, digital boosters included).** Boosters (layouts and fully resolved sheets, with foils and etched foils), decklists, boxes, cases, bundles, starter/theme decks and promo cards |
| `data/printings.json`, `data/printings/<set>.json` | 101,303 printings: name and rarity; then artist, flavour and print-sheet code (read on demand) |
| `data/cards_all.json` | All 36,506 cards: cost, type, text, P/T, colours, first printing (`pp`). The app uses this; the engine tests still use `cards_early.json` |
| `data/extra/<letter>.json` | Zoom panel background: printings, rulings, Reserved List, B&R in 8 formats |
| `tools/build_sealed_all.py` | Rebuilds all of the above from magic-sealed-data (`sealed_extended_data.json`) plus a magic-search-engine `index/`. The older `tools/build_sealed.py` and `build_card_extra.py` were for the 17 early sets only and are superseded |
| `sealed/packs.gd` | Opens packs, starters, boxes, cases and displays with the real collation odds |
| `sealed/collection.gd` | The collection: printings owned, history of what was opened, set completion, extras |
| `sealed/deck.gd` | Deck rules (sealed 40 from the pool, constructed 60 with at most 4 copies, owned-copies checks), stats, land suggestion, hypergeometric odds, sample hands, automatic builder, text import/export |
| `sealed/event.gd` | Sealed events: everyone opens the same product, computer players build decks, best-of-three Swiss rounds on the rules engine, standings with opponents' match-win % |
| `ui/` | The screens: `app.gd` (shell, card preview), `screen_store.gd`, `screen_collection.gd`, `screen_decks.gd`, `screen_sealed.gd`; `card_view.gd` (card picture or drawn stand-in), `images.gd` (picture cache plus Scryfall download), `kit.gd` (look and helpers) |
| `tests/test_sealed.gd`, `tests/test_ui.gd` | Pack odds, collection, decks and events (headless); UI click-through (needs a display) |
| `tools/shot.gd` | Screenshots of any screen (`-- screen=store do=open:ice:Ice Age Booster Pack:15`) |

## How to run
Run the import once first: `godot --headless --path . --import`.

```
godot --headless --path . --script res://tests/run_tests.gd -- sims=300
godot --headless --path . --script res://tools/coverage.gd
```

On Windows, use `Godot_v4.3-stable_win64_console.exe` in place of `godot`.

## Pack authenticity
- **Source.** The data comes from the magic-search-engine collation research (github.com/taw/magic-search-engine). That project gathered the original WotC print-sheet checklists (codes like "C4": four copies on the 121-card common sheet), lethe.xyz print-sheet scans, and booster and starter layouts from openings on video.
- **How a slot draws.** Each slot draws from its real sheet, weighted by copies printed. For example, an Arabian Nights common printed 11 times is 11 times as likely as one printed once. Alpha's Plains comes from the common, uncommon and rare sheets.
- **Three kinds of sheet:**
  - *Plain:* no repeated card from the same sheet in a booster, except basic lands.
  - *Colour-balanced:* commons for Fourth Edition, Ice Age, Mirage, Visions and Fifth Edition; at least one of each colour.
  - *Duplicates:* starter decks, cut straight from the sheets, so repeats are allowed.
- **Starters.** Revised starters use the two known layouts: 2 rares + 13 uncommons, or 3 rares + 12 uncommons.
- **Boxes and cases** have their real pack counts: 36 for most sets, 45 for Alliances and Chronicles, 60 for Arabian Nights, Antiquities, The Dark, Fallen Empires and Homelands. Cases hold 6 boxes. Starter displays hold 10, or 12 for Mirage and 5th Edition.
- **Two deliberate changes from the research model**, both so that every sheet's odds hold exactly:
  1. *Basic lands may repeat within a sheet.* Without this, Alpha packs had 3.9 basics against 5.0 on the sheets. Real Alpha and Beta packs often had two of the same basic.
  2. *A repeated colour-balanced common is redrawn from the same colour.* The research model re-rolls the colour instead, which tilts packs toward the small colourless group.
- **Limits.**
  - Exact sheet layouts aren't public for Fourth Edition, Ice Age, Mirage, Visions or Fifth Edition. There every card of a rarity is equally likely, as in the research.
  - Run-to-run collation quirks (which commons sat next to each other on a sheet) aren't modelled.
  - Fixed-content products are left out, such as the 5th Edition two-player starter and the Visions preview packs.
- **Tests** (`tests/test_sealed.gd`, 31 checks):
  - A chi-square test of single slots against the sheets (Arabian Nights, Antiquities, Alpha, Legends, Homelands, Fallen Empires).
  - Colour shares per pack (Ice Age, Fourth Edition, Mirage).
  - Alpha basic lands per pack.
  - Contents of every product.
  - No repeats where there shouldn't be.
  - A full 8-player event.

## Engine API
- **Setup and moves.** Call `setup(db, decks, names, seed, first)` to start a game. Then `act(move)` returns `{ok, why}`. A refused move comes back with a plain-English reason.
- **Moves:**
  - `pass`
  - `land {id}`
  - `cast {id, targets, x, mode}`
  - `activate {id, ab, targets, x, choice}`
  - `attack {ids}`
  - `block {blocks: {blocker: attacker}}`
  - `discard {ids}`
  - `answer {yes | target | ids}`
  - `concede`
- **Asking what's next.** `actor()` says who must act. `pending()` says what they must do: `priority`, `attack`, `block`, `discard`, `question` or `over`.
- **Determinism.** All state is in `s` and is JSON-safe. `snapshot()` and `restore()` save and reload it. A game replays exactly from its seed plus `s.moves`, which is the basis for rewind, spectating and saves.

## What the engine handles
- **Turn and priority:** the full turn structure with priority passing, and a stack that resolves last in, first out.
- **Targets and casting:**
  - target legality, with re-checking when a spell or ability resolves;
  - protection, shroud and hexproof;
  - casting speed (instant or flash versus sorcery speed).
- **Mana:**
  - automatic payment from the mana pool, basic land types and parsed `{T}: Add` abilities;
  - mana abilities that don't use the stack;
  - summoning sickness for mana creatures.
- **Combat:**
  - flying and reach, landwalk, protection;
  - first strike and double strike in two damage rounds;
  - trample, deathtouch, lifelink, vigilance, flanking and rampage;
  - "can't block", "can't attack" and "can't be blocked by" effects.
- **State-based actions:** life, poison, drawing from an empty library, toughness 0 or less, lethal damage with regeneration, and auras with nothing to enchant.
- **Triggers and effects:**
  - triggers for entering, leaving, dying, upkeep, end step, attacks, blocks, becoming blocked and combat damage, with "you may" questions and target questions;
  - delayed "next upkeep" triggers;
  - anthems and aura static abilities;
  - cleanup discard down to seven.

## Test results (latest run)
- 307 checks pass in all (see the staples round below). Earlier: 86 checks pass (8 for the Circles of Protection round: CoP: Red against a Bolt by hand, the computer using it against a Bolt and against a Gray Ogre, Reverse Damage, Eye for an Eye, Reflect Damage, Honorable Passage; 24 more in the second round: banding on attack and defence, Lightning Cloud, Sol Grail, Ward of Lights, Cursed Rack, The Rack and Black Vise, Lost Order of Jarkeld, Ali from Cairo, Nightmare, Plague Rats, Orgg, Tar Pit Warrior, Twiddle, Zebra Unicorn, Quagmire and Orcish Oriflamme, Jungle Wurm, Shadow Guildmage, Miraculous Recovery, Red Elemental Blast; 31 new in the "more cards" round: Psionic Blast, Phantasmal Forces, Mesmeric Trance, Fog, Crypt Cobra, Cockatrice, Natural Order, Rampant Growth, Thallid, Triskelion, ante, Iron Star, Juggernaut, Dandân, Force Spike, Raise Dead, Stampede, Fallen Angel, Breezekeeper). The first 23 cover:
  - Bolt, Counterspell, Llanowar Elves, Serra Angel versus Wall of Stone, Giant Growth in response;
  - Prodigal Sorcerer, Wrath of God versus regeneration, Drudge Skeletons;
  - Holy Strength, Terror versus protection from black, Disenchant;
  - lands that enter tapped, flanking, hand size;
  - replay and snapshot determinism.
- 300 AI vs AI games with random two-colour decks: 295 ended in a win and 5 hit the 60-turn cap. No stuck games and no inconsistent states. Each game takes about 0.27 s.

## Parser coverage (30 Nov 2026, "teach the engine more cards")
**1,054 of 2,070 early-set cards (50.9%) are fully understood** after the staples round (see below); 803 (38.8%) after the first three rounds, up from 489 (23.6%). Run `tools/coverage.gd` for the per-set split and `tools/staples.gd` for what to teach next.

Circles of Protection (30 Nov, late night):
- **"The next time a (red) source of your choice would deal damage to you this turn, prevent that damage."** All six Circles of Protection, Greater Realm of Preservation, Pentagram of the Ages, Righteous Aura, Prismatic Circle (chosen colour), Circle of Despair (any target), Dark Sphere (half), Bone Mask-style shields, Reverse Damage (gain that much), Shadowbane, Honorable Passage, Eye for an Eye, Reflect Damage.
- **How:** op `shield`. As the ability resolves you choose the source (a `pick` question; `shield_sources()` lists matching spells on the stack first, then attackers by power, then other permanents). The shield lives in `s.shields` until cleanup and is used up by that source's next damage to that player or creature (`_shielded()` inside `deal_damage`), with variants for half, redirect to the source's controller, gain, and "deals that much to the source's controller".
- **The computer** raises a Circle against a damage spell aimed at it and against each unblocked attacker of that colour after blocks, one activation per threat.
- **The table** now stops on the opponent's turn after blocks when you can respond (so you can use a Circle or a combat trick), as well as when their spell is on the stack.

Second round (30 Nov, night):
- **Banding.** `attack {ids, bands: [[ids]]}`: creatures with banding plus at most one without. Blocking one member blocks the band; the attacking player divides each blocker's damage among the band, and a blocker with banding lets the defending player divide an attacker's damage. Both divisions are made by `assign_damage()` (kill as few, and as cheap, creatures as possible). The table and the AI attack with `default_bands()` (every banding attacker plus the strongest attacker without banding) and the prompt says so.
- **Choosing a colour / an opponent as it enters** (new question kind `choose`, answered `{choice}`; the table shows one button per option): Sol Grail and Quirion Elves (mana of that colour), the Wards (protection, Prismatic Ward's prevention), Cursed Rack (hand size, `hand_limit(p)`), The Rack, Black Vise, Lost Order of Jarkeld. "Tap or untap target …" (Twiddle, Jolt, Elder Druid) uses the same question.
- **Payments whose result targets** (the Talismans, Lightning Cloud): the target is chosen as the trigger goes on the stack, the cost paid as it resolves.
- **Power/toughness from counts** (Nightmare, Plague Rats, Keldon Warlord, Dakkon Blackblade, People of the Woods …), "+N/+N for each aura", "as long as an opponent controls a black permanent".
- **More:** landwalk switched off (Quagmire, Undertow, Lord Magnus …), "can't be the target of aura spells", Orgg's attack limit, Ali from Cairo's life floor, attacking-creature anthems, "can't block white creatures with power N or greater", "becomes the target → sacrifice" (Tar Pit Warrior), "you gain that much life", Jungle Wurm's shrinking, "put target creature on top of its owner's library", "self phases out", mill, returning a creature card to the battlefield, colour-specific counterspells (the Elemental Blasts), "activate no more than twice each turn", Mirage fetch lands, "target enchanted creature", "power N or less" and "N/N creature" filters.
- **"it"** in a spell now means the card the effect before acted on (Miraculous Recovery's counter goes on the returned creature), falling back to the card itself.
- Tools: `tools/single_blockers.gd <n>` lists the lines that alone keep a card from working; `tools/blocked_with.gd "<prefix>"` lists cards held back by a line.

First round:

A card now only counts as understood when the engine can also carry out everything the parser read from it: `Game.support_problem(parsed)` checks every effect, static ability, trigger and delayed trigger against the engine's `OPS`, `STATICS`, `EVENTS` and `DELAYS` lists. `tools/coverage.gd` uses it, so the number can't run ahead of the engine. `tools/dump_complete.gd <file>` writes every understood card with its parse, for spot checks.

New this round:
- **Payments** (new question kind `pay`, answered `{yes}`): "sacrifice/destroy self unless you pay …" (mana, life, returning an untapped land, sacrificing, discarding at random); **cumulative upkeep** (age counters, mana or life); "you may pay {X}. If you do, …"; "counter target spell unless its controller pays {X}".
- **Choices** (new question kind `pick`, answered `{ids}`): additional costs ("as an additional cost, sacrifice a creature / pay N life / discard a card"); activated costs "sacrifice a creature", "remove a counter", "discard a card"; library searches (basic land, any card, a green creature…, onto the battlefield tapped or into your hand); return a card from your graveyard. Nothing is paid until the choice is made, and the player can cancel.
- **Counters and tokens:** +1/+1, -1/-1, spore, storage, depletion, age …; "enters with N counters"; "doesn't untap if it has a depletion counter"; creature tokens (Saproling, Zombie …) that cease to exist when they leave the battlefield.
- **Timing:** "cast only during combat / declare blockers / after combat / your turn / an opponent's upkeep"; Mirage's flash auras (sacrificed at cleanup when cast at instant speed).
- **Triggers:** each player's / each opponent's upkeep, the upkeep of enchanted permanent's controller, your draw step, blocks or becomes blocked (by a non-Wall creature …), attacks and isn't blocked, deals damage (to a player), whenever a player / opponent / you casts a <colour or type> spell; delayed "at end of combat".
- **Other:** poison counters, Fog, "N damage to any target and N damage to you", colour anthems for your creatures, attacking/blocking creature pumps, "can't block / can't be blocked this turn", "attacks each combat if able", "sacrifice it when you control no Islands", phasing (with auras), ante cards removed before play.
- **Effects no longer lost after a question:** when an effect stops to ask (discard, pay, pick), the rest of the spell or ability runs after the answer.
- **The table** shows Pay / Don't pay buttons, and a pick box of the cards on offer (click to choose, then Choose; Cancel or Choose none where allowed). The computer player answers both.

What's left is a long tail: storage lands (5), "for as long as self remains tapped" (3), control-changing auras (3), "whenever a creature dealt damage by self dies" (Sengir Vampire, 2), land-type changes (Glaciers, Conversion), and many one-card rules.

## Staples round (30 Nov 2026, late)
Coverage 44.2% → **50.9% (1,054 of 2,070)**. Weighted by how many sets each card was printed in, **76% of the early cards you'd actually meet are playable** (was 62%). Core sets: Alpha/Beta/Unlimited 86%, Revised 88%, Fourth 81%, Fifth 73%.
- **Tools.** `tools/staples.gd -- [top=60] [lines=40]`: blocked early cards ranked by number of printings, plus the blocking lines weighted the same way; this decides what to teach next. `tools/card_lines.gd -- "Card" … | staples=N`: each card's lines as the parser sees them, ✗ on the ones not understood.
- **Cards taught (about 140)**, among them: Nevinyrral's Disk, Earthquake, Howling Mine, Sengir Vampire, City of Brass, Clone, Copy Artifact, Animate Dead, Arcane Denial, Mana Vault, Fear, Balance, Hypnotic Specter, Disintegrate, Disrupting Scepter, Winter Orb, Lord of the Pit, Spell Blast, Relentless Assault, Stone Giant, Clockwork Beast/Avian/Swarm, Mishra's Factory, Glasses of Urza, Manabarbs, Pestilence, Steal Artifact, Dingus Egg, Memory Lapse, Ankh of Mishra, Mana Short, Mana Flare, Phantasmal Terrain, Force of Nature, Drain Life, Mind Twist, Spitting Earth, Blood Moon, Land Tax, Karma, Evil Presence, Soul Net, The Hive, Paralyze, Berserk, Animate Wall, Psychic Venom, Jalum Tome, Living Lands, Library of Leng, Fungusaur, Stasis, Nekrataal, Lifetap, Gloom, Impulse, Sleight of Mind, Magical Hack, the five Laces, Instill Energy, Spirit Link, Smoke, Fastbond, the Urza lands, Animate Artifact, Mystical/Vampiric Tutor, Living Artifact, Tormod's Crypt, Elven Riders, Conversion, Kormus Bell, Scavenging Ghoul, Aspect of Wolf, Wheel of Fortune, Coercion, Sacrifice, Creature Bond, Dissipate, Detonate, Demonic Hordes, Hymn to Tourach, Winds of Change, Invisibility, Lhurgoyf, Maro, Ivory Tower, Power Surge, Gaseous Form, Nicol Bolas, Serrated Arrows, Hurkyl's Recall, Erhnam Djinn, Whirling Dervish, Erg Raiders, Underworld Dreams, Wall of Roots, Teferi's Puzzle Box, Earthbind, Hammer of Bogardan, Fellwar Stone.
- **General parser rules** (most of the gain): "artifacts, creatures, and enchantments"; "each creature without flying and each player"; "activate only during your turn [and only once each turn]" / "during your upkeep"; "look at target player's hand"; "draw a card, then discard a card"; "discards N cards at random" / "discards their hand"; "draws an additional card"; "deals damage … equal to the number of <lands> you/they control"; "<effect> unless you pay <mana>"; "that creature can't be regenerated"; tokens "named …"; fear; "<creatures> don't untap during their controllers' untap steps"; land types ("nonbasic lands are mountains", "all mountains are plains", "enchanted land is a swamp" / "the chosen type"); "search … for up to three basic land cards"; costs "put a -0/-1 counter on self"; **intervening "if" on triggers** (self tapped/untapped, no creatures on the battlefield, no <kind> counters, an opponent controls more lands, attacked or blocked this combat, dealt damage to an opponent this turn); new trigger events (each player's draw step, becomes tapped, enchanted land becomes tapped, a <land> an opponent controls becomes tapped, a player taps a land for mana, is dealt damage, enchanted creature deals damage / dies, at end of combat, a creature it damaged dies, a creature dies, a land goes to the graveyard / enters, an opponent draws, you're dealt damage).
- **Engine machinery:**
  - *Land types* (`_land_type_override`): Blood Moon / Conversion apply in that order, then auras; a land given a new basic type loses its other abilities (`abil_of` returns no abilities), keeps Basic/Snow/Legendary, and taps for the new colour.
  - *Animation* (`_anim`): Mishra's Factory until end of turn (`temp.anim`), Living Lands / Kormus Bell (`animate_all`), Animate Artifact (P/T = mana value). `type_line`, `power`, `toughness` and `colors` see it.
  - `s.fx_land` / `s.fx_anim` / `s.fx_flare` and **`s.watch`** (trigger events something on the battlefield listens for) are recounted by `_recount_fx()` whenever a permanent enters or leaves the battlefield or phases in, so the common lookups skip all of this when nothing needs it. Code that places cards directly (like the tests' `put()`) must call `_recount_fx()`.
  - **All tapping goes through `tap_obj(id, for_mana)`** (payments, tapping by hand, attacking, tap effects, regeneration). Payments use painful sources (City of Brass, a land with Psychic Venom) last.
  - *Mana:* one source can make several mana (Mana Vault, Sol Ring: `{C}{C}{C}` counts as three; before, they weren't used for payments at all), plus Mana Flare and the Urza lands assembled (`extra_mana`). Fellwar Stone makes only colours the opponent's lands could. Gloom taxes spells and abilities (`_tax`, `ability_mana`); the table's X prompt now uses `max_x`, so Drain Life and Soul Burn get the right maximum.
  - *Counters:* any "+N/+M" counter counts toward P/T (`_counter_pt`), so Clockwork Beast's +1/+0 counters now work.
  - *Clone / Copy Artifact:* a pick as it resolves (none allowed); the object takes the copied card's name (`o.orig` keeps the original; it's a Clone again once it leaves).
  - *Untapping:* Stasis, Winter Orb (while untapped), Smoke, Meekstone. Fastbond (any number of lands; 1 damage from the second). Extra combat after main phase 2 (`s.extra_combats`; Relentless Assault casts in main phase 1 fold into the same count). `attacked_turn`, `ctl_turn`, `dealt_opp_turn`, `hit_by` are tracked on objects.
  - *Targets:* "target spell or permanent" (`kind: spell_or_perm`); "with mana value X" (`mv_x`: cast_problem checks X against the target; the computer and the table fill X in from the target).
  - Text changes reuse Balduvian Shaman's `swap` with `cu: false` (Sleight of Mind: colour words; Magical Hack: land types). Arcane Denial's draws use the delayed `fixed_player` ref. `may_pay` can name its payer (Paralyze: the creature's controller).
- **The computer:** smart vs simple still 68% (27 of 40, random decks from the larger pool; decisions avg 67 ms, 95% at the 600 ms budget). Spell Blast/Detonate set X from the target; harmful auras (Earthbind, Creature Bond, Psychic Venom, Steal Artifact, Evil Presence/Phantasmal Terrain, Gaseous Form) go on the opponent's cards; land-type and text-change choices are made against the opponent's colours; Balance only when it helps.
- **Tests:** `staples()` in run_tests.gd, **113 checks** (307 in all). ALL PASSED; test_sealed 35 pass; test_ui passes (one run in five showed a harmless "lambda on a null instance" error from a UI callback after its node was freed; not reproducible). 150 random-deck games with the larger pool: all finished, no stalls or bad states. Per move the engine is ~7% slower in like-for-like games (more to track).
- **Simplified / not yet:** Fireball and Pyrotechnics (dividing damage among several targets needs multi-target casting), Zombie Master / Energy Flux / Farmstead (abilities granted to other permanents), Channel, Sylvan Library, Chain Lightning's copy, Force of Will / Fireblast / Pyrokinesis (alternative costs), Jade Monolith, Personal Incarnation, Island Sanctuary, Nether Shadow (triggers from the graveyard). Winter Orb untaps the first tapped land in play order rather than asking which. Library of Leng always puts an effect-discarded card on top of the library (no choice). Arcane Denial's controller always draws both cards.

## Next stages (from the design doc)
2. **Table and cards on screen:** 3D board, hand fan, drag to cast, targeting arrows, stack view.
3. **Parser waves** to pass mtg_1's coverage, then the remaining sets.
4. **Stronger AI** that searches over snapshots.
5. **Sound and animation**, and import of mtg_1 decks, collection and mats.
6. **Packaging** as a Windows .exe.

## Table top picture (30 Nov 2026)
- **The default** is the user's oak photo, `assets/table.jpg` (1792×1008, their own picture). It's used behind both the pack show and the game table, covering the window with a soft lamp-light vignette shader on top.
- **Override:** a `C:\MTG\table.jpg` or `table.png` takes precedence. The shader-drawn wood is the fallback when there's no picture.
- **Code:** `assets.gd make_table_bg()`. `assets/.gdignore` keeps the Godot editor from importing the folder; the picture is read at run time with `Image.load_from_file`.

## The game table (30 Nov 2026)
- **Files.** `ui/table.gd` is the table and `ui/table_card.gd` is one card on it. Ways in: the **Play** screen (`ui/screen_play.gd`: your deck against an example deck or a sealed deck the computer builds), **Play ▶** in the deck builder, and **Play it on the table ▶** for your sealed-event match (best of three; the result is recorded).
- **Layout** (1600×900 design, on the oak table without the emblem):
  - the computer's portrait at top left, with its hand as card backs across the top;
  - each side's lands at the back and creatures and other permanents in front; auras sit on their creature;
  - a dark middle band with the turn steps and the prompt;
  - the stack at the right with "who → target" labels and target arrows;
  - libraries and graveyard buttons on the right (the button lists the graveyard);
  - your fanned hand at the bottom (a card lifts when you point at it), your portrait at bottom left, and the big button at bottom right;
  - the last six events at the left, plus Log, Concede and Leave.
- **Playing:**
  - Green glow = usable now. Click a land to play it, a spell to cast it (modes and X are asked first, then each target), or a permanent to use its ability (a menu if it has several).
  - Mana is paid automatically by the engine.
  - Attack: click creatures (they step forward), then "Attack with N" (or "All attack"). Block: click your creature, then an attacker; blue arrows show the blocks.
  - Discard: select cards. "You may" questions have Yes/No. Trigger targets work like spell targets.
  - Space presses the big button, Esc or a right-click cancels, and Z zooms.
- **Auto-pass (Arena-style stops).**
  - You get priority on your first main phase, and on your second when you have something to play.
  - When the opponent's spell is on the stack, you only stop if you can respond. On their end step you stop only if you hold something instant-speed.
  - Your own spells resolve without a stop. "Full control" stops everywhere.
- **The computer** is `simple_ai`, paced at 0.35–0.7 s per action, with sounds.
- **Wording.** The feed rewrites the engine's "You casts" as "You cast".
- **The end** shows an overlay (win/lose/draw) with Continue; `finished` emits `{winner, turns, over}`.
- **Testing.** `tests/test_ui.gd` plays three whole games through the table's own click handlers. Screenshots: `tools/shot.gd -- screen=play "do=table:<turn>[:block][:hover]"`.
- **Not yet:** mulligans, a "choose which mana to tap" mode, dragging cards, and animations beyond the cards gliding to their places.

## Open packs: sets grouped by year (30 Nov 2026)
The set list has a gold heading per year (newest first, "▾ 1995 · 4 sets"); clicking a heading folds or opens that year (remembered in settings as `store_shut_years`). "Fold all years" / "Open all" sit above the list. A search shows every matching set regardless of folding. Set names no longer carry the year prefix.

## Keyword rules round (30 Nov 2026): cumulative upkeep, banding, trample, first strike, flying, defender, reach, landwalk, protection, haste, snow
Coverage 38.8% → **42.4% (877 of 2,070)**. `tools/term_report.gd` lists, per term, the cards that mention it, how many are understood and the lines still not.
| term | cards | understood before → now |
|---|---|---|
| cumulative upkeep | 49 | 12 → 14 |
| banding | 44 | 24 → 28 |
| trample | 66 | 21 → 27 |
| first strike | 75 | 49 → 57 |
| flying | 235 | 115 → 125 |
| defender | 53 | 25 → 26 |
| landwalk | 67 | 36 → 46 |
| protection | 42 | 32 → 34 |
| haste | 23 | 9 → 11 |
| snow | 37 | 5 → 12 |
New machinery:
- **Lords** (`anthem` with a `filter` and `kw`): "other Goblins get +1/+1 and have mountainwalk", "wall creatures you control get +1/+0 and have banding", "all creatures have haste", "creatures with flying get +1/+1", "untapped creatures you control get +0/+2". Creature types come from `data/creature_types.json` (422 types from cards_all) via `Parser.creature_type()`; "wall creatures" means Walls.
- **Conditional statics** (`cond`): "self has trample as long as you control a snow land", "has first strike as long as it's attacking", "gets +1/+2 as long as you control a Forest", "enchanted creature has first strike as long as it's blocking and you control a snow land" (`_cond_holds`: attacking/blocking/tapped/untapped; you/an opponent/defending player controls (no) …).
- **Losing and choosing keywords:** "loses flying until end of turn" (`temp.lose`), "gains flying and loses trample", "loses first strike or swampwalk" and "gains your choice of banding, flying, first strike, or trample" (`kw_choice` → `choose` question).
- **Landwalk** generalised (`_walk_applies`): basic types, **snow forestwalk** (snow lands of that type only), legendary landwalk, nonbasic landwalk. Snow-Covered lands count as their basic type everywhere.
- **Protection:** from creatures; an aura falls off a creature that gains protection from it, unless it says "this effect doesn't remove" it (Black Ward, Ward of Lights).
- **Defender:** "can attack this turn as though it didn't have defender" (Walking Wall, Wall of Wonder).
- **Cumulative upkeep:** "pay {B} and 1 life", "sacrifice a land" (scaled by age counters).
- **Snow:** "snow" in filters (snow land, snow swamp), plus legendary / basic / nonbasic; zoom glossary explains snow.
- "creatures with flying don't untap during their controllers' untap steps" (Energy Storm, Blizzard).
- `keywords()` guards against loops (a lord whose filter asks about keywords).
Tests (`keyword_rules()` in run_tests.gd, 28 checks): trample over a blocker and with its blocker removed (and the blocked non-trampler dealing nothing), first strike, protection both ways, flying/reach/vigilance, defender and Walking Wall, swampwalk vs a Snow-Covered Swamp, snow forestwalk vs Forest and Snow-Covered Forest, Goblin King, Black Ward knocking off Unholy Strength, haste and Concordant Crossroads, Polar Kraken's 1 then 2 lands, Fortified Area, Woolly Mammoths with/without a snow land, a Snow-Covered Mountain paying for Bolt, Kird Ape, Radjan Spirit, Urza's Avenger.

## Stronger computer opponent (30 Nov 2026)
- `ai/smart_ai.gd` (same interface as simple_ai: `choose(g, p)`). It looks ahead on copies of the game (`Game.clone()`: deep copy of `s` without the log and move list; the parse cache is shared) and keeps the choice whose position scores best:
  - **main phase / responses:** every castable spell (each mode, each target; up to 16 target combinations) and non-mana ability, played on until the stack has settled (or, in combat, until combat ends), compared with passing (+0.6 needed, so cards aren't thrown away). Lands first, choosing the colour the hand needs most.
  - **attacks:** every group of up to 5 attackers (more: all / the simple choice / all but one), with the opponent blocking.
  - **blocks:** greedy — keep adding the block that improves the result most.
  - In attack and block trials the player may then use a combat trick (`_try_combat`: best of passing and each trick).
  - **questions:** trigger targets, "pay or …", "you may" are tried each way.
  - **score():** life (worth more the lower it is: 0.6/pt above 10, 1.2 from 6–10, 2.5 below 6), creatures (power, toughness and keywords, ignoring end-of-turn boosts and damage), other permanents, lands, cards in hand, delayed draws, poison, a near-empty library; minus what the opponent could hit back with next turn (`_crack_back`), heavily if it would be lethal. Inside look-aheads both sides are played by the simple player.
  - 600 ms thinking budget per decision (best so far is kept). Typical decisions take ~12 ms; 95% under 50 ms.
- **Strength** (`tools/ai_match.gd -- games=60 [decks=examples] [log=<game>]`): beats the simple player 73% with random two-colour decks (60 games) and 67% with the Ice Age example decks (30 games), each deck played from both seats.
- The table's opponent uses it unless Options → **Game** → Computer opponent is set to Casual (setting `opponent`). Sealed-event matches between computer players still use the simple player (an 8-player event would otherwise take minutes).
- Tests: Bolt picks the Hill Giant over Elves; chump-blocks a Craw Wurm only when the damage would be lethal; blocks a Hill Giant with Grizzly Bears and pumps them with Giant Growth; 6 whole games finish.

## Options (30 Nov 2026)
- **Opening:** Esc (when no zoom is open and the table/pack show have nothing to cancel) or the **mtg_2** logo at top left. `ui/options.gd` (overlay, z 2100), `ui/graphics.gd` (presets and applying), settings in `settings.cfg` [graphics].
- **Graphics tab — Quality preset Low / Medium / High / Ultra (Custom when edited):**
  | | Low | Medium (default) | High | Ultra |
  |---|---|---|---|---|
  | Rendering engine | OpenGL | OpenGL | Vulkan | Vulkan |
  | Anti-aliasing (2D MSAA) | off | off | 4× | 8× |
  | Card picture filtering (mipmaps) | plain | smooth | smooth | smooth |
  | Card picture quality (Scryfall) | 488 px | 488 px | 672 px "large" | 745 px PNG |
  | Effects (lightning, sparks, foil, vignette) | low | medium | high | ultra |
  | VSync / fps cap | on / 60 | on / 60 | on / none | on / none |
  | Save power when idle | on | off | off | off |
  Direct3D 12 is also offered. The engine is written to `override.cfg` beside project.godot (with `fallback_to_opengl3`) and needs a restart ("Restart mtg_2 now" button uses `OS.set_restart_on_exit`).
- **Why not DLSS/FSR:** those upscale 3D scenes rendered below screen resolution; mtg_2 draws 2D at full resolution, so there's nothing to upscale, and Godot doesn't ship DLSS. The useful equivalents are MSAA (Godot's 2D MSAA works only on Vulkan/D3D12 — checked: "2D MSAA is not yet supported for GLES3"), mipmaps, sharper scans and frame pacing.
- **Display tab:** windowed / borderless / exclusive full screen, window size (capped to the screen), interface size 80–150 % (`content_scale_factor`), frame-rate counter. **Sound tab:** on/off and master volume.
- Pictures: `images.gd` takes a size ("normal", "large", "png" — PNG saved as .png), generates mipmaps when filtering is on, `peek()` (cache only) and `forget()`. `card_view.gd` uses the chosen quality for cards 180 px wide and up, showing the standard scan until the sharper one arrives.
- Tested on OpenGL and on Vulkan (lavapipe): test_ui passes on both; MSAA visibly smooths the hand fan on Vulkan.

## Zoom shows the printed wording (30 Nov 2026)
- The zoom panel used Oracle text (today's rules wording), which for old cards reads nothing like the picture (Tinder Wall: "Summon Wall … Play this ability as an interrupt" vs "Defender / Sacrifice this creature: Add {R}{R}").
- `ui/printed.gd` (`app.printed`): the first time a set is zoomed, its MTGJSON file `mtgjson.com/api/v5/<SET>.json` is downloaded (to a temp file, parsed on a worker thread), and only `number -> {t: originalText, y: originalType}` is kept in `C:\MTG\cache\_spellbench\printed\<set>.json`. Later look-ups are instant and offline. `set_ready(code)` re-renders an open zoom.
- Zoom: the type line and text are the printed ones; when today's wording differs, a "Today's wording (Oracle)" section follows. Keywords are explained from the printed text, plus old rules words (`OLD_TERMS`: interrupt, mana source, Summon, bury, "remove … from the game", mana pool, fast effect, mana burn); keywords only today's wording has (walls → Defender) are listed under "Keywords in today's wording". Comparison ignores reminder text, the card's own name and "this creature" (`_plain`).
- Confirmed on the PC: fem.json downloaded (187 printings). MTGJSON writes the old tap symbol as "ocT"; the zoom turns it into {T}.

## Set spreadsheet (30 Nov 2026)
- **Collection → "Set spreadsheet" tab** (next to "Cards"; the choice is remembered). Pick any set on the left (tick "All" for sets you own nothing from). `ui/set_sheet.gd` shows every printing in the set (`packs.keys_of_set`, e.g. 383 for Ice Age including the basic-land variants), owned or not.
- Columns: #, Card, Rarity (coloured), Own, Foil, CA$, CA$ foil, My value, Cost (real mana symbols, drawn by `_cost_icon()` from `app.symbols` into one picture per cost), Type, P/T, Artist. Missing cards are dimmed. Click a column title to sort (again to reverse); money columns sort most valuable first. Search box and "Every card / Cards I own / Cards I'm missing". Clicking a row shows the card in the preview pane.
- Summary line: different cards owned of the set's total and %, copies, value of your cards, value of one of every printing, and how many printings are priced.
- **Prices:** opening a set's sheet prices every printing in it through Scryfall `/cards/collection` (75 a request, cached a day); "Update prices" does it again.
- **Export CSV** writes `C:\MTG\exports\<Set name> (<CODE>).csv` (UTF-8 with BOM for Excel) with the rules text added, and opens the folder.
- Collection set buttons now trim long names so the left column stays 290 px wide.

## Fix: Z zoom on the table (30 Nov 2026)
The table raises its cards, arrows and prompts with `z_index` (up to ~350), so the zoom panel was drawn underneath them. `app.zoom()` now puts the zoom at `z_index` 2000 (absolute) and last among the app's children, so it covers everything, with its dim backdrop. Screenshot check: `tools/shot.gd -- screen=play "do=table:10::zoom"`.

## Fix: huge sheet weights (30 Nov 2026)
Newer sets give sheet weights in the trillions (Final Fantasy's Play Booster wildcard sheet totals 1.77e14). `RandomNumberGenerator.randi_range` only covers 32 bits, so past 2^31 the draw overflowed and kept landing on the first cards of the sheet — a Bahamut (often foil) in nearly every Final Fantasy pack. `Packs.below(rng, n)` now builds a 63-bit draw from two `randi()` calls whenever n passes 2^31; all four weighted draws (sheet cards, colour balance, layouts, variable products) use it. Checked: 2.1% of 3,000 Final Fantasy Play Boosters had a Bahamut against 2.2% expected. `tests/test_sealed.gd` now checks four of these big sheets (35 checks).

## Window sizes and the card preview (30 Nov 2026)
- The screen area clips its contents (`_body.clip_contents`), so nothing can slide under the card preview on the right.
- Open packs: product names and descriptions wrap (a long box-set description used to push the quantity box and Open button under the preview).
- **Card preview** button at the top right shows or hides the preview pane (remembered in settings); Z still zooms any card.
- The window scales with `canvas_items` / `expand` (1600×900 design size): any window size or full screen fits, and wider or taller windows get extra room. Checked at 1100×900, 1600×900 and 2560×1080.

## English only (30 Nov 2026)
At the user's request mtg_2 knows nothing about other languages:
- the zoom panel has no "In other languages" section, and `data/extra` carries no foreign names;
- `build_sealed_all.py` skips every non-English printing, the foreign-language-only sets (Renaissance, Rinascimento, Salvat 2005/2011, Challenger Decks 2019 Japan, Japanese promo sets) and language-specific products (the Japanese draft, set, collector and box-topper boosters of War of the Spark, Ikoria and Strixhaven; the Klingon Secret Lair);
- English boosters that had a few Japanese-language cards on a sheet (Strixhaven's Japanese Mystical Archive, Kamigawa: Neon Dynasty and Phyrexia: All Will Be One showcase slots, War of the Spark prerelease planeswalkers, the Core Set 2020 promo pack) now draw only the English cards of those sheets; a slot left with no English card is dropped from the layout.
**Digital boosters are included** (user's choice, 30 Nov): the Magic Online boosters (Masters Editions I–IV, Vintage Masters, Tempest Remastered) and the MTG Arena boosters (Amonkhet/Kaladesh Remastered, Shadows over Innistrad Remastered, Pioneer Masters, Alchemy Horizons: Baldur's Gate, Through the Omenpaths, and the Arena boosters of the paper sets) with their real collation; their names say "Magic Online" or "Arena". Sealed events prefer a paper booster and use a digital one only for a set that never had a paper one.
**Only real products** (user's choice): sets never sold in booster packs (Commander, Duel Decks, From the Vault …) keep just their decks and box sets; no made-up boosters. Digital-only sets that never had boosters of their own (Alchemy, Historic Anthologies) aren't listed.
Result: 350 openable sets, 4,096 products, 1,018 booster types. Up to 36 packs can be opened at once.

## Set symbols and what each set offers (30 Nov 2026)
- `ui/set_icons.gd` (`app.set_icons`): Scryfall set SVGs in `C:\MTG\cache\_spellbench\sets\<code>.svg` (shared with mtg_1). Missing ones download from `svgs.scryfall.io/sets/<code>.svg`, three at a time; a set that borrows another set's symbol is looked up via `api.scryfall.com/sets/<code>` (`icon_svg_uri`). Rendered as a white silhouette so it can be tinted; `loaded(code)` fires when one arrives.
- **Open packs:** each set in the list has its symbol; the set heading shows it large in gold, with a line saying what the set offers ("Booster packs, booster boxes, cases, starter decks …" or "… · never sold in booster packs"). A drop-down filters the list: all sets / sets with booster packs / decks and box sets only. Each product row has a thumbnail: your own pack or starter photo from `C:\MTG\packs` if there is one, otherwise the set symbol.
- 141 of the sets only ever came as decks or box sets (Commander, Duel Decks, From the Vault, Premium Deck Series, Challenger Decks, Secret Lair box sets …), so they have no booster to open. 15 more had packs but no booster box (promo and land-program packs, Signature Spellbooks, Secret Lair packs, Ugin's Fate, Zendikar Rising Expeditions …).

## Every set, and collection filters (30 Nov 2026)
- **Source data.** Pack data comes from **magic-sealed-data** (github.com/taw/magic-sealed-data, updated 18 Nov 2026): every booster with its sheets already resolved to exact printings and weights. It's exported from the same collation research as before, so the early sets are unchanged. Running magic-search-engine's own Ruby code to resolve queries was blocked as untrusted downloaded code, and this data export avoids needing it.
- **Sheet kinds.** `fixed` was added (cards included every time). Foils are opened as `set:number#f`; etched foils as `#e`.
- **Products.** Boxes, cases, bundles and displays nest products. Bundles and theme or two-player decks open their real decklists (`deck_index.json`). Promo cards open as fixed cards. "Variable" products pick one sub-product by its chance. Digital-only boosters (Arena, MTGO) and MTGO redemption are left out.
- **Open packs.** The set list is newest first, with a search box (name, code or year). Product descriptions count what's inside. The odds panel lists each pack's layouts (with their share) and, per sheet, the odds per pack for each rarity and foil group.
- **The show.** Mythic and special cards get the electric finale too; a foil counts as rarer than its plain version. Foils shimmer (`card_view.gd` foil shader). Decks open like starter boxes.
- **Sealed events.** The format is "Starter + 2 boosters" where starters existed, otherwise 6 Play / Draft / regular boosters (never Collector, Set or Promo boosters).
- **Collection screen:**
  - The set list shows only sets you own cards from, unless "All" is ticked, with a search box.
  - Filters: text, colour, rarity (now including mythic and special), type (including Planeswalker and Battle), mana value, foil or non-foil, and minimum value (CA$1/5/20/100).
  - Sorting: name, **most valuable first**, rarity, newest or oldest set, mana value.
  - Owned cards show one tile per printing, with foils separate; each tile shows its CAD price.
  - "Worth ≈ CA$…" totals what's shown. "Update prices" looks up every owned printing through Scryfall `/cards/collection` (75 per request), cached for a day. Choosing "Most valuable first" starts the lookup automatically.

## Several collections (29 Nov 2026)
- **Controls.** The Collection screen has a collection picker plus four buttons:
  - **Save as…** keeps a copy under a new name and carries on with the copy.
  - **New** starts an empty collection; the current one stays saved.
  - **Empty…** removes every card from the current collection, after a confirmation.
  - **Delete…** deletes the saved collection, after a confirmation.
- **Storage.** Each collection is its own file: `user://collections/<name>.json` (on Windows `%APPDATA%\Godot\app_userdata\mtg_2\collections\`). The one in use is remembered in `settings.cfg`. An older single `collection.json` becomes "My collection" the first time.
- **Where cards go.** Packs you open and sealed pools you keep go into whichever collection is in use.
- **Code.** `app.gd`: `collection_names`, `active_collection`, `switch_collection`, `save_collection_as`, `new_collection`, `purge_collection`, `delete_collection`. `collection.gd`: `clear()`.

## Pack opening show (29 Nov 2026, revised the same evening)
- **Files.** `ui/pack_ceremony.gd` runs the show, `ui/sfx.gd` holds the sounds, `ui/assets.gd` finds your pictures and `ui/zoom.gd` is the Z zoom.
- **The table.** An old oak table drawn by a shader: planks, grain, knots, worn seams and warm lamp light. A faint burned ring of five mana-coloured studs sits in the middle.
- **Sequence:**
  1. The pack drops in with a foil shine. Click or press Space to tear it open.
  2. The cards are dealt face down.
  3. **You turn them over**, one per click (or Space, Enter or →): commons first, then uncommons. A counter shows "Commons 6 of 11 · 8 to go before the rare". "Turn over the rest" flips everything up to the rare.
  4. **A rare (or rarer)** gets the electric finale. On the next click it moves to the centre and charges up for about 3.4 s: blue and gold glow, lightning crawling over it and reaching further, shaking, a drumroll with a rising electric hum and zaps.
  5. Then it flips with a thunder crack, a blue-white flash, 14 bolts thrown to the screen edges, rings, gold rays and sparks. Its name and odds appear, and it settles back after about 3 s.
  6. A pack without a rare (Arabian Nights, The Dark and so on) ends with a normal flip of its last card.
- **Starter decks.** The box lid lifts off. The first click turns all the basic lands over together, then one card per click; "Turn over the rest" helps here.
- **"Quick"** turns the cards over by themselves; **"Off"** skips the show.
- **Z zoom.** Point at any face-up card anywhere in the app and press Z. The card appears large where it sits, with a reading panel on the side that has room. The panel shows:
  - cost, type, rules text and P/T;
  - flavour text for that printing;
  - keywords explained;
  - rarity, set and number, the print-sheet copies, pack odds for that printing and for any version;
  - artist, how many you own, and how much the rules engine handles.
  Z, Esc or a click closes it. The flavour text comes from `data/sealed_early.json` (printing field `flavor`, rebuilt by `tools/build_sealed.py`).
- **Rounded corners.** Card scans have square white or black corners. `images.gd round_corners()` cuts real-card rounded corners (radius 5% of the width, antialiased) into every picture and the card back as it loads, so the corners are see-through.
- **Your pictures, read at run time and never bundled:** `C:\MTG\cardback.png`, and `C:\MTG\packs\<Set name>\*.jpg` with mtg_1's naming rules.
- **Testing.** The show is stepped by `advance(dt)`. Screenshots use `tools/shot.gd -- screen=store "do=show:ice:Ice Age Booster Pack:<seconds>:<clicks>[:zoom:<n>]"`.

## Zoom panel details (29 Nov 2026, late)
- **Mana symbols.** `ui/symbols.gd` shows Scryfall's symbol SVGs from `C:\MTG\cache\_spellbench\symbols\` (mtg_1's cache), loaded with `Image.load_svg_from_buffer`. Missing symbols download from `svgs.scryfall.io/card-symbols/<S>.svg` into the same folder; a coloured disc stands in until then. `symbols.append(rich_text_label, bbcode)` turns every `{X}` into its picture.
- **Keywords.** A keyword is explained only when it's a whole word in the card's rules text (regex word boundaries). This fixed "ante" matching inside "enchanted". Added menace, fear, lifelink, deathtouch, hexproof, indestructible and flash.
- **Sections** (the panel scrolls with the mouse wheel; text can be selected):
  - **The card.**
  - **Pulling it from a pack.** Print-sheet copies; odds per booster and starter deck, for this printing and any version; expected copies per box, or the chance of at least one.
  - **Value (Canadian dollars).** `ui/prices.gd` takes Scryfall's daily price for that exact printing (TCGplayer market, USD) and converts it with the Bank of Canada Valet daily USD→CAD rate. It shows near-mint and foil prices and a link to the card on Scryfall. Both are cached for a day in `user://prices.json`.
  - **From the records.** First printing, every set it was printed in, art versions, artists, Reserved List, banned/restricted status in Vintage, Legacy and Premodern with dates, ante.
  - **Official rulings** (dated) and **Cards that mention it**.
- **Background data.** `data/card_extra.json` is built by `tools/build_card_extra.py` from the magic-search-engine index (mtgjson printings, WotC rulings, B&R history). Only facts in the data are shown; there's no hand-written trivia.

## Card pictures
- **Lookup order.** Pictures are looked up in `C:\MTG\cache\<set>\normal\<number> <name>.jpg` first. That is mtg_1's cache with the same file naming, so pictures you already have are reused.
- **Downloads.** Missing pictures come from Scryfall (`/cards/<set>/<number>?format=image`), at most 3 at a time and about 8 a second, and are saved into the same cache.
- **Offline.** Without a connection, cards are drawn as stand-ins showing name, cost, type, text and P/T. These are mtg_2's own design, not WotC frames.
- The pack backs on the opening screen are mtg_2's own design too.

## Ground rules carried over from mtg_1
- Personal use only.
- WotC art, the card back, pack photos and the soundtrack stay out of the project.
- API keys are never written to files.

## Update 25 — Ice Age playtest decks (not yet installed: laptop offline)
- decks/ice_age_rg_stampede.txt and decks/ice_age_wb_knights.txt: 65-card Ice Age decks built only from engine-supported cards (import via Decks → paste text).
- tools/playtest.gd: `a=deck b=deck seed=N first=0|1 out=file`. Strong AI on both sides; full log with deck lists and life totals per turn.
- Fixed in smart_ai `_priority`: outside combat with an empty stack the baseline is the current board (was "pass", which ran into the opponent's draw and made any free activation look good → endless Hyalopterous Lemure {0} loop).
- engine: one-card discard now names the card (or says the hand is empty); "Game over" logged once.
- 10-game series: Red-Green 6, White-Black 4. Tests ALL PASSED; smart vs simple 23/30.

## Update 26 — lessons from the Ice Age playtests (30 games)
What the games showed, and the fix for each:
- **Dark Ritual never cast** (0 in 30 games): the look-ahead saw only the lost card. `smart_ai._is_ritual` / `_try_ritual`: a mana-only spell is scored by the best spell its mana pays for right after. Now cast ~9 times per 30 games.
- **Attackers never used tricks before blocks** (Hyalopterous Lemure's {0}: flying used once): `_try_combat` → `_combat_rest(g, p, done, before_blocks)`; after attacking, abilities/spells that give a keyword (`_gives_keyword`) are tried in the declare-attackers step, then the usual after-blocks trick. Lemure now flies over ~11 times.
- **No double-blocks anywhere:** simple_ai `_gang_block` (two blockers that together kill an attacker worth more than the one it can take; trample excluded; first strike respected) and `_strikes_first` in single-block survive/kill checks; smart_ai `_blocks` tries blocker pairs after the greedy singles. 14 gang blocks in 30 games (was 0). Because the look-ahead's model defender now gang-blocks, the strong player stops walking into them.
- **Simple player bounced its own Blinking Spirit every turn** (ability with `bounce` of `self` counted as "harmful to the opponent"): self-aimed effects no longer count.
- Decks: Shatter → 4th Giant Growth, Disenchant → 4th Dark Banishing (neither had a target in this matchup).
- Tests: +5 in `smart_ai()` (Rally after blocking, Dark Ritual into Legions of Lim-Dûl, Lemure flies over Wall of Stone, simple and smart double-block a Hill Giant). ALL PASSED; test_sealed and test_ui pass.
- Strength: smart vs simple 80% (random decks). With the example decks 53–57% with 4 sixty-turn draws: board stalls where the red example deck holds only unsupported cards (Lava Burst, Incinerate, Pyroblast, Jokulhaups) — fixed by the pending "staples first" work, not the AI.
- `tools/playtest.gd` also prints final hands and takes `debug=1` (logs untapped blockers at each block). `tools/ai_match.gd log=<n>` prints end boards.

## Update 27 — answering an outside critique of game 4
Checked against the log and the seeded draws (seed 4): the critique was right that Giant Growth was used badly and that Knight of Stromgald attacked into Gorilla Pack; wrong about the Order's first strike on turn 11 (all 5 of White-Black's lands were spent on its own turn 10), about turn 17 (a lone 1/1 Elves into three untapped blockers, life 3–2), about removal (no Dark Banishing was drawn that game; 15–22 cast per 30-game series) and about activations (dozens per series).
- **Tricks wait for blocks:** in begin-combat/declare-attackers with an empty stack, smart_ai scores passing *and* each candidate with `_try_then_combat` (play on with the after-blocks trick still available, via `_combat_rest`). Giant Growth before blocks went from routine to 1 of 13 casts; Lemure's flying (which only helps before blocks) still fires.
- **Simple blocking rewritten** (it is also the look-ahead's model of the defender): ranks every block — safe-and-kills, safe, fair trade — and treats a band as one unit whose total power hits the blocker (with the attacking player spreading the blocker's damage); lethal chump blocks afterwards; no gang blocks on bands.
- Deck: Gorilla Pack (can't attack a deck without Forests) → Pygmy Allosaurus (swampwalk vs White-Black).
- Tests +2 (Growth held until blocks; Pack blocks the lone Knight rather than the band). ALL PASSED; sealed and UI pass. Smart vs simple 80%. Series: White-Black 18, Red-Green 12.

## Fix: doubled message at the start of a match (30 Nov 2026)
`table.gd start()` showed "You go first" and, one frame later, `_process` showed turn 1's "Your turn" in the same place, so the two overlapped. The opening message now stands in for turn 1 (`_last_turn` set at start), `_banner()` replaces any message still fading (`_banner_label`), the wording is fixed ("Computer goes first", was "Computer goes go first"), and the message sits on a dark rounded strip just below the step bar and hint line.

## Update 29 — "do all 4" (30 Nov 2026, evening)
### 1. Every card in the five Ice Age example decks now works (33 cards)
- `parser/card_scripts.gd`: hand-written readings of Oracle lines too particular for the general rules (like Forge's card scripts). `Scripts.lookup(line)` returns a fragment (`spell` / `abilities` / `statics` / `set` / `mode`) merged by `parser._merge_script`; modal "•" lines are looked up too.
- New engine ops: plow (Swords), boon + boon_counters (+0/+1 counters; Sacred Boon), link_sac (Kjeldoran Guards: sacrificed when that creature leaves this turn, `s.links`), recolor_text (Balduvian Shaman: per-object `swap` → `_parsed_swapped`, gains cumulative upkeep {1}), hand_to_top (Brainstorm, `_ask_to_top`), arrange_top (Portent; then keep/shuffle), look_hand (Clairvoyance), return_self (Ashen Ghoul), sac_pick (Kjeldoran Dead, Pox), necro (face-down exile, back at your end step, `s.necro`), consult (Demonic Consultation: choose a name), pox_life, marton, fight1 (Karplusan Yeti), tap_all_lands (Power Sink).
- Options on existing ops: damage `no_regen` (Incinerate), `no_prevent` (Lava Burst, via `_no_prevent`), `drain` (Soul Burn), `if_target_snow` (Icequake); bounce `with_auras` (Word of Undoing); counter_unless `x_cost` + `tap_lands`; discard / sac_pick `third` (Pox).
- New statics: control_enchanted (Binding Grasp, Dance of the Dead; SBA moves the creature between battlefields), bound (aura leaves → creature sacrificed), skip_draw, discard_exile (`discard_card()` used by every discard), aura_extra_mana (Wild Growth: `extra_mana()`, payment plan counts the bonus), aura_lure (forced blocks in `_do_block`). New trigger blocks_flyer; "noncreature" cast triggers (Mystic Remora); delay `next_end`.
- Activated-ability fields: `zone: graveyard`, `needs` (combat, def_no_snow, snow_mountain, your_upkeep, above3 → `_need_problem`), `once`. Dance of the Dead (`reanimate`): cast with no target, choose a creature card in any graveyard on resolution (pick slot `dance`). Soul Burn's X is paid in {B} (`cast_cost`, `max_x`; red can't pay X — a simplification).
- AI: graveyard abilities and sacrifice-mana abilities (Orcish Lumberjack, per combination) as candidates; mana abilities count as rituals; Necropotence's pending cards scored (2.0 / 1.5 / 1.0 by hand size); Simple answers consult / recolor / keep-or-shuffle.
- Tests: `example_deck_cards()` (52 checks). Coverage 42.5% → **44.2%** (915/2,070); Ice Age 44% → 53%. `tools/deck_gaps.gd` lists any example-deck card the engine can't fully play (now none).
- Remaining 60-turn draws with the example decks are real stalls: Circle of Protection: Red against the mono-red deck, or both players flooded.
### 2. Keeping mana open
`smart_ai._reserve_value`: on its own turn, untapped mana that could pay for an instant in hand (1.2) or for instant-speed combat/protection abilities (0.6 each, up to 2) adds to the score. 60 games each: 68% with vs 67% without (neutral-positive); kept on. `tools/ai_match.gd` now takes `reserve=0|1`, `old_pool=1`, `trace=1`. Baseline vs the simple player is ~67% now (the random-deck pool grew).
### 3. Table: mulligans, tapping lands by hand, dividing banding damage
- Engine: `begin_mulligans()` (London: starting player first; `mulligan` / `keep {bottom}` moves; pending "mulligan"); `mana {id, color}` move taps a land into the pool (paid first by later spells; `pool_text`); banding division by hand for players with `manual_split`: `_ask_split()` asks before damage (question kind `split`, answer `{split: {id: n}}`), `_chosen_split()` uses it.
- Table: Keep / Mulligan buttons, then click the cards for the bottom (blue glow); clicking your untapped land taps it (colour chooser for duals), floating mana shown by your portrait ("Mana RG"); a split box with − / + per creature, Assign when all is placed. Choose boxes wrap for long lists (Demonic Consultation). Log grammar for "You keep / mulligan / put / their→your".
- Options → Game: Mulligans On/Off, Banding damage "I divide it" / Automatic (settings `mulligans`, `split_by_hand`).
- Simple AI mulligans 0–1 or 6–7 land hands (twice at most) and bottoms extra lands or the dearest spells.
- Tests: `table_rules()` (16 checks) and 7 table UI checks; the UI test's three games now go through mulligans and choose questions.
### 4. Windows .exe
- `export_presets.cfg` ("Windows Desktop", pck beside the exe; data/*.json included; tests/tools/assets excluded), `icon.png` / `icon.ico` (mtg_2's own design: two cards and five coloured pips), `tools/build_exe.sh` (needs the 4.3 Windows release template in ~/.local/share/godot/export_templates/4.3.stable; only windows_release_x86_64*.exe were extracted from the official 4.3 tpz).
- rcedit isn't used: `tools/patch_exe_icon.py` writes the icon over the template's icon images at identical byte sizes and renames "Godot Engine" to "mtg_2" in the version strings.
- Install: `mtg_2.exe` + `mtg_2.pck` into `C:\MTG\mtg_2\`. The exe finds C:\MTG one level up (as before), reads `override.cfg` beside itself, and the oak photo from `assets/table.jpg` beside itself. Saves stay in %APPDATA%\Godot\app_userdata\mtg_2.

## GitHub (30 Nov 2026)
Private repository **github.com/Renock82/mtg_2**, branch `main`. The project folder is the clone (remote `origin`). `.gitignore` keeps out `.godot/`, `build/`, `override.cfg`, `exports/`, `.env` and the personal pictures in `assets/` (the oak table photo). Commit after each piece of work and push with `git push`.

## Installers (30 Nov 2026)
`tools/build_installers.sh` (env GODOT, VERSION) builds into build/:
- **mtg_2-setup.exe** — Windows 10/11, NSIS (`installers/windows/mtg_2.nsi`, `makensis` from Ubuntu's nsis package). Per-user (no admin), default `C:\MTG\mtg_2`, Start-menu shortcut, optional desktop shortcut, Settings → Apps entry (HKCU), "Start mtg_2 now" at the end. Uninstall removes only mtg_2.exe/.pck/icon/shortcuts; C:\MTG and saves stay. Unsigned, so SmartScreen asks once ("More info → Run anyway").
- **mtg_2-linux.tar.gz** — unpack, `./install.sh [MTG folder]` (no root): laid out like Windows — MTG folder `~/Games/MTG`, program in `~/Games/MTG/mtg_2`; `~/.local/bin/mtg_2`, menu entry (Games), icon; `~/Games/MTG/mtg_2/uninstall.sh` keeps the MTG folder and saves. Tested here: install, launch, uninstall.
- Linux export preset "Linux" (template `linux_release.x86_64` from the official 4.3 tpz).
- **The MTG folder** is now decided in one place, `ui/paths.gd home()`: `MTG_HOME` if set; from source the folder above the project; installed, the folder above the program's own on both systems (C:\MTG; ~/Games/MTG). Saves: Windows %APPDATA%\Godot\app_userdata\mtg_2, Linux ~/.local/share/godot/app_userdata/mtg_2.

## Playable computer decks and the Ice Age / Mirage commons (1 Dec 2026)
- **Coverage:** 1,054 → **1,086 of 2,070 (52.5%)**; weighted by printings 76% → 76.8%. By what you'd actually open (common 1, uncommon ⅓, rare ⅛): **Ice Age 64.5% → 72.8%, Mirage 61.3% → 70.0%.** New tool `tools/set_gaps.gd -- set=ice [top=40] [lines=40]` ranks one set's blocked cards and lines that way, which is what matters for that set's sealed games.
- **Computer decks:** `Deck.engine_gap(card)` / `Deck.playable(card)` apply the coverage test (every line read and `Game.support_problem` clear). `auto_build` takes its spells from fully playable cards first and only then from the rest; `rating()`, the nonbasic-land pick and the deck stats' "fully automated" count use the same test (before, they only asked whether the parser had read the text). Computer sealed decks now carry on average (10 pools each): Ice Age 4.3 → **0** partly playable cards, Mirage 3.8 → **1.1**, Fourth Edition 0.8 → 0.
- **Card preview** says why a card is partial: "partly automated (not read: <line>)" or "(the engine can't do this yet: <what>)".
- **Rules added:** menace (keyword; a lone blocker is refused); `max_one_blocker`; `cant_block_color`; `cant_be_blocked_by` with `if_def_snow`; `aura_attack_alone`; `aura_color`; temp flags `no_combat_dmg_by` / `no_combat_dmg` in combat damage; ops `no_regen`, `color_until` (until end of turn, "" = colorless), `tinker`; event `enchanted_dealt` (enchanted creature *is dealt* damage; `enchanted_dmg` remains "deals damage"); ref `target_obj` (the object targeted earlier in the same spell, for "untap target creature. it gets …"); amounts `target_mv`, `if_snow_swamp`, `other_attacking_named`; filters `not_attacking`, `blocked_by_src` / `blocking_src` (remembered in `combat.left_blocks` when the source is sacrificed as the cost), `on_creature`; damage `if_target_nonbasic`; prevent `bonus_color` / `bonus_amount`.
- `Game.block_set_problem(blocks)` is checked when blocks are declared (the table shows the reason); `Game.legal_blocks()` and `Game.legal_attackers()` clean up the computer players' choices.
- **Cards** (scripts in `card_scripts.gd`): Imposing Visage, Searing Spear Askari, Stalking Tiger, Gibbering Hyenas, Arctic Foxes, Errantry, Grave Servitude, Warning, Foxfire, Alarum, Touch of Death, Essence Filter, Arenson's Aura, Tinder Wall, Wall of Corpses, Urborg Panther's first ability, Divine Offering, Pyric Salamander, Raging Spirit, Reality Ripple, Seedling Charm, Lim-Dûl's Cohort, Orcish Healer, Elvish Healer, Goblin Tinkerer, Choking Sands, Binding Agony, Seizures, Gangrenous Zombies, Aurochs.
- **Fixes:** `_act(..., {"sac_self": true})` put `sac_self` on the ability instead of its cost, so Tormod's Crypt was never sacrificed. The zoom panel's price lookup now calls a method instead of a lambda that uses `self`: Godot 4.3 can't tell when a lambda's object was freed, which caused test_ui's occasional "lambda on a null instance" error (`prices.gd _alive()`).
- **Tests:** `commons_round()` in run_tests.gd (41 checks; **348 in all**, ALL PASSED, 150 simulated games: 148 won, 2 turn cap, 0 stalls, 0 bad states); test_sealed 35 pass; test_ui 50 pass (clean in 5 runs).
