#!/bin/sh
# Makes the App Store's screenshots, in English and in Brazilian
# Portuguese, into build/app-store/<language>: the ReadmeMedia UI test
# makes the README's designs on a 13-inch iPad, which is the size the App
# Store asks for (2064 × 2752), shooting the screen as it goes.
#
#   scripts/store-shots.sh                         on "iPad Pro 13-inch (M5)"
#   scripts/store-shots.sh "iPad Pro 13-inch (M4)"
#   LANGUAGES=pt-BR scripts/store-shots.sh         in one language only
#
# Needs ffmpeg (brew install ffmpeg). The designs on that simulator are
# cleared.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

device=${1:-iPad Pro 13-inch (M5)}
out=build/app-store
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

command -v ffmpeg >/dev/null || { echo "ffmpeg is needed: brew install ffmpeg" >&2; exit 1; }

udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for devices in json.load(sys.stdin)["devices"].values():
    for device in devices:
        if device["name"] == name:
            print(device["udid"])
            raise SystemExit
' "$device")
[ -n "$udid" ] || { echo "No simulator called $device." >&2; exit 1; }
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null

if [ ! -d Packages/BroidyCore/BroidyCoreFFI.xcframework ]; then
    scripts/build-core.sh
fi
xcodebuild -project Broidy.xcodeproj -scheme Broidy -destination "id=$udid" \
    -derivedDataPath build/DerivedDataMedia -quiet build-for-testing

# What's shown in the App Store, in this order.
shots="editor sashiko player lettering layers designs export"

# The app's words, for the test to find its buttons by in Portuguese. (A
# copy: the test can't read folders the Mac keeps private, as Desktop.)
cp Broidy/Localizable.xcstrings "$work/Localizable.xcstrings"

for language in ${LANGUAGES:-en-US pt-BR}; do
    case $language in
        en-US) asked=en ;;
        *) asked=$language ;;
    esac
    mkdir -p "$work/$language"
    if ! TEST_RUNNER_README_MEDIA="$work/$language" TEST_RUNNER_MEDIA_LANGUAGE="$asked" \
        TEST_RUNNER_MEDIA_CATALOG="$work/Localizable.xcstrings" \
        xcodebuild -project Broidy.xcodeproj -scheme Broidy -destination "id=$udid" \
        -derivedDataPath build/DerivedDataMedia -only-testing:BroidyUITests/ReadmeMedia \
        test-without-building >"$work/$language.log" 2>&1; then
        grep -E "error:|Test Case" "$work/$language.log" >&2 || true
        echo "The $language screenshots weren't all made." >&2
        exit 1
    fi
    rm -rf "${out:?}/$language"
    mkdir -p "$out/$language"
    number=1
    for shot in $shots; do
        # (Flat, with nothing see-through: as the App Store takes them.)
        ffmpeg -nostdin -loglevel error -y -i "$work/$language/$shot.png" -pix_fmt rgb24 \
            "$out/$language/$number-$shot.png"
        number=$((number + 1))
    done
done

ls -l "$out"/*
