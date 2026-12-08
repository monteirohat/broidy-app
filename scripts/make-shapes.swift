// Draws the ready shapes that aren't plain geometry (a whale, a cactus…) and
// writes their outlines to Broidy/Model/ReadyShapeArt.swift.
//
// Each shape is put together from pieces (discs, strokes, blobs drawn with
// curves) in a box 100 a side, y down. The edge of them all, taken together,
// is traced and thinned out to the points worth keeping: one way round, no
// holes.
//
//   swiftc -O scripts/make-shapes.swift -o /tmp/make-shapes
//   /tmp/make-shapes Broidy/Model/ReadyShapeArt.swift [proof.png]
//
// The proof is a sheet of them all, to look over.

import AppKit
import Foundation

// MARK: Pieces

/// How far a place is from a piece's edge, more or less: under zero, inside.
typealias Piece = (Double, Double) -> Double
typealias Point = (x: Double, y: Double)

func disc(_ cx: Double, _ cy: Double, _ r: Double) -> Piece {
    { x, y in hypot(x - cx, y - cy) - r }
}

/// An ellipse, turned `turn` degrees the way a clock's hands go.
func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, turn: Double = 0) -> Piece {
    let (c, s) = (cos(turn * .pi / 180), sin(turn * .pi / 180))
    return { x, y in
        let (dx, dy) = (x - cx, y - cy)
        let (lx, ly) = (dx * c + dy * s, -dx * s + dy * c)
        return (hypot(lx / rx, ly / ry) - 1) * min(rx, ry)
    }
}

/// A box with its corners rounded by `round`.
func box(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double, round: Double = 0) -> Piece {
    let (cx, cy) = ((left + right) / 2, (top + bottom) / 2)
    let (hw, hh) = ((right - left) / 2 - round, (bottom - top) / 2 - round)
    return { x, y in
        let (qx, qy) = (abs(x - cx) - hw, abs(y - cy) - hh)
        return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - round
    }
}

/// What a closed line through `points` goes round.
func shape(_ points: [Point]) -> Piece {
    { x, y in
        var nearest = Double.infinity
        var inside = false
        var j = points.count - 1
        for i in 0..<points.count {
            let (a, b) = (points[j], points[i])
            let (ex, ey) = (b.x - a.x, b.y - a.y)
            let (wx, wy) = (x - a.x, y - a.y)
            let t = max(0, min(1, (wx * ex + wy * ey) / max(ex * ex + ey * ey, 1e-12)))
            nearest = min(nearest, hypot(wx - ex * t, wy - ey * t))
            if (a.y > y) != (b.y > y), x < a.x + (y - a.y) / (b.y - a.y) * ex {
                inside.toggle()
            }
            j = i
        }
        return inside ? -nearest : nearest
    }
}

/// The points along a line drawn as an SVG path would be: M, L, C, Q and Z,
/// with places as they are in the box (none relative to the last).
func line(_ drawn: String) -> [Point] {
    var points: [Point] = []
    let scanner = Scanner(string: drawn)
    scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,\n\t")
    func place() -> Point {
        let x = scanner.scanDouble() ?? 0
        let y = scanner.scanDouble() ?? 0
        return (x, y)
    }
    var command: Character = "M"
    while !scanner.isAtEnd {
        if let letter = scanner.scanCharacters(from: .letters) {
            command = letter.last ?? command
            if command == "Z" { continue }
        }
        switch command {
        case "M", "L":
            points.append(place())
        case "Q":
            let (from, by, to) = (points.last ?? (0, 0), place(), place())
            for step in 1...16 {
                let t = Double(step) / 16
                let u = 1 - t
                points.append((
                    u * u * from.x + 2 * u * t * by.x + t * t * to.x,
                    u * u * from.y + 2 * u * t * by.y + t * t * to.y
                ))
            }
        case "C":
            let (from, one, two, to) = (points.last ?? (0, 0), place(), place(), place())
            for step in 1...24 {
                let t = Double(step) / 24
                let u = 1 - t
                points.append((
                    u * u * u * from.x + 3 * u * u * t * one.x + 3 * u * t * t * two.x + t * t * t * to.x,
                    u * u * u * from.y + 3 * u * u * t * one.y + 3 * u * t * t * two.y + t * t * t * to.y
                ))
            }
        default:
            fatalError("no \(command) in \(drawn)")
        }
    }
    return points
}

