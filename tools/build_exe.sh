#!/bin/sh
# Builds build/mtg_2.exe + build/mtg_2.pck for Windows (needs the 4.3 Windows release template in
# ~/.local/share/godot/export_templates/4.3.stable/), then puts mtg_2's icon and name into the .exe.
# Install: copy both files into C:\MTG\mtg_2\ (the .exe finds C:\MTG beside its folder).
set -e
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
mkdir -p build
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
"$GODOT" --headless --path . --export-release "Windows Desktop" build/mtg_2.exe 2>&1 | grep -iE "error|warning" || true
python3 tools/patch_exe_icon.py icon.png build/mtg_2.exe
ls -la build
