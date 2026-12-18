#!/bin/zsh
# Builds Wax, moves it to /Applications and restarts it. Takes the same options as build.sh.
set -euo pipefail
cd -- "${0:A:h}"

if [[ -e /Applications/Wax.app ]] &&
   [[ "$(plutil -extract CFBundleIdentifier raw /Applications/Wax.app/Contents/Info.plist)" != local.musicwidget.prototype ]]; then
    print -u2 '/Applications/Wax.app is a different app; not replacing it.'
    exit 1
fi

./build.sh "$@"
pkill -x MusicWidget || true
while pgrep -x MusicWidget >/dev/null; do sleep 0.2; done
pkill -x MusicWidgetExtension || true
rm -rf /Applications/Wax.app
# Move, not copy: two apps with one bundle ID confuse macOS about which widget to run.
mv build/Wax.app /Applications/Wax.app
open /Applications/Wax.app
