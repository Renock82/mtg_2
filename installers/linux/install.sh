#!/bin/sh
# mtg_2 installer for Linux (made for CachyOS / Arch; works on any x86_64 desktop). No root needed.
# Lays things out like Windows (C:\MTG\mtg_2):
#   MTG folder  ~/Games/MTG/          card pictures (cache/), pack photos (packs/), exports/, cardback.png, table.jpg
#   program     ~/Games/MTG/mtg_2/    mtg_2.x86_64, mtg_2.pck, uninstall.sh
#   command     ~/.local/bin/mtg_2
#   menu entry  ~/.local/share/applications/mtg_2.desktop (Games)
# Another place: ./install.sh /path/to/MTG   (the program goes in /path/to/MTG/mtg_2)
# Saved collections and decks: ~/.local/share/godot/app_userdata/mtg_2/
# Run again to update; uninstall.sh (in the program folder) removes the program but never the
# MTG folder's own files or your saves.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
MTG="${1:-$HOME/Games/MTG}"
DEST="$MTG/mtg_2"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
BIN="$HOME/.local/bin"
APPS="$DATA/applications"
ICONS="$DATA/icons/hicolor/256x256/apps"

for f in mtg_2.x86_64 mtg_2.pck icon.png uninstall.sh; do
	[ -f "$HERE/$f" ] || { echo "Missing $f next to install.sh"; exit 1; }
done

echo "Installing Spellbench Desktop to $DEST"
mkdir -p "$DEST" "$BIN" "$APPS" "$ICONS"
install -m 755 "$HERE/mtg_2.x86_64" "$DEST/mtg_2.x86_64"
install -m 644 "$HERE/mtg_2.pck" "$DEST/mtg_2.pck"
install -m 644 "$HERE/icon.png" "$DEST/icon.png"
install -m 644 "$HERE/icon.png" "$ICONS/mtg_2.png"
install -m 755 "$HERE/uninstall.sh" "$DEST/uninstall.sh"

cat > "$BIN/mtg_2" <<LAUNCH
#!/bin/sh
exec "$DEST/mtg_2.x86_64" "\$@"
LAUNCH
chmod 755 "$BIN/mtg_2"

cat > "$APPS/mtg_2.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Spellbench Desktop
GenericName=Magic: The Gathering workbench
Comment=Open packs, build decks and play Magic against the computer
Exec="$DEST/mtg_2.x86_64"
Path=$DEST
Icon=mtg_2
Terminal=false
Categories=Game;CardGame;
StartupWMClass=mtg_2
DESK

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS" >/dev/null 2>&1 || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q "$DATA/icons/hicolor" >/dev/null 2>&1 || true

echo "Done. Start it from your applications menu (Games), or run: mtg_2"
case ":$PATH:" in
	*":$BIN:"*) ;;
	*) echo "(~/.local/bin isn't on your PATH yet; the menu entry works regardless.)" ;;
esac
printf '%s\n' "Your MTG folder is $MTG (like C:\\MTG on Windows)."
printf '%s\n' 'To skip re-downloading card pictures, copy the Windows C:\MTG\cache folder into it as cache.'
