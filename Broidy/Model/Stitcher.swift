import CoreGraphics
import Foundation
import BroidyCore

/// One reading of the pen: where it was on the cloth (mm from the middle of
/// the hoop) and how hard it pressed (0–1).
struct PenSample: Equatable {
    var x: Float
    var y: Float
    var pressure: Float
    /// How many times its settings' width a satin is here: 1 as it's drawn,
    /// more or less once the stroke has been resized.
    var width: Float = 1
}

/// A piece of thread: the stitches sewn before the thread is next cut.
struct ThreadPiece: Equatable {
    /// How many needle points are its.
    var count: Int
    /// Its thread, as 0xRRGGBB, where that isn't the object's own (a
    /// tartan's other stripe).
    var color: UInt32?
    /// The machine stops before it: for another thread, or a step of an
    /// appliqué.
    var stop = false
}

/// A pen stroke, sewn.
struct Stitching: Equatable {
    /// Needle points, mm from the middle of the hoop, in sewing order.
    var stitches: [CGPoint] = []
    /// The pieces of thread they're sewn in, one after another.
    var pieces: [ThreadPiece] = []

    /// The stitches, a piece of thread at a time, and the thread of each
    /// where it isn't the object's own.
    var threads: [(stitches: ArraySlice<CGPoint>, color: UInt32?)] {
        var threads: [(stitches: ArraySlice<CGPoint>, color: UInt32?)] = []
        var from = 0
        for piece in pieces {
            let to = min(from + piece.count, stitches.count)
            threads.append((stitches[from..<to], piece.color))
            from = to
        }
        // (Whatever no piece owns is one more.)
        if from < stitches.count {
            threads.append((stitches[from...], nil))
        }
        return threads
    }
}

/// The Broidy engine, as the canvas asks it for stitches.
enum Stitcher {
    /// A pen stroke sewn in `thread`. Fast enough, for the kinds of stitch
    /// that are drawn, to call for the whole stroke on every frame while
    /// the pen is down.
    /// `exact`: the path was placed point by point, and is sewn as it is,
    /// without the smoothing a line drawn by hand gets.
    /// `holes`: the lines round the holes in the area it covers (what an
    /// eraser leaves of a fill), mm.
    static func sew(
        _ samples: [PenSample], settings: StitchSettings, thread: ThreadColor, exact: Bool = false, holes: [[CGPoint]] = []
    ) -> Stitching {
        guard samples.count >= 2 else { return Stitching() }
        guard !holes.isEmpty else {
            return stitching(stitchStroke(samples: packed(samples), settings: settings, thread: thread.rgb, exact: exact), thread: thread)
        }
        return stitching(
            stitchArea(samples: packed(samples), holes: holes.map { packed($0) }, settings: settings, thread: thread.rgb, exact: exact),
            thread: thread
        )
    }

    /// The needle points of a run sewn from the end of one object to the
    /// start of the next, both ends among them (as it's written to a
    /// machine's file where the first is sewn on to the next).
    static func runToNext(from: CGPoint, to: CGPoint) -> [CGPoint] {
        [from] + places(BroidyCore.runToNext(x0: Float(from.x), y0: Float(from.y), x1: Float(to.x), y1: Float(to.y))) + [to]
    }

    // MARK: Reading a design

    /// A design read from an SVG (Broidy's own, or any drawing): nothing,
    /// where it isn't one, or there's nothing drawn in it.
    static func opened(svg: String) -> OpenedDesign? {
        openSvg(svg: svg)
    }

    /// What an object read from a drawing is: its line (mm), the holes in
    /// what that goes round, and, of a column, the points across it.
    static func line(of object: OpenedObject) -> [CGPoint] {
        places(object.line)
    }

    static func holes(of object: OpenedObject) -> [[CGPoint]] {
        object.holes.map(places)
    }

    static func column(of object: OpenedObject) -> [CurvePoint]? {
        guard let packed = object.column else { return nil }
        let numbers = packed.withUnsafeBytes { raw in
            stride(from: 0, to: raw.count - 3, by: 4).map { raw.loadUnaligned(fromByteOffset: $0, as: Float.self) }
        }
        let points = stride(from: 0, to: numbers.count - 2, by: 3).map {
            CurvePoint(at: CGPoint(x: CGFloat(numbers[$0]), y: CGFloat(numbers[$0 + 1])), corner: numbers[$0 + 2] != 0)
        }
        return points.count >= 4 ? points : nil
    }