/// What a closed line drawn as a path goes round.
func blob(_ drawn: String) -> Piece {
    shape(line(drawn))
}

/// A line through `points` with some body to it: `from` wide at its start,
/// `to` at its end (half of it each side).
func stroke(_ points: [Point], _ from: Double, _ to: Double? = nil) -> Piece {
    let to = to ?? from
    var lengths = [0.0]
    for (a, b) in zip(points, points.dropFirst()) {
        lengths.append(lengths.last! + hypot(b.x - a.x, b.y - a.y))
    }
    let whole = max(lengths.last!, 1e-9)
    return { x, y in
        var nearest = Double.infinity
        for i in 0..<(points.count - 1) {
            let (a, b) = (points[i], points[i + 1])
            let (ex, ey) = (b.x - a.x, b.y - a.y)
            let (wx, wy) = (x - a.x, y - a.y)
            let t = max(0, min(1, (wx * ex + wy * ey) / max(ex * ex + ey * ey, 1e-12)))
            let along = (lengths[i] + t * (lengths[i + 1] - lengths[i])) / whole
            nearest = min(nearest, hypot(wx - ex * t, wy - ey * t) - (from + (to - from) * along))
        }
        return nearest
    }
}

func stroke(_ drawn: String, _ from: Double, _ to: Double? = nil) -> Piece {
    stroke(line(drawn), from, to)
}

/// A leaf from one place to another: its two sides bow out `one` and `other`
/// to the left of the way there (to the right, under zero).
func leaf(_ from: Point, _ to: Point, _ one: Double, _ other: Double) -> Piece {
    let (dx, dy) = (to.x - from.x, to.y - from.y)
    let length = max(hypot(dx, dy), 1e-9)
    let (nx, ny) = (dy / length, -dx / length)
    let middle = ((from.x + to.x) / 2, (from.y + to.y) / 2)
    func side(_ bow: Double) -> [Point] {
        let by = (middle.0 + 2 * bow * nx, middle.1 + 2 * bow * ny)
        return (0...20).map { step in
            let t = Double(step) / 20
            let u = 1 - t
            return (u * u * from.x + 2 * u * t * by.0 + t * t * to.x, u * u * from.y + 2 * u * t * by.1 + t * t * to.y)
        }
    }
    return shape(side(one) + side(other).reversed())
}

func all(_ pieces: Piece...) -> Piece {
    { x, y in pieces.map { $0(x, y) }.min()! }
}

func all(_ pieces: [Piece]) -> Piece {
    { x, y in pieces.map { $0(x, y) }.min()! }
}

func without(_ piece: @escaping Piece, _ cut: @escaping Piece) -> Piece {
    { x, y in max(piece(x, y), -cut(x, y)) }
}

/// A piece as it is the other side of the middle of the box.
func mirrored(_ piece: @escaping Piece) -> Piece {
    { x, y in piece(100 - x, y) }
}

func both(_ piece: @escaping Piece) -> Piece {
    all(piece, mirrored(piece))
}

/// A piece turned `turn` degrees about a place, the way a clock's hands go.
func turned(_ piece: @escaping Piece, _ turn: Double, about: Point = (50, 50)) -> Piece {
    let (c, s) = (cos(turn * .pi / 180), sin(turn * .pi / 180))
    return { x, y in
        let (dx, dy) = (x - about.x, y - about.y)
        return piece(about.x + dx * c + dy * s, about.y - dx * s + dy * c)
    }
}

func around(_ count: Int, _ piece: @escaping Piece) -> Piece {
    all((0..<count).map { turned(piece, 360 * Double($0) / Double(count)) })
}

