#!/bin/sh
# Makes the README's pictures and films, in docs/media: the ReadmeMedia
# UI test makes designs as anyone would, shooting the screen as it goes,
# while the simulator's screen is filmed; each film is cut out of that
# as a GIF.
#
#   scripts/readme-media.sh                  on "iPad Air 11-inch (M4)"
#   scripts/readme-media.sh "iPad Pro 13-inch (M5)"
#
# Needs ffmpeg (brew install ffmpeg). The designs on that simulator are
# cleared.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

device=${1:-iPad Air 11-inch (M4)}
out=docs/media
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
# (Built first, so the film doesn't wait on it.)
xcodebuild -project Broidy.xcodeproj -scheme Broidy -destination "id=$udid" \
    -derivedDataPath build/DerivedDataMedia -quiet build-for-testing

# The screen, filmed all along; and when the film began.
xcrun simctl io "$udid" recordVideo --codec=h264 --force "$work/screen.mp4" 2>"$work/film.log" &
filming=$!
until grep -q "Recording started" "$work/film.log"; do sleep 0.05; done
began=$(python3 -c 'import time; print(time.time())')

status=0
TEST_RUNNER_README_MEDIA="$work" xcodebuild -project Broidy.xcodeproj -scheme Broidy \
    -destination "id=$udid" -derivedDataPath build/DerivedDataMedia \
    -only-testing:BroidyUITests/ReadmeMedia test-without-building >"$work/test.log" 2>&1 || status=$?
kill -INT "$filming"
wait "$filming" || true
if [ "$status" -ne 0 ]; then
    grep -E "error:|Test Case" "$work/test.log" >&2 || true
    echo "The pictures weren't all made: nothing in $out was changed." >&2
    exit 1
fi

mkdir -p "$out"
# The pictures, at the screen's size in points. (The start screen's top
# only: there are only two designs on it.)
for shot in "$work"/*.png; do
    width=$(( $(sips -g pixelWidth "$shot" | awk '/pixelWidth/ { print $2 }') / 2 ))
    sips --resampleWidth "$width" "$shot" --out "$out/$(basename "$shot")" >/dev/null
    if [ "$(basename "$shot")" = designs.png ]; then
        ffmpeg -nostdin -loglevel error -y -i "$out/designs.png" -vf "crop=$width:560:0:0" "$work/top.png"
        mv "$work/top.png" "$out/designs.png"
    fi
done
# The films, each from when it began to when it ended, half as fast again.
while read -r name start end; do
    from=$(python3 -c "print(max(0, $start - $began))")
    length=$(python3 -c "print($end - $start)")
    ffmpeg -nostdin -loglevel error -y -ss "$from" -t "$length" -i "$work/screen.mp4" \
        -vf "setpts=PTS/1.5,fps=12,scale=480:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=96:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle" \
        -loop 0 "$out/$name.gif"
done <"$work/films.txt"

ls -l "$out"