    // MARK: Writing a design out

    /// An object as the engine takes it to write out: as it was made, how
    /// it's sewn, and its stitches as they are.
    static func exported(_ object: StitchObject) -> ExportObject {
        var text = object.text
        text?.font = object.text?.family ?? ""
        let column = packedColumn(of: object)
        // (The pieces of thread it's sewn in; all of it one, with none said.)
        var pieces = object.pieces.map {
            SewnPiece(points: UInt32($0.count), thread: $0.color ?? object.thread.rgb, stop: $0.stop)
        }
        if pieces.isEmpty {
            pieces = [SewnPiece(points: UInt32(object.stitches.count), thread: object.thread.rgb, stop: false)]
        }
        return ExportObject(
            name: object.name, thread: object.thread.rgb, settings: object.settings,
            samples: packed(object.samples), exact: object.exact, holes: object.holes.map { packed($0) },
            column: column, text: text, x: Float(object.textAt.x), y: Float(object.textAt.y),
            turned: Float(object.textTurned), mirrored: object.textMirrored, photo: object.photo?.picture,
            sewn: Sewn(points: packed(object.stitches), pieces: pieces), after: object.after
        )
    }

    /// The ladder an object was placed by, if it was, as the engine takes
    /// it: its points pair by pair.
    private static func packedColumn(of object: StitchObject) -> Data? {
        guard let points = object.column, points.count >= 4 else { return nil }
        var floats: [Float] = []
        for point in points.prefix(points.count / 2 * 2) {
            floats += [Float(point.at.x), Float(point.at.y), point.corner ? 1 : 0]
        }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: Sashiko

    /// Objects as the areas a sashiko is tried over: each one's outline
    /// and the lines round its holes.
    static func sashikoAreas(of objects: [StitchObject]) -> [Sashiko.Area] {
        objects.map { Sashiko.Area(samples: packed($0.samples), holes: $0.holes.map { packed($0) }, exact: $0.exact) }
    }

    // MARK: Borders

    /// The lines a border goes along round an object, mm, each back to
    /// where it begins: round what a fill covers and each hole in it,
    /// round a satin's column, round each letter of a text and what's
    /// inside it, round a photo's frame. Round the outside of the
    /// object's stitches: as far past its outline as a fill's rows or a
    /// satin's stitches are carried for the pull. None, of what's a line
    /// itself.
    static func borderLines(of object: StitchObject) -> [[CGPoint]] {
        if object.photo != nil {
            return borderLinesRound(outlines: [packed(object.frame)], evenOdd: false, sewn: nil).map(places)
        }
        if let text = object.text {
            var named = text
            named.font = text.family
            let outline = BroidyCore.textOutline(
                text: named, x: Float(object.textAt.x), y: Float(object.textAt.y),
                turned: Float(object.textTurned), mirrored: object.textMirrored
            )
            // (A font drawn in lines has no outline to go round.)
            guard outline.filled else { return [] }
            return borderLinesRound(outlines: outline.lines, evenOdd: outline.evenOdd, sewn: object.settings).map(places)
        }
        let holes = StitchObject.areas.contains(object.settings.kind) ? object.holes : []
        return BroidyCore.borderLines(
            samples: packed(object.samples), holes: holes.map { packed($0) }, column: packedColumn(of: object),
            settings: object.settings, exact: object.exact
        ).map(places)
    }

    // MARK: Nodes

    /// A path with the stretch after its point `after` bent, so that the
    /// place `along` it (0 to 1) moves `by` (mm): a straight stretch
    /// becomes a curve.
    static func bent(_ path: [PathPoint], closed: Bool, after: Int, along: CGFloat, by: CGVector) -> [PathPoint] {
        points(pathBend(path: packed(path), closed: closed, after: UInt32(after), along: Float(along), dx: Float(by.dx), dy: Float(by.dy)))
    }

    // MARK: The eraser (the engine's)

    /// What's left of the area a stroke goes round once an eraser `size`
    /// mm across has been rubbed along `line`: nothing said, where it
    /// rubbed none of it out; otherwise its pieces (none, all of it gone),
    /// each the line round it and the lines round its holes.
    /// `square`: the eraser is a square that stays upright, not a disc.
    static func erase(
        area samples: [PenSample], exact: Bool, holes: [[CGPoint]], along line: [CGPoint], size: CGFloat, square: Bool
    ) -> [(outline: [CGPoint], holes: [[CGPoint]])]? {
        let left = eraseArea(
            samples: packed(samples), exact: exact, holes: holes.map { packed($0) }, line: packed(line), size: Float(size), square: square
        )
        guard left.touched else { return nil }
        return left.pieces.map { (places($0.outline), $0.holes.map(places)) }
    }

    /// What's left of a path once the eraser has been rubbed along `line`:
    /// nothing said, where it didn't pass over it; otherwise the lines
    /// it's cut into (none, all of it gone). A piece shorter than `least`
    /// mm isn't kept.
    static func erase(
        line path: [PathPoint], closed: Bool, along line: [CGPoint], size: CGFloat, least: CGFloat, square: Bool
    ) -> [[PathPoint]]? {
        let left = eraseLine(
            path: packed(path), closed: closed, line: packed(line), size: Float(size), least: Float(least), square: square
        )
        guard left.touched else { return nil }
        return left.pieces.map(points)
    }

    /// A stroke as the engine takes it: four numbers a reading.
    private static func packed(_ samples: [PenSample]) -> Data {
        var floats: [Float] = []
        floats.reserveCapacity(samples.count * 4)
        for sample in samples {
            floats.append(sample.x)
            floats.append(sample.y)
            floats.append(sample.pressure)
            floats.append(sample.width)
        }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: Lettering

    /// A text sewn in `thread`, the middle of its letters `at` (mm) and
    /// turned `turned` degrees about there; on a path, where the path is.
    /// `mirrored`: turned over, left to right, before it's turned.
    static func sewText(
        _ text: TextSettings, settings: StitchSettings, at: CGPoint, turned: Double, mirrored: Bool, thread: ThreadColor
    ) -> Stitching {
        var named = text
        named.font = text.family
        return stitching(
            stitchText(
                text: named, settings: settings, x: Float(at.x), y: Float(at.y), turned: Float(turned),
                mirrored: mirrored, thread: thread.rgb
            ),
            thread: thread
        )
    }

    /// A photo sewn in `thread`: its picture in rows over `frame`, the
    /// four corners it lies between (mm, from its top left, clockwise).
    static func sewPhoto(_ photo: PhotoSource, frame: [CGPoint], settings: StitchSettings, thread: ThreadColor) -> Stitching {
        guard frame.count == 4 else { return Stitching() }
        return stitching(
            stitchPhoto(picture: photo.picture, corners: packed(frame), settings: settings, thread: thread.rgb), thread: thread
        )
    }

    /// The letters of a text set that way, as shapes: the outlines of what's
    /// filled, or (not `filled`) the lines of a font drawn in lines. mm.
    static func textOutline(
        _ text: TextSettings, at: CGPoint, turned: Double, mirrored: Bool
    ) -> (lines: [[CGPoint]], filled: Bool) {
        var named = text
        named.font = text.family
        let outline = BroidyCore.textOutline(
            text: named, x: Float(at.x), y: Float(at.y), turned: Float(turned), mirrored: mirrored
        )
        return (outline.lines.map(places), outline.filled)
    }

    /// A text's path, as its settings keep it.
    static func textPath(_ points: [PathPoint]) -> Data {
        packed(points)
    }

    static func textPath(_ path: Data) -> [PathPoint] {
        points(path)
    }

    // MARK: A fill's direction line

    /// The line a fill's rows follow as its settings keep it, and as the
    /// points it is.
    static func guide(_ line: [PathPoint]) -> Data {
        packed(line)
    }

    static func line(_ guide: Data) -> [PathPoint] {
        points(guide)
    }

    /// A direction line in `shape` (an arc, a peak, a wave) for the fill of
    /// what `samples` goes round, laid the way rows at `angle` (degrees)
    /// run, from side to side through its middle; the other way up, where
    /// `line` is that already. None, with nothing to lay it across.
    static func rows(_ shape: RowShape, across samples: [PenSample], exact: Bool, angle: Double, line: Data?) -> Data? {
        let laid = fillRows(samples: packed(samples), exact: exact, angle: angle, shape: shape, line: line)
        return laid.isEmpty ? nil : laid
    }

    /// Which of those shapes a fill's line is, as it was laid, if any.
    static func rowsLaid(_ line: Data, across samples: [PenSample], exact: Bool, angle: Double) -> RowsLaid? {
        fillRowsLaid(samples: packed(samples), exact: exact, angle: angle, line: line)
    }

    /// A fill's line gone round with its angle, set from `from` to `to`
    /// (degrees).
    static func turned(_ line: Data, across samples: [PenSample], exact: Bool, from: Double, to: Double) -> Data {
        fillLineTurned(samples: packed(samples), exact: exact, line: line, from: from, to: to)
    }

    /// A direction line with its point `index` dragged to `to` (mm): a
    /// smooth point between its ends, or one in a straight stretch, bends
    /// the line through it; a corner and an end just move.
    static func dragged(_ line: [PathPoint], point index: Int, to: CGPoint) -> [PathPoint] {
        points(fillLineDragged(line: packed(line), index: UInt32(index), x: Float(to.x), y: Float(to.y)))
    }

    /// A direction line with a point more where it passes within `reach`
    /// (mm) of `at`; as it was, where it doesn't.
    static func split(_ line: [PathPoint], at: CGPoint, reach: CGFloat) -> [PathPoint] {
        points(fillLineSplit(line: packed(line), x: Float(at.x), y: Float(at.y), reach: Float(reach)))
    }

    /// A satin column drawn as a ladder, sewn in `thread`: `points` in the
    /// order they were placed, one on each edge by turns (a point without
    /// its partner is left out). A stitch lies along each pair; the column
    /// is as wide as its edges are apart.
    static func sewColumn(_ points: [CurvePoint], settings: StitchSettings, thread: ThreadColor) -> Stitching {
        var floats: [Float] = []
        for point in points.prefix(points.count / 2 * 2) {
            floats += [Float(point.at.x), Float(point.at.y), point.corner ? 1 : 0]
        }
        guard floats.count >= 12 else { return Stitching() }
        let packed = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        return stitching(stitchColumn(pairs: packed, settings: settings, thread: thread.rgb), thread: thread)
    }

    /// What the engine sewed, as the app keeps it.
    private static func stitching(_ sewn: Sewn, thread: ThreadColor) -> Stitching {
        let stitches = sewn.points.withUnsafeBytes { raw in
            let size = MemoryLayout<Float>.size
            var points: [CGPoint] = []
            points.reserveCapacity(raw.count / (2 * size))
            var at = 0
            while at + 2 * size <= raw.count {
                let x = raw.loadUnaligned(fromByteOffset: at, as: Float.self)
                let y = raw.loadUnaligned(fromByteOffset: at + size, as: Float.self)
                points.append(CGPoint(x: CGFloat(x), y: CGFloat(y)))
                at += 2 * size
            }
            return points
        }
        let pieces = sewn.pieces.map {
            ThreadPiece(count: Int($0.points), color: $0.thread == thread.rgb ? nil : $0.thread, stop: $0.stop)
        }
        return Stitching(stitches: stitches, pieces: pieces)
    }

    /// The points a pen tool would have placed a line by (mm): as few as go
    /// through it, with their handles. `closed`: it goes back to its start.
    /// `drawn`: it was drawn by hand, and its tremor isn't kept; otherwise
    /// it's an outline, whose corners are.
    static func fit(_ line: [CGPoint], closed: Bool, drawn: Bool) -> [PathPoint] {
        guard line.count >= 2 else { return [] }
        var floats: [Float] = []
        floats.reserveCapacity(line.count * 2)
        for place in line {
            floats.append(Float(place.x))
            floats.append(Float(place.y))
        }
        return points(fitPath(points: floats.withUnsafeBufferPointer { Data(buffer: $0) }, closed: closed, drawn: drawn))
    }

    /// A path's points as the engine gives them: six numbers a point.
    private static func points(_ packed: Data) -> [PathPoint] {
        packed.withUnsafeBytes { raw in
            let size = MemoryLayout<Float>.size
            func place(_ at: Int) -> CGPoint {
                CGPoint(
                    x: CGFloat(raw.loadUnaligned(fromByteOffset: at, as: Float.self)),
                    y: CGFloat(raw.loadUnaligned(fromByteOffset: at + size, as: Float.self))
                )
            }
            return stride(from: 0, to: raw.count - 6 * size + 1, by: 6 * size).map { at in
                PathPoint(at: place(at), handleIn: place(at + 2 * size), handleOut: place(at + 4 * size))
            }
        }
    }

    /// And as it takes them.
    private static func packed(_ path: [PathPoint]) -> Data {
        var floats: [Float] = []
        floats.reserveCapacity(path.count * 6)
        for point in path {
            for place in [point.at, point.handleIn, point.handleOut] {
                floats.append(Float(place.x))
                floats.append(Float(place.y))
            }
        }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: The brushes (the engine's smoothing and areas)

    /// Places as the engine takes them: two numbers each.
    private static func packed(_ places: [CGPoint]) -> Data {
        var floats: [Float] = []
        floats.reserveCapacity(places.count * 2)
        for place in places {
            floats.append(Float(place.x))
            floats.append(Float(place.y))
        }
        return floats.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// And as it gives them.
    // MARK: Motifs

    /// A motif's lines as the engine keeps them, and as places.
    static func motif(_ lines: [Data]) -> [[CGPoint]] {
        lines.map(places)
    }

    static func motif(_ lines: [[CGPoint]]) -> [Data] {
        lines.map { packed($0) }
    }

    /// An object's drawing as a motif: its line (a shape's goes back to
    /// where it began) from its top-left corner, mm, with no more points
    /// than say where it goes. Nothing, of lettering.
    static func motif(of object: StitchObject) -> [[CGPoint]] {
        guard object.text == nil else { return [] }
        return motifOf(samples: packed(object.samples), settings: object.settings, exact: object.exact).map(places)
    }

    private static func places(_ packed: Data) -> [CGPoint] {
        packed.withUnsafeBytes { raw in
            let size = MemoryLayout<Float>.size
            return stride(from: 0, to: raw.count - 2 * size + 1, by: 2 * size).map { at in
                CGPoint(
                    x: CGFloat(raw.loadUnaligned(fromByteOffset: at, as: Float.self)),
                    y: CGFloat(raw.loadUnaligned(fromByteOffset: at + size, as: Float.self))
                )
            }
        }
    }

    /// A line painted by hand as a path's points, its tremor taken out:
    /// more of it with more `tolerance` (mm) and more `passes`. `closed`:
    /// its end joins its start.
    static func brush(_ line: [CGPoint], tolerance: CGFloat, passes: Int, closed: Bool) -> [PathPoint] {
        points(brushPath(points: packed(line), tolerance: Float(tolerance), passes: UInt32(passes), closed: closed))
    }

    /// The outline of what a round brush `size` mm across covers, painted
    /// along a line by hand (smoothed first); a dab, of one place.
    static func blob(_ line: [CGPoint], size: CGFloat, tolerance: CGFloat, passes: Int) -> [CGPoint] {
        places(blobOutline(points: packed(line), size: Float(size), tolerance: Float(tolerance), passes: UInt32(passes)))
    }

    /// Two outlines as one, where they overlap; nothing, where they're
    /// apart.
    static func joined(_ one: [CGPoint], _ other: [CGPoint]) -> [CGPoint] {
        places(joinedOutline(one: packed(one), other: packed(other)))
    }

    // MARK: The curvature tool's rules

    /// The curve through `through`: smoothly through each point that isn't
    /// a corner; back to the first, `closed`.
    static func curve(_ through: [CurvePoint], closed: Bool) -> [PathPoint] {
        var floats: [Float] = []
        for point in through {
            floats += [Float(point.at.x), Float(point.at.y), point.corner ? 1 : 0]
        }
        return points(curvaturePath(points: floats.withUnsafeBufferPointer { Data(buffer: $0) }, closed: closed))
    }

    /// An open path gone on with, from its end to `to`. The end it had
    /// curves smoothly into the new stretch (`smooth`: the tool placed it),
    /// or keeps the curve it came in by.
    static func curve(_ path: [PathPoint], goneOnTo to: CGPoint, smooth: Bool) -> [PathPoint] {
        points(curvatureExtend(path: packed(path), x: Float(to.x), y: Float(to.y), smooth: smooth))
    }

    /// A path with one of its points moved: only the two stretches at it
    /// change.
    static func curve(_ path: [PathPoint], closed: Bool, moving index: Int, to: CGPoint) -> [PathPoint] {
        points(curvatureMove(path: packed(path), closed: closed, index: UInt32(index), x: Float(to.x), y: Float(to.y)))
    }

    /// A path with a smooth point more on the stretch after one of its
    /// points, so far along it: its shape as it was.
    static func curve(_ path: [PathPoint], closed: Bool, addingAfter index: Int, along: CGFloat) -> [PathPoint] {
        points(curvatureInsert(path: packed(path), closed: closed, after: UInt32(index), along: Float(along)))
    }

    /// A path with one of its points turned between smooth and a corner.
    static func curve(_ path: [PathPoint], closed: Bool, turning index: Int) -> [PathPoint] {
        points(curvatureTurn(path: packed(path), closed: closed, index: UInt32(index)))
    }
}
