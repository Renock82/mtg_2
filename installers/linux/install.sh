#!/bin/sh
# mtg_2 installer for Linux (made for CachyOS / Arch; works on any x86_64 desktop).
# Installs for your user only, no root needed:
#   program     ~/.local/share/mtg_2/          (mtg_2.x86_64, mtg_2.pck, icon)
#   command     ~/.local/bin/mtg_2
#   menu entry  ~/.local/share/applications/mtg_2.desktop
#   MTG folder  ~/MTG   (card pictures, set symbols, pack photos, exports; like C:\MTG on Windows)
# Saved collections and decks go to ~/.local/share/godot/app_userdata/mtg_2/.
# Run again to update; ./uninstall.sh removes the program but never ~/MTG or your saves.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
DEST="${XDG_DATA_HOME:-$HOME/.local/share}/mtg_2"
BIN="$HOME/.local/bin"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICONS="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/256x256/apps"

for f in mtg_2.x86_64 mtg_2.pck icon.png; do
	[ -f "$HERE/$f" ] || { echo "Missing $f next to install.sh"; exit 1; }
done

echo "Installing mtg_2 to $DEST"
mkdir -p "$DEST" "$BIN" "$APPS" "$ICONS" "$HOME/MTG"
install -m 755 "$HERE/mtg_2.x86_64" "$DEST/mtg_2.x86_64"
install -m 644 "$HERE/mtg_2.pck" "$DEST/mtg_2.pck"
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
Name=mtg_2
GenericName=Magic: The Gathering workbench
Comment=Open packs, build decks and play Magic against the computer
Exec=$DEST/mtg_2.x86_64
Icon=mtg_2
Terminal=false
Categories=Game;CardGame;
StartupWMClass=mtg_2
DESK

command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS" >/dev/null 2>&1 || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -q "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor" >/dev/null 2>&1 || true

echo "Done. Start it from your applications menu (Games), or run: mtg_2"
case ":$PATH:" in
	*":$BIN:"*) ;;
	*) echo "(~/.local/bin isn't on your PATH yet; the menu entry works regardless.)" ;;
esac
printf '%s\n' 'Card pictures and other shared files go in ~/MTG. To skip re-downloading pictures,'
printf '%s\n' 'copy C:\MTG\cache from your Windows PC into ~/MTG/cache.'
