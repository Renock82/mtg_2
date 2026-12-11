# Spellbench Web: versions

Every version is one self-contained `spellbench.html`. The newest is always `web/spellbench.html`.
Each earlier version stays next to it, untouched, as `spellbench-web-<version>.html`, and
`versions.json` lists them for the Versions screen in the app (Spellbench menu → Versions).
Each version is also a branch on GitHub, `release/web-<version>`.

## 1.1.4 · 10 December 2026 · Pictures ahead of time

Asked for so that cards are not blank while their picture is on its way, which shows most on a fresh
install with an empty cache folder.

**A set's pictures in one go.** On the Sealed screen every row of the product list has "Download the
pictures of <set>". It reads the set's card list (the same request the pack opener makes, so packs of
that set then open without another one), and asks the launcher to keep the everyday picture of every
card, one after another, 100 ms apart. The row shows how far it is, has Stop, and carries on later
where it left off; a picture that is already kept costs nothing. What was fetched is noted in
`localStorage['spellbench.setdl']` (housekeeping, not in backups: it describes the cache folder of
this computer).

**A game fetches its decks' pictures.** When a game is on the table (new or resumed), the everyday
pictures of every card in both decks are asked for in the background, through the launcher, so a
card is there before it is drawn. Without the launcher the browser fetches them instead.

Scryfall's rules on this, as read on 10 December 2026: its picture hosts have no request limit, and it
asks applications to keep what they download. The card list of one set is two to four requests, sent
half a second apart like every search.

Not tested against the real launcher or the real Scryfall: `tests/preload.py` runs against stand-ins.
The launcher was not changed. It handles one request at a time, so while it fetches a picture other
requests wait a moment; that is why pictures are asked for one by one with a pause in between.

Kept compatible: one new housekeeping key, nothing new in decks, collections or saved games.

## 1.1.3 · 10 December 2026 · The Magic card back, and Scryfall's new pictures

**The card back.** The zip for new players has no `cardback.png`: the Magic card back is Wizards of the
Coast's artwork and stays out of everything that is handed on, like the card pictures. So that a new
player still sees it, Spellbench now loads it from Scryfall when no card back of the player's own is
next to it (`https://backs.scryfall.io/normal/0/a/0aeebaf5-8c7d-4636-9e82-8c27447861f7.jpg`, the
`card_back_id` every ordinary card carries). The order is: `cardback.png`, `.jpg` or `.webp` in the
Spellbench folder, then Scryfall's, then the back drawn in the stylesheet. The launcher does not keep
a copy (it only keeps files from the card and symbol hosts, and was not changed); the browser does.

**Scryfall's pictures change on 1 January 2027.** Scryfall announced that most JPEG versions stop
then (`small`, `large`, `art_crop`, `border_crop`); only the `normal` JPEG stays, and WebP versions
under new names take over (`display` for `large`, `art` for `art_crop`, `grid` for `normal`).
Spellbench used `large` for the zoom and `art_crop` for deck tiles. From this version:
- The zoom asks for `display` (WebP) first, then `large`, then the everyday picture.
- Deck tiles ask for `art` (WebP) first, then `art_crop`.
- The everyday picture is still the `normal` JPEG; if that address ever fails, `grid` (WebP) is tried.
- A card's saved address gives the others (same path, other version name), so decks and collections
  saved earlier need no update. Cards fetched from now on read `normal`, `jpeg` or `grid` for the
  picture and `art` or `art_crop` for the crop, whichever Scryfall offers.
- Kept copies: WebP files are kept as `.webp` beside the existing `.jpg` files in `cache/`, and a kept
  copy of either kind is used before anything is downloaded.

What this rests on: Scryfall's own announcement could not be opened from here; the names and the date
come from its search summary and from three projects that have already switched. The new addresses
of `display` and `art` are derived from the pattern of the others. If one is wrong, the old address
is still tried, so until the end of 2026 nothing is lost either way; it should be checked against the
real service before then. `tests/pictures.py` runs all of this against a stand-in.

Kept compatible: no new storage keys, no new fields on saved cards.

## 1.1.2 · 10 December 2026 · Ready to hand to another player

Made so that Spellbench Web can go to someone else as a zip (`tools/make_zip.py`, see "The zip for new
players" below).

**A first start is a welcome.** A browser that has never held Spellbench data gets a short welcome
(what to click first, where pictures come from, where decks are kept) instead of the update note, and
no backup of nothing. The note steps aside when a match takes the screen.

**No fixed folder.** Backups and Music said `C:\MTG\backups` and `C:\MTG\soundtrack`; they now say
"the backups folder next to Spellbench". The launcher always served whatever folder it sits in.

**About Spellbench Web** (Spellbench menu, and a link under the decks): version, the unofficial
fan-content notice, the licence (GNU GPL version 3, no warranty, with links to `LICENSE.txt` and
`NOTICES.txt`), and the projects Spellbench is built on.

**Polite to Scryfall.** Scryfall's limits are 2 requests a second for searches, lookups by name and
card collections, and 10 a second for the rest. Spellbench sent everything 110 ms apart. Those three
kinds now go out 520 ms apart; a set download or a long import takes a second or two longer. If
Scryfall answers 429 (too many requests), Spellbench says so, waits half a minute and tries once
more by itself.

**Whose art it is.** A deck tile shows a crop of a card's art, so it now names the artist (Scryfall's
image guidelines). Cards saved before this version carry no artist; their tiles name the card.

Kept compatible: one new field on saved cards (`artist`), which earlier versions ignore. No new
browser-storage keys.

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
opens 1.1.0 directly, and the other `spellbench-web-<version>.html` files likewise. They are in `C:\MTG`.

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
7. Copy `spellbench.html`, the new `spellbench-web-<old>.html` and `versions.json` to `C:\MTG`
   (and `LICENSE.txt`, `NOTICES.txt` or a read-me, if they changed).
8. If the new version should go to other players: `python3 web/tools/make_zip.py`.

## The zip for new players

`python3 web/tools/make_zip.py` writes `dist/Spellbench-Web-<version>.zip` (the `dist` folder is not
kept in git). It holds one folder, "Spellbench Web": `READ ME FIRST.txt` (from `package/`, with the
version filled in), the launcher, `spellbench.html`, `LICENSE.txt`, `NOTICES.txt`, a `versions.json`
that lists only this version, the `forge` card scripts, and the read-mes of `mats`, `packs` and
`soundtrack`. `--with-earlier` also packs the earlier versions.

What must never be in it, and is refused by file type: card pictures, the picture cache, mats, the
card back, pack photos, music, backups. (Asked on 10 December why `cardback.png` was missing: it is
Wizards' artwork, so the app fetches the card back from Scryfall instead, see 1.1.3.) They are personal material and stay on the PC. Keys for AI
opponents live only in the browser and are in no file.

Because the Forge card scripts are under the GNU GPL version 3, a copy that goes to someone else
goes under that licence as a whole (decided 29 November 2026). The zip carries the licence text, the
notices, and the app's own source (`spellbench.html` is the source). The MIT notice of the booster
data is in `NOTICES.txt`. `tests/package.py` checks all of this and then starts the unpacked copy in
an empty browser.

Not covered: Mac and Linux (the launcher is Windows PowerShell), and a start on real Windows, which
no test here can do.

Rules that keep going back safe:
- Never edit an archived `spellbench-web-*.html`.
- Only add browser-storage keys; never change what an existing `sb.*` key means.
- Anything added to a saved game must be something older versions can ignore.
- All URLs in the app stay relative, so an archived copy runs from the same folder.