/// Three puffs on a flat base, `size` times as large as fills the box.
func cloud(_ cx: Double, _ cy: Double, _ size: Double) -> Piece {
    func at(_ x: Double, _ y: Double) -> Point { (cx + x * size, cy + y * size) }
    let (left, top, right) = (at(-26, 6), at(-4, -12), at(24, 5))
    return all(
        disc(left.x, left.y, 19 * size),
        disc(top.x, top.y, 25 * size),
        disc(right.x, right.y, 20 * size),
        box(left.x, at(0, 2).y, right.x, at(0, 25).y)
    )
}

// MARK: The shapes

let shapes: [(name: String, piece: Piece)] = [
    ("fire", blob("""
        M50 97 C26 97 13 80 17 60 C19 49 27 43 30 31 C38 37 41 46 42 54
        C46 38 42 20 57 3 C59 22 72 32 79 47 C86 61 85 76 76 87 C69 94 60 97 50 97 Z
        """)),

    ("palm", all(
        // The trunk, leaning, wider at the foot.
        blob("M35 97 C40 80 44 62 51 45 L59 47 C55 62 53 80 53 97 Z"),
        // Its fronds, from the crown.
        leaf((55, 44), (6, 52), 17, 5),
        leaf((55, 44), (12, 16), 12, 2),
        leaf((55, 44), (50, 4), 9, -3),
        leaf((55, 44), (90, 12), 3, -11),
        leaf((55, 44), (97, 46), -3, -16),
        disc(55, 44, 5)
    )),

    ("cactus", all(
        disc(50, 22, 11),
        box(39, 22, 61, 96),
        stroke("M50 64 L27 64 L27 42", 6.5),
        stroke("M50 54 L74 54 L74 30", 6.5)
    )),

    ("tree", all(
        disc(50, 30, 22), disc(30, 42, 17), disc(70, 42, 17), disc(40, 56, 15), disc(60, 56, 15),
        blob("M44 60 L56 60 C56 76 58 88 64 97 L36 97 C42 88 44 76 44 60 Z")
    )),

    ("cherry", all(
        disc(28, 74, 19), disc(73, 78, 19),
        stroke("M31 57 Q38 30 60 10", 2.4),
        stroke("M71 60 Q70 32 60 10", 2.4),
        leaf((60, 10), (92, 8), 9, -5)
    )),

    ("whale", blob("""
        M4 56 C4 38 24 28 46 30 C60 31 70 38 78 48 C83 43 84 34 81 25
        C76 24 70 20 67 12 C74 11 80 13 84 18 C88 12 93 10 99 12 C98 20 94 26 89 28
        C92 42 90 56 80 66 C70 75 52 78 34 78 C14 78 4 70 4 56 Z
        """)),

    ("whaleTail", all(
        blob("""
            M38 90 C43 72 46 56 46 44 C34 42 16 36 4 14 C22 15 40 20 50 29
            C60 20 78 15 96 14 C84 36 66 42 54 44 C54 56 57 72 62 90 Z
            """),
        stroke("M5 88 Q16 81 27 88 Q38 95 50 88 Q62 81 73 88 Q84 95 95 88", 3.4)
    )),

    ("bookmark", blob("M33 4 L67 4 Q72 4 72 9 L72 96 L50 78 L28 96 L28 9 Q28 4 33 4 Z")),

    ("banner", all(
        box(18, 28, 82, 60, round: 2),
        blob("M2 40 L26 40 L26 72 L2 72 L11 56 Z"),
        blob("M98 40 L74 40 L74 72 L98 72 L89 56 Z")
    )),

    ("bannerArch", all(
        stroke("M20 42 Q50 68 80 42", 12),
        blob("M3 18 L24 26 L30 50 L9 46 L15 32 Z"),
        blob("M97 18 L76 26 L70 50 L91 46 L85 32 Z")
    )),

    ("ribbon", blob("""
        M4 30 C24 12 44 44 66 30 C76 24 86 22 97 24 L85 40 L97 56
        C86 54 76 56 66 62 C44 76 24 44 4 62 Z
        """)),

    ("snowflake", all(
        around(6, all(
            stroke("M50 50 L50 5", 3),
            stroke("M50 22 L39 11", 2.6), stroke("M50 22 L61 11", 2.6),
            stroke("M50 35 L44 29", 2.4), stroke("M50 35 L56 29", 2.4)
        )),
        disc(50, 50, 7)
    )),

    ("monstera", all(
        without(
            blob("""
                M50 97 C22 86 4 60 7 36 C10 16 32 6 50 20 C68 6 90 16 93 36 C96 60 78 86 50 97 Z
                """),
            both(all(
                stroke("M-2 40 L34 46", 4.6, 1.2),
                stroke("M4 66 L37 60", 4.4, 1.2),
                stroke("M22 88 L43 72", 4, 1.2)
            ))
        ),
        stroke("M50 22 L50 4", 2.8)
    )),

    ("saturn", all(
        disc(50, 50, 27),
        ellipse(50, 50, 49, 12, turn: -22)
    )),

    ("whaleLeaping", all(
        // Up out of the water in an arc: its tail low on the left, its
        // blunt head high on the right, belly to the outside.
        blob("""
            M15 80 C10 52 26 24 54 14 C70 8 90 12 97 27 C100 36 96 44 88 46
            C74 48 60 46 48 56 C38 64 32 74 28 84 Z
            """),
        leaf((21, 82), (0, 88), 10, -2),
        leaf((21, 82), (32, 100), 2, -10),
        leaf((60, 48), (74, 70), -7, 2)
    )),

    ("paperclip", {
        // A wire bent round three times, leaning.
        func bend(_ cx: Double, _ cy: Double, _ r: Double, from: Double, to: Double) -> [Point] {
            (0...16).map { step in
                let angle = (from + (to - from) * Double(step) / 16) * .pi / 180
                return (cx + r * cos(angle), cy + r * sin(angle))
            }
        }
        let wire: [Point] = [(40, 28)]
            + bend(52, 70, 12, from: 180, to: 0)
            + bend(46, 26, 18, from: 0, to: -180)
            + bend(50, 74, 22, from: 180, to: 0)
            + [(72, 16)]
        return turned(stroke(wire, 2.8), 35)
    }()),

    ("beetle", all(
        ellipse(50, 60, 22, 30),
        ellipse(50, 31, 16, 10),
        disc(50, 18, 8),
        both(all(
            stroke("M36 36 L21 31 L14 18", 2.2),
            stroke("M29 56 L13 55 L6 66", 2.2),
            stroke("M33 76 L20 83 L17 96", 2.2),
            stroke("M46 12 Q41 4 32 5", 1.6)
        ))
    )),

    ("pinwheel", all(
        around(4, blob("M50 50 L50 5 C62 8 72 18 74 30 Z")),
        disc(50, 50, 5)
    )),

    ("butterfly", all(
        both(all(
            ellipse(28, 34, 25, 19, turn: 28),
            ellipse(33, 68, 17, 20, turn: -22),
            stroke("M49 24 Q43 10 33 7", 1.4),
            disc(33, 7, 2.4)
        )),
        stroke("M50 22 L50 80", 4.2)
    )),

    ("hummingbird", all(
        // Hovering, its bill to the left.
        disc(30, 40, 9.5),
        stroke("M24 39 L2 33", 2.4, 0.7),
        ellipse(50, 54, 24, 11.5, turn: 30),
        leaf((60, 60), (97, 80), 4, -4),
        leaf((58, 64), (84, 93), 4, -4),
        leaf((44, 46), (82, 4), 13, -1),
        leaf((50, 48), (97, 30), 9, -2)
    )),

    ("clouds", all(
        cloud(42, 64, 0.82),
        cloud(68, 34, 0.56)
    )),

    ("openBook", both(blob("""
        M51 26 C40 17 22 14 5 20 L5 82 C22 76 40 79 51 88 Z
        """))),

    ("book", all(
        // Its cover, the block of its pages showing under it, and the
        // ribbon that marks the place.
        box(20, 4, 80, 82, round: 6),
        box(28, 78, 76, 91, round: 2),
        blob("M54 88 L66 88 L66 104 L60 98 L54 104 Z")
    )),
]

