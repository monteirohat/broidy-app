// Takes the shapes chosen from the sheets of vectors in shapes/ and writes
// their outlines to Broidy/Model/ReadyShapeSheets.swift.
//
// The sheets are read the way the app reads a shape someone adds
// (ShapeTracer): each thing drawn apart from the rest is a shape, one line
// round its outside. `chosen` below says which of them are kept, by where
// they come in each sheet, and what they're kept as; the rest are left out
// (the same as a shape there already is, or as another kept; or not one
// line round: thin lines, rings, parts of a pattern).
//
//   swiftc -O -parse-as-library scripts/trace-shapes.swift \
//       Broidy/Model/ShapeTracer.swift Broidy/Model/ReadyShape.swift \
//       Broidy/Model/ReadyShapeArt.swift -o /tmp/trace-shapes
//   /tmp/trace-shapes shapes Broidy/Model/ReadyShapeSheets.swift [proof.png]
//
// It says which of the kept ones look alike, or like a shape there is, and
// the proof is a sheet of them all to look over.

import AppKit
import Foundation

/// Which shapes of a sheet are kept, as what: its number among those of
/// its family follows from the order here.
let chosen: [(sheet: String, family: String, shapes: [Int])] = [
    ("7", "lightning", [4]),

    ("1", "star", [5, 6, 60, 22]),
    ("4", "star", [2, 17, 30]),
    ("7", "star", [0, 2]),

    ("1", "flower", [4, 8, 10, 12]),
    ("4", "flower", [23]),
    ("6", "flower", [4]),
    ("7", "flower", [1, 3, 5]),

    ("4", "badge", [7, 28, 35]),
    ("6", "badge", [7]),
    ("1", "badge", [17]),

    ("5", "label", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]),

    ("3", "blob", [0, 1, 2, 3, 4, 5, 6, 7, 8]),

    ("1", "abstract", [0, 1, 61, 19, 41, 3, 59, 9, 14, 20, 21, 26, 49, 51, 52, 53, 54, 56, 58]),
    ("2", "abstract", [0, 1, 2, 3, 4, 5, 6, 7, 8]),
    ("6", "abstract", [5, 8]),
    ("7", "abstract", [7]),
    ("4", "abstract", [34]),
]

/// How much of two outlines is common ground: all of it, 1.
func alike(_ one: [CGPoint], _ other: [CGPoint]) -> Double {
    func ground(_ outline: [CGPoint]) -> [Bool] {
        let side = 72
        var ground = [Bool](repeating: false, count: side * side)
        for row in 0..<side {
            let y = (Double(row) + 0.5) / Double(side) - 0.5
            for column in 0..<side {
                let x = (Double(column) + 0.5) / Double(side) - 0.5
                var inside = false
                var before = outline[outline.count - 1]
                for point in outline {
                    if (before.y > y) != (point.y > y), x < before.x + (y - before.y) / (point.y - before.y) * (point.x - before.x) {
                        inside.toggle()
                    }
                    before = point
                }
                ground[row * side + column] = inside
            }
        }
        return ground
    }
    let (a, b) = (ground(one), ground(other))
    var (both, either) = (0, 0)
    for index in a.indices {
        if a[index] && b[index] { both += 1 }
        if a[index] || b[index] { either += 1 }
    }
    return either == 0 ? 0 : Double(both) / Double(either)
}

@main
enum TraceShapes {
    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3 else {
            print("usage: trace-shapes <folder of sheets> ReadyShapeSheets.swift [proof.png]")
            exit(1)
        }
        var sheets: [String: [[CGPoint]]] = [:]
        var kept: [(family: String, number: Int, from: String, outline: [CGPoint])] = []
        var numbers: [String: Int] = [:]
        for (sheet, family, shapes) in chosen {
            if sheets[sheet] == nil {
                let url = URL(fileURLWithPath: arguments[1]).appendingPathComponent("\(sheet).svg")
                guard let data = try? Data(contentsOf: url) else {
                    print("no sheet at \(url.path)")
                    exit(1)
                }
                sheets[sheet] = ShapeTracer.shapes(svg: data, side: 2400, least: 0.004, most: 400)
            }
            for index in shapes {
                guard let all = sheets[sheet], all.indices.contains(index) else {
                    print("sheet \(sheet) has no shape \(index)")
                    exit(1)
                }
                numbers[family, default: 0] += 1
                kept.append((family, numbers[family] ?? 1, "\(sheet):\(index)", all[index]))
            }
        }

        // Which look alike.
        let ready = ReadyShape.allCases.map { (name: $0.rawValue, outline: $0.outline) }
        for (index, shape) in kept.enumerated() {
            for other in ready {
                let same = alike(shape.outline, other.outline)
                if same > 0.86 {
                    print("\(shape.family) \(shape.number) (\(shape.from)) is \(Int(same * 100)) % \(other.name)")
                }
            }
            for other in kept[(index + 1)...] {
                let same = alike(shape.outline, other.outline)
                if same > 0.86 {
                    print("\(shape.family) \(shape.number) (\(shape.from)) is \(Int(same * 100)) % \(other.family) \(other.number) (\(other.from))")
                }
            }
        }

        var source = """
        // Made by scripts/trace-shapes.swift: change which shapes are kept there,
        // not here.

        /// The outlines of the ready shapes taken from sheets of vectors: what
        /// each is one of, its number among those, and the way round it, as
        /// "x,y" pairs in ten-thousandths of a box one unit a side about zero,
        /// y down.
        nonisolated enum ReadyShapeSheets {
            static let shapes: [(family: String, number: Int, outline: String)] = [

        """
        for shape in kept {
            let pairs = shape.outline.map { "\(Int(($0.x * 10000).rounded())),\(Int(($0.y * 10000).rounded()))" }
            source += "        (\"\(shape.family)\", \(shape.number), \"\(pairs.joined(separator: " "))\"),\n"
        }
        source += "    ]\n}\n"
        try! source.write(toFile: arguments[2], atomically: true, encoding: .utf8)
        print("\(kept.count) shapes, \(kept.map(\.outline.count).reduce(0, +)) points")

        guard arguments.count >= 4 else { return }
        let (columns, cell) = (10, 170.0)
        let rows = (kept.count + columns - 1) / columns
        let size = NSSize(width: Double(columns) * cell, height: Double(rows) * cell)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        for (index, shape) in kept.enumerated() {
            let (column, row) = (index % columns, index / columns)
            let middle = NSPoint(x: (Double(column) + 0.5) * cell, y: size.height - (Double(row) + 0.42) * cell)
            let path = NSBezierPath()
            for (step, point) in shape.outline.enumerated() {
                let at = NSPoint(x: middle.x + point.x * cell * 0.66, y: middle.y - point.y * cell * 0.66)
                step == 0 ? path.move(to: at) : path.line(to: at)
            }
            path.close()
            NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.78, alpha: 0.16).setFill()
            path.fill()
            NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.78, alpha: 1).setStroke()
            path.lineWidth = 2
            path.lineJoinStyle = .round
            path.stroke()
            let label = NSAttributedString(string: "\(shape.family) \(shape.number)", attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.black,
            ])
            label.draw(at: NSPoint(x: middle.x - label.size().width / 2, y: middle.y - cell * 0.5))
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[3]))
    }
}
