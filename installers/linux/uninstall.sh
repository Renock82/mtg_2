#!/bin/sh
# Removes the mtg_2 program, command, menu entry and icon. Leaves ~/MTG (pictures, exports) and
# your saved collections and decks (~/.local/share/godot/app_userdata/mtg_2) alone.
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -f "$DATA/mtg_2/mtg_2.x86_64" "$DATA/mtg_2/mtg_2.pck" "$DATA/mtg_2/uninstall.sh" "$DATA/mtg_2/override.cfg"
rmdir "$DATA/mtg_2" 2>/dev/null || true
rm -f "$HOME/.local/bin/mtg_2" "$DATA/applications/mtg_2.desktop" "$DATA/icons/hicolor/256x256/apps/mtg_2.png"
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$DATA/applications" >/dev/null 2>&1 || true
echo "mtg_2 removed. ~/MTG and your saved collections were kept."