// MARK: Tracing the edge

/// The way round the largest of what a piece covers, as places in the box;
/// and how much of the rest there is (other parts, or holes) next to it.
func traced(_ piece: Piece) -> (outline: [Point], rest: Double) {
    let (low, step, count) = (-12.0, 0.4, 310)
    func at(_ i: Int) -> Double { low + Double(i) * step }
    var field = [Double](repeating: 0, count: (count + 1) * (count + 1))
    for j in 0...count {
        for i in 0...count {
            field[j * (count + 1) + i] = piece(at(i), at(j))
        }
    }
    func value(_ i: Int, _ j: Int) -> Double { field[j * (count + 1) + i] }

    // A crossing of the edge with a line of the grid: across (0) from
    // (i, j), or down (1) from it.
    struct Crossing: Hashable { let i: Int; let j: Int; let down: Bool }
    func place(_ crossing: Crossing) -> Point {
        let a = value(crossing.i, crossing.j)
        let b = crossing.down ? value(crossing.i, crossing.j + 1) : value(crossing.i + 1, crossing.j)
        let t = a / (a - b)
        return crossing.down
            ? (at(crossing.i), at(crossing.j) + t * step)
            : (at(crossing.i) + t * step, at(crossing.j))
    }
    var joined: [Crossing: [Crossing]] = [:]
    func join(_ a: Crossing, _ b: Crossing) {
        joined[a, default: []].append(b)
        joined[b, default: []].append(a)
    }
    for j in 0..<count {
        for i in 0..<count {
            let inside = [value(i, j) < 0, value(i + 1, j) < 0, value(i + 1, j + 1) < 0, value(i, j + 1) < 0]
            let (top, right) = (Crossing(i: i, j: j, down: false), Crossing(i: i + 1, j: j, down: true))
            let (bottom, left) = (Crossing(i: i, j: j + 1, down: false), Crossing(i: i, j: j, down: true))
            var crossed: [Crossing] = []
            if inside[0] != inside[1] { crossed.append(top) }
            if inside[1] != inside[2] { crossed.append(right) }
            if inside[2] != inside[3] { crossed.append(bottom) }
            if inside[3] != inside[0] { crossed.append(left) }
            if crossed.count == 2 {
                join(crossed[0], crossed[1])
            } else if crossed.count == 4 {
                // Two corners in, across from each other: joined through the
                // middle, or not, as the middle is.
                let middle = (value(i, j) + value(i + 1, j) + value(i + 1, j + 1) + value(i, j + 1)) / 4 < 0
                if inside[0] == middle {
                    join(top, right)
                    join(bottom, left)
                } else {
                    join(top, left)
                    join(right, bottom)
                }
            }
        }
    }

    var loops: [[Point]] = []
    var seen = Set<Crossing>()
    for start in joined.keys.sorted(by: { ($0.j, $0.i, $0.down ? 1 : 0) < ($1.j, $1.i, $1.down ? 1 : 0) }) where !seen.contains(start) {
        var loop: [Point] = []
        var (before, here): (Crossing?, Crossing) = (nil, start)
        while !seen.contains(here) {
            seen.insert(here)
            loop.append(place(here))
            guard let next = joined[here]?.first(where: { $0 != before && !seen.contains($0) }) else { break }
            (before, here) = (here, next)
        }
        loops.append(loop)
    }
    func area(_ loop: [Point]) -> Double {
        var sum = 0.0
        for (a, b) in zip(loop, loop.dropFirst() + [loop[0]]) {
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }
    let sized = loops.map { ($0, area($0)) }.sorted { $0.1 > $1.1 }
    guard let largest = sized.first else { return ([], 0) }
    return (largest.0, sized.dropFirst().map(\.1).max().map { $0 / largest.1 } ?? 0)
}

/// A closed line with the points it can do without (to within `slack`)
/// left out.
func thinned(_ loop: [Point], slack: Double) -> [Point] {
    func kept(_ points: ArraySlice<Point>) -> [Point] {
        guard points.count > 2, let first = points.first, let last = points.last else { return Array(points) }
        let (ex, ey) = (last.x - first.x, last.y - first.y)
        let length = max(hypot(ex, ey), 1e-12)
        var (far, furthest) = (points.startIndex, 0.0)
        for index in points.indices.dropFirst().dropLast() {
            let off = abs((points[index].x - first.x) * ey - (points[index].y - first.y) * ex) / length
            if off > furthest {
                (far, furthest) = (index, off)
            }
        }
        guard furthest > slack else { return [first, last] }
        return kept(points[points.startIndex...far]).dropLast() + kept(points[far...])
    }
    // From the point furthest from the first, both ways round.
    guard loop.count > 4 else { return loop }
    let far = loop.indices.max { hypot(loop[$0].x - loop[0].x, loop[$0].y - loop[0].y) < hypot(loop[$1].x - loop[0].x, loop[$1].y - loop[0].y) }!
    let there = kept(loop[0...far])
    let back = kept((Array(loop[far...]) + [loop[0]])[...])
    return there.dropLast() + back.dropLast()
}

/// Moved and sized to fill a box one unit a side about zero.
func fitted(_ points: [Point]) -> [Point] {
    let (xs, ys) = (points.map(\.x), points.map(\.y))
    let (left, right, top, bottom) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
    let side = max(right - left, bottom - top)
    return points.map { (($0.x - (left + right) / 2) / side, ($0.y - (top + bottom) / 2) / side) }
}

// MARK: Writing them out

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    print("usage: make-shapes ReadyShapeArt.swift [proof.png]")
    exit(1)
}

