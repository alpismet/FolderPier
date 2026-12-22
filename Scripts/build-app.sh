#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="$PWD/.build/FolderPier.app"
icons="$PWD/.build/FolderPier.iconset"
resources="$app/Contents/Resources"
swift build -c release -Xswiftc -DPACKAGED_APP
bin_dir="$(swift build -c release --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$resources" "$icons"
install -m 755 "$bin_dir/FolderPier" "$app/Contents/MacOS/FolderPier"
install -m 755 "$bin_dir/PierCLI" "$app/Contents/Helpers/folderpier"
codesign --force --sign - --options runtime "$app/Contents/Helpers/folderpier"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
for localization in Sources/FolderPier/Resources/*.lproj; do
    plutil -lint "$localization/Localizable.strings"
    ditto "$localization" "$resources/$(basename "$localization")"
done
swift Scripts/DrawIcon.swift "$icons"
iconutil --convert icns --output "$resources/FolderPier.icns" "$icons"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict --deep "$app"
printf 'Built %s\n' "$app"
