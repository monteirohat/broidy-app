// swift-tools-version: 5.9
import PackageDescription

// The ZigZag engine for the app. Both the library and the Swift file are
// written by scripts/build-core.sh; neither is kept in the repository.
let package = Package(
    name: "BroidyCore",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "BroidyCore", targets: ["BroidyCore"]),
    ],
    targets: [
        .binaryTarget(name: "broidy_coreFFI", path: "BroidyCoreFFI.xcframework"),
        .target(name: "BroidyCore", dependencies: ["broidy_coreFFI"]),
    ]
)
