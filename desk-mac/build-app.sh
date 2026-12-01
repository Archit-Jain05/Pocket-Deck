#!/bin/zsh
# Builds "PocketDeck.app" (the menu-bar Desk) into desk-mac/build and signs it.
# Signed with your Apple Development certificate when there is one, so the
# Accessibility permission survives rebuilds; otherwise signed ad hoc, and
# macOS asks again after each build.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
app="build/PocketDeck.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Desk "$app/Contents/MacOS/Desk"
cp Info.plist "$app/Contents/Info.plist"
identity=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $2; exit }')
codesign --force --options runtime --entitlements Desk.entitlements --sign "${identity:--}" "$app"
if [[ -n "$identity" ]]; then how="with your Apple Development certificate"; else how="ad hoc"; fi
echo "Built $PWD/$app (signed $how)"
