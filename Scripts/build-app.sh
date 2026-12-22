#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="$PWD/.build/FolderPier.app"
icons="$PWD/.build/FolderPier.iconset"
resources="$app/Contents/Resources"
extension="$app/Contents/PlugIns/FolderPierFinder.appex"
swift build -c release -Xswiftc -DPACKAGED_APP
bin_dir="$(swift build -c release --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$resources" "$icons"
install -m 755 "$bin_dir/FolderPier" "$app/Contents/MacOS/FolderPier"
install -m 755 "$bin_dir/PierCLI" "$app/Contents/Helpers/folderpier"
codesign --force --sign - --options runtime "$app/Contents/Helpers/folderpier"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
mkdir -p "$extension/Contents/MacOS" "$extension/Contents/Resources"
install -m 644 FinderExtension/Info.plist "$extension/Contents/Info.plist"
xcrun swiftc -O -parse-as-library -application-extension -framework FinderSync \
    -target "$(uname -m)-apple-macosx14.0" -Xlinker -e -Xlinker _NSExtensionMain \
    FinderExtension/FinderSync.swift -o "$extension/Contents/MacOS/FolderPierFinder"
for localization in Sources/FolderPier/Resources/*.lproj; do
    plutil -lint "$localization/Localizable.strings"
    ditto "$localization" "$resources/$(basename "$localization")"
    ditto "$localization" "$extension/Contents/Resources/$(basename "$localization")"
done
codesign --force --sign - --options runtime --entitlements FinderExtension/FolderPierFinder.entitlements "$extension"
if [[ "$(xcrun --show-sdk-version | cut -d. -f1)" -ge 26 ]]; then
    fs="$app/Contents/Extensions/FolderPierFS.appex"
    mkdir -p "$fs/Contents/MacOS" "$fs/Contents/Resources"
    xcrun swiftc -O -swift-version 5 -parse-as-library -application-extension -framework FSKit \
        -target "$(uname -m)-apple-macosx26.0" FileSystemExtension/*.swift Sources/PierCore/MountIdentity.swift \
        -o "$fs/Contents/MacOS/FolderPierFS"
    install -m 644 FileSystemExtension/Info.plist "$fs/Contents/Info.plist"
    install -m 644 FileSystemExtension/LICENSE.txt "$fs/Contents/Resources/LICENSE.txt"
    codesign --force --sign - --options runtime --entitlements FileSystemExtension/FolderPierFS.entitlements "$fs"
fi
swift Scripts/DrawIcon.swift "$icons"
iconutil --convert icns --output "$resources/FolderPier.icns" "$icons"
offline="$PWD/.build/Offline.iconset"
mkdir -p "$offline"
swift Scripts/DrawIcon.swift "$offline" --offline
iconutil --convert icns --output "$resources/Offline.icns" "$offline"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict --deep "$app"
printf 'Built %s\n' "$app"
