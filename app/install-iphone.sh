#!/bin/bash
# Builds PocketDeck and installs it on the iPhone plugged into this Mac, then
# opens it. With a free Apple account an install opens for 7 days: run this
# again before then (Mac Desk's menu says when it's due).
set -euo pipefail
cd "$(dirname "$0")"

echo "Building…"
flutter build ios --config-only --release >/dev/null
(cd ios && xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  -derivedDataPath ../build/ios-dd -quiet build)
app=build/ios-dd/Build/Products/Release-iphoneos/Runner.app

# The iPhone on the cable (or on the network), with Developer Mode on.
list=$(mktemp)
xcrun devicectl list devices --json-output "$list" >/dev/null 2>&1
device=$(python3 -I -c '
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h, c = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if h.get("deviceType") == "iPhone" and c.get("transportType") in ("wired", "localNetwork") and c.get("tunnelState") == "connected":
        print(h["udid"]); break' "$list")
rm -f "$list"
if [ -z "$device" ]; then
  echo "No iPhone found: plug it in, unlock it, and check Developer Mode is on." >&2
  exit 1
fi

echo "Installing…"
xcrun devicectl device install app --device "$device" "$app" >/dev/null
xcrun devicectl device process launch --device "$device" in.architjain.pocketdeck >/dev/null 2>&1 || true

# When this install stops opening, for Mac Desk's menu to remind you.
until=$(security cms -D -i "$app/embedded.mobileprovision" | plutil -extract ExpirationDate raw -o - -)
folder="$HOME/Library/Application Support/PocketDeck"
mkdir -p "$folder" && printf '%s\n' "$until" > "$folder/iphone-expires"
echo "Installed. It opens until $(date -r "$(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%SZ' "$until" +%s)" '+%a %-d %b, %-I:%M %p')."
