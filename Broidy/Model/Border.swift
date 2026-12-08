import CoreGraphics
import BroidyCore

/// How a border is sewn until it's set otherwise: as the outline of a
/// design digitised by hand is. A running stitch that goes over its own
/// holes twice, its stitches as long as this on the straight, shorter
/// round a curve, with a hole in each corner (the engine's side of it
/// works them out).
nonisolated enum Border {
    /// How long its stitches are on the straight, mm, and how long or
    /// short they can be set.
    static let length = 2.4
    static let lengths = 1.0...5.0
    /// How many times it goes over its line.
    static let passes: UInt32 = 2

    /// A border as it first comes: nothing of it set, which is that.
    static var usual: StitchSettings {
        StitchSettings(kind: .border)
    }

    /// The thread a border starts in round something sewn in `thread`: a
    /// dark tone of the same color (round a caramel bear, a dark brown).
    /// One of the basic ones where it's among them.
    @MainActor static func thread(round thread: ThreadColor) -> ThreadColor {
        let rgb = borderThread(rgb: thread.rgb)
        return ThreadColor.palette.first { $0.rgb == rgb } ?? ThreadColor(own: rgb)
    }
}
