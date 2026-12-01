#!/bin/sh
# Builds both installers into build/:
#   mtg_2-setup.exe        Windows 10/11 setup (NSIS)
#   mtg_2-linux.tar.gz     Linux: unpack, then ./install.sh
# Needs: Godot 4.3 with the Windows and Linux release templates, makensis, python3 + pefile + Pillow.
set -e
cd "$(dirname "$0")/.."
GODOT=${GODOT:-godot}
VERSION=${VERSION:-$(date +%Y.%m.%d)}
GODOT="$GODOT" sh tools/build_exe.sh >/dev/null
mkdir -p build/linux
"$GODOT" --headless --path . --export-release "Linux" build/linux/mtg_2.x86_64 2>&1 | grep -iE "^(error|warning)" || true
# Windows setup
(cd installers/windows && makensis -V2 -DVERSION="$VERSION" mtg_2.nsi)
# Linux archive
rm -rf build/mtg_2-linux && mkdir -p build/mtg_2-linux
cp build/linux/mtg_2.x86_64 build/linux/mtg_2.pck icon.png installers/linux/install.sh installers/linux/uninstall.sh build/mtg_2-linux/
chmod +x build/mtg_2-linux/*.sh build/mtg_2-linux/mtg_2.x86_64
tar -C build -czf build/mtg_2-linux.tar.gz mtg_2-linux
ls -la build/mtg_2-setup.exe build/mtg_2-linux.tar.gz
