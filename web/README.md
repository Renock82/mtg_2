# Spellbench Web
The browser version of Spellbench: deck builder, collection, sealed pack opening and a refereed
play table, all in one file, `spellbench.html`. The Godot version at the top of this repository
is Spellbench Desktop.

Personal use only. Card names and rules text belong to Wizards of the Coast; no card art, card
backs, pack photos or music are included here.

## Running (Windows)
Put the three files in `C:\MTG` and double-click `Start Spellbench Web.bat`. It starts
`spellbench-server.ps1`, a small server on http://localhost:8765 for this computer only, and opens
the app in your browser. Keep the black window open while you play.

## Not in this repository
These live only in `C:\MTG` on the PC:
- `forge\`: card scripts from the Forge project (GPL-3), packed from github.com/Card-Forge/forge.
  Without them Spellbench Web still works, with less automation.
- `cache\`, `packs\`, `mats\`, `soundtrack\`, `cardback.png`: card pictures and personal material.
- `backups\`: saved decks, collections and games.

`.gdignore` keeps the Godot editor from scanning this folder.