var outlines: [(name: String, points: [Point])] = []
for (name, piece) in shapes {
    let (outline, rest) = traced(piece)
    let points = fitted(thinned(outline, slack: 0.1))
    outlines.append((name, points))
    let note = rest > 0.004 ? "  <- and something else \(Int(rest * 1000)) per mille its size" : ""
    print("\(name): \(points.count) points\(note)")
}

var source = """
// Made by scripts/make-shapes.swift: change the shapes there, not here.

/// The outlines of the ready shapes that are drawn, not worked out: each
/// the way round it, as "x,y" pairs in ten-thousandths of a box one unit a
/// side about zero, y down.
enum ReadyShapeArt {
    static let outlines: [String: String] = [

"""
for (name, points) in outlines {
    let pairs = points.map { "\(Int(($0.x * 10000).rounded())),\(Int(($0.y * 10000).rounded()))" }
    source += "        \"\(name)\": \"\(pairs.joined(separator: " "))\",\n"
}
source += "    ]\n}\n"
try! source.write(toFile: arguments[1], atomically: true, encoding: .utf8)

if arguments.count >= 3 {
    let (columns, cell) = (6, 240.0)
    let rows = (outlines.count + columns - 1) / columns
    let size = NSSize(width: Double(columns) * cell, height: Double(rows) * cell)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    for (index, shape) in outlines.enumerated() {
        let (column, row) = (index % columns, index / columns)
        let middle = NSPoint(x: (Double(column) + 0.5) * cell, y: size.height - (Double(row) + 0.45) * cell)
        let path = NSBezierPath()
        for (step, point) in shape.points.enumerated() {
            let at = NSPoint(x: middle.x + point.x * cell * 0.72, y: middle.y - point.y * cell * 0.72)
            step == 0 ? path.move(to: at) : path.line(to: at)
        }
        path.close()
        NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.78, alpha: 0.16).setFill()
        path.fill()
        NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.78, alpha: 1).setStroke()
        path.lineWidth = 2.5
        path.lineJoinStyle = .round
        path.stroke()
        let label = NSAttributedString(string: shape.name, attributes: [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black,
        ])
        label.draw(at: NSPoint(x: middle.x - label.size().width / 2, y: middle.y - cell * 0.5))
    }
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[2]))
}
