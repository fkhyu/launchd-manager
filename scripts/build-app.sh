#!/bin/zsh
# Builds "build/Launchd Manager.app" and signs it for use on this Mac.
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --product LaunchdManager
binary="$(swift build -c release --show-bin-path)/LaunchdManager"
app="build/Launchd Manager.app"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/LaunchdManager"
cp scripts/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp scripts/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"

echo "Built: $PWD/$app"
