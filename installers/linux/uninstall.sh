#!/bin/sh
# Removes the mtg_2 program (the folder this script is in), its command, menu entry and icon.
# The MTG folder's own files (cache, packs, exports, pictures) and your saved collections and
# decks (~/.local/share/godot/app_userdata/mtg_2) are kept.
HERE=$(cd "$(dirname "$0")" && pwd)
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -f "$HERE/mtg_2.x86_64" "$HERE/mtg_2.pck" "$HERE/icon.png" "$HERE/override.cfg" "$HERE/uninstall.sh"
rmdir "$HERE" 2>/dev/null || true
rm -f "$HOME/.local/bin/mtg_2" "$DATA/applications/mtg_2.desktop" "$DATA/icons/hicolor/256x256/apps/mtg_2.png"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DATA/applications" >/dev/null 2>&1 || true
echo "Spellbench Desktop removed. Your MTG folder and saved collections were kept."
