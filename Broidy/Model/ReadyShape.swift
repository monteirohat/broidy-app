import SwiftUI

/// A shape ready to add to a design. The plain ones are worked out from
/// their geometry; the rest are drawn (see `ReadyShapeArt`). Either way the
/// same outline is what's shown to choose it by and what's sewn.
enum ReadyShape: String, CaseIterable, Identifiable {
    case circle, ellipse, square, rectangle
    case triangle, diamond, pentagon, hexagon
    case star, heart, flower, cloud
    case drop, moon, arrow, plus
    // Drawn.
    case fire, palm, cactus, tree, cherry, snowflake, monstera, clouds, saturn
    case whale, whaleTail, whaleLeaping, beetle, butterfly, hummingbird
    case bookmark, banner, bannerArch, ribbon, paperclip, pinwheel, openBook, book

    var id: String { rawValue }

    /// The kinds of shape there are: how the gallery of them is laid out.
    enum Group: String, CaseIterable, Identifiable {
        case basic, symbols, nature, animals, objects
        // (Of the shapes taken from sheets of vectors: see `ShapeFamily`.)
        case stars, flowers, badges, labels, blobs, abstract

        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .basic: "Basic"
            case .symbols: "Symbols"
            case .nature: "Nature"
            case .animals: "Animals"
            case .objects: "Objects"
            case .stars: "Stars"
            case .flowers: "Flowers"
            case .badges: "Badges"
            case .labels: "Labels"
            case .blobs: "Blobs"
            case .abstract: "Abstract"
            }
        }
    }

    var group: Group {
        switch self {
        case .circle, .ellipse, .square, .rectangle, .triangle, .diamond, .pentagon, .hexagon: .basic
        case .star, .heart, .arrow, .plus: .symbols
        case .flower, .cloud, .drop, .moon, .fire, .palm, .cactus, .tree, .cherry, .snowflake, .monstera, .clouds, .saturn: .nature
        case .whale, .whaleTail, .whaleLeaping, .beetle, .butterfly, .hummingbird: .animals
        case .bookmark, .banner, .bannerArch, .ribbon, .paperclip, .pinwheel, .openBook, .book: .objects
        }
    }

    /// The shapes offered straight from the tools; the gallery has them
    /// all.
    static let usual: [ReadyShape] = [
        .circle, .ellipse, .square, .rectangle,
        .triangle, .diamond, .pentagon, .hexagon,
        .star, .heart, .flower, .cloud,
        .drop, .moon, .arrow, .plus,
    ]

    var title: LocalizedStringKey {
        switch self {
        case .circle: "Circle"
        case .ellipse: "Ellipse"
        case .square: "Square"
        case .rectangle: "Rectangle"
        case .triangle: "Triangle"
        case .diamond: "Diamond"
        case .pentagon: "Pentagon"
        case .hexagon: "Hexagon"
        case .star: "Star"
        case .heart: "Heart"
        case .flower: "Flower"
        case .cloud: "Cloud"
        case .drop: "Drop"
        case .moon: "Moon"
        case .arrow: "Arrow"
        case .plus: "Plus"
        case .fire: "Fire"
        case .palm: "Palm"
        case .cactus: "Cactus"
        case .tree: "Tree"
        case .cherry: "Cherry"
        case .snowflake: "Snowflake"
        case .monstera: "Monstera"
        case .clouds: "Clouds"
        case .saturn: "Saturn"
        case .whale: "Whale"
        case .whaleTail: "Whale tail"
        case .whaleLeaping: "Whale leaping"
        case .beetle: "Beetle"
        case .butterfly: "Butterfly"
        case .hummingbird: "Hummingbird"
        case .bookmark: "Bookmark"
        case .banner: "Banner"
        case .bannerArch: "Banner arch"
        case .ribbon: "Ribbon"
        case .paperclip: "Paperclip"
        case .pinwheel: "Pinwheel"
        case .openBook: "Open book"
        case .book: "Book"
        }
    }

    /// The way round the shape, back to where it starts: points in a box
    /// one unit a side with its middle at zero, y down, the shape's longer
    /// side filling the box.
    var outline: [CGPoint] {
        Self.outlines[self] ?? []
    }

    /// Worked out once.
    private static let outlines = Dictionary(uniqueKeysWithValues: allCases.map { ($0, fitted($0.drawn)) })

    /// The outline at whatever size comes easiest.
    private var drawn: [CGPoint] {
        switch self {
        case .circle:
            return Self.round(96) { _ in 1 }
        case .ellipse:
            return Self.round(96) { _ in 1 }.map { CGPoint(x: $0.x, y: 0.62 * $0.y) }
        case .square:
            return Self.corners((-1, -1), (1, -1), (1, 1), (-1, 1))
        case .rectangle:
            return Self.corners((-1, -0.64), (1, -0.64), (1, 0.64), (-1, 0.64))
        case .triangle:
            return Self.round(3) { _ in 1 }
        case .diamond:
            return Self.corners((0, -1), (0.68, 0), (0, 1), (-0.68, 0))
        case .pentagon:
            return Self.round(5) { _ in 1 }
        case .hexagon:
            return Self.round(6) { _ in 1 }
        case .star:
            // Five points, and the five corners between them.
            var inner = true
            return Self.round(10) { _ in
                inner.toggle()
                return inner ? 0.42 : 1
            }
        case .heart:
            return (0..<120).map { step in
                let t = 2 * Double.pi * Double(step) / 120
                return CGPoint(
                    x: 16 * pow(sin(t), 3),
                    y: -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))
                )
            }
        case .flower:
            // Five petals, a crease between each and the next.
            return Self.round(200) { turn in
                0.3 + 0.7 * pow(abs(cos(2.5 * turn)), 0.6)
            }
        case .cloud:
            return Self.puffs
        case .drop:
            // A point at the top, round at the bottom.
            return (0..<120).map { step in
                let t = 2 * Double.pi * Double(step) / 120
                return CGPoint(x: sin(t) * pow(sin(t / 2), 1.5), y: -cos(t))
            }
        case .moon:
            return Self.crescent
        case .arrow:
            return Self.corners(
                (-1, -0.3), (0.15, -0.3), (0.15, -0.72), (1, 0), (0.15, 0.72), (0.15, 0.3), (-1, 0.3)
            )
        case .fire, .palm, .cactus, .tree, .cherry, .snowflake, .monstera, .clouds, .saturn,
             .whale, .whaleTail, .whaleLeaping, .beetle, .butterfly, .hummingbird,
             .bookmark, .banner, .bannerArch, .ribbon, .paperclip, .pinwheel, .openBook, .book:
            return Self.art(rawValue)
        case .plus:
            let arm = 0.34
            return Self.corners(
                (-arm, -1), (arm, -1), (arm, -arm), (1, -arm), (1, arm), (arm, arm),
                (arm, 1), (-arm, 1), (-arm, arm), (-1, arm), (-1, -arm), (-arm, -arm)
            )
        }
    }

    /// A drawn shape's outline, as `ReadyShapeArt` has it.
    private static func art(_ name: String) -> [CGPoint] {
        (ReadyShapeArt.outlines[name] ?? "").split(separator: " ").compactMap { pair in
            let numbers = pair.split(separator: ",").compactMap { Double($0) }
            return numbers.count == 2 ? CGPoint(x: numbers[0] / 10000, y: numbers[1] / 10000) : nil
        }
    }

    private static func corners(_ at: (Double, Double)...) -> [CGPoint] {
        at.map { CGPoint(x: $0.0, y: $0.1) }
    }

    /// `count` points round the middle, the first straight up, each as far
    /// out as `radius` says for how far round it is from there (radians).
    private static func round(_ count: Int, radius: (Double) -> Double) -> [CGPoint] {
        (0..<count).map { step in
            let turn = 2 * Double.pi * Double(step) / Double(count)
            let out = radius(turn)
            return CGPoint(x: out * sin(turn), y: -out * cos(turn))
        }
    }

    /// Three puffs on a flat base: the edge of them all, as seen from a
    /// place low in the middle.
    private static var puffs: [CGPoint] {
        let discs: [(x: Double, y: Double, radius: Double)] = [(-0.52, 0.18, 0.38), (-0.10, -0.20, 0.50), (0.44, 0.16, 0.40)]
        func inside(_ x: Double, _ y: Double) -> Bool {
            if (-0.52...0.44).contains(x), (0.1...0.56).contains(y) {
                return true
            }
            return discs.contains { hypot(x - $0.x, y - $0.y) <= $0.radius }
        }
        let middle = (x: -0.04, y: 0.3)
        return (0..<240).map { step in
            let turn = 2 * Double.pi * Double(step) / 240
            // In from well outside, to the first of it.
            var out = 1.6
            while out > 0, !inside(middle.x + out * sin(turn), middle.y - out * cos(turn)) {
                out -= 0.004
            }
            return CGPoint(x: middle.x + out * sin(turn), y: middle.y - out * cos(turn))
        }
    }

    /// A disc with a bite out of its right side: round the back of it, and
    /// back along the bite.
    private static var crescent: [CGPoint] {
        let (whole, bite) = (1.0, 0.82)
        let (far, towards) = (0.52, -0.22)
        // How far along the line to the bite the two edges cross, and how
        // far round each circle that is.
        let along = (whole * whole - bite * bite + far * far) / (2 * far)
        let back = acos(along / whole)
        let front = atan2(sqrt(whole * whole - along * along), along - far)
        let center = CGPoint(x: far * cos(towards), y: far * sin(towards))
        let steps = 72
        let outer = (0...steps).map { step in
            let angle = towards + back + (2 * Double.pi - 2 * back) * Double(step) / Double(steps)
            return CGPoint(x: whole * cos(angle), y: whole * sin(angle))
        }
        let inner = (1..<steps).map { step in
            let angle = towards - front - (2 * Double.pi - 2 * front) * Double(step) / Double(steps)
            return CGPoint(x: center.x + bite * cos(angle), y: center.y + bite * sin(angle))
        }
        return outer + inner
    }

    /// `points` moved and sized to fill a box one unit a side about zero.
    private static func fitted(_ points: [CGPoint]) -> [CGPoint] {
        let (xs, ys) = (points.map(\.x), points.map(\.y))
        guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return [] }
        let side = max(right - left, bottom - top, 0.0001)
        let middle = CGPoint(x: (left + right) / 2, y: (top + bottom) / 2)
        return points.map { CGPoint(x: ($0.x - middle.x) / side, y: ($0.y - middle.y) / side) }
    }
}
