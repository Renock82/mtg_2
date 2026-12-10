# Spellbench Web
The browser version of Spellbench: deck builder, collection, sealed pack opening and a refereed
play table, all in one file, `spellbench.html`. The Godot version at the top of this repository
is Spellbench Desktop.

Unofficial fan content. Card names and rules text belong to Wizards of the Coast; no card art, card
backs, pack photos or music are included here, or in the zip made from it.

## What's here
- `spellbench.html`: the whole app, newest version. Its number is shown at the top left of the app
  and is the `latest` entry of `versions.json`.
- `spellbench-web-<version>.html`: every earlier version, unchanged, so you can go back.
  `versions.json` lists them for the Versions screen in the app; `CHANGELOG.md` says what each
  version brought and how a version is released.
- `Start Spellbench Web.bat` and `spellbench-server.ps1`: the launcher and its small local server.
- `LICENSE.txt` (GNU GPL version 3) and `NOTICES.txt`: the licence and whose work is in here. The
  app's About screen links to both.
- `package/READ ME FIRST.txt` and `tools/make_zip.py`: the read-me for a new player and the script
  that builds the zip to hand out (`python3 web/tools/make_zip.py`; see `CHANGELOG.md`).
- `mats/README.txt`, `soundtrack/README.txt`: what a player can put in those folders.
- `forge/`: card scripts packed from the Forge project (github.com/Card-Forge/forge, GPL-3; see
  `forge/LICENSE.txt`). The referee reads card behaviour from them. Because of them, a copy of
  Spellbench Web that is shared goes out under the GPL as a whole; since 1.1.2 it says so itself.
- `packs/README.txt`: how to name your own pack photos for the opening show.
- `tests/`: the test bench (a real browser playing the app; see `tests/README.md`).
- `tools/devsplit.py`: splits `spellbench.html` into parts that are comfortable to edit, and joins
  them back. The single file stays the source.

## Running (Windows)
Copy everything in this folder into `C:\MTG` and double-click `Start Spellbench Web.bat`. It starts
`spellbench-server.ps1`, a small server on http://localhost:8765 for this computer only, and opens
the app in your browser. Keep the black window open while you play.

## Versions and going back
The newest version is always `spellbench.html`. In the app, Spellbench menu → Versions shows what is
new, opens an earlier version, or makes Spellbench always start with one. All versions share the
same decks, collection, saved game and settings. Each version is also a branch here:
`release/web-1.0.0`, `release/web-1.1.0`, and so on.

## Not in this repository
These live only in `C:\MTG` on the PC and are personal material, not source:
- `cache\`: downloaded card pictures (they download again by themselves).
- `packs\` photos, `mats\`, `soundtrack\`, `cardback.png`.
- `backups\`: saved decks, collections and games.

`.gdignore` keeps the Godot editor from scanning this folder.
