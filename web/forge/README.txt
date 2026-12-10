Spellbench card scripts
=======================

These files hold the card scripts that Spellbench's playtest referee runs, so it can
carry out what cards do (triggers, auras, equipment, tokens, searching, and so on).

They come from Forge, an open-source Magic: The Gathering rules engine:
  https://github.com/Card-Forge/forge   (folders forge-gui/res/cardsfolder and tokenscripts)
Forge and these scripts are licensed under the GNU General Public License, version 3
(see LICENSE.txt in this folder). They are used here unchanged apart from being packed
into one JSON file per first letter and stripped of AI hints.

Spellbench uses a card's script only when it supports every part of it. Other cards keep
Spellbench's own Oracle-text reader, and anything it can't do opens an effect window.

Keep this folder next to spellbench.html. If it's missing, Spellbench still works,
with less automation.
Packed from Forge commit 34fa21c74c5cd210a165d2443880c59d2e66443c (Mon Nov 30 01:33:43 2026 +0800).
