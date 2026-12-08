import CoreGraphics
import Foundation

/// Finds the shapes in a drawing (an SVG file) or a picture: each thing
/// drawn apart from the rest becomes a shape, the way round its outside, y
/// down, in a box one unit a side about zero. What's inside an outline
/// (holes, or more drawn there) isn't kept: a shape is one line round.
///
/// The drawing is painted as it would be seen, and the edge of the paint is
/// what's followed; so it doesn't matter how it was made (filled, or a line
/// with some width to it, in one piece or several that touch).
nonisolated enum ShapeTracer {
    /// How many shapes one file is read for, at most.
    static let most = 60

    /// The shapes in an SVG file, in reading order. None, if it can't be
    /// read as one or nothing's drawn in it.
    static func shapes(svg data: Data, side: Int = 1200, least: Double = 0.012, most: Int = most) -> [[CGPoint]] {
        guard let drawing = SVGDrawing(data), let context = canvas(side) else { return [] }
        drawing.draw(in: context, side: CGFloat(side))
        return shapes(in: context, least: least, most: most)
    }

    /// The shapes in a picture: what's dark, or colored, on white or on
    /// nothing.
    static func shapes(picture: CGImage, side: Int = 1200, least: Double = 0.012) -> [[CGPoint]] {
        guard let context = canvas(side), picture.width > 0, picture.height > 0 else { return [] }
        let room = CGFloat(side) * 0.96
        let scale = min(room / CGFloat(picture.width), room / CGFloat(picture.height))
        let size = CGSize(width: CGFloat(picture.width) * scale, height: CGFloat(picture.height) * scale)
        context.draw(picture, in: CGRect(
            x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2,
            width: size.width, height: size.height
        ))
        return shapes(in: context, least: least, most: most)
    }

    /// Something to paint on, `side` a side, with nothing on it.
    private static func canvas(_ side: Int) -> CGContext? {
        CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// The shapes painted on a canvas: each `least` the size of the largest
    /// or more.
    private static func shapes(in context: CGContext, least: Double, most: Int) -> [[CGPoint]] {
        guard let data = context.data else { return [] }
        let (width, height) = (context.width, context.height)
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        // How much of each place is painted: all of it, 1. White doesn't
        // count as paint (it's what a drawing's page is), unless there's
        // nothing else.
        func ink(countingWhite: Bool) -> [Float] {
            var ink = [Float](repeating: 0, count: width * height)
            for index in 0..<(width * height) {
                let alpha = Float(pixels[index * 4 + 3]) / 255
                guard alpha > 0 else { continue }
                if countingWhite {
                    ink[index] = alpha
                    continue
                }
                let palest = Float(min(pixels[index * 4], pixels[index * 4 + 1], pixels[index * 4 + 2])) / 255 / alpha
                let color = min(max((1 - palest - 0.04) / 0.08, 0), 1)
                ink[index] = alpha * color
            }
            return ink
        }
        var painted = ink(countingWhite: false)
        if !painted.contains(where: { $0 > 0.5 }) {
            painted = ink(countingWhite: true)
        }

        let loops = edges(of: painted, width: width, height: height)
            .map { (points: $0, area: area($0)) }
            .sorted { $0.area > $1.area }
        guard let largest = loops.first?.area, largest > 16 else { return [] }

        // The outsides only: not a line round a hole, nor round anything
        // inside another.
        var outsides: [(points: [CGPoint], area: Double)] = []
        for loop in loops where loop.area >= least * largest {
            guard let first = loop.points.first else { continue }
            if !outsides.contains(where: { contains($0.points, first) }) {
                outsides.append(loop)
            }
        }

        // In reading order: row by row, then across.
        let boxes = outsides.map { loop in
            (points: loop.points, box: box(loop.points))
        }
        let tall = boxes.map(\.box.height).sorted()[boxes.count / 2]
        let rows = boxes.sorted { $0.box.midY < $1.box.midY }
        var ordered: [[CGPoint]] = []
        var row: [(points: [CGPoint], box: CGRect)] = []
        for shape in rows {
            if let last = row.last, shape.box.midY - last.box.midY > 0.5 * tall {
                ordered += row.sorted { $0.box.midX < $1.box.midX }.map(\.points)
                row = []
            }
            row.append(shape)
        }
        ordered += row.sorted { $0.box.midX < $1.box.midX }.map(\.points)

        return ordered.prefix(most).map { fitted(thinned($0)) }
    }

    // MARK: Following the edge of the paint

    /// The closed lines along which `ink` (so much paint at each place of a
    /// grid `width` by `height`) is half there: places in the grid.
    private static func edges(of ink: [Float], width: Int, height: Int) -> [[CGPoint]] {
        // (The grid has a rim of nothing round it: what's painted to the
        // edge is closed there.)
        func value(_ x: Int, _ y: Int) -> Float {
            x < 0 || y < 0 || x >= width || y >= height ? 0.5 : 0.5 - ink[y * width + x]
        }
        // A crossing of the edge with a line of the grid: across from
        // (x, y), or down from it.
        struct Crossing: Hashable {
            let x: Int32
            let y: Int32
            let down: Bool
        }
        func place(_ crossing: Crossing) -> CGPoint {
            let (x, y) = (Int(crossing.x), Int(crossing.y))
            let a = value(x, y)
            let b = crossing.down ? value(x, y + 1) : value(x + 1, y)
            let t = CGFloat(a / (a - b))
            return crossing.down ? CGPoint(x: CGFloat(x), y: CGFloat(y) + t) : CGPoint(x: CGFloat(x) + t, y: CGFloat(y))
        }
        var joined: [Crossing: [Crossing]] = [:]
        func join(_ a: Crossing, _ b: Crossing) {
            joined[a, default: []].append(b)
            joined[b, default: []].append(a)
        }
        for y in -1..<height {
            for x in -1..<width {
                let (a, b, c, d) = (value(x, y) < 0, value(x + 1, y) < 0, value(x + 1, y + 1) < 0, value(x, y + 1) < 0)
                guard a != b || b != c || c != d else { continue }
                let (x32, y32) = (Int32(x), Int32(y))
                let top = Crossing(x: x32, y: y32, down: false)
                let right = Crossing(x: x32 + 1, y: y32, down: true)
                let bottom = Crossing(x: x32, y: y32 + 1, down: false)
                let left = Crossing(x: x32, y: y32, down: true)
                var crossed: [Crossing] = []
                if a != b { crossed.append(top) }
                if b != c { crossed.append(right) }
                if c != d { crossed.append(bottom) }
                if d != a { crossed.append(left) }
                if crossed.count == 2 {
                    join(crossed[0], crossed[1])
                } else if crossed.count == 4 {
                    // Two corners painted, across from each other: joined
                    // through the middle, or not, as the middle is.
                    let middle = (value(x, y) + value(x + 1, y) + value(x + 1, y + 1) + value(x, y + 1)) / 4 < 0
                    if a == middle {
                        join(top, right)
                        join(bottom, left)
                    } else {
                        join(top, left)
                        join(right, bottom)
                    }
                }
            }
        }

        var loops: [[CGPoint]] = []
        var seen = Set<Crossing>()
        for start in joined.keys where !seen.contains(start) {
            var loop: [CGPoint] = []
            var (before, here): (Crossing?, Crossing) = (nil, start)
            while !seen.contains(here) {
                seen.insert(here)
                loop.append(place(here))
                guard let next = joined[here]?.first(where: { $0 != before && !seen.contains($0) }) else { break }
                (before, here) = (here, next)
            }
            if loop.count >= 8 {
                loops.append(loop)
            }
        }
        return loops
    }

    private static func area(_ loop: [CGPoint]) -> Double {
        var sum = 0.0
        var before = loop[loop.count - 1]
        for point in loop {
            sum += Double(before.x * point.y - point.x * before.y)
            before = point
        }
        return abs(sum) / 2
    }

    private static func box(_ loop: [CGPoint]) -> CGRect {
        let (xs, ys) = (loop.map(\.x), loop.map(\.y))
        return CGRect(
            x: xs.min() ?? 0, y: ys.min() ?? 0,
            width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0)
        )
    }

    /// A place is inside a closed line.
    private static func contains(_ loop: [CGPoint], _ place: CGPoint) -> Bool {
        var inside = false
        var before = loop[loop.count - 1]
        for point in loop {
            if (before.y > place.y) != (point.y > place.y),
               place.x < before.x + (place.y - before.y) / (point.y - before.y) * (point.x - before.x) {
                inside.toggle()
            }
            before = point
        }
        return inside
    }

    /// A closed line with the points it can do without left out: it stays
    /// within a seven-hundredth of its size of where it was.
    private static func thinned(_ loop: [CGPoint]) -> [CGPoint] {
        guard loop.count > 8 else { return loop }
        let size = box(loop)
        let slack = max(size.width, size.height) / 700
        func kept(_ points: ArraySlice<CGPoint>) -> [CGPoint] {
            guard points.count > 2, let first = points.first, let last = points.last else { return Array(points) }
            let (ex, ey) = (last.x - first.x, last.y - first.y)
            let length = max(hypot(ex, ey), 1e-9)
            var (far, furthest) = (points.startIndex, CGFloat(0))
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
        let first = loop[0]
        let far = loop.indices.max {
            hypot(loop[$0].x - first.x, loop[$0].y - first.y) < hypot(loop[$1].x - first.x, loop[$1].y - first.y)
        } ?? 0
        guard far > 0 else { return loop }
        let there = kept(loop[0...far])
        let back = kept((Array(loop[far...]) + [first])[...])
        return there.dropLast() + back.dropLast()
    }

    /// Moved and sized to fill a box one unit a side about zero.
    private static func fitted(_ loop: [CGPoint]) -> [CGPoint] {
        let size = box(loop)
        let side = max(size.width, size.height, 1e-9)
        return loop.map { CGPoint(x: ($0.x - size.midX) / side, y: ($0.y - size.midY) / side) }
    }
}

/// What an SVG file draws: its paths, as far as they're needed to see what
/// shapes are in it. Paths, the plain shapes (rect, circle, ellipse, line,
/// polyline, polygon), groups, transforms, and whether a thing is filled,
/// lined or neither, in white or in something else; styles set in
/// attributes, in `style` or by a class. No text, gradients' looks, or
/// things used from elsewhere in the file.
nonisolated final class SVGDrawing: NSObject, XMLParserDelegate {
    private struct Look {
        var fill: Paint = .ink(0, 0, 0)
        var stroke: Paint = .none
        var width: CGFloat = 1
        var evenOdd = false
        var hidden = false
    }

    private enum Paint {
        case none
        case ink(CGFloat, CGFloat, CGFloat)
    }

    private struct Drawn {
        var path: CGPath
        var look: Look
        /// How much larger than drawn its transforms make it.
        var scale: CGFloat
    }

    private var drawn: [Drawn] = []
    private var page: CGRect?
    private var size: CGSize?
    private var transforms: [CGAffineTransform] = [.identity]
    private var looks: [Look] = [Look()]
    /// How deep in something that isn't drawn where it stands (definitions).
    private var apart = 0
    private var inStyle = false
    private var sheet = ""
    private var rules: [String: [String: String]] = [:]
    private var waiting: [(element: String, attributes: [String: String], transform: CGAffineTransform, look: Look)] = []

    init?(_ data: Data) {
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse() || !waiting.isEmpty else { return nil }
        // (A style sheet can come after what it styles.)
        for (element, attributes, transform, inherited) in waiting {
            add(element, attributes, transform, inherited)
        }
        guard !drawn.isEmpty else { return nil }
    }

    /// Paints the drawing in a canvas `side` a side, fitted in it with a
    /// little room round it, the right way up.
    func draw(in context: CGContext, side: CGFloat) {
        var all = page ?? size.map { CGRect(origin: .zero, size: $0) } ?? .null
        if all.isNull || all.width <= 0 || all.height <= 0 {
            all = drawn.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath.insetBy(dx: -$1.look.width, dy: -$1.look.width)) }
        }
        guard !all.isNull, all.width > 0, all.height > 0 else { return }
        let room = side * 0.96
        let scale = min(room / all.width, room / all.height)
        context.saveGState()
        // (SVG's y goes down the page.)
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: (side - all.width * scale) / 2, y: (side - all.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -all.minX, y: -all.minY)
        for thing in drawn {
            if case let .ink(red, green, blue) = thing.look.fill {
                context.addPath(thing.path)
                context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
                context.fillPath(using: thing.look.evenOdd ? .evenOdd : .winding)
            }
            if case let .ink(red, green, blue) = thing.look.stroke, thing.look.width > 0 {
                context.addPath(thing.path)
                context.setStrokeColor(red: red, green: green, blue: blue, alpha: 1)
                context.setLineWidth(thing.look.width * thing.scale)
                context.setLineJoin(.round)
                context.strokePath()
            }
        }
        context.restoreGState()
    }

    // MARK: Reading

    private static let notDrawn: Set<String> = [
        "defs", "clipPath", "mask", "symbol", "pattern", "marker", "linearGradient", "radialGradient", "filter", "metadata", "title", "desc",
    ]
    private static let shapes: Set<String> = ["path", "rect", "circle", "ellipse", "line", "polyline", "polygon"]

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        let name = element.split(separator: ":").last.map(String.init) ?? element
        if name == "style" {
            inStyle = true
            return
        }
        if Self.notDrawn.contains(name) || apart > 0 {
            apart += 1
            return
        }
        if name == "svg", page == nil, size == nil {
            if let box = attributes["viewBox"].map(Self.numbers), box.count == 4 {
                page = CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
            }
            if let wide = attributes["width"].flatMap(Self.length), let tall = attributes["height"].flatMap(Self.length) {
                size = CGSize(width: wide, height: tall)
            }
        }
        let transform = (attributes["transform"].map(Self.transform) ?? .identity).concatenating(transforms[transforms.count - 1])
        if Self.shapes.contains(name) {
            // (Looked at once the whole file's been read: see `init`.)
            waiting.append((name, attributes, transform, looks[looks.count - 1]))
            apart += 1
            return
        }
        transforms.append(transform)
        looks.append(look(attributes, from: looks[looks.count - 1]))
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        let name = element.split(separator: ":").last.map(String.init) ?? element
        if name == "style" {
            inStyle = false
            read(sheet: sheet)
            return
        }
        if apart > 0 {
            apart -= 1
            return
        }
        if transforms.count > 1 {
            transforms.removeLast()
            looks.removeLast()
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inStyle {
            sheet += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        if inStyle, let text = String(data: block, encoding: .utf8) {
            sheet += text
        }
    }

    /// ".name { fill: red; … }": what each class sets.
    private func read(sheet: String) {
        for rule in sheet.split(separator: "}") {
            let parts = rule.split(separator: "{", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let set = Self.settings(String(parts[1]))
            for selector in parts[0].split(separator: ",") {
                let name = selector.trimmingCharacters(in: .whitespacesAndNewlines)
                if name.hasPrefix(".") {
                    rules[String(name.dropFirst()), default: [:]].merge(set) { $1 }
                }
            }
        }
    }

    private static func settings(_ style: String) -> [String: String] {
        var set: [String: String] = [:]
        for setting in style.split(separator: ";") {
            let parts = setting.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                set[parts[0].trimmingCharacters(in: .whitespacesAndNewlines)] = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return set
    }

    /// How a thing looks: as what it's in does, but for what its own
    /// attributes, its classes and its `style` set (the later over the
    /// earlier).
    private func look(_ attributes: [String: String], from inherited: Look) -> Look {
        var set = attributes
        for name in (attributes["class"] ?? "").split(separator: " ") {
            set.merge(rules[String(name)] ?? [:]) { $1 }
        }
        set.merge(Self.settings(attributes["style"] ?? "")) { $1 }
        var look = inherited
        if let fill = set["fill"] {
            look.fill = Self.paint(fill)
        }
        if let stroke = set["stroke"] {
            look.stroke = Self.paint(stroke)
        }
        if let width = set["stroke-width"].flatMap(Self.length) {
            look.width = width
        }
        if let rule = set["fill-rule"] {
            look.evenOdd = rule == "evenodd"
        }
        if set["display"] == "none" || set["visibility"] == "hidden" || set["opacity"].flatMap(Double.init) == 0 {
            look.hidden = true
        }
        if set["fill-opacity"].flatMap(Double.init) == 0 {
            look.fill = .none
        }
        if set["stroke-opacity"].flatMap(Double.init) == 0 {
            look.stroke = .none
        }
        return look
    }

    private func add(_ element: String, _ attributes: [String: String], _ transform: CGAffineTransform, _ inherited: Look) {
        let look = look(attributes, from: inherited)
        guard !look.hidden else { return }
        func number(_ name: String) -> CGFloat {
            attributes[name].flatMap(Self.length) ?? 0
        }
        let path = CGMutablePath()
        switch element {
        case "path":
            Self.draw(attributes["d"] ?? "", in: path)
        case "rect":
            let box = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
            guard box.width > 0, box.height > 0 else { return }
            let rx = min(attributes["rx"].flatMap(Self.length) ?? attributes["ry"].flatMap(Self.length) ?? 0, box.width / 2)
            let ry = min(attributes["ry"].flatMap(Self.length) ?? rx, box.height / 2)
            path.addRoundedRect(in: box, cornerWidth: rx, cornerHeight: ry)
        case "circle":
            let r = number("r")
            path.addEllipse(in: CGRect(x: number("cx") - r, y: number("cy") - r, width: 2 * r, height: 2 * r))
        case "ellipse":
            let (rx, ry) = (number("rx"), number("ry"))
            path.addEllipse(in: CGRect(x: number("cx") - rx, y: number("cy") - ry, width: 2 * rx, height: 2 * ry))
        case "line":
            path.move(to: CGPoint(x: number("x1"), y: number("y1")))
            path.addLine(to: CGPoint(x: number("x2"), y: number("y2")))
        default:
            let places = Self.numbers(attributes["points"] ?? "")
            guard places.count >= 4 else { return }
            path.addLines(between: stride(from: 0, to: places.count - 1, by: 2).map { CGPoint(x: places[$0], y: places[$0 + 1]) })
            if element == "polygon" {
                path.closeSubpath()
            }
        }
        var transform = transform
        guard !path.isEmpty, let placed = path.copy(using: &transform) else { return }
        let scale = sqrt(abs(transform.a * transform.d - transform.b * transform.c))
        drawn.append(Drawn(path: placed, look: look, scale: scale))
    }

    // MARK: Numbers, colors and transforms

    /// Every number in a string, however they're told apart.
    private static func numbers(_ text: String) -> [CGFloat] {
        var reader = Reader(text)
        var numbers: [CGFloat] = []
        while let number = reader.number() {
            numbers.append(number)
        }
        return numbers
    }

    /// A length: the number it starts with (as px, whatever its unit).
    private static func length(_ text: String) -> CGFloat? {
        guard !text.hasSuffix("%") else { return nil }
        var reader = Reader(text)
        return reader.number()
    }

    private static func paint(_ text: String) -> Paint {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name == "none" || name == "transparent" {
            return .none
        }
        if name == "white" {
            return .ink(1, 1, 1)
        }
        if name.hasPrefix("#") {
            var digits = String(name.dropFirst())
            if digits.count == 3 || digits.count == 4 {
                digits = digits.map { "\($0)\($0)" }.joined()
            }
            if digits.count >= 6, let value = UInt32(digits.prefix(6), radix: 16) {
                return .ink(CGFloat((value >> 16) & 255) / 255, CGFloat((value >> 8) & 255) / 255, CGFloat(value & 255) / 255)
            }
        }
        if name.hasPrefix("rgb") {
            let parts = numbers(name)
            if parts.count >= 3 {
                let whole: CGFloat = name.contains("%") ? 100 : 255
                return .ink(parts[0] / whole, parts[1] / whole, parts[2] / whole)
            }
        }
        // Some color or other: not white, as far as anyone can tell.
        return .ink(0.15, 0.15, 0.15)
    }

    private static func transform(_ text: String) -> CGAffineTransform {
        var whole = CGAffineTransform.identity
        // "translate(10 20) rotate(45)": the first is done last.
        for part in text.split(separator: ")") {
            let pieces = part.split(separator: "(", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            let name = pieces[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t"))
            let n = numbers(String(pieces[1]))
            var one = CGAffineTransform.identity
            switch name {
            case "matrix" where n.count == 6:
                one = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
            case "translate" where !n.isEmpty:
                one = CGAffineTransform(translationX: n[0], y: n.count > 1 ? n[1] : 0)
            case "scale" where !n.isEmpty:
                one = CGAffineTransform(scaleX: n[0], y: n.count > 1 ? n[1] : n[0])
            case "rotate" where !n.isEmpty:
                let turn = CGAffineTransform(rotationAngle: n[0] * .pi / 180)
                one = n.count >= 3
                    ? CGAffineTransform(translationX: -n[1], y: -n[2]).concatenating(turn).concatenating(CGAffineTransform(translationX: n[1], y: n[2]))
                    : turn
            case "skewX" where !n.isEmpty:
                one = CGAffineTransform(a: 1, b: 0, c: tan(n[0] * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY" where !n.isEmpty:
                one = CGAffineTransform(a: 1, b: tan(n[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default:
                break
            }
            whole = one.concatenating(whole)
        }
        return whole
    }

    /// Reads numbers out of a string of them.
    private struct Reader {
        private let text: [UInt8]
        private var at = 0

        init(_ text: String) {
            self.text = Array(text.utf8)
        }

        private mutating func skip() {
            while at < text.count, text[at] == 32 || text[at] == 44 || (text[at] >= 9 && text[at] <= 13) {
                at += 1
            }
        }

        /// The letter that's next, if one is (and not part of a number).
        mutating func letter() -> UInt8? {
            skip()
            guard at < text.count else { return nil }
            let next = text[at]
            guard (next >= 65 && next <= 90) || (next >= 97 && next <= 122), next != 101, next != 69 else { return nil }
            at += 1
            return next
        }

        var isAtEnd: Bool {
            mutating get {
                skip()
                return at >= text.count
            }
        }

        mutating func number() -> CGFloat? {
            skip()
            // (Up to the next number, past whatever else there is.)
            while at < text.count, !(text[at] == 43 || text[at] == 45 || text[at] == 46 || (text[at] >= 48 && text[at] <= 57)) {
                if (text[at] >= 65 && text[at] <= 90) || (text[at] >= 97 && text[at] <= 122) {
                    return nil
                }
                at += 1
            }
            let start = at
            if at < text.count, text[at] == 43 || text[at] == 45 { at += 1 }
            var (digits, dot) = (0, false)
            while at < text.count {
                if text[at] >= 48, text[at] <= 57 {
                    digits += 1
                } else if text[at] == 46, !dot {
                    dot = true
                } else {
                    break
                }
                at += 1
            }
            guard digits > 0 else {
                at = start
                return nil
            }
            if at < text.count, text[at] == 101 || text[at] == 69 {
                var end = at + 1
                if end < text.count, text[end] == 43 || text[end] == 45 { end += 1 }
                if end < text.count, text[end] >= 48, text[end] <= 57 {
                    while end < text.count, text[end] >= 48, text[end] <= 57 { end += 1 }
                    at = end
                }
            }
            return Double(String(decoding: text[start..<at], as: UTF8.self)).map { CGFloat($0) }
        }

        /// One of the two flags of an arc: a 0 or a 1, which may have
        /// nothing between it and what follows.
        mutating func flag() -> Bool? {
            skip()
            guard at < text.count, text[at] == 48 || text[at] == 49 else { return nil }
            at += 1
            return text[at - 1] == 49
        }
    }

    /// Draws what a path's `d` says.
    private static func draw(_ d: String, in path: CGMutablePath) {
        var reader = Reader(d)
        var command: UInt8 = 77
        var (here, start) = (CGPoint.zero, CGPoint.zero)
        // The handle the last curve came in by, for the smooth ones.
        var (cubic, quad): (CGPoint?, CGPoint?) = (nil, nil)
        while !reader.isAtEnd {
            if let letter = reader.letter() {
                command = letter
                if command == 90 || command == 122 {
                    path.closeSubpath()
                    here = start
                    (cubic, quad) = (nil, nil)
                    continue
                }
            }
            let relative = command >= 97
            func place() -> CGPoint? {
                guard let x = reader.number(), let y = reader.number() else { return nil }
                return relative ? CGPoint(x: here.x + x, y: here.y + y) : CGPoint(x: x, y: y)
            }
            switch command {
            case 77, 109:
                guard let to = place() else { return }
                path.move(to: to)
                (here, start) = (to, to)
                // (More places after a move are lines.)
                command = relative ? 108 : 76
                (cubic, quad) = (nil, nil)
            case 76, 108:
                guard let to = place() else { return }
                path.addLine(to: to)
                here = to
                (cubic, quad) = (nil, nil)
            case 72, 104:
                guard let x = reader.number() else { return }
                here.x = relative ? here.x + x : x
                path.addLine(to: here)
                (cubic, quad) = (nil, nil)
            case 86, 118:
                guard let y = reader.number() else { return }
                here.y = relative ? here.y + y : y
                path.addLine(to: here)
                (cubic, quad) = (nil, nil)
            case 67, 99:
                guard let one = place(), let two = place(), let to = place() else { return }
                path.addCurve(to: to, control1: one, control2: two)
                (here, cubic, quad) = (to, two, nil)
            case 83, 115:
                guard let two = place(), let to = place() else { return }
                let one = cubic.map { CGPoint(x: 2 * here.x - $0.x, y: 2 * here.y - $0.y) } ?? here
                path.addCurve(to: to, control1: one, control2: two)
                (here, cubic, quad) = (to, two, nil)
            case 81, 113:
                guard let by = place(), let to = place() else { return }
                path.addQuadCurve(to: to, control: by)
                (here, cubic, quad) = (to, nil, by)
            case 84, 116:
                guard let to = place() else { return }
                let by = quad.map { CGPoint(x: 2 * here.x - $0.x, y: 2 * here.y - $0.y) } ?? here
                path.addQuadCurve(to: to, control: by)
                (here, cubic, quad) = (to, nil, by)
            case 65, 97:
                guard let rx = reader.number(), let ry = reader.number(), let turn = reader.number(),
                      let large = reader.flag(), let sweep = reader.flag(), let to = place() else { return }
                arc(in: path, from: here, to: to, rx: abs(rx), ry: abs(ry), turn: turn * .pi / 180, large: large, sweep: sweep)
                here = to
                (cubic, quad) = (nil, nil)
            default:
                return
            }
        }
    }

    /// An arc of an ellipse from one place to another, as SVG has it, in
    /// curves.
    private static func arc(
        in path: CGMutablePath, from: CGPoint, to: CGPoint, rx: CGFloat, ry: CGFloat, turn: CGFloat, large: Bool, sweep: Bool
    ) {
        guard rx > 0, ry > 0, from != to else {
            path.addLine(to: to)
            return
        }
        let (c, s) = (cos(turn), sin(turn))
        let (dx, dy) = ((from.x - to.x) / 2, (from.y - to.y) / 2)
        let (x1, y1) = (c * dx + s * dy, -s * dx + c * dy)
        var (rx, ry) = (rx, ry)
        let short = x1 * x1 / (rx * rx) + y1 * y1 / (ry * ry)
        if short > 1 {
            rx *= sqrt(short)
            ry *= sqrt(short)
        }
        let over = rx * rx * y1 * y1 + ry * ry * x1 * x1
        let factor = sqrt(max(0, (rx * rx * ry * ry - over) / over)) * (large == sweep ? -1 : 1)
        let (cx1, cy1) = (factor * rx * y1 / ry, -factor * ry * x1 / rx)
        let center = CGPoint(x: c * cx1 - s * cy1 + (from.x + to.x) / 2, y: s * cx1 + c * cy1 + (from.y + to.y) / 2)
        let first = atan2((y1 - cy1) / ry, (x1 - cx1) / rx)
        var round = atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx) - first
        if sweep, round < 0 {
            round += 2 * .pi
        } else if !sweep, round > 0 {
            round -= 2 * .pi
        }
        // A quarter turn at a time, or less.
        let pieces = max(1, Int((abs(round) / (.pi / 2)).rounded(.up)))
        let each = round / CGFloat(pieces)
        let handle = 4 / 3 * tan(each / 4)
        func place(_ angle: CGFloat, _ lead: CGFloat) -> CGPoint {
            let (x, y) = (rx * (cos(angle) - lead * sin(angle)), ry * (sin(angle) + lead * cos(angle)))
            return CGPoint(x: center.x + c * x - s * y, y: center.y + s * x + c * y)
        }
        for piece in 0..<pieces {
            let (a, b) = (first + CGFloat(piece) * each, first + CGFloat(piece + 1) * each)
            path.addCurve(to: place(b, 0), control1: place(a, handle), control2: place(b, -handle))
        }
    }
}
