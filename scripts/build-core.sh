#!/bin/sh
# Builds the Rust engine (core/) for iPad and the iPad simulator and puts it
# where the Xcode project looks for it: Packages/BroidyCore.
#
#   scripts/build-core.sh
#
# Needs Rust with the iOS targets:
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
core="$root/core"
pkg="$root/Packages/BroidyCore"
out="$core/target/bridge"
lib=libbroidy_core.a

cd "$core"
cargo build --release --locked --target aarch64-apple-ios --target aarch64-apple-ios-sim

# The Swift side of the bridge, read off the library just built.
rm -rf "$out"
mkdir -p "$out/swift" "$out/headers"
cargo run --quiet --locked --features bindgen --bin uniffi-bindgen -- generate \
    --library "target/aarch64-apple-ios/release/$lib" \
    --language swift --out-dir "$out/swift"
mv "$out/swift/broidy_coreFFI.h" "$out/headers/"
mv "$out/swift/broidy_coreFFI.modulemap" "$out/headers/module.modulemap"

rm -rf "$pkg/BroidyCoreFFI.xcframework"
mkdir -p "$pkg/Sources/BroidyCore"
xcodebuild -create-xcframework \
    -library "target/aarch64-apple-ios/release/$lib" -headers "$out/headers" \
    -library "target/aarch64-apple-ios-sim/release/$lib" -headers "$out/headers" \
    -output "$pkg/BroidyCoreFFI.xcframework"
cp "$out/swift/broidy_core.swift" "$pkg/Sources/BroidyCore/broidy_core.swift"

echo "Built $pkg"
