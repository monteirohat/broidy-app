import CoreGraphics
import Foundation
import BroidyCore

/// A motif fill's motif: a small drawing, repeated over an area in rows
/// and sewn as a running stitch. Its lines are places, mm, from the
/// top-left corner of them all.
nonisolated enum Motif {
    /// What an area is given when it's first sewn as a motif fill: a
    /// zigzag 4 mm across and 2 mm tall. (One of the person's own takes its
    /// place with Use as Motif.)
    static let usual: [[CGPoint]] = [[CGPoint(x: 0, y: 2), CGPoint(x: 2, y: 0), CGPoint(x: 4, y: 2)]]

    /// How far apart copies of a motif that has no width (or no height)
    /// to speak of are, mm, until that's set.
    static let leastTile = 1.0

    /// Where the copy in column `i` of row `j` goes, the copies `tile`
    /// apart: as the engine lays them out.
    static func offset(_ layout: MotifLayout, tile: CGSize, column i: Int, row j: Int) -> CGPoint {
        let (across, down) = (CGFloat(i), CGFloat(j))
        func odd(_ n: Int) -> CGFloat { n % 2 == 0 ? 0 : 0.5 }
        return switch layout {
        case .grid: CGPoint(x: across * tile.width, y: down * tile.height)
        case .brick: CGPoint(x: (across + odd(j)) * tile.width, y: down * tile.height)
        case .brickColumn: CGPoint(x: across * tile.width, y: (down + odd(i)) * tile.height)
        case .hex: CGPoint(x: (across + odd(j)) * tile.width, y: down * tile.height * 0.75)
        case .hexColumn: CGPoint(x: across * tile.width * 0.75, y: (down + odd(i)) * tile.height)
        }
    }
}

extension StitchSettings {
    /// Its motif's lines; none, with no motif.
    var motifLines: [[CGPoint]] {
        get { motif.map(Stitcher.motif) ?? [] }
        set { motif = newValue.isEmpty ? nil : Stitcher.motif(newValue) }
    }

    /// How wide and tall its motif is, mm.
    var motifSize: CGSize {
        let points = motifLines.joined()
        guard let first = points.first else { return .zero }
        var (low, high) = (first, first)
        for p in points {
            low = CGPoint(x: min(low.x, p.x), y: min(low.y, p.y))
            high = CGPoint(x: max(high.x, p.x), y: max(high.y, p.y))
        }
        return CGSize(width: high.x - low.x, height: high.y - low.y)
    }

    /// How far apart its copies are with nothing set: as far as the motif
    /// is wide and tall, so they touch.
    var motifOwnTile: CGSize {
        let size = motifSize
        return CGSize(
            width: size.width < 0.5 ? Motif.leastTile : size.width,
            height: size.height < 0.5 ? Motif.leastTile : size.height
        )
    }

    /// And as it's set.
    var motifTile: CGSize {
        let own = motifOwnTile
        return CGSize(width: tileWMm ?? own.width, height: tileHMm ?? own.height)
    }

    /// Makes the motif as large as `longer` on its longer side, mm: its
    /// lines, and how far apart its copies are with them.
    mutating func sizeMotif(to longer: Double) {
        let size = motifSize
        let was = Double(max(size.width, size.height))
        guard was > 0.001, longer > 0.1 else { return }
        let by = longer / was
        func rounded(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        motifLines = motifLines.map { line in
            line.map { CGPoint(x: rounded(Double($0.x) * by), y: rounded(Double($0.y) * by)) }
        }
        tileWMm = tileWMm.map { rounded($0 * by) }
        tileHMm = tileHMm.map { rounded($0 * by) }
    }
}
