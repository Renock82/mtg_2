# Spellbench Web: versions

Every version is one self-contained `spellbench.html`. The newest is always `web/spellbench.html`.
Each earlier version stays next to it, untouched, as `spellbench-web-<version>.html`, and
`versions.json` lists them for the Versions screen in the app (Spellbench menu → Versions).
Each version is also a branch on GitHub, `release/web-<version>`.

## 1.1.1 · 10 December 2026 · The version number on screen

**The version in use is on screen.** At the top left: next to the Spellbench name in the site bar, and
under the Spellbench logo at the whole-screen table, where the site bar is hidden. A copy opened under
its archive name shows its number in amber, with the words "earlier version" next to the name.

**The update note looks back as far as it needs to.** The note that appears the first time a version
runs, and the Versions screen behind its "What's new" button, cover every version since the one last
used in that browser, not only the newest. Someone who goes from 1.0.0 straight to 1.1.1 still gets
the introduction to the 1.1.0 table. The Versions screen also lists what each earlier version brought.

Kept compatible: no new browser-storage keys and nothing new in a saved game. The site bar is about
50 px wider, so it wraps to two rows in windows narrower than about 900 px (it was about 850 px).

## 1.1.0 · 10 December 2026 · The table pass

**Sound on the table.** Draws, lands, spells (each colour has its own voice), abilities, counterspells,
attacks, blocks, hits to creatures and to players, life gain, deaths, exile, tokens, taps, turns,
winning and losing. All of it is made with Web Audio; nothing is recorded. Volume and an off switch
are under Spellbench menu → Sound and effects, and on the speaker button at the table.

**Impact and motion.** Attackers step forward and lunge at what they hit; hits flash, throw sparks,
show their damage and shake the table; creatures that die break apart where they stood; spells stay
on the stack while a bolt flies to each target; cards the opponent draws and casts come out of their
hand; life totals count up and down; each turn opens with a banner, and the game ends with one.
The computer waits for what is on screen before it moves on. Motion has three settings: Full,
Simple (cards only glide, as in 1.0) and Off. A system set to reduce motion starts at Off.

**The match gets the whole screen.** The site bar steps aside during a game (the Spellbench logo at the
top left of the table opens the menu, which also leads to the other screens). Cards are sized to the
window, the two battlefields always share the height equally, the stack is large enough to read, the
hand is bigger and rises when you point at a card, and F switches full screen. Windows smaller than
980 × 560 keep the 1.0 layout. The whole-screen layout can be switched off under Sound and effects.

**Versions.** The Versions screen shows what is new, lists the earlier versions found next to
Spellbench, opens one, and can make Spellbench always start with one. The first time a new version
runs it backs up your decks, collection and saved game through the launcher before anything else.

**Fixed along the way.** The hover preview and the Ctrl magnifier follow the pointer again (in 1.0
they sat in the top-left corner); at the whole-screen table the preview of a card in your hand sits
beside the hand instead of over it, and a preview no longer stays behind when its card leaves. A targeted spell the referee refuses no longer leaves the table
asking for a target. A permanent whose ability is on the stack no longer glides back from the stack.

Kept compatible: one new browser-storage key (`sb.fx`, the sound and effects settings) and one new
field in a saved game (`fxj`, the referee's notes on who dealt damage to what, read once by the
table). 1.0.0 ignores both.

## 1.0.0 · 9 December 2026 · First numbered version

Everything Spellbench Web did on that day: the deck builder, collection and sealed openings, the
referee for every format, the Arena-style table, the computer opponent, watch mode, table mats,
music and backups.

---

## Going back to an earlier version

In the app: Spellbench menu → Versions → **Open** next to the version, or **Always open** to have
Spellbench start with it every time (a notice at start lets you return to the newest).
All versions use the same decks, collection, saved game and settings.

By hand: while the launcher is running, the address `http://localhost:8765/spellbench-web-1.1.0.html`
opens 1.1.0 directly, and `spellbench-web-1.0.0.html` opens 1.0.0. The files are in `C:\MTG`.

From GitHub: `git checkout release/web-1.1.0 -- web/spellbench.html` brings that version's file back
(any `release/web-<version>` branch works the same way).

## Releasing a version (for whoever works on this next)

1. Build the new `spellbench.html` with its number and date in `APP` and a new first entry in
   `CHANGES` (both near the top of the "table pass" block in the script).
2. Copy the `web/spellbench.html` that is being replaced, unchanged, to
   `web/spellbench-web-<its version>.html`.
3. In `web/versions.json`, add the new version first and point the previous one at its archived file.
4. Add a section at the top of this file.
5. Run `python3 web/tests/run_all.py`.
6. Commit to `main`, then `git branch release/web-<version>` and push both. (Tags cannot be pushed
   from a Claude session; branches can.)
7. Copy `spellbench.html`, the new `spellbench-web-<old>.html` and `versions.json` to `C:\MTG`.

Rules that keep going back safe:
- Never edit an archived `spellbench-web-*.html`.
- Only add browser-storage keys; never change what an existing `sb.*` key means.
- Anything added to a saved game must be something older versions can ignore.
- All URLs in the app stay relative, so an archived copy runs from the same folder.
