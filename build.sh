#!/bin/zsh
set -euo pipefail
cd -- "${0:A:h}"

output="$PWD/build"
app="$output/Wax.app"
widget="$app/Contents/PlugIns/MusicWidgetExtension.appex"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$widget/Contents/MacOS"

cp App/Info.plist "$app/Contents/Info.plist"
cp App/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Widget/Info.plist "$widget/Contents/Info.plist"

layout_flags=()
case "${1:-}" in
    --compact)
        layout_flags=(-D MUSICWIDGET_COMPACT_LAYOUT)
        for plist in "$app/Contents/Info.plist" "$widget/Contents/Info.plist"; do
            version="$(plutil -extract CFBundleVersion raw "$plist")"
            plutil -replace CFBundleVersion -string "$version.1" "$plist"
        done
        ;;
    "") ;;
    *) print -u2 'Usage: ./build.sh [--compact]'; exit 2 ;;
esac

target="$(uname -m)-apple-macos14.0"
xcrun swiftc -swift-version 5 -target "$target" -O -parse-as-library "${layout_flags[@]}" \
    Shared/NowPlaying.swift App/main.swift -o "$app/Contents/MacOS/MusicWidget"
xcrun swiftc -swift-version 5 -target "$target" -O -parse-as-library -application-extension \
    "${layout_flags[@]}" \
    -Xlinker -e -Xlinker _NSExtensionMain \
    Shared/NowPlaying.swift Widget/MusicWidget.swift -o "$widget/Contents/MacOS/MusicWidgetExtension"

codesign --force --sign - --entitlements Widget/Widget.entitlements "$widget"
codesign --force --sign - --options runtime --entitlements App/App.entitlements "$app"
codesign --verify --deep --strict "$app"
print -r -- "$app"
