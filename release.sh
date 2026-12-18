#!/bin/zsh
# Builds build/Wax.dmg for Apple silicon and Intel Macs.
set -euo pipefail
cd -- "${0:A:h}"

rm -rf build/Wax.app build/dmg
ARCHS="arm64 x86_64" ./build.sh
mkdir -p build/dmg
mv build/Wax.app build/dmg/Wax.app
ln -s /Applications build/dmg/Applications
hdiutil create -quiet -ov -volname Wax -srcfolder build/dmg -format UDZO build/Wax.dmg
rm -rf build/dmg
print -r -- "$PWD/build/Wax.dmg"
