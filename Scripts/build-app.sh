#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="$PWD/.build/FolderPier.app"
icons="$PWD/.build/FolderPier.iconset"
resources="$app/Contents/Resources"
extension="$app/Contents/PlugIns/FolderPierFinder.appex"
identity="${FOLDERPIER_SIGN_IDENTITY:--}"
team="${FOLDERPIER_DEVELOPMENT_TEAM:-}"
fs="$app/Contents/Extensions/FolderPierFS.appex"
sdk="$(xcrun --show-sdk-version | cut -d. -f1)"

# Request an FSKit profile only when the developer opts in. A signing
# certificate alone cannot authorize an FSKit module.
if [[ -n "$team" ]]; then
    if [[ ! "$team" =~ ^[A-Z0-9]{10}$ || "$identity" == "-" || "$sdk" -lt 26 ]]; then
        echo "Set a development team and its Apple Development signing identity. Use the macOS 26+ SDK." >&2
        exit 1
    fi
    derived="$PWD/.build/FSKitDerivedData"
    xcodebuild -project FileSystemExtension/FolderPierFS.xcodeproj -scheme FolderPierFS \
        -configuration Release -destination "platform=macOS,arch=$(uname -m)" \
        -derivedDataPath "$derived" DEVELOPMENT_TEAM="$team" -allowProvisioningUpdates -quiet build
    module="$derived/Build/Products/Release/FolderPierFS.appex"
    test -s "$module/Contents/embedded.provisionprofile"
    codesign --verify --strict "$module"
    codesign -dv "$module" 2>&1 | grep -Fxq "TeamIdentifier=$team"
elif [[ -e "$fs/Contents/embedded.provisionprofile" ]]; then
    echo "This build already contains a provisioned extension. Use the same team or a separate build directory." >&2
    exit 1
fi

swift build -c release -Xswiftc -DPACKAGED_APP
bin_dir="$(swift build -c release --show-bin-path)"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$resources" "$icons"
install -m 755 "$bin_dir/FolderPier" "$app/Contents/MacOS/FolderPier"
install -m 755 "$bin_dir/PierCLI" "$app/Contents/Helpers/folderpier"
codesign --force --sign "$identity" --timestamp=none --options runtime "$app/Contents/Helpers/folderpier"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
mkdir -p "$extension/Contents/MacOS" "$extension/Contents/Resources"
install -m 644 FinderExtension/Info.plist "$extension/Contents/Info.plist"
xcrun swiftc -O -parse-as-library -application-extension -framework FinderSync \
    -target "$(uname -m)-apple-macosx14.0" -Xlinker -e -Xlinker _NSExtensionMain \
    FinderExtension/FinderSync.swift -o "$extension/Contents/MacOS/FolderPierFinder"
for localization in Sources/FolderPier/Resources/*.lproj; do
    plutil -lint "$localization/Localizable.strings" "$localization/InfoPlist.strings"
    ditto "$localization" "$resources/$(basename "$localization")"
    ditto "$localization" "$extension/Contents/Resources/$(basename "$localization")"
done
codesign --force --sign "$identity" --timestamp=none --options runtime --entitlements FinderExtension/FolderPierFinder.entitlements "$extension"
if [[ -n "$team" ]]; then
    ditto "$module" "$fs"
elif [[ "$sdk" -ge 26 ]]; then
    mkdir -p "$fs/Contents/MacOS" "$fs/Contents/Resources"
    xcrun swiftc -O -swift-version 5 -parse-as-library -application-extension -framework FSKit \
        -target "$(uname -m)-apple-macosx26.0" FileSystemExtension/*.swift Sources/PierCore/MountIdentity.swift \
        -o "$fs/Contents/MacOS/FolderPierFS"
    install -m 644 FileSystemExtension/Info.plist "$fs/Contents/Info.plist"
    install -m 644 FileSystemExtension/LICENSE.txt "$fs/Contents/Resources/LICENSE.txt"
    codesign --force --sign "$identity" --timestamp=none --options runtime --entitlements FileSystemExtension/FolderPierFS.entitlements "$fs"
fi
swift Scripts/DrawIcon.swift "$icons"
iconutil --convert icns --output "$resources/FolderPier.icns" "$icons"
offline="$PWD/.build/Offline.iconset"
mkdir -p "$offline"
swift Scripts/DrawIcon.swift "$offline" --offline
iconutil --convert icns --output "$resources/Offline.icns" "$offline"
codesign --force --sign "$identity" --timestamp=none --options runtime "$app"
codesign --verify --strict --deep "$app"
if [[ -n "$team" ]]; then
    for target in "$app" "$fs" "$app/Contents/Helpers/folderpier" "$extension"; do
        codesign -dv "$target" 2>&1 | grep -Fxq "TeamIdentifier=$team"
    done
else
    echo "Local build without an FSKit profile. In-place Finder connections are unavailable."
fi
printf 'Built %s\n' "$app"
