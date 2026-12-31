#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
product=SStatMenu
destination="$PWD/dist/S Stat Menu.app"

plutil -lint Resources/Info.plist
xcrun swift build -c release --product "$product"
bin_dir="$(xcrun swift build -c release --show-bin-path)"

# Stage on the destination volume so a failed build leaves the previous app intact.
mkdir -p dist
stage="$(mktemp -d "$PWD/dist/.SStatMenu.XXXXXXXX")"
app="$stage/S Stat Menu.app"
cleanup() {
    if [[ -d "$stage/previous.app" && ! -e "$destination" ]]; then
        mv "$stage/previous.app" "$destination" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin_dir/$product" "$app/Contents/MacOS/$product"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
xcrun swift Scripts/MakeIcon.swift "$stage/AppIcon.iconset"
iconutil -c icns "$stage/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

# Keep local build paths and private symbols out of the distribution.
strip -x "$app/Contents/MacOS/$product"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"

if [[ -e "$destination" ]]; then
    mv "$destination" "$stage/previous.app"
fi
mv "$app" "$destination"
printf 'Built %s\n' "$destination"
