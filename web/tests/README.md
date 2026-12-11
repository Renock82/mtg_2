# Spellbench Web: the test bench

These tests open `web/spellbench.html` in a real browser and use it the way a player does. They need
no network and none of the personal material that lives only on the PC: a small stand-in for the
launcher (`server.py`) serves this `web/` folder, and Scryfall is stood in for from the card data in
this repository (`data/cards_all.json`). Cards have no pictures here, so they show as text.

## Running

    pip install playwright
    playwright install chromium            # or point SB_CHROME at an installed Chrome
    python3 web/tests/run_all.py           # everything, about a quarter of an hour
    SB_CHROME=/usr/bin/google-chrome python3 web/tests/ui.py     # one test

Each test prints one line per check and ends with "all passed" or the number that failed.
`SB_PORT` changes the port (default 8765). `SB_VERBOSE=1` prints the detail behind passing checks.

## What each test does

| File | What it covers |
|---|---|
| `sound.py` | Renders every table sound offline and measures it: audible, cannot clip, not too long. Nobody can listen in a test; this checks what can be measured. |
| `ui.py` | The update note and its backup, the Versions screen, the version shown at the top left (site bar and table), opening and pinning an earlier version and coming back, every archived version opening, Sound and effects, the menus, full screen, the site bar stepping aside and returning, small windows. |
| `scryfall.py` | Requests to Scryfall keep to its limits (2 a second for searches, name lookups and collections, 10 a second otherwise); an answer of 429 is waited out and retried once; deck tiles name the artist. Scryfall is stood in for, so only Spellbench's side is checked. |
| `pictures.py` | Card pictures and the card back against a stand-in for Scryfall as it is in late 2026, as it will be from 1 January 2027 (most JPEG versions gone, WebP ones under new names), and with the new addresses missing; a card back of the player's own; no card back at all. |
| `preload.py` | Pictures ahead of time: the set download in the Sealed product list (every card asked for once, progress, stop and carry on, pictures that cannot be fetched, no launcher), and the decks' pictures fetched in the background when a game starts. |
| `package.py` | Builds the zip for new players and checks what is in it (and that no pictures, music, backups, keys or folder names from the author's PC are), then unpacks it into an empty folder and starts it in a browser that has never seen Spellbench: welcome, About and licence links, Versions, a first game. |
| `effects.py` | Forces every kind of change through the referee's by-hand tools (enter, exile, return to hand, die, tokens, control change, mill, draw, discard, life, poison, cast, counter, tap) and checks each is recognised and plays without raising anything. |
| `modes.py` | Motion Simple and Off, a system that asks for less motion, sound off, the classic table, the practice dummy, two players on one device. |
| `play.py` | A whole game against the computer from the human seat, through the real buttons and cards. `play.py some_folder` also saves frames of the main effects. |
| `soak.py` | Computer against computer at watch speeds 8, 2 and 1. `soak.py 120` runs each for 120 seconds. |

`driver.js` is loaded into the page by the tests: it chooses the next sensible click for the human
seat and records what the effects layer was told. `bench.py` holds the shared pieces.

## What is not tested here
- The real launcher (`spellbench-server.ps1`): it needs Windows PowerShell.
- Card pictures, mats, the card back and music: they are not in this repository.
- How the sounds actually sound.
- The rules engine has no unit tests any more (the old `tests/*.js` were lost with earlier
  workspaces); `play.py` and `soak.py` exercise it only by playing.
