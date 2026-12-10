# Spellbench Desktop (mtg_2)
The Godot version of Spellbench. The browser version is Spellbench Web.

A personal Magic: The Gathering workbench built in Godot 4.3 (GDScript): a rules engine that plays
early-era cards (Alpha through Fifth Edition, Ice Age, Mirage, Visions), a look-ahead computer
opponent, pack opening with real collation odds for every set, a collection with set spreadsheets
and prices, a deck builder, sealed events, and a game table.

Personal use only. Card names and rules text belong to Wizards of the Coast; no card art, card
backs or packaging are included here.

## Running
- Windows: put `Godot_v4.3-stable_win64.exe` in `C:\MTG\Godot` and run `Start Spellbench Desktop.bat`,
  or build `mtg_2.exe` with `tools/build_exe.sh` and copy `build/mtg_2.exe` + `build/mtg_2.pck` into `C:\MTG\mtg_2\`.
- Tests: `godot --headless --path . --script res://tests/run_tests.gd`

See `HANDOFF.md` for how everything works.
