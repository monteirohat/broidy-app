#!/bin/sh
# Builds Broidy, puts it on an iPad and opens it there.
#
#   scripts/run-ipad.sh            the one iPad plugged into (or paired with) this Mac
#   scripts/run-ipad.sh <udid>     that iPad, when there's more than one
#
# Before the first run:
#   1. Config/Local.xcconfig has your team and bundle id (see Config/Signing.xcconfig).
#   2. The iPad is plugged in, unlocked, and has trusted this Mac.
#   3. Developer Mode is on (Settings › Privacy & Security › Developer Mode).
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

if [ ! -f Config/Local.xcconfig ]; then
    echo "Config/Local.xcconfig is missing: Apple needs your team to sign the app." >&2
    echo "See Config/Signing.xcconfig for what to put in it." >&2
    exit 1
fi

udid=${1:-}
if [ -z "$udid" ]; then
    list=$(mktemp)
    trap 'rm -f "$list"' EXIT
    xcrun devicectl list devices --json-output "$list" >/dev/null
    found=$(python3 - "$list" <<'PY'
import json, sys
for device in json.load(open(sys.argv[1]))["result"]["devices"]:
    hardware = device.get("properties", {}).get("hardware") or device.get("hardwareProperties", {})
    if hardware.get("deviceType") == "iPad" and hardware.get("reality") != "simulated":
        name = device.get("deviceProperties", {}).get("name") or hardware.get("marketingName", "iPad")
        print(hardware.get("udid", device["identifier"]), name, sep="\t")
PY
)
    count=$(printf '%s' "$found" | grep -c . || true)
    if [ "$count" -eq 0 ]; then
        echo "No iPad found. Plug it in, unlock it, and tap Trust when it asks about this Mac." >&2
        exit 1
    elif [ "$count" -gt 1 ]; then
        echo "More than one iPad. Say which, by its id:" >&2
        printf '%s\n' "$found" | sed 's/^/    /' >&2
        exit 1
    fi
    udid=$(printf '%s' "$found" | cut -f1)
    echo "iPad: $(printf '%s' "$found" | cut -f2)"
fi

if [ ! -d Packages/BroidyCore/BroidyCoreFFI.xcframework ]; then
    scripts/build-core.sh
fi

# These two let Xcode make the certificate and the profile the first time,
# and register the iPad with your team (it has to be, to run your builds).
xcodebuild -project Broidy.xcodeproj -scheme Broidy -configuration Debug \
    -destination "id=$udid" -derivedDataPath build/DerivedData \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration -quiet build

app=build/DerivedData/Build/Products/Debug-iphoneos/Broidy.app
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
xcrun devicectl device install app --device "$udid" "$app"
if ! xcrun devicectl device process launch --device "$udid" "$bundle"; then
    echo >&2
    echo "Installed, but the iPad wouldn't open it (the reason is above). If it's locked," >&2
    echo "unlock it and open Broidy. With a free team, trust yourself once first:" >&2
    echo "Settings › General › VPN & Device Management › your Apple ID › Trust." >&2
    exit 1
fi
