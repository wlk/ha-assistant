#!/bin/bash
# Builds "HA assistant.app" with Swift Package Manager alone, so Xcode is not needed.
# Usage: scripts/bundle.sh [release|debug] [output folder]
set -euo pipefail
cd "$(dirname "$0")/.."

configuration="${1:-release}"
output="${2:-dist}"
app="$output/HA assistant.app"

# Without Xcode, SwiftPM records the oldest supported macOS as the SDK it built with. macOS would then
# treat the app as an old one and give it outdated looks and behavior.
minimum="$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)"
sdk="$(xcrun --sdk macosx --show-sdk-version)"
swift build --configuration "$configuration" --product HAAssistant \
    -Xlinker -platform_version -Xlinker macos -Xlinker "$minimum" -Xlinker "$sdk"
binary="$(swift build --configuration "$configuration" --show-bin-path)/HAAssistant"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/HAAssistant"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

if [[ "$configuration" == debug ]]; then
    # A separate identity, so a development build never stands in for the installed app.
    plutil -replace CFBundleIdentifier -string "io.github.wlk.ha-assistant.debug" "$app/Contents/Info.plist"
    for key in CFBundleName CFBundleDisplayName; do
        plutil -replace "$key" -string "HA assistant (Debug)" "$app/Contents/Info.plist"
    done
else
    strip "$app/Contents/MacOS/HAAssistant"
fi

# "-" signs for this Mac only. Set SIGNING_IDENTITY to a Developer ID to distribute the app.
codesign --force --options runtime --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
