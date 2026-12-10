import CoreGraphics
import Foundation
import Observation
import BroidyCore

/// What the pen does on the cloth.
enum Tool: Hashable {
    /// Picks an object up, to move it.
    case select
    /// Draws a line of running stitch.
    case running
    /// Draws a straight line of running stitch: from where the pen goes
    /// down to where it's let go.
    case line
    /// Draws a satin column.
    case satin
    /// Draws round an area, which is filled: the line is closed, from
    /// where it ends back to where it began.
    case fill
    /// Places a path point by point: a line, or a shape once it's closed.
    case pen
    /// Places a path point by point too, but with no handles to pull: the
    /// curve goes smoothly through the points.
    case curvature
    /// Paints a filled shape, as wide as the brush: it joins the fills in
    /// the same thread that it touches.
    case blob
    /// Places a satin column as a ladder: a point on one edge, then one on
    /// the other, and on down it. A stitch lies along each pair.
    case column
    /// Sets which way the rows of the fill picked run: a drag across it is
    /// the angle, and the line across it is bent by its points. (Not
    /// among the tools: taken up from the fill's settings.)
    case angle
    /// Rubs out what it's drawn over: a fill loses that area, a line is
    /// cut where it passes.
    case eraser
    /// Cuts a line in two where it's tapped, the second piece sewn
    /// straight after the first; a shape's outline is opened there, so
    /// what's sewn round it begins and ends at the cut.
    case scissors
    /// Sets text: a tap on the cloth puts a text there, one on a text
    /// picks it, to set in the lettering panel.
    case type
    /// Sews a border round what it taps: a new object, the outline of
    /// that one, sewn last.
    case border

    /// It places a path point by point (and has the object picked in hand,
    /// to go on with).
    var places: Bool {
        self == .pen || self == .curvature
    }

    /// It paints: the line under the pen is what it makes, once it's let
    /// go, not stitches as it goes.
    var paints: Bool {
        self == .blob
    }

    /// It shares the running stitch's place among the tools: the line
    /// drawn freely, the straight one, or the border.
    var isRuns: Bool {
        self == .running || self == .line || self == .border
    }

    /// It shares the eraser's place among the tools: the eraser itself,
    /// or the scissors.
    var isErasers: Bool {
        self == .eraser || self == .scissors
    }

    /// It shares the satin's place among the tools: the satin itself, or
    /// the satin column tool.
    var isSatins: Bool {
        self == .satin || self == .column
    }

    /// It shares the fill's place among the tools: the fill itself, or the
    /// blob brush, which paints one.
    var isFills: Bool {
        self == .fill || self == .blob
    }
}

/// A point the curvature tool placed: the curve goes smoothly through it,
/// unless it's a corner.
struct CurvePoint: Equatable {
    var at: CGPoint
    var corner = false
}

/// A point of a path placed with the pen tool, mm from the middle of the
/// hoop, and its two handles: where the curve into it comes from and where
/// the curve out of it heads. A handle at the point itself is none: a
/// corner.
struct PathPoint: Equatable {
    var at: CGPoint
    var handleIn: CGPoint
    var handleOut: CGPoint
    /// Its two handles go their own ways, though one may happen to be
    /// straight across from the other: a corner, said to be one (see
    /// `isSmooth`).
    var split = false

    /// The path goes smoothly through it: it has a handle each side, one
    /// straight across from the other, and hasn't been split. Its handles
    /// turn together. Otherwise it's a corner, and each goes its own way.
    var isSmooth: Bool {
        guard !split else { return false }
        let (into, from) = (
            CGVector(dx: handleIn.x - at.x, dy: handleIn.y - at.y), CGVector(dx: handleOut.x - at.x, dy: handleOut.y - at.y)
        )
        let (lengthIn, lengthOut) = (hypot(into.dx, into.dy), hypot(from.dx, from.dy))
        return lengthIn > 1e-6 && lengthOut > 1e-6
            && abs(into.dx * from.dy - into.dy * from.dx) <= 0.02 * lengthIn * lengthOut
            && into.dx * from.dx + into.dy * from.dy < 0
    }

    /// Its handle on one side turned to be straight across from the one
    /// on the other, as long as it was: `out`, the one the curve leaves
    /// by is the one turned.
    mutating func straighten(out: Bool) {
        let fixed = out ? handleIn : handleOut
        let turned = out ? handleOut : handleIn
        let far = hypot(fixed.x - at.x, fixed.y - at.y)
        let reach = hypot(turned.x - at.x, turned.y - at.y)
        guard far > 1e-6 else { return }
        let across = CGPoint(x: at.x - (fixed.x - at.x) / far * reach, y: at.y - (fixed.y - at.y) / far * reach)
        if out {
            handleOut = across
        } else {
            handleIn = across
        }
    }

    init(at: CGPoint, handleIn: CGPoint, handleOut: CGPoint) {
        self.at = at
        self.handleIn = handleIn
        self.handleOut = handleOut
    }

    /// The point as it is with the path gone along the other way: what
    /// came into it leaves it.
    var turnedRound: PathPoint {
        PathPoint(at: at, handleIn: handleOut, handleOut: handleIn)
    }

    /// The curve from this point to `next` has no bend to it: neither has
    /// a handle on that side.
    func straight(to next: PathPoint) -> Bool {
        handleOut == at && next.handleIn == next.at
    }

    /// A corner at `at`.
    init(_ at: CGPoint) {
        self.at = at
        handleIn = at
        handleOut = at
    }

    /// A smooth point at `at`, the curve leaving it towards `handleOut`
    /// and arriving from straight across.
    init(_ at: CGPoint, pulledTo handleOut: CGPoint) {
        self.at = at
        self.handleOut = handleOut
        handleIn = CGPoint(x: 2 * at.x - handleOut.x, y: 2 * at.y - handleOut.y)
    }

    /// The point as it is once the cloth it's on is moved or reshaped: `by`
    /// takes each place to where it goes.
    func applying(_ by: CGAffineTransform) -> PathPoint {
        var moved = self
        moved.at = at.applying(by)
        moved.handleIn = handleIn.applying(by)
        moved.handleOut = handleOut.applying(by)
        return moved
    }

    /// The path through `points` (back to the first, `closed`) as points
    /// along it, mm: its corners, and each curve in steps of `step` or so.
    static func flattened(_ points: [PathPoint], closed: Bool, step: CGFloat = 0.5) -> [CGPoint] {
        guard let first = points.first else { return [] }
        var line = [first.at]
        var pairs = Array(zip(points, points.dropFirst()))
        if closed, let last = points.last, points.count > 1 {
            pairs.append((last, first))
        }
        for (a, b) in pairs {
            if a.handleOut == a.at, b.handleIn == b.at {
                line.append(b.at)
                continue
            }
            // No shorter than straight across, no longer than by way of
            // the handles.
            let reach = hypot(a.handleOut.x - a.at.x, a.handleOut.y - a.at.y)
                + hypot(b.handleIn.x - a.handleOut.x, b.handleIn.y - a.handleOut.y)
                + hypot(b.at.x - b.handleIn.x, b.at.y - b.handleIn.y)
            let steps = min(max(Int((reach / step).rounded(.up)), 2), 2000)
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let u = 1 - t
                let (wa, wb, wc, wd) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                line.append(CGPoint(
                    x: wa * a.at.x + wb * a.handleOut.x + wc * b.handleIn.x + wd * b.at.x,
                    y: wa * a.at.y + wb * a.handleOut.y + wc * b.handleIn.y + wd * b.at.y
                ))
            }
        }
        return line
    }
}

/// Where the scissors would cut: the object, and the place on its
/// outline, `along` the stretch after its point `after` (none of the way:
/// at that point). `at` is where that is on the cloth, mm; `outline` the
/// points the object goes by, and whether it goes back to the first.
struct CutPlace: Equatable {
    let id: StitchObject.ID
    let after: Int
    let along: CGFloat
    let at: CGPoint
    let outline: [PathPoint]
    let closed: Bool
}

/// An object as the pen tool has it in hand: the points it goes on from,
/// and whether it's a shape, going back to the first of them.
struct PenObject: Equatable {
    let id: StitchObject.ID
    var points: [PathPoint]
    var closed: Bool
}

/// One thing drawn: a pen stroke and the stitches the engine made of it.
struct StitchObject: Identifiable, Equatable {
    let id = UUID()
    /// What it's called in the list of layers: "Run 2".
    var name: String
    /// The stroke as the pen drew it, kept so it can be stitched again with
    /// other settings.
    var samples: [PenSample]
    var settings: StitchSettings
    var thread: ThreadColor
    /// Needle points, mm from the middle of the hoop, in sewing order.
    var stitches: [CGPoint]
    /// The pieces of thread they're sewn in, one after another: the thread
    /// is cut between them.
    var pieces: [ThreadPiece]
    /// Not shown on the cloth, and not there for the arrow to pick.
    var hidden = false
    /// Stays where it is: the arrow doesn't pick it on the cloth or move it.
    var locked = false
    /// How far it's been turned since it was drawn, degrees, the way a
    /// clock's hands go; -180 to 180.
    var angle = 0.0
    /// Its path was placed point by point with the pen tool: it's sewn as
    /// it is, corners and all, not smoothed as a line drawn by hand is.
    var exact = false
    /// The points the pen tool placed it by, and whether it goes back to
    /// the first of them (a shape): kept so the pen tool can go on with
    /// it. None, for what was made any other way (see `anchors`).
    var path: [PathPoint]?
    var closed = false
    /// The ladder it was placed by with the satin column tool: points on
    /// one edge and the other by turns. While it's a satin, it's sewn from
    /// edge to edge of that; its line is the middle of it.
    var column: [CurvePoint]?
    /// The text it is and how that's set, if it's lettering: sewn from
    /// that, not from a stroke. And where the middle of its letters is,
    /// mm (`angle` is how far it's turned about there).
    var text: TextSettings?
    var textAt = CGPoint.zero
    /// Lettering turned over, left to right or top to bottom (or both):
    /// it reads as in a mirror. (`angle` is still how far it's turned, as
    /// of anything else turned over.)
    var mirroredAcross = false
    var mirroredDown = false
    /// The picture it's sewn from, if it's a photo: `samples` are then
    /// its frame, the four corners the picture lies between (from its
    /// top left, clockwise), wherever they've been moved, turned,
    /// stretched or turned over to.
    var photo: PhotoSource?

    /// A photo's frame, mm.
    var frame: [CGPoint] {
        samples.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
    }

    /// How lettering is set, with those: turned over left to right or not
    /// (top to bottom is that, and half a turn), then turned this far.
    var textMirrored: Bool { mirroredAcross != mirroredDown }
    var textTurned: Double { angle + (mirroredDown ? 180 : 0) }
    /// Has it go by `points` (back to the first, `closed`) instead of the
    /// line it had: placed by them from now on, and sewn as it is.
    mutating func place(by points: [PathPoint], closed: Bool) {
        samples = PathPoint.flattened(points, closed: closed).map {
            PenSample(x: Float($0.x), y: Float($0.y), pressure: 1)
        }
        exact = true
        path = points
        self.closed = closed
    }

    /// What the thread does once it's sewn, on its way to the next object:
    /// cut, to begin with.
    var after = AfterSewn.trim
    /// The lines round the holes in the area it covers, mm: what an
    /// eraser left of it. (Sewn round, where it's sewn as an area.)
    var holes: [[CGPoint]] = []

    /// The kinds of stitch that fill what the line goes round.
    static let areas: Set<StitchKind> = [.fill, .contour, .applique, .meander, .ripple, .cross, .tartan, .motif, .sashiko]

    /// It's a border that goes along more lines than its own (kept as
    /// its `holes`: round a shape and round the holes in it, round each
    /// letter of a text). It hasn't one line of points to reshape, to rub
    /// out or to cut.
    var bordersMore: Bool {
        settings.kind == .border && !holes.isEmpty
    }

    /// Another object like it in everything but which it is: for a piece
    /// of it, once it's in pieces.
    func again() -> StitchObject {
        var other = StitchObject(name: name, samples: samples, settings: settings, thread: thread, stitches: stitches, pieces: pieces)
        other.hidden = hidden
        other.locked = locked
        other.angle = angle
        other.exact = exact
        other.path = path
        other.closed = closed
        other.holes = holes
        other.after = after
        return other
    }

    /// The points a pen tool goes on from: the ones it was placed by, or,
    /// drawn any other way, as few as go through its line (a line drawn by
    /// hand without its tremor, a ready shape with its corners). And
    /// whether it's a shape, going back to its start. Nothing, of less
    /// than a line.
    var anchors: (points: [PathPoint], closed: Bool)? {
        // (A photo's frame isn't a line to go on with, or to reshape.)
        guard photo == nil else { return nil }
        if let path, path.count >= 2 {
            return (path, closed)
        }
        guard samples.count >= 2, let first = samples.first, let last = samples.last else { return nil }
        let line = samples.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        let round = hypot(first.x - last.x, first.y - last.y) < 0.05 || Self.areas.contains(settings.kind)
        let points = Stitcher.fit(line, closed: round, drawn: !exact)
        return points.count >= 2 ? (points, round) : nil
    }

    /// Lettering resized, stretched or turned: its letters are set
    /// again, larger or smaller (resized evenly), wider or taller
    /// (stretched), and turned about their middle, which goes where `by`
    /// takes it. It stays text, to set otherwise later.
    private func reshaped(_ text: TextSettings, by: CGAffineTransform, area: CGFloat) -> StitchObject {
        var text = text
        let across = hypot(by.a, by.b)
        let up = across > 1e-9 ? area / across : 1
        if abs(across - up) <= 0.01 * max(across, up) {
            text.sizeMm = min(max((text.sizeMm * across * 100).rounded() / 100, 2), 200)
            text.spacingMm = (text.spacingMm * across * 100).rounded() / 100
            text.arcMm = (text.arcMm * across * 100).rounded() / 100
        } else {
            text.hScale = min(max((text.hScale * across).rounded(), 10), 1000)
            text.vScale = min(max((text.vScale * up).rounded(), 10), 1000)
        }
        text.path = text.path.map { Stitcher.textPath(Stitcher.textPath($0).map { $0.applying(by) }) }
        var reshaped = self
        reshaped.text = text
        reshaped.textAt = textAt.applying(by)
        if by.a * by.d - by.b * by.c > 0 {
            reshaped.angle = angle + Double(atan2(by.b, by.a)) * 180 / .pi
        } else {
            // Turned over: its letters are, as in a mirror. Where its own
            // left-to-right goes now, turned over and then turned…
            let was = textTurned * .pi / 180
            let (sin, cos) = (CGFloat(Foundation.sin(was)), CGFloat(Foundation.cos(was)))
            let turned = Double(atan2(-(by.b * cos + by.d * sin), -(by.a * cos + by.c * sin))) * 180 / .pi
            // …which is said as turned over left to right, or top to
            // bottom: whichever leaves it turned as far the other way,
            // as anything else turned over is.
            func apart(_ a: Double, _ b: Double) -> Double {
                var apart = (a - b).truncatingRemainder(dividingBy: 360)
                if apart > 180 { apart -= 360 }
                if apart < -180 { apart += 360 }
                return abs(apart)
            }
            let across = turned - (mirroredDown ? 180 : 0)
            let down = turned - (mirroredDown ? 0 : 180)
            if apart(across, -angle) <= apart(down, -angle) {
                reshaped.mirroredAcross.toggle()
                reshaped.angle = across
            } else {
                reshaped.mirroredDown.toggle()
                reshaped.angle = down
            }
        }
        while reshaped.angle > 180 { reshaped.angle -= 360 }
        while reshaped.angle < -180 { reshaped.angle += 360 }
        // Too small to be sewn at all: it stays as it is.
        return reshaped.resewn() ?? self
    }

    /// Which way a fill's rows run, degrees: none set is level.
    var rowAngle: Double { settings.angle ?? 0 }

    /// The line its rows follow, if it's a fill that has one.
    var rowLine: [PathPoint]? {
        settings.kind == .fill ? settings.guide.map(Stitcher.line) : nil
    }

    /// Gives a fill the line `line` for its rows to follow. Its angle goes
    /// with it: the way the line goes from end to end. A line of two
    /// points with nothing between them to bend it is just that angle.
    mutating func setRowLine(_ line: [PathPoint]) {
        guard let first = line.first, let last = line.last, line.count >= 2 else { return }
        let (dx, dy) = (last.at.x - first.at.x, last.at.y - first.at.y)
        if hypot(dx, dy) > 1e-6 {
            settings.angle = Self.rowAngle(dx: dx, dy: dy, to: 0.1)
        }
        let straight = line.count == 2 && line.allSatisfy { $0.handleIn == $0.at && $0.handleOut == $0.at }
        settings.guide = straight ? nil : Stitcher.guide(line)
    }

    /// The angle of rows that run the way (`dx`, `dy`) goes, degrees, to
    /// the nearest `to`: from -90 to 90 (a row runs both ways).
    static func rowAngle(dx: CGFloat, dy: CGFloat, to step: Double) -> Double {
        var angle = Double(atan2(dy, dx)) * 180 / .pi
        if angle > 90 { angle -= 180 }
        if angle <= -90 { angle += 180 }
        return (angle / step).rounded() * step
    }

    /// Its settings were `before`: where it's a fill whose angle is what
    /// changed, the line its rows follow goes round with it.
    mutating func turnRowLine(from before: StitchSettings) {
        guard settings.kind == .fill, before.kind == .fill, let guide = settings.guide, guide == before.guide else { return }
        let (from, to) = (before.angle ?? 0, rowAngle)
        guard from != to else { return }
        settings.guide = Stitcher.turned(guide, across: samples, exact: exact, from: from, to: to)
    }

    /// The box round its stitches, mm.
    var bounds: CGRect {
        guard let first = stitches.first else { return .null }
        var (low, high) = (first, first)
        for p in stitches {
            low = CGPoint(x: min(low.x, p.x), y: min(low.y, p.y))
            high = CGPoint(x: max(high.x, p.x), y: max(high.y, p.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    /// Its stitches, a piece of thread at a time, and the thread of each
    /// where it isn't the object's own.
    var threads: [(stitches: ArraySlice<CGPoint>, color: UInt32?)] {
        Stitching(stitches: stitches, pieces: pieces).threads
    }

    /// Sewn again, from the pen's path, as its settings have it now.
    /// Nothing, when there's nothing to sew that way.
    func resewn() -> StitchObject? {
        let sewn = if let photo {
            Stitcher.sewPhoto(photo, frame: frame, settings: settings, thread: thread)
        } else if let text {
            Stitcher.sewText(text, settings: settings, at: textAt, turned: textTurned, mirrored: textMirrored, thread: thread)
        } else if let column, settings.kind == .satin {
            Stitcher.sewColumn(column, settings: settings, thread: thread)
        } else {
            // (A border's are the other lines it goes along.)
            Stitcher.sew(
                samples, settings: settings, thread: thread, exact: exact,
                holes: Self.areas.contains(settings.kind) || settings.kind == .border ? holes : []
            )
        }
        guard sewn.stitches.count >= 2 else { return nil }
        var resewn = self
        resewn.stitches = sewn.stitches
        resewn.pieces = sewn.pieces
        return resewn
    }

    /// Itself, `by` (mm) from where it is: the same stitches, somewhere else.
    func moved(by: CGVector) -> StitchObject {
        var moved = self
        moved.samples = samples.map {
            var sample = $0
            sample.x += Float(by.dx)
            sample.y += Float(by.dy)
            return sample
        }
        moved.stitches = stitches.map { CGPoint(x: $0.x + by.dx, y: $0.y + by.dy) }
        moved.path = path?.map { $0.applying(CGAffineTransform(translationX: by.dx, y: by.dy)) }
        moved.textAt = CGPoint(x: textAt.x + by.dx, y: textAt.y + by.dy)
        moved.holes = holes.map { $0.map { CGPoint(x: $0.x + by.dx, y: $0.y + by.dy) } }
        moved.text?.path = text?.path.map { Stitcher.textPath(Stitcher.textPath($0).map { $0.applying(CGAffineTransform(translationX: by.dx, y: by.dy)) }) }
        moved.settings.guide = settings.guide.map { Stitcher.guide(Stitcher.line($0).map { $0.applying(CGAffineTransform(translationX: by.dx, y: by.dy)) }) }
        moved.column = column?.map { CurvePoint(at: CGPoint(x: $0.at.x + by.dx, y: $0.at.y + by.dy), corner: $0.corner) }
        return moved
    }

    /// Itself, resized, stretched or turned: `by` takes each place on the
    /// cloth (mm) to where it goes. The pen's path is what's reshaped, and
    /// it's sewn again: the stitches stay as long and as close as they were,
    /// there are just more or fewer of them. A satin's column widens and
    /// narrows as the cloth under it would: stretched along the column it
    /// keeps its width, stretched across it gets wider. A fill's rows turn
    /// with it.
    func reshaped(by: CGAffineTransform) -> StitchObject {
        // How many times the area anything covers it makes it.
        let area = abs(by.a * by.d - by.b * by.c)
        if let text {
            return reshaped(text, by: by, area: area)
        }
        var reshaped = self
        reshaped.samples = samples.indices.map { index in
            var sample = samples[index]
            // The way the stroke is going here, over a few samples (one to
            // the next is mostly the hand's tremor).
            let (before, after) = (samples[max(index - 3, 0)], samples[min(index + 3, samples.count - 1)])
            let (dx, dy) = (CGFloat(after.x - before.x), CGFloat(after.y - before.y))
            let length = hypot(dx, dy)
            // How many times as long it makes the stroke here; the column
            // is the area over that as many times as wide.
            let longer = length > 1e-6 ? hypot(by.a * dx + by.c * dy, by.b * dx + by.d * dy) / length : area.squareRoot()
            if longer > 1e-6 {
                sample.width *= Float(area / longer)
            }
            let to = CGPoint(x: CGFloat(sample.x), y: CGFloat(sample.y)).applying(by)
            sample.x = Float(to.x)
            sample.y = Float(to.y)
            return sample
        }
        if settings.kind == .fill || settings.kind == .tartan {
            // Which way a row runs, once the cloth it's on is reshaped.
            let rows = (settings.angle ?? 0) * .pi / 180
            let (dx, dy) = (cos(rows), sin(rows))
            var turned = atan2(by.b * dx + by.d * dy, by.a * dx + by.c * dy) * 180 / .pi
            // (A row runs both ways: -90 to 90 says them all.)
            if turned > 90 { turned -= 180 }
            if turned <= -90 { turned += 180 }
            turned = (turned * 10).rounded() / 10
            if abs(turned - (settings.angle ?? 0)) > 0.01 {
                reshaped.settings.angle = turned
            }
        }
        if settings.kind == .sashiko {
            // Its pattern turns with it, all the way round (some of them
            // have a right way up).
            let was = (settings.angle ?? 0) * .pi / 180
            let (dx, dy) = (cos(was), sin(was))
            var turned = atan2(by.b * dx + by.d * dy, by.a * dx + by.c * dy) * 180 / .pi
            turned = (turned * 10).rounded() / 10
            if turned < 0 { turned += 360 }
            if turned >= 360 { turned -= 360 }
            if abs(turned - (settings.angle ?? 0)) > 0.01 {
                reshaped.settings.angle = turned
            }
        }
        reshaped.path = path?.map { $0.applying(by) }
        reshaped.holes = holes.map { $0.map { $0.applying(by) } }
        // (The line a fill's rows follow is on the cloth too.)
        reshaped.settings.guide = settings.guide.map { Stitcher.guide(Stitcher.line($0).map { $0.applying(by) }) }
        reshaped.column = column?.map { CurvePoint(at: $0.at.applying(by), corner: $0.corner) }
        // Too small to be sewn at all: it stays as it is.
        guard let sewn = reshaped.resewn() else { return self }
        reshaped = sewn
        if by.a * by.d - by.b * by.c < 0 {
            // Turned over, it's turned as far the other way.
            reshaped.angle = -angle
        } else {
            reshaped.angle = angle + Double(atan2(by.b, by.a)) * 180 / .pi
        }
        while reshaped.angle > 180 { reshaped.angle -= 360 }
        while reshaped.angle < -180 { reshaped.angle += 360 }
        return reshaped
    }
}

/// The design being drawn and the settings the next stroke is sewn with.
@Observable
final class DesignModel: Identifiable {
    let id: UUID
    private(set) var name: String
    private(set) var hoop: Hoop {
        didSet { checkSoon() }
    }
    /// The unit its sizes are shown in.
    private(set) var unit: LengthUnit
    /// The grid ruled on its cloth.
    private(set) var grid = Grid.medium
    /// Whose it is, and what there is to say about it.
    private(set) var author = ""
    private(set) var notes = ""
    /// The color of the cloth it's shown on, and its weave: none, a cloth
    /// of that color and nothing more.
    private(set) var cloth = Cloth.natural
    private(set) var weave: Weave?
    /// How far apart its grid was last ruled: what it's ruled at when
    /// it's put back.
    private var gridShown = Grid.medium

    /// When it was last changed (or made, if it never was).
    private(set) var edited = Date()
    /// Told of each change, as it's made: whoever keeps the design, so
    /// it's still there the next time the app is opened.
    @ObservationIgnored var onEdit: ((DesignModel) -> Void)?

    /// What's in the design, in the order it's sewn.
    private(set) var objects: [StitchObject] = [] {
        didSet { checkSoon() }
    }
    /// The pictures laid on the cloth to draw over, the first under the
    /// others: under everything that's sewn, and not sewn themselves.
    private(set) var references: [ReferenceImage] = []
    /// What's likely to go wrong when it's sewn, the most serious first:
    /// found a moment after each change to it (see `checkSoon`).
    private(set) var issues: [Issue] = []
    @ObservationIgnored private var checking: Task<Void, Never>?
    /// What a change is taken back to: what was in the design, and the
    /// pictures it was drawn over.
    private struct Step: Equatable {
        var objects: [StitchObject]
        var references: [ReferenceImage]
    }
    private var past: [Step] = []
    private var future: [Step] = []
    /// The design as it is, to take a change back to.
    private var now: Step { Step(objects: objects, references: references) }
    /// What the design was, and how far what's picked was turned, when the
    /// angle began to be set little by little (see `turnSelection`).
    private var turningFrom: (objects: [StitchObject], angle: Double)?
    /// What the design was when a setting of what's picked (or how
    /// strongly a picture under it shows) began to be tried out (see
    /// `adjustSelection`, `adjustReference`).
    private var adjustingFrom: Step?

    var tool: Tool = .running {
        didSet {
            if oldValue.places, tool != oldValue {
                // Put down, a tool that places a path leaves the one it was
                // on as a line.
                finishPath(closed: false)
            }
            if oldValue == .angle, tool != .angle {
                endAiming()
            }
            if oldValue == .type, tool != .type {
                pickingTextPath = false
            }
            if oldValue == .column, tool != .column {
                // And the column tool, the column it was on.
                finishColumn()
            }
            if tool.places {
                pathTool = tool
            }
            if tool.isRuns {
                runTool = tool
            }
            if tool.isSatins {
                satinTool = tool
            }
            if tool.isFills {
                fillTool = tool
            }
            if tool.isErasers {
                eraseTool = tool
            }
        }
    }
    /// The tool that has the running stitch's place among the tools: the
    /// one of them that was last in hand.
    private(set) var runTool = Tool.running
    /// And the one that has the satin's.
    private(set) var satinTool = Tool.satin
    /// And the one that has the fill's: the fill, or the blob brush.
    private(set) var fillTool = Tool.fill
    /// And the eraser's: the eraser, or the scissors.
    private(set) var eraseTool = Tool.eraser
    /// Which way the rows of a fill drawn with the fill tool run, degrees
    /// (the way a clock's hands go, from level), and how far apart, mm.
    var fillAngle = 0.0
    var fillSpacingMm = 0.25
    /// The arrow shows the points of the object picked, to reshape it by
    /// them, instead of the frame that resizes it.
    var nodes = false
    /// Which of the points that show is picked (its handles show): the
    /// canvas says.
    var pickedNode: Int?
    /// The points of the object the arrow is dragging a point or a stretch
    /// of, as they were when the drag began.
    private var nodeBase: PenObject?
    /// The player, while it's open (see `Sequence.swift`); and the part
    /// of a stitch it has yet to sew, as time goes by.
    var player: Player?
    @ObservationIgnored var playerClock = 0.0
    /// What it shows besides the stitches: nothing, to begin with.
    var playerShows: Set<PlayerShow> = []
    /// How wide the eraser rubs out, mm.
    var eraserSizeMm = 3.0
    /// The eraser is a square that stays upright on the cloth as it's
    /// rubbed along; not, a disc.
    var eraserSquare = false
    /// How wide the blob brush paints, mm, and how much of the hand's
    /// tremor it takes out, 0 to 100.
    var blobSizeMm = 4.0
    var blobSmoothness = 40.0
    /// The points of the column the satin column tool is placing, in the
    /// order they were placed: one edge's, then the other's, pair by pair.
    private(set) var column: [CurvePoint] = []
    /// The tool that places paths that was last in hand: the pen tool, or
    /// the curvature tool (they share a place among the tools).
    private(set) var pathTool = Tool.pen
    /// The points the curvature tool has placed of the path it's in the
    /// middle of, when it began it (`path` is the curve through them). And,
    /// when it's going on with an object instead, how many points that had:
    /// those keep the curves they have.
    private var curve: [CurvePoint] = []
    private var wentOnFrom: Int?
    /// The path the pen tool is in the middle of: not in the design yet.
    private(set) var path: [PathPoint] = []
    /// The object the path being placed goes on with (it began as that
    /// object's own points); none, for a new path.
    private(set) var continuing: StitchObject.ID?
    /// The points last worked out for the pen tool to go on from, and the
    /// object they're of: working them out isn't done over and over.
    @ObservationIgnored private var fitted: (of: StitchObject, pen: PenObject)?
    /// The objects picked: the ones the arrow moves, marked in the layers.
    private(set) var selection: Set<StitchObject.ID> = []
    var stitchLengthMm = 2.5
    var satinWidthMm = 4.0
    var satinSpacingMm = 0.4
    /// What the satin tool's stitches look like: one of the satins ready
    /// to pick sets it, with the width and the spacing.
    private(set) var satinLook = SatinLook.plain
    /// How the next text put on the cloth is set, and the kind of stitch
    /// its letters are sewn in.
    private(set) var nextText = Lettering.usual
    private(set) var nextTextKind = StitchKind.satin
    /// The text in hand is waiting for the path it's to go on: the next
    /// object the type tool taps.
    var pickingTextPath = false
    /// The text is being typed, in the lettering panel: a tap on the
    /// cloth then is done typing, not a place for another text.
    var typingText = false
    /// The line across the fill in hand as it was when the fill angle
    /// tool's drag of one of its points began (and whether it was the
    /// fill's own), and as it's shown now.
    private var aimBase: (points: [PathPoint], own: Bool, shown: [PathPoint])?
    /// Which shape the line of a fill was last found to be laid in, and
    /// the fill it's of: it's searched for, not done over and over.
    @ObservationIgnored private var laid: (of: StitchObject, rows: RowsLaid?)?
    var pressureSetsWidth = true
    var thread = ThreadColor.initial
    /// How what's on the cloth is shown: as thread, to begin with.
    var view = ClothView.thread

    /// Goes up each time the view is asked to show the whole hoop again:
    /// in the middle of the screen, or (`fitsBetween`) in what of it the
    /// bars and panels leave clear.
    private(set) var fitRequests = 0
    private(set) var fitsBetween = false
    /// How large the cloth is shown, points a mm: the canvas says, as it's
    /// zoomed. And the size it's asked to show it at, each time
    /// `zoomRequests` goes up.
    var shownScale: CGFloat = Zoom.actual
    private(set) var zoomRequests = 0
    private(set) var zoomTarget: CGFloat = Zoom.actual

    init(name: String, hoop: Hoop, unit: LengthUnit) {
        id = UUID()
        self.name = name
        self.hoop = hoop
        self.unit = unit
    }

    /// A design as it was left, the last time the app was open: itself
    /// again (`id`), with all it had in it and nothing to undo.
    init(
        id: UUID, name: String, hoop: Hoop, unit: LengthUnit, grid: Grid, cloth: Cloth, weave: Weave?, author: String,
        notes: String, edited: Date, objects: [StitchObject], references: [ReferenceImage] = []
    ) {
        self.id = id
        self.name = name
        self.hoop = hoop
        self.unit = unit
        self.grid = grid
        self.cloth = cloth
        self.weave = weave
        self.author = author
        self.notes = notes
        self.edited = edited
        self.objects = objects
        self.references = references
        checkSoon()
    }

    /// Looks the design over for what's likely to go wrong when it's
    /// sewn, once it's been left alone a moment: not at each step of a
    /// change that's still being made. What's hidden isn't sewn, and
    /// isn't looked at.
    private func checkSoon() {
        checking?.cancel()
        checking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            let sewn = objects.filter { !$0.hidden && $0.stitches.count >= 2 }
            guard !sewn.isEmpty else {
                issues = []
                return
            }
            let found = await IssueCheck.found(name: name, hoop: hoop, objects: sewn.map(Stitcher.exported))
            guard !Task.isCancelled else { return }
            let ids = sewn.map(\.id)
            issues = found.enumerated().map { index, issue in
                Issue(
                    id: index, level: issue.level, kind: issue.kind,
                    object: issue.object.flatMap { ids.indices.contains(Int($0)) ? ids[Int($0)] : nil },
                    values: issue.values, places: Int(issue.places)
                )
            }
        }
    }

    /// Picks out the object an issue is about, with the arrow that
    /// picks: there to be looked at and changed. (Nothing, of an issue
    /// that's about the design as a whole.)
    func show(_ issue: Issue) {
        guard let id = issue.object, objects.contains(where: { $0.id == id }) else { return }
        tool = .select
        select(id)
    }

    /// It's changed: now is when it last was, and whoever keeps it is told.
    private func touch() {
        edited = Date()
        onEdit?(self)
    }

    /// How the next stroke is sewn.
    var settings: StitchSettings {
        // (Whether pressure sets the width goes with a line of running
        // stitch too: it's what it has for a width, sewn as a satin later.)
        if tool == .satin {
            StitchSettings(
                kind: .satin, widthMm: satinWidthMm, spacingMm: satinSpacingMm,
                look: satinLook == .plain ? nil : satinLook, pressureWidth: pressureSetsWidth
            )
        } else if tool == .fill {
            StitchSettings(kind: .fill, spacingMm: fillSpacingMm, angle: fillAngle)
        } else {
            StitchSettings(kind: .running, lengthMm: stitchLengthMm, pressureWidth: pressureSetsWidth)
        }
    }

    /// The satin ready to pick that the satin tool is set as, if it's set
    /// as one of them: none, once its width or spacing is set to another.
    var satinPreset: SatinPreset? {
        SatinPreset.all.first {
            $0.look == satinLook && abs($0.widthMm - satinWidthMm) < 0.001 && abs($0.spacingMm - satinSpacingMm) < 0.001
        }
    }

    /// Sets the satin tool as a satin ready to pick.
    func use(_ preset: SatinPreset) {
        satinWidthMm = preset.widthMm
        satinSpacingMm = preset.spacingMm
        satinLook = preset.look
    }

    /// How many stitches the design is: its objects', and those of the
    /// ways sewn from one to the next.
    var stitchCount: Int {
        objects.reduce(0) { $0 + $1.stitches.count } + links.reduce(0) { $0 + max($1.stitches.count - 2, 0) }
    }
    var canUndo: Bool { !past.isEmpty || !path.isEmpty || !column.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var isEmpty: Bool { objects.isEmpty }

    /// Adds a stroke the pen just finished, sewn as `sewn`.
    func add(samples: [PenSample], sewn: Stitching) {
        guard sewn.stitches.count >= 2 else { return }
        let name = newName(settings.kind, among: objects)
        change {
            objects.append(StitchObject(
                name: name,
                samples: samples,
                settings: settings,
                thread: thread,
                stitches: sewn.stitches,
                pieces: sewn.pieces
            ))
        }
        selection = []
    }

    /// Adds a point to the path the pen tool is placing.
    func addPoint(_ point: PathPoint) {
        if path.isEmpty {
            // A new path: nothing else is picked while it's placed.
            selection = []
        }
        path.append(point)
    }

    /// What the pen tool has in hand while it's placing no path: the one
    /// object picked, as the points it goes on from. Its points show on the
    /// cloth; an end of a line is where to go on from, its outline where to
    /// add a point, a point where to take one away. Nothing, with none or
    /// several picked, or one that's locked or hidden.
    var penObject: PenObject? {
        guard tool.places, path.isEmpty, selection.count == 1,
              let object = objects.first(where: { selection.contains($0.id) }),
              !object.locked, !object.hidden else { return nil }
        if let fitted, fitted.of == object {
            return fitted.pen
        }
        guard let anchors = object.anchors else { return nil }
        let pen = PenObject(id: object.id, points: anchors.points, closed: anchors.closed)
        fitted = (object, pen)
        return pen
    }

    /// Goes on with the line in hand from one of its ends: its points are
    /// the path being placed again, that end the last of them. The object
    /// stays as it is until the path ends.
    func resumePath(fromStart: Bool) {
        guard let pen = penObject, !pen.closed else { return }
        path = fromStart ? pen.points.reversed().map(\.turnedRound) : pen.points
        continuing = pen.id
        curve = []
        wentOnFrom = path.count
    }

    // MARK: The brushes

    /// The pen painted `line` (mm) with the blob brush, the cloth shown at
    /// `scale` points a mm.
    func paint(_ line: [CGPoint], scale: CGFloat) {
        guard !line.isEmpty, scale > 0 else { return }
        if tool == .blob {
            blob(line, scale: scale)
        } else if tool == .eraser {
            erase(line, scale: scale)
        }
    }

    // MARK: What the thread does after an object

    /// Says what the thread does once an object is sewn. One change.
    func setAfter(_ after: AfterSewn, for id: StitchObject.ID) {
        guard let index = objects.firstIndex(where: { $0.id == id }), objects[index].after != after else { return }
        change { objects[index].after = after }
    }

    // MARK: A design read from a drawing

    /// Puts the objects read from a drawing on the cloth, sewn, over the
    /// pictures it was drawn over, if it has any: all there is in the
    /// design, to begin with (nothing to undo). How many objects there
    /// are (one there's nothing to sew of is left out).
    @discardableResult
    func load(_ opened: OpenedDesign) -> Int {
        let made = sewn(opened, among: [])
        objects = made
        references = opened.references.compactMap(ReferenceImage.init(kept:))
        past.removeAll()
        future.removeAll()
        selection = []
        return made.count
    }

    /// Adds the objects read from a drawing to what's on the cloth, after
    /// it in the sewing, and picks them out with the arrow: one change.
    /// How many of them there are (none: nothing changes).
    @discardableResult
    func place(_ opened: OpenedDesign) -> Int {
        let made = sewn(opened, among: objects)
        guard !made.isEmpty else { return 0 }
        tool = .select
        change { objects += made }
        selection = Set(made.map(\.id))
        return made.count
    }

    /// The objects read from a drawing, sewn, and named: as the drawing
    /// calls them or, with no name there, for what they are, numbered on
    /// from `others`.
    private func sewn(_ opened: OpenedDesign, among others: [StitchObject]) -> [StitchObject] {
        var made: [StitchObject] = []
        for read in opened.objects {
            let line = Stitcher.line(of: read)
            var object = StitchObject(
                name: "", samples: line.map { PenSample(x: Float($0.x), y: Float($0.y), pressure: 1) },
                // (Its thread by its name, where it's one of the basic ones;
                // by its color's own code otherwise.)
                settings: read.settings,
                thread: ThreadColor.palette.first { $0.rgb == read.thread } ?? ThreadColor(own: read.thread),
                stitches: [], pieces: []
            )
            object.exact = true
            object.closed = read.closed
            object.holes = Stitcher.holes(of: read)
            object.column = Stitcher.column(of: read)
            object.after = read.after
            object.photo = read.photo.map { PhotoSource($0) }
            if let text = read.text {
                object.text = text
                object.textAt = CGPoint(x: CGFloat(read.x), y: CGFloat(read.y))
            }
            guard var sewn = object.resewn() else { continue }
            // What it's called in the drawing; or, with no name there, what
            // it is.
            let named = read.name.trimmingCharacters(in: .whitespaces)
            sewn.name = !named.isEmpty ? named : read.text.map(Lettering.name) ?? newName(sewn.settings.kind, among: others + made)
            made.append(sewn)
        }
        return made
    }

    // MARK: An agent's changes

    /// A number that's another whenever the design has changed.
    var revision: UInt64 {
        edited.timeIntervalSinceReferenceDate.bitPattern
    }

    /// The design as an agent is told of it: every object there is, in
    /// the order they're sewn, and the revision that's of.
    var told: McpRead {
        McpRead(
            name: name, hoopW: hoop.width, hoopH: hoop.height, revision: revision,
            objects: objects.map {
                McpObject(id: $0.id.uuidString, hidden: $0.hidden, locked: $0.locked, object: Stitcher.exported($0))
            }
        )
    }

    /// Has the design be what an agent made of it: each object one there
    /// is, as it was (but for its name, and whether it's hidden or
    /// locked), or a new one, sewn as one read from a drawing is. One
    /// change, to undo. What each of them goes by now, in their order
    /// (empty, of one there was nothing to sew of). Not done, of a
    /// design that's changed since the agent read it.
    func apply(_ change: McpChange) -> [String]? {
        guard change.revision == revision else { return nil }
        var made: [StitchObject] = []
        var ids: [String] = []
        for part in change.parts {
            if let kept = part.kept {
                guard var object = objects.first(where: { $0.id.uuidString == kept }) else { return nil }
                let named = part.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !named.isEmpty {
                    object.name = named
                }
                (object.hidden, object.locked) = (part.hidden, part.locked)
                made.append(object)
                ids.append(kept)
            } else if let opened = part.opened {
                guard var object = sewn(OpenedDesign(hoop: nil, objects: [opened], references: []), among: objects + made).first else {
                    ids.append("")
                    continue
                }
                // A text turned, or turned over: set again as it is.
                if object.text != nil, part.turned != 0 || part.mirrored {
                    object.angle = Double(part.turned)
                    object.mirroredAcross = part.mirrored
                    object = object.resewn() ?? object
                }
                (object.hidden, object.locked) = (part.hidden, part.locked)
                made.append(object)
                ids.append(object.id.uuidString)
            } else {
                return nil
            }
        }
        if made != objects {
            self.change { objects = made }
        }
        let hoop = Hoop(width: change.hoopW, height: change.hoopH)
        if hoop.isValid {
            setHoop(hoop)
        }
        return ids
    }

    /// Takes back the last change, for an agent: a change to what's on
    /// the cloth, and not a point of a line still being drawn. False:
    /// there's none.
    func undoLast() -> Bool {
        guard column.isEmpty, path.isEmpty, !past.isEmpty else { return false }
        undo()
        return true
    }

    // MARK: Photos

    /// Puts a photo in the middle of the hoop, `width` mm wide, sewn as
    /// `settings` say in `thread`, and picks it out with the arrow: to
    /// move, to size, and to set otherwise in the panel of stitches. One
    /// change. Not done, where there's nothing to sew of it that way.
    @discardableResult
    func addPhoto(_ photo: PhotoSource, width: Double, settings: StitchSettings, thread: ThreadColor) -> Bool {
        let samples = Photo.frame(width: width, aspect: photo.aspect).map { PenSample(x: Float($0.x), y: Float($0.y), pressure: 1) }
        var placed = StitchObject(name: "", samples: samples, settings: settings, thread: thread, stitches: [], pieces: [])
        placed.exact = true
        placed.closed = true
        placed.photo = photo
        guard var object = placed.resewn() else { return false }
        object.name = newName(.photo, among: objects)
        tool = .select
        change { objects.append(object) }
        selection = [object.id]
        return true
    }

    /// Says a photo picked is for dark cloth, or for light: the thread is
    /// then its picture's light, or its dark. One still in the thread
    /// photos start in goes into the other one, which shows on that
    /// cloth. One change.
    func setPhotoFabric(dark: Bool) {
        endAdjusting()
        adjustPicked { object in
            guard object.photo != nil else { return }
            object.settings.darkFabric = dark ? true : nil
            if object.thread.rgb == (dark ? Photo.darkThread : Photo.lightThread) {
                object.thread = Photo.thread(onDark: dark)
            }
        }
        endAdjusting()
    }

    /// Sews a photo picked the other way: as Reef's one wandering line, or
    /// as Flash's rows, set as that style first comes (rows 1.6 mm apart
    /// and loops 0.8 mm apart aren't the same thing). Its contrast, its
    /// cloth and its background are kept. One change.
    func setPhotoStyle(reef: Bool) {
        setSelection {
            guard $0.kind == .photo, ($0.reef == true) != reef else { return }
            $0.reef = reef ? true : nil
            ($0.spacingMm, $0.angle, $0.maze, $0.detail) = (nil, nil, nil, nil)
        }
    }

    /// Something picked is a photo: it isn't sewn as another kind.
    var photoPicked: Bool {
        objects.contains { selection.contains($0.id) && $0.photo != nil }
    }

    // MARK: Pictures to draw over

    /// Lays a picture on the cloth to draw over, where it's been laid
    /// (see `ReferenceImage.init(image:name:hoopWidth:hoopHeight:)`): over the ones there
    /// already, under everything sewn. One change.
    func addReference(_ reference: ReferenceImage) {
        change { references.append(reference) }
    }

    /// What the next picture laid to draw over is called: "Reference 2".
    var newReferenceName: String {
        var number = references.count + 1
        while references.contains(where: { $0.name == String(localized: "Reference \(number)") }) {
            number += 1
        }
        return String(localized: "Reference \(number)")
    }

    /// Takes a reference off the cloth, or puts it back. It stays in the
    /// design. One change.
    func setReferenceHidden(_ hidden: Bool, for id: ReferenceImage.ID) {
        guard let index = references.firstIndex(where: { $0.id == id }), references[index].hidden != hidden else { return }
        change { references[index].hidden = hidden }
    }

    /// Sets how strongly a reference shows, from 0 (not at all) to 1 (as
    /// it is). Meant to be called over and over as it's tried out: until
    /// `endAdjusting`, it all counts as one change.
    func adjustReference(_ id: ReferenceImage.ID, opacity: Double) {
        endTurning()
        let opacity = min(max(opacity, 0), 1)
        guard let index = references.firstIndex(where: { $0.id == id }), references[index].opacity != opacity else { return }
        adjustingFrom = adjustingFrom ?? now
        references[index].opacity = opacity
        touch()
    }

    /// Takes a reference out of the design. One change.
    func removeReference(_ id: ReferenceImage.ID) {
        guard references.contains(where: { $0.id == id }) else { return }
        change { references.removeAll { $0.id == id } }
    }

    // MARK: Borders

    /// The border tool tapped object `id` (or none): a border is sewn
    /// round it. A new object, the outline of that one (round a fill and
    /// the holes in it, a satin's column, each letter of a text, a
    /// photo's frame), in a dark tone of its thread, sewn last, over
    /// everything; picked, to set otherwise in the panel of stitches. One
    /// change. Nothing, of what has no outline (a line of running
    /// stitch, another border) or is hidden; and of what has this border
    /// already, that one is picked.
    func addBorder(to id: StitchObject.ID?) {
        guard let tapped = objects.first(where: { $0.id == id && !$0.hidden }) else { return }
        let lines = Stitcher.borderLines(of: tapped)
        guard let first = lines.first else { return }
        var placed = StitchObject(
            name: "", samples: first.map { PenSample(x: Float($0.x), y: Float($0.y), pressure: 1) },
            settings: Border.usual, thread: Border.thread(round: tapped.thread), stitches: [], pieces: []
        )
        placed.exact = true
        placed.holes = Array(lines.dropFirst())
        if let there = objects.first(where: {
            $0.settings.kind == .border && $0.samples == placed.samples && $0.holes == placed.holes
        }) {
            selection = [there.id]
            return
        }
        guard var object = placed.resewn() else { return }
        object.name = newName(.border, among: objects)
        change { objects.append(object) }
        selection = [object.id]
    }

    /// The box round all that's sewn, mm.
    var sewnBounds: CGRect {
        objects.reduce(CGRect.null) { $0.union($1.bounds) }
    }

    // MARK: Nodes

    /// The object whose points the arrow shows, to reshape it by: the one
    /// picked, with nodes on. None for lettering, for a satin placed as a
    /// column (which have no line of points to move), or for one that's
    /// locked or hidden: those keep their frame.
    var nodeObject: PenObject? {
        guard nodes, tool == .select, selection.count == 1,
              let object = objects.first(where: { selection.contains($0.id) }),
              !object.locked, !object.hidden, object.text == nil, object.photo == nil, object.column == nil,
              !object.bordersMore else { return nil }
        if let fitted, fitted.of == object {
            return fitted.pen
        }
        guard let anchors = object.anchors else { return nil }
        let pen = PenObject(id: object.id, points: anchors.points, closed: anchors.closed)
        fitted = (object, pen)
        return pen
    }

    /// The arrow dragged point `index` of the object whose points show to
    /// `to` (mm): it goes there, its handles with it, and the object is
    /// the shape its points make now. Called over and over as it's
    /// dragged: one change, once `endNodes` is.
    func dragNode(_ index: Int, to: CGPoint) {
        guard let base = nodeBase ?? nodeObject, base.points.indices.contains(index) else { return }
        nodeBase = base
        var points = base.points
        let by = CGAffineTransform(translationX: to.x - points[index].at.x, y: to.y - points[index].at.y)
        points[index] = points[index].applying(by)
        adjustPicked { $0.place(by: points, closed: base.closed) }
    }

    /// The arrow dragged the stretch after point `index`, by the place
    /// `along` it (0 to 1), `by` so far (mm): it bends that way, a
    /// straight stretch into a curve. Called over and over, as `dragNode`.
    func bendNodes(after index: Int, along: CGFloat, by: CGVector) {
        guard let base = nodeBase ?? nodeObject, base.points.indices.contains(index) else { return }
        nodeBase = base
        var points = Stitcher.bent(base.points, closed: base.closed, after: index, along: along, by: by)
        guard points.count == base.points.count else { return }
        for at in points.indices {
            points[at].split = base.points[at].split
        }
        // The handles towards each other are what moved: at an end the
        // path goes smoothly through, the other handle turns with it.
        let next = (index + 1) % points.count
        if base.points[index].isSmooth {
            points[index].straighten(out: false)
        }
        if base.points[next].isSmooth {
            points[next].straighten(out: true)
        }
        adjustPicked { $0.place(by: points, closed: base.closed) }
    }

    /// The arrow dragged a handle of point `index` to `to` (mm): the one
    /// the curve leaves the point by (`out`), or the one it comes in by.
    /// The curve goes that way through the point. Where it went smoothly
    /// through it, it still does: the other handle turns with this one,
    /// as long as it was. Dropped on the point, the handle's gone: a
    /// corner that side. Called over and over, as `dragNode`.
    func dragHandle(of index: Int, out: Bool, to: CGPoint) {
        guard let base = nodeBase ?? nodeObject, base.points.indices.contains(index) else { return }
        nodeBase = base
        var points = base.points
        var point = points[index]
        let smooth = point.isSmooth
        let far = hypot(to.x - point.at.x, to.y - point.at.y)
        if out {
            point.handleOut = far < 0.3 ? point.at : to
        } else {
            point.handleIn = far < 0.3 ? point.at : to
        }
        if smooth, far >= 0.3 {
            point.straighten(out: !out)
        } else {
            // (A corner's handles are set one by one: it stays a corner,
            // though they should come to lie straight across.)
            point.split = true
        }
        points[index] = point
        adjustPicked { $0.place(by: points, closed: base.closed) }
    }

    /// The point picked of the object whose points show is one the path
    /// goes smoothly through: there's it to split.
    var canSplitNode: Bool {
        guard let index = pickedNode, let points = nodeObject?.points, points.indices.contains(index) else { return false }
        return points[index].isSmooth
    }

    /// Splits the point picked: a corner from now on, its handles where
    /// they are but each going its own way. One change.
    func splitNode() {
        guard canSplitNode, let index = pickedNode, let pen = nodeObject,
              let place = objects.firstIndex(where: { $0.id == pen.id }) else { return }
        var points = pen.points
        points[index].split = true
        repath(place, points, closed: pen.closed)
    }

    /// The drag of a point or a stretch is over: it was one change.
    func endNodes() {
        nodeBase = nil
        endAdjusting()
    }

    // MARK: The eraser

    /// The eraser was rubbed along `line` (mm), the cloth shown at `scale`
    /// points a mm. What's under it is gone: a fill loses that area (and
    /// may be left in pieces, each an object, or with a hole in it), a
    /// line is cut where it passes, into so many lines. Of what's picked
    /// only, with anything picked; of anything, with nothing. Lettering
    /// stays as it is, and so does a satin placed as a column, and what's
    /// locked or hidden. One change.
    private func erase(_ line: [CGPoint], scale: CGFloat) {
        var remade: [StitchObject] = []
        var left: Set<StitchObject.ID> = []
        var changed = false
        for (place, object) in objects.enumerated() {
            guard selection.isEmpty || selection.contains(object.id),
                  !object.locked, !object.hidden, object.text == nil, object.photo == nil, object.column == nil,
                  !object.bordersMore,
                  let pieces = erased(object, along: line, scale: scale) else {
                remade.append(object)
                continue
            }
            changed = true
            for (index, piece) in pieces.enumerated() {
                var piece = piece
                // (The first of them is the object still; the rest are new,
                // and named as such, among what there is now.)
                if index > 0 {
                    piece.name = newName(piece.settings.kind, among: remade + objects[(place + 1)...])
                }
                remade.append(piece)
                left.insert(piece.id)
            }
        }
        guard changed else { return }
        let picked = !selection.isEmpty
        change { objects = remade }
        if picked {
            selection = selection.union(left).intersection(remade.map(\.id))
        }
    }

    /// What the eraser leaves of an object: nothing said, where it rubbed
    /// none of it out; otherwise its pieces, sewn (none, all of it gone).
    private func erased(_ object: StitchObject, along line: [CGPoint], scale: CGFloat) -> [StitchObject]? {
        if StitchObject.areas.contains(object.settings.kind) {
            guard let pieces = Stitcher.erase(
                area: object.samples, exact: object.exact, holes: object.holes, along: line, size: eraserSizeMm, square: eraserSquare
            ) else { return nil }
            return pieces.enumerated().compactMap { index, piece in
                var made = index == 0 ? object : object.again()
                made.samples = piece.outline.map { PenSample(x: Float($0.x), y: Float($0.y), pressure: 1) }
                made.holes = piece.holes
                // (An outline as it is now: not a line drawn by hand, to
                // smooth, nor the points it was placed by.)
                made.exact = true
                made.path = nil
                made.closed = true
                return made.resewn()
            }
        }
        guard let anchors = object.anchors,
              let pieces = Stitcher.erase(
                  line: anchors.points, closed: anchors.closed, along: line, size: eraserSizeMm, least: 2 / scale, square: eraserSquare
              ) else { return nil }
        return pieces.enumerated().compactMap { index, points in
            placed(points, closed: false, as: object.settings, from: index == 0 ? object : object.again())
        }
    }

    // MARK: The scissors

    /// The points each object goes by, as last worked out for the
    /// scissors: finding a hand-drawn line's isn't done at every move of
    /// the pen.
    @ObservationIgnored private var cutOutlines: [StitchObject.ID: (of: StitchObject, points: [PathPoint], closed: Bool)] = [:]

    private func cutOutline(of object: StitchObject) -> (points: [PathPoint], closed: Bool)? {
        if let kept = cutOutlines[object.id], kept.of == object {
            return (kept.points, kept.closed)
        }
        guard let anchors = object.anchors else { return nil }
        if cutOutlines.count > 40 {
            cutOutlines.removeAll()
        }
        cutOutlines[object.id] = (object, anchors.points, anchors.closed)
        return anchors
    }

    /// Where the scissors at `at` (mm) would cut, no further than `reach`
    /// from an outline: of one of the objects picked before any other,
    /// then of the one in front. A point of the outline near enough is
    /// where it's cut. Nowhere, at an end of a line (there's nothing to
    /// cut off), or on lettering, a satin placed as a column, or what's
    /// locked or hidden.
    func cutPlace(at: CGPoint, within reach: CGFloat) -> CutPlace? {
        let picked = objects.filter { selection.contains($0.id) }
        let rest = objects.reversed().filter { !selection.contains($0.id) }
        for object in picked + rest {
            guard !object.locked, !object.hidden, object.text == nil, object.photo == nil, object.column == nil,
                  !object.bordersMore,
                  object.bounds.insetBy(dx: -reach, dy: -reach).contains(at),
                  let outline = cutOutline(of: object) else { continue }
            let (points, count) = (outline.points, outline.points.count)
            func apart(_ p: CGPoint) -> CGFloat { hypot(p.x - at.x, p.y - at.y) }
            var place: (after: Int, along: CGFloat, at: CGPoint)?
            // A point of it, near enough.
            if let index = points.indices.min(by: { apart(points[$0].at) < apart(points[$1].at) }),
               apart(points[index].at) <= reach * 0.6 {
                place = (index, 0, points[index].at)
            } else {
                // Or the place nearest on a stretch between two.
                var least = reach
                for index in 0..<(outline.closed ? count : count - 1) {
                    let (a, b) = (points[index], points[(index + 1) % count])
                    let near = Self.nearest(at, from: a, to: b)
                    if apart(near.at) <= least {
                        least = apart(near.at)
                        place = (index, near.along, near.at)
                    }
                }
                // (At the very end of a stretch, it's the point there.)
                if let found = place, found.along > 0.999 {
                    place = ((found.after + 1) % count, 0, points[(found.after + 1) % count].at)
                } else if let found = place, found.along < 0.001 {
                    place = (found.after, 0, points[found.after].at)
                }
            }
            guard let place else { continue }
            if !outline.closed, place.along == 0, place.after == 0 || place.after == count - 1 {
                continue
            }
            return CutPlace(id: object.id, after: place.after, along: place.along, at: place.at, outline: points, closed: outline.closed)
        }
        return nil
    }

    /// The place on the stretch from `a` to `b` nearest `at`: how far
    /// along it (as a point put in there is, see `insertPoint`), and where.
    private static func nearest(_ at: CGPoint, from a: PathPoint, to b: PathPoint) -> (along: CGFloat, at: CGPoint) {
        func apart(_ p: CGPoint) -> CGFloat { hypot(p.x - at.x, p.y - at.y) }
        if a.straight(to: b) {
            let (dx, dy) = (b.at.x - a.at.x, b.at.y - a.at.y)
            let length = dx * dx + dy * dy
            let along = length > 0 ? min(max(((at.x - a.at.x) * dx + (at.y - a.at.y) * dy) / length, 0), 1) : 0
            return (along, CGPoint(x: a.at.x + dx * along, y: a.at.y + dy * along))
        }
        func curve(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            let (w0, w1, w2, w3) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
            return CGPoint(
                x: w0 * a.at.x + w1 * a.handleOut.x + w2 * b.handleIn.x + w3 * b.at.x,
                y: w0 * a.at.y + w1 * a.handleOut.y + w2 * b.handleIn.y + w3 * b.at.y
            )
        }
        // Roughly, then closer and closer about there.
        let steps = 40
        var best = (0...steps).map { CGFloat($0) / CGFloat(steps) }.min { apart(curve($0)) < apart(curve($1)) } ?? 0
        var span = 1 / CGFloat(steps)
        for _ in 0..<12 {
            span /= 2
            for t in [best - span, best + span] where t >= 0 && t <= 1 && apart(curve(t)) < apart(curve(best)) {
                best = t
            }
        }
        return (best, curve(best))
    }

    /// The scissors cut there. A line is in two, each a line of its own,
    /// the second sewn straight after the first (the thread isn't cut
    /// between them); what came after the line comes after the second. A
    /// shape's outline is opened: the same object, beginning and ending at
    /// the cut. One change; what's left is picked. Nothing, where a piece
    /// would be too short to sew.
    func cut(_ place: CutPlace) {
        guard let index = objects.firstIndex(where: { $0.id == place.id }) else { return }
        let object = objects[index]
        // (Still the outline that was aimed at.)
        guard let outline = cutOutline(of: object), outline.points == place.outline, outline.closed == place.closed,
              outline.points.indices.contains(place.after) else { return }
        var points = outline.points
        var cut = place.after
        if place.along > 0 {
            // A point there first, the outline keeping its shape.
            let next = (place.after + 1) % points.count
            let (a, b) = (points[place.after], points[next])
            func between(_ p: CGPoint, _ q: CGPoint) -> CGPoint {
                CGPoint(x: p.x + (q.x - p.x) * place.along, y: p.y + (q.y - p.y) * place.along)
            }
            if a.straight(to: b) {
                points.insert(PathPoint(between(a.at, b.at)), at: place.after + 1)
            } else {
                let (q0, q1, q2) = (between(a.at, a.handleOut), between(a.handleOut, b.handleIn), between(b.handleIn, b.at))
                let (r0, r1) = (between(q0, q1), between(q1, q2))
                points[place.after].handleOut = q0
                points[next].handleIn = q2
                points.insert(PathPoint(at: between(r0, r1), handleIn: r0, handleOut: r1), at: place.after + 1)
            }
            cut = place.after + 1
        }
        let count = points.count
        if outline.closed {
            // From the cut round to the cut again.
            var opened = (0..<count).map { points[(cut + $0) % count] }
            var last = opened[0]
            opened[0].handleIn = opened[0].at
            last.handleOut = last.at
            opened.append(last)
            guard let made = placed(opened, closed: false, as: object.settings, from: object) else { return }
            change { objects[index] = made }
            selection = [made.id]
            return
        }
        guard cut > 0, cut < count - 1 else { return }
        var (left, right) = (Array(points[...cut]), Array(points[cut...]))
        left[cut].handleOut = left[cut].at
        right[0].handleIn = right[0].at
        guard var first = placed(left, closed: false, as: object.settings, from: object),
              var second = placed(right, closed: false, as: object.settings, from: object.again()) else { return }
        first.after = .jump
        second.after = object.after
        second.name = newName(object.settings.kind, among: objects)
        change {
            objects[index] = first
            objects.insert(second, at: index + 1)
        }
        selection = [first.id, second.id]
    }

    /// How near a line painted keeps to the hand (points on the screen) and
    /// how many times it's relaxed, for a smoothness of 0 to 100.
    private static func fidelity(_ smoothness: Double) -> (tolerance: CGFloat, passes: Int) {
        let share = min(max(smoothness, 0), 100) / 100
        return (0.6 + 7.4 * share, Int((share * 4).rounded()))
    }

    // MARK: The satin column tool

    /// The two edges of the column being placed, as the curves through
    /// their points: to show.
    var columnEdges: (a: [PathPoint], b: [PathPoint]) {
        func edge(_ first: Int) -> [PathPoint] {
            let points = stride(from: first, to: column.count, by: 2).map { column[$0] }
            return points.count >= 2 ? Stitcher.curve(points, closed: false) : points.map { PathPoint($0.at) }
        }
        return (edge(0), edge(1))
    }

    /// There's a column to make of what's been placed: two pairs or more.
    var canFinishColumn: Bool { column.count >= 4 }

    /// A point more of the column: on the edge whose turn it is. A pair
    /// that would cross the column over is taken the other way round, so
    /// either edge can be placed first.
    func addColumnPoint(_ at: CGPoint) {
        if column.isEmpty {
            selection = []
        }
        column.append(CurvePoint(at: at))
        let count = column.count
        guard count >= 4, count.isMultiple(of: 2) else { return }
        let (a, b, c, d) = (column[count - 4].at, column[count - 3].at, column[count - 2].at, column[count - 1].at)
        func apart(_ p: CGPoint, _ q: CGPoint) -> CGFloat { hypot(p.x - q.x, p.y - q.y) }
        if apart(a, d) + apart(b, c) < apart(a, c) + apart(b, d) {
            column.swapAt(count - 2, count - 1)
        }
    }

    /// Ends the column being placed, and adds it to the design: a satin
    /// whose stitches lie along its pairs. Less than two pairs is dropped.
    func finishColumn() {
        let points = Array(column.prefix(column.count / 2 * 2))
        column = []
        guard points.count >= 4 else { return }
        // (Down its middle, for what else is made of it: another kind of
        // stitch, or the pen tool's points.)
        var middle: [CurvePoint] = []
        for index in stride(from: 0, to: points.count, by: 2) {
            let (one, other) = (points[index], points[index + 1])
            let between = CGPoint(x: (one.at.x + other.at.x) / 2, y: (one.at.y + other.at.y) / 2)
            middle.append(CurvePoint(at: between, corner: one.corner && other.corner))
        }
        let samples = PathPoint.flattened(Stitcher.curve(middle, closed: false), closed: false).map {
            PenSample(x: Float($0.x), y: Float($0.y), pressure: 1)
        }
        var placed = StitchObject(
            name: "", samples: samples,
            settings: StitchSettings(
                kind: .satin, spacingMm: satinSpacingMm,
                look: satinLook == .plain ? nil : satinLook, pressureWidth: false
            ),
            thread: thread, stitches: [], pieces: []
        )
        placed.exact = true
        placed.column = points
        guard var object = placed.resewn() else { return }
        object.name = newName(.satin, among: objects)
        change { objects.append(object) }
        selection = []
    }

    // MARK: The blob brush

    /// The blob brush's paint: a new fill; or, where it overlaps fills in
    /// the same thread, more of them. The one of those sewn last grows to
    /// take in the paint and the others, which go. One change.
    private func blob(_ line: [CGPoint], scale: CGFloat) {
        let (tolerance, passes) = Self.fidelity(blobSmoothness)
        var outline = Stitcher.blob(line, size: blobSizeMm, tolerance: tolerance / scale, passes: passes)
        guard outline.count >= 3 else { return }
        // (Joined to one, it may touch another it didn't: round again.)
        var joined: Set<Int> = []
        var grew = true
        while grew {
            grew = false
            for index in objects.indices where !joined.contains(index) {
                let object = objects[index]
                guard object.settings.kind == .fill, object.text == nil, object.thread == thread, !object.hidden, !object.locked else { continue }
                let whole = Stitcher.joined(outline, object.samples.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
                if whole.count >= 3 {
                    outline = whole
                    joined.insert(index)
                    grew = true
                }
            }
        }
        let samples = (outline + [outline[0]]).map { PenSample(x: Float($0.x), y: Float($0.y), pressure: 1) }
        if let keep = joined.max() {
            var grown = objects[keep]
            grown.samples = samples
            grown.exact = true
            // (Its points are worked out again from what it is now.)
            grown.path = nil
            grown.column = nil
            grown.closed = true
            guard let sewn = grown.resewn() else { return }
            change {
                objects[keep] = sewn
                objects = objects.enumerated().filter { $0.offset == keep || !joined.contains($0.offset) }.map(\.element)
            }
        } else {
            var painted = StitchObject(name: "", samples: samples, settings: StitchSettings(kind: .fill), thread: thread, stitches: [], pieces: [])
            painted.exact = true
            painted.closed = true
            guard var sewn = painted.resewn() else { return }
            sewn.name = newName(.fill, among: objects)
            change { objects.append(sewn) }
        }
        selection = []
    }

    // MARK: The curvature tool

    /// A point more of the path the curvature tool is placing: the curve
    /// goes smoothly through it. Going on with an object, the points that
    /// had keep their curves.
    func addCurvePoint(_ at: CGPoint) {
        guard tool != .column else {
            addColumnPoint(at)
            return
        }
        if path.isEmpty {
            // A new path: nothing else is picked while it's placed.
            selection = []
            curve = []
            wentOnFrom = nil
        }
        if let wentOnFrom {
            path = Stitcher.curve(path, goneOnTo: at, smooth: path.count > wentOnFrom)
        } else {
            curve.append(CurvePoint(at: at))
            path = Stitcher.curve(curve, closed: false)
        }
    }

    /// Turns a point between smooth and a corner: of the path being placed,
    /// or, with none, of the object in hand (one change).
    func turnCurvePoint(_ index: Int) {
        guard tool != .column else {
            if column.indices.contains(index) {
                column[index].corner.toggle()
            }
            return
        }
        if path.isEmpty {
            guard let pen = penObject, let place = objects.firstIndex(where: { $0.id == pen.id }),
                  pen.points.indices.contains(index) else { return }
            repath(place, Stitcher.curve(pen.points, closed: pen.closed, turning: index), closed: pen.closed)
        } else if wentOnFrom != nil {
            guard path.indices.contains(index) else { return }
            path = Stitcher.curve(path, closed: false, turning: index)
        } else if curve.indices.contains(index) {
            curve[index].corner.toggle()
            path = Stitcher.curve(curve, closed: false)
        }
    }

    /// Moves a point, the curve following: of the path being placed, or,
    /// with none, of the object in hand (one change).
    func moveCurvePoint(_ index: Int, to: CGPoint) {
        guard tool != .column else {
            if column.indices.contains(index) {
                column[index].at = to
            }
            return
        }
        if path.isEmpty {
            guard let pen = penObject, let place = objects.firstIndex(where: { $0.id == pen.id }),
                  pen.points.indices.contains(index) else { return }
            repath(place, Stitcher.curve(pen.points, closed: pen.closed, moving: index, to: to), closed: pen.closed)
        } else if wentOnFrom != nil {
            guard path.indices.contains(index) else { return }
            path = Stitcher.curve(path, closed: false, moving: index, to: to)
        } else if curve.indices.contains(index) {
            curve[index].at = to
            path = Stitcher.curve(curve, closed: false)
        }
    }

    /// Adds a smooth point to the object in hand, on its outline after the
    /// point at `index`, so far along to the next: its shape as it was,
    /// there to move. One change.
    func insertCurvePoint(after index: Int, along: CGFloat) {
        guard let pen = penObject, let place = objects.firstIndex(where: { $0.id == pen.id }),
              pen.points.indices.contains(index), pen.closed || index + 1 < pen.points.count else { return }
        repath(place, Stitcher.curve(pen.points, closed: pen.closed, addingAfter: index, along: along), closed: pen.closed)
    }

    /// Adds a point to the object in hand, on its outline between the
    /// point at `index` and the next: `along` of the way there, if that's
    /// straight; otherwise where the curve is at `along`, the curve
    /// keeping its shape. One change.
    /// `smooth`: the point added is one the path goes smoothly through,
    /// with a handle each side (on a straight stretch, along it: the
    /// path's the same until one's moved).
    func insertPoint(after index: Int, along: CGFloat, smooth: Bool = false) {
        // (The pen tool's object in hand, or the one the arrow shows the
        // points of.)
        guard let pen = penObject ?? nodeObject, let place = objects.firstIndex(where: { $0.id == pen.id }),
              pen.points.indices.contains(index), pen.closed || index + 1 < pen.points.count else { return }
        var points = pen.points
        let next = (index + 1) % points.count
        let (a, b) = (points[index], points[next])
        func between(_ p: CGPoint, _ q: CGPoint) -> CGPoint {
            CGPoint(x: p.x + (q.x - p.x) * along, y: p.y + (q.y - p.y) * along)
        }
        if a.straight(to: b) {
            var added = PathPoint(between(a.at, b.at))
            if smooth {
                // (A third of the way to the point either side of it.)
                added.handleIn = CGPoint(x: added.at.x + (a.at.x - added.at.x) / 3, y: added.at.y + (a.at.y - added.at.y) / 3)
                added.handleOut = CGPoint(x: added.at.x + (b.at.x - added.at.x) / 3, y: added.at.y + (b.at.y - added.at.y) / 3)
            }
            points.insert(added, at: index + 1)
        } else {
            let (q0, q1, q2) = (between(a.at, a.handleOut), between(a.handleOut, b.handleIn), between(b.handleIn, b.at))
            let (r0, r1) = (between(q0, q1), between(q1, q2))
            points[index].handleOut = q0
            points[next].handleIn = q2
            points.insert(PathPoint(at: between(r0, r1), handleIn: r0, handleOut: r1), at: index + 1)
        }
        repath(place, points, closed: pen.closed)
    }

    /// Takes a point away from the object in hand, while that leaves a
    /// line (or, of a shape, a shape). One change.
    func deletePoint(_ index: Int) {
        guard let pen = penObject ?? nodeObject, let place = objects.firstIndex(where: { $0.id == pen.id }),
              pen.points.indices.contains(index), pen.points.count > (pen.closed ? 3 : 2) else { return }
        var points = pen.points
        points.remove(at: index)
        repath(place, points, closed: pen.closed)
    }

    /// There's a line to make of the path being placed.
    var canFinishPath: Bool { path.count >= 2 }

    /// An object placed by `points`: `from` another (the same object, its
    /// name, its thread and the rest), or new.
    private func placed(_ points: [PathPoint], closed: Bool, as kind: StitchSettings, from: StitchObject? = nil) -> StitchObject? {
        var object = from ?? StitchObject(name: "", samples: [], settings: kind, thread: thread, stitches: [], pieces: [])
        object.settings = kind
        object.samples = PathPoint.flattened(points, closed: closed).map {
            PenSample(x: Float($0.x), y: Float($0.y), pressure: 1)
        }
        object.exact = true
        object.path = points
        object.closed = closed
        // (Placed by points, it's no longer a ladder.)
        object.column = nil
        return object.resewn()
    }

    /// How a new line of the pen tool's is sewn.
    private var line: StitchSettings {
        StitchSettings(kind: .running, lengthMm: stitchLengthMm)
    }

    /// The object at `index` placed by `points` instead of what it was: as
    /// one change, and left picked. Sewn as it was; or, with nothing to
    /// sew of it that way now, as a new path is.
    private func repath(_ index: Int, _ points: [PathPoint], closed: Bool) {
        let before = objects[index]
        // Nothing different, nothing changes.
        guard before.path != points || before.closed != closed else {
            selection = [before.id]
            return
        }
        var object = placed(points, closed: closed, as: before.settings, from: before)
        if object == nil {
            object = (closed ? placed(points, closed: true, as: StitchSettings(kind: .fill), from: before) : nil)
                ?? placed(points, closed: false, as: line, from: before)
            if let kind = object?.settings.kind {
                object?.name = newName(kind, among: objects.filter { $0.id != before.id })
            }
        }
        guard let object else { return }
        change { objects[index] = object }
        selection = [object.id]
    }

    /// Ends the path the pen tool was placing, and adds it to the design:
    /// `closed`, back to its first point, as a shape, filled; otherwise as
    /// a line of running stitch. (A shape with no area to it is the line.)
    /// Less than a line, it's just dropped. A path that went on with an
    /// object is that object again. Either way it's left picked, in hand
    /// for the pen tool to go on with.
    func finishPath(closed: Bool) {
        // (The curvature tool's own curve, closed, curves at every point.)
        let points = closed && !curve.isEmpty && wentOnFrom == nil ? Stitcher.curve(curve, closed: true) : path
        let going = continuing.flatMap { id in objects.firstIndex { $0.id == id } }
        path = []
        continuing = nil
        curve = []
        wentOnFrom = nil
        guard points.count >= 2 else { return }
        if let going {
            repath(going, points, closed: closed)
            return
        }
        let shape = closed ? placed(points, closed: true, as: StitchSettings(kind: .fill)) : nil
        guard var object = shape ?? placed(points, closed: false, as: line) else { return }
        object.name = newName(object.settings.kind, among: objects)
        change { objects.append(object) }
        selection = [object.id]
    }

    /// How large a ready shape is when it's added: this much of the hoop's
    /// shorter side.
    private static let shapeShare = 0.4

    /// Adds a ready shape in the middle of the hoop, filled, and picks it
    /// out with the arrow: to move, to size, and to sew as another kind.
    func addShape(_ outline: [CGPoint]) {
        let side = (Self.shapeShare * min(hoop.width, hoop.height)).rounded()
        guard let first = outline.first else { return }
        // Round it, and back to where it starts.
        let samples = (outline + [first]).map {
            PenSample(x: Float($0.x * side), y: Float($0.y * side), pressure: 1)
        }
        var placed = StitchObject(name: "", samples: samples, settings: StitchSettings(kind: .fill), thread: thread, stitches: [], pieces: [])
        placed.exact = true
        guard var object = placed.resewn() else { return }
        object.name = newName(object.settings.kind, among: objects)
        tool = .select
        change { objects.append(object) }
        selection = [object.id]
    }

    /// What a new object of the kind is called, `others` being there already.
    /// Numbered among its own kind: the second satin is "Satin 2". (And past
    /// any number still in use, when earlier ones were deleted.)
    private func newName(_ kind: StitchKind, among others: [StitchObject]) -> String {
        var number = others.count { $0.settings.kind == kind } + 1
        func named(_ number: Int) -> String {
            switch kind {
            case .running: String(localized: "Run \(number)")
            case .satin: String(localized: "Satin \(number)")
            case .fill: String(localized: "Fill \(number)")
            case .contour: String(localized: "Contour \(number)")
            case .blanket: String(localized: "Blanket \(number)")
            case .applique: String(localized: "Appliqué \(number)")
            case .meander: String(localized: "Meander \(number)")
            case .ripple: String(localized: "Ripple \(number)")
            case .cross: String(localized: "Cross-stitch \(number)")
            case .tartan: String(localized: "Tartan \(number)")
            case .motif: String(localized: "Motif \(number)")
            case .manual: String(localized: "Manual \(number)")
            case .photo: String(localized: "Photo \(number)")
            case .border: String(localized: "Border \(number)")
            case .sashiko: String(localized: "Sashiko \(number)")
            }
        }
        while others.contains(where: { $0.name == named(number) }) {
            number += 1
        }
        return named(number)
    }

    /// The kind of stitch what's picked is sewn in, if it's all of one kind.
    var selectionKind: StitchKind? {
        let kinds = Set(objects.filter { selection.contains($0.id) }.map(\.settings.kind))
        return kinds.count == 1 ? kinds.first : nil
    }

    /// Sews objects as another kind of stitch, from the path the pen drew
    /// (along it or, for the kinds that cover an area, what it goes round),
    /// as one change. Each is sewn as is usual for the kind, and named for
    /// what it is now. The locked ones stay, and so do those there's
    /// nothing to sew of that way (a line that goes round no area, filled).
    func setStitch(_ kind: StitchKind, for ids: Set<StitchObject.ID>) {
        var remade = objects
        for index in remade.indices {
            var object = remade[index]
            // (A photo stays one: it's a picture that's sewn, not a line.)
            guard ids.contains(object.id), !object.locked, object.settings.kind != kind, object.photo == nil, kind != .photo else { continue }
            object.settings = StitchSettings(kind: kind, pressureWidth: object.settings.pressureWidth)
            if kind == .motif {
                // (Something to repeat, until it's given a drawing.)
                object.settings.motifLines = Motif.usual
            }
            guard var sewn = object.resewn() else { continue }
            // (Lettering is called what it says, however it's sewn.)
            if object.text == nil {
                sewn.name = newName(kind, among: remade.filter { $0.id != object.id })
            }
            remade[index] = sewn
        }
        guard remade != objects else { return }
        change { objects = remade }
    }

    /// How what's picked is sewn, if it's all of one kind: the first of
    /// them that isn't locked speaks for them all.
    var selectionSettings: StitchSettings? {
        guard selectionKind != nil else { return nil }
        return objects.first { selection.contains($0.id) && !$0.locked }?.settings
    }

    /// Changes how what's picked is sewn, and sews it again. Meant to be
    /// called over and over as a setting is tried out: until
    /// `endAdjusting`, it all counts as one change. The locked ones stay.
    func adjustSelection(_ edit: (inout StitchSettings) -> Void) {
        adjustPicked { object in
            let before = object.settings
            edit(&object.settings)
            // (A fill's line goes round with its angle.)
            object.turnRowLine(from: before)
        }
    }

    /// `adjustSelection`, for a change that takes more than the settings
    /// to work out (the object's own outline: a fill's line).
    private func adjustPicked(_ edit: (inout StitchObject) -> Void) {
        endTurning()
        var remade = objects
        for index in remade.indices where selection.contains(remade[index].id) && !remade[index].locked {
            var object = remade[index]
            edit(&object)
            // Nothing to sew that way: it stays as it is.
            guard object != remade[index], let sewn = object.resewn() else { continue }
            remade[index] = sewn
        }
        guard remade != objects else { return }
        adjustingFrom = adjustingFrom ?? now
        objects = remade
        touch()
    }

    /// The setting tried out is the one kept: one change, to undo.
    func endAdjusting() {
        guard let from = adjustingFrom else { return }
        adjustingFrom = nil
        guard from != now else { return }
        past.append(from)
        future.removeAll()
    }

    /// Changes how what's picked is sewn, as one change.
    func setSelection(_ edit: (inout StitchSettings) -> Void) {
        endAdjusting()
        adjustSelection(edit)
        endAdjusting()
    }

    // MARK: Lettering

    /// The text the lettering panel has in hand: the one object picked,
    /// if it's lettering and isn't locked.
    var pickedText: StitchObject? {
        guard selection.count == 1, let id = selection.first,
              let object = objects.first(where: { $0.id == id }), object.text != nil, !object.locked else { return nil }
        return object
    }

    /// The text the lettering panel shows, and how it's set: the one in
    /// hand, or the next one to be put on the cloth.
    var lettering: TextSettings {
        pickedText?.text ?? nextText
    }

    /// The kind of stitch its letters are sewn in.
    var letteringKind: StitchKind {
        pickedText?.settings.kind ?? nextTextKind
    }

    /// And its thread.
    var letteringThread: ThreadColor {
        pickedThread
    }

    /// Sets the text in hand otherwise, and sews it again; with none in
    /// hand, it's the next text that's set. Meant to be called over and
    /// over as a setting is tried out (or the text typed): until
    /// `endAdjusting`, it's all one change.
    func adjustLettering(_ edit: (inout TextSettings) -> Void) {
        guard pickedText != nil else {
            edit(&nextText)
            return
        }
        adjustPicked { object in
            guard var text = object.text else { return }
            edit(&text)
            object.text = text
            object.name = Lettering.name(of: text)
        }
        // The next text is set as this one is now: all but what it says,
        // and where it is.
        if var next = pickedText?.text {
            next.text = nextText.text
            next.path = nil
            next.pathClosed = false
            next.pathStart = 0
            next.pathEnd = nil
            next.pathFlip = false
            next.kern = []
            nextText = next
        }
    }

    /// The same, as one change.
    func setLettering(_ edit: (inout TextSettings) -> Void) {
        endAdjusting()
        adjustLettering(edit)
        endAdjusting()
    }

    /// Sets the text in hand (or the next one) in a font. One made for
    /// embroidery is drawn as single lines, with nothing to fill: it's
    /// sewn as a running stitch. Back in a font of outlines from one of
    /// those, it's sewn as satin again. (A run that was chosen for a
    /// font of outlines stays, in another of them.)
    func setLetteringFont(_ family: String) {
        let wasLines = Lettering.isEmbroidery(lettering.family)
        setLettering { $0.font = family }
        if Lettering.isEmbroidery(family) {
            if letteringKind == .satin || letteringKind == .fill {
                setLetteringKind(.running)
            }
        } else if wasLines, letteringKind == .running {
            setLetteringKind(.satin)
        }
    }

    /// Sews the letters of the text in hand (or of the next one) in a
    /// kind of stitch.
    func setLetteringKind(_ kind: StitchKind) {
        nextTextKind = kind
        if let text = pickedText {
            setStitch(kind, for: [text.id])
        }
    }

    /// And in a thread: the one in hand from now on, too.
    func setLetteringThread(_ thread: ThreadColor) {
        setPickedThread(thread)
    }

    /// The thread to show as the one in hand: the thread of what's picked
    /// (the first of them that isn't locked speaks for them all), or,
    /// with nothing picked, the one the next stroke is sewn in.
    var pickedThread: ThreadColor {
        objects.first { selection.contains($0.id) && !$0.locked }?.thread ?? thread
    }

    /// Takes a thread in hand: the next stroke is sewn in it, and so is
    /// what's picked, from now on (the locked ones stay). One change.
    func setPickedThread(_ thread: ThreadColor) {
        self.thread = thread
        guard objects.contains(where: { selection.contains($0.id) && !$0.locked && $0.thread != thread }) else { return }
        endAdjusting()
        adjustPicked { $0.thread = thread }
        endAdjusting()
    }

    /// Puts the next text on the cloth, the middle of its letters `at`
    /// (mm; the middle of the hoop, with nowhere said), and has it in
    /// hand. Nothing, of no text or of a font with none of its letters.
    func addText(at: CGPoint = .zero) {
        var object = StitchObject(
            name: Lettering.name(of: nextText), samples: [],
            settings: StitchSettings(kind: nextTextKind), thread: thread, stitches: [], pieces: []
        )
        object.text = nextText
        object.text?.font = nextText.family
        object.textAt = at
        guard let sewn = object.resewn() else { return }
        change { objects.append(sewn) }
        selection = [sewn.id]
    }

    /// The type tool tapped the cloth `at` (mm), on object `id` or on
    /// none. With a text waiting for a path to go on, what's tapped is
    /// that path. Otherwise a text tapped is the one in hand, and a tap
    /// anywhere else puts the next text there.
    func typeTapped(at: CGPoint, on id: StitchObject.ID?) {
        let tapped = objects.first { $0.id == id && !$0.locked && !$0.hidden }
        if typingText, !pickingTextPath, tapped?.text == nil {
            typingText = false
            return
        }
        if pickingTextPath {
            pickingTextPath = false
            if let tapped, tapped.text == nil {
                putText(on: tapped)
            }
        } else if let tapped, tapped.text != nil {
            select(tapped.id)
        } else {
            addText(at: at)
        }
    }

    /// The text in hand goes along `path`'s line, which is its path from
    /// now on: the object isn't sewn any more. One change.
    private func putText(on path: StitchObject) {
        guard let text = pickedText, let line = path.anchors, line.points.count >= 2 else { return }
        var remade = objects.filter { $0.id != path.id }
        guard let index = remade.firstIndex(where: { $0.id == text.id }) else { return }
        var object = remade[index]
        object.text?.path = Stitcher.textPath(line.points)
        object.text?.pathClosed = line.closed
        object.text?.pathStart = 0
        object.text?.pathEnd = nil
        object.text?.pathFlip = false
        object.text?.arcMm = 0
        // (Along a line, from where it starts.)
        if !line.closed {
            object.text?.align = .left
        }
        guard let sewn = object.resewn() else { return }
        remade[index] = sewn
        change { objects = remade }
    }

    /// Takes the text in hand off its path, or its arc: straight again.
    func straightenLettering() {
        pickingTextPath = false
        setLettering {
            $0.path = nil
            $0.pathEnd = nil
            $0.pathStart = 0
            $0.pathFlip = false
            $0.arcMm = 0
        }
    }

    // MARK: Which way a fill's rows run

    /// The fill the fill angle tool has in hand: the one object picked, if
    /// it's a fill, and neither locked nor hidden.
    var aimedFill: StitchObject? {
        guard selection.count == 1, let id = selection.first,
              let object = objects.first(where: { $0.id == id }),
              object.settings.kind == .fill, object.text == nil, !object.locked, !object.hidden else { return nil }
        return object
    }

    /// The line the fill angle tool shows across that fill: its own, the
    /// one its rows follow; or (not `own`) a straight one of three points
    /// through its middle at its angle: its ends turn it, and its middle
    /// bends it.
    var aimLine: (points: [PathPoint], own: Bool)? {
        if let aimBase { return (aimBase.shown, aimBase.own) }
        return aimedFill.map(Self.aimLine)
    }

    private static func aimLine(of fill: StitchObject) -> (points: [PathPoint], own: Bool) {
        if let line = fill.rowLine, line.count >= 2 {
            return (line, true)
        }
        let box = fill.bounds
        let middle = CGPoint(x: box.midX, y: box.midY)
        let half = max(0.3 * hypot(box.width, box.height), 4)
        let angle = fill.rowAngle * .pi / 180
        let reach = CGVector(dx: half * cos(angle), dy: half * sin(angle))
        return ([
            PathPoint(CGPoint(x: middle.x - reach.dx, y: middle.y - reach.dy)),
            PathPoint(middle),
            PathPoint(CGPoint(x: middle.x + reach.dx, y: middle.y + reach.dy)),
        ], false)
    }

    /// Which of the shapes a line can be laid in (an arc, a peak, a wave)
    /// the line of the fill picked is, if any: the first of the fills
    /// picked that isn't locked speaks for them all.
    var rowsLaid: RowsLaid? {
        guard let fill = objects.first(where: { selection.contains($0.id) && !$0.locked }),
              fill.settings.kind == .fill, let guide = fill.settings.guide else { return nil }
        if let laid, laid.of == fill { return laid.rows }
        let rows = Stitcher.rowsLaid(guide, across: fill.samples, exact: fill.exact, angle: fill.rowAngle)
        laid = (fill, rows)
        return rows
    }

    /// Lays a line in `shape` across each fill picked, for its rows to run
    /// in arcs, chevrons or waves; across one that has that line already,
    /// the other way up. One change.
    func layRows(_ shape: RowShape) {
        endAdjusting()
        adjustPicked { object in
            guard object.settings.kind == .fill, let line = Stitcher.rows(
                shape, across: object.samples, exact: object.exact, angle: object.rowAngle, line: object.settings.guide
            ) else { return }
            object.settings.guide = line
        }
        endAdjusting()
    }

    /// Takes the line away from each fill picked: its rows run straight
    /// across at its angle again. One change.
    func sewStraight() {
        setSelection { $0.guide = nil }
    }

    /// The fill angle tool was dragged across the fill in hand: its rows
    /// run that way, `angle` degrees, and a line they follow goes round
    /// with them. Called over and over as it's dragged: one change, once
    /// `endAiming` is.
    func aim(_ angle: Double) {
        guard aimedFill != nil else { return }
        adjustSelection { $0.angle = angle }
    }

    /// The fill angle tool dragged point `index` of the line across the
    /// fill in hand to `to` (mm). An end of a straight line turns it: the
    /// fill's angle. Its middle bends it, and any point of a line the fill
    /// has moves or bends that. Called over and over, as `aim` is.
    func dragAimPoint(_ index: Int, to: CGPoint) {
        guard let fill = aimedFill else { return }
        // (From the line as it was when the drag began.)
        let base = aimBase ?? {
            let line = Self.aimLine(of: fill)
            return (points: line.points, own: line.own, shown: line.points)
        }()
        guard base.points.indices.contains(index) else { return }
        aimBase = base
        if !base.own, index != 1 {
            // (The end in hand goes the way it's dragged, the other the
            // other way: the line stays through the middle, as long.)
            let middle = base.points[1].at
            let (dx, dy) = (to.x - middle.x, to.y - middle.y)
            let far = hypot(dx, dy)
            guard far > 0.5 else { return }
            let angle = StitchObject.rowAngle(dx: dx, dy: dy, to: 1)
            adjustSelection { $0.angle = angle }
            let half = hypot(base.points[2].at.x - middle.x, base.points[2].at.y - middle.y)
            let held = CGPoint(x: middle.x + dx / far * half, y: middle.y + dy / far * half)
            let other = CGPoint(x: middle.x - dx / far * half, y: middle.y - dy / far * half)
            aimBase?.shown = [PathPoint(index == 0 ? held : other), PathPoint(middle), PathPoint(index == 0 ? other : held)]
        } else {
            let line = Stitcher.dragged(base.points, point: index, to: to)
            guard line.count >= 2 else { return }
            aimBase?.shown = line
            adjustPicked { $0.setRowLine(line) }
        }
    }

    /// The drag of the fill angle tool is over: it was one change.
    func endAiming() {
        aimBase = nil
        endAdjusting()
    }

    /// The fill angle tool tapped the line across the fill in hand at
    /// `at` (within `reach`, mm): a point more there, to bend it by.
    func splitAimLine(at: CGPoint, reach: CGFloat) {
        guard let fill = aimedFill else { return }
        let line = Self.aimLine(of: fill).points
        let split = Stitcher.split(line, at: at, reach: reach)
        guard split.count > line.count else { return }
        endAdjusting()
        adjustPicked { $0.setRowLine(split) }
        endAdjusting()
    }

    /// Sews what's picked as is usual for its kind again, as one change.
    func resetSelection() {
        // (A motif fill keeps its motif: that's what it is, not how it's set.)
        // (Nor a sashiko its pattern.)
        setSelection {
            $0 = StitchSettings(kind: $0.kind, motif: $0.motif, darkFabric: $0.darkFabric, reef: $0.reef, sashiko: $0.sashiko, pressureWidth: $0.pressureWidth)
        }
    }

    // MARK: Sashiko

    /// What of what's picked a sashiko is sewn over: the fills, and the
    /// ones that are sashiko already. Not lettering, nor what's locked.
    private var sashikoTargets: [StitchObject] {
        objects.filter {
            selection.contains($0.id) && !$0.locked && $0.text == nil && $0.photo == nil
                && ($0.settings.kind == .fill || $0.settings.kind == .sashiko)
        }
    }

    /// There's something picked to sew as a sashiko, and nothing picked
    /// that can't be.
    var canSashiko: Bool {
        let targets = sashikoTargets
        return !targets.isEmpty && targets.count == objects.count { selection.contains($0.id) && !$0.locked }
    }

    /// How a sashiko is set to begin with: as the first of what's picked
    /// that's one already; as the usual, with none.
    var sashikoSettings: StitchSettings {
        sashikoTargets.first { $0.settings.kind == .sashiko }?.settings ?? Sashiko.usual
    }

    /// What's picked as the areas a sashiko is tried over.
    var sashikoAreas: [Sashiko.Area] {
        Stitcher.sashikoAreas(of: sashikoTargets)
    }

    /// Sews the fills picked as a sashiko set this way (and sets the
    /// ones that are one already), as one change. Each is named for what
    /// it is now. Those there's nothing to sew of that way stay.
    func setSashiko(_ settings: StitchSettings) {
        let targets = Set(sashikoTargets.map(\.id))
        var remade = objects
        for index in remade.indices where targets.contains(remade[index].id) {
            var object = remade[index]
            let was = object.settings.kind
            object.settings = settings
            object.settings.kind = .sashiko
            guard var sewn = object.resewn() else { continue }
            if was != .sashiko {
                sewn.name = newName(.sashiko, among: remade.filter { $0.id != object.id })
            }
            remade[index] = sewn
        }
        guard remade != objects else { return }
        change { objects = remade }
    }

    // MARK: Motifs

    /// The drawing and the shapes for Use as Motif, of what's picked: the
    /// one line among them (or, with no line, the smallest shape) is the
    /// motif, and the shapes left are what it's used on. None, with fewer
    /// than two picked, more than one line, lettering, or any of them
    /// locked.
    var motifPair: (source: StitchObject, targets: [StitchObject.ID])? {
        let picked = objects.filter { selection.contains($0.id) }
        guard picked.count >= 2, !picked.contains(where: { $0.text != nil || $0.photo != nil || $0.locked }) else { return nil }
        func covers(_ object: StitchObject) -> Bool { StitchObject.areas.contains(object.settings.kind) }
        let lines = picked.filter { !covers($0) }
        let source: StitchObject
        switch lines.count {
        case 1:
            source = lines[0]
        case 0:
            guard let smallest = picked.min(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) else {
                return nil
            }
            source = smallest
        default:
            return nil
        }
        let targets = picked.filter { $0.id != source.id && covers($0) }.map(\.id)
        return targets.isEmpty ? nil : (source, targets)
    }

    /// Use as Motif: the drawing picked becomes the motif of the shapes
    /// picked with it, which are sewn as motif fills, and goes. One
    /// change; the shapes stay picked, to set the motif's size and layout.
    func useAsMotif() {
        guard let pair = motifPair else { return }
        let lines = Stitcher.motif(of: pair.source)
        guard !lines.isEmpty else { return }
        var remade = objects.filter { $0.id != pair.source.id }
        for index in remade.indices where pair.targets.contains(remade[index].id) {
            var object = remade[index]
            let was = object.settings.kind
            if was != .motif {
                object.settings = StitchSettings(kind: .motif, pressureWidth: object.settings.pressureWidth)
            }
            object.settings.motifLines = lines
            // (Its copies touching, to begin with.)
            object.settings.tileWMm = nil
            object.settings.tileHMm = nil
            guard var sewn = object.resewn() else { continue }
            if was != .motif {
                sewn.name = newName(.motif, among: remade.filter { $0.id != object.id })
            }
            remade[index] = sewn
        }
        change { objects = remade }
        selection = Set(pair.targets)
    }

    /// Some of what's picked isn't locked: there's something to delete or flip.
    var canChangeSelection: Bool {
        objects.contains { selection.contains($0.id) && !$0.locked }
    }

    /// Picks these objects out, and no others.
    func select(_ ids: Set<StitchObject.ID>) {
        selection = ids.intersection(objects.map(\.id))
    }

    /// What's picked is still what's there of it, after a change.
    private func keepPicked() {
        selection = selection.intersection(objects.map(\.id))
    }

    /// Picks an object out with the ones picked already; or, one of them,
    /// lets it go.
    func togglePicked(_ id: StitchObject.ID) {
        select(selection.symmetricDifference([id]))
    }

    /// Picks the one object out (or, with nil, none).
    func select(_ id: StitchObject.ID?) {
        select(id.map { [$0] } ?? [])
    }

    /// Moves objects `by` (mm) from where they are, as one change. The
    /// locked ones stay.
    func move(_ ids: Set<StitchObject.ID>, by: CGVector) {
        guard by != .zero else { return }
        remake(ids) { $0.moved(by: by) }
    }

    /// Resizes, stretches or turns objects, as one change: see
    /// `StitchObject.reshaped`. The locked ones stay.
    func reshape(_ ids: Set<StitchObject.ID>, by: CGAffineTransform) {
        remake(ids) { $0.reshaped(by: by) }
    }

    /// Puts what `made` makes of each of the objects in its place, the
    /// locked ones left as they are.
    private func remake(_ ids: Set<StitchObject.ID>, _ made: (StitchObject) -> StitchObject) {
        let remade = objects.map { ids.contains($0.id) && !$0.locked ? made($0) : $0 }
        guard remade != objects else { return }
        change { objects = remade }
    }

    /// Calls an object something else: what's typed, without the spaces
    /// round it. Nothing typed, and it's called what it was. One change.
    func rename(_ id: StitchObject.ID, to name: String) {
        let named = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !named.isEmpty, let index = objects.firstIndex(where: { $0.id == id }), objects[index].name != named else { return }
        change { objects[index].name = named }
    }

    /// Takes an object off the cloth, or puts it back. It stays in the design.
    func setHidden(_ hidden: Bool, for id: StitchObject.ID) {
        guard let index = objects.firstIndex(where: { $0.id == id }), objects[index].hidden != hidden else { return }
        change { objects[index].hidden = hidden }
    }

    /// Locks an object where it is, or lets it go.
    func setLocked(_ locked: Bool, for id: StitchObject.ID) {
        guard let index = objects.firstIndex(where: { $0.id == id }), objects[index].locked != locked else { return }
        change { objects[index].locked = locked }
    }

    /// Makes another of each of the objects, as one change: sewn right
    /// after the one it's of, a little down and to the right so it shows,
    /// and picked, ready to be moved. A copy is neither hidden nor locked,
    /// whatever the object is.
    func copy(_ ids: Set<StitchObject.ID>) {
        var with: [StitchObject] = []
        var copies: [StitchObject] = []
        for from in objects {
            with.append(from)
            guard ids.contains(from.id) else { continue }
            var copy = StitchObject(
                // (Lettering is called what it says, its copy too.)
                name: from.text.map { Lettering.name(of: $0) } ?? newName(from.settings.kind, among: objects + copies),
                samples: from.samples,
                settings: from.settings,
                thread: from.thread,
                stitches: from.stitches,
                pieces: from.pieces
            )
            copy.angle = from.angle
            copy.photo = from.photo
            copy.holes = from.holes
            copy.exact = from.exact
            copy.closed = from.closed
            copy.column = from.column
            copy.path = from.path
            // Lettering is lettering still: what it says and how it's set,
            // where it is, and turned over if it is.
            copy.text = from.text
            copy.textAt = from.textAt
            copy.mirroredAcross = from.mirroredAcross
            copy.mirroredDown = from.mirroredDown
            // (All of it down and to the right: its line, its holes, its
            // column, its points, its text.)
            copy = copy.moved(by: CGVector(dx: Self.copyOffsetMm, dy: Self.copyOffsetMm))
            with.append(copy)
            copies.append(copy)
        }
        guard !copies.isEmpty else { return }
        change { objects = with }
        selection = Set(copies.map(\.id))
    }

    func copy(_ id: StitchObject.ID) {
        copy([id])
    }

    /// Sews objects elsewhere in the order: the ones at `from` go to
    /// before the one that's at `to` now. One change.
    func resequence(from: IndexSet, to: Int) {
        var moved = objects
        moved.move(fromOffsets: from, toOffset: to)
        guard moved != objects else { return }
        change { objects = moved }
    }

    /// Turns objects over, as one change: left to right (`.horizontal`) or
    /// top to bottom, about the middle of the box round them all. The locked
    /// ones stay.
    func flip(_ ids: Set<StitchObject.ID>, _ way: Flip) {
        let box = Self.box(of: ids, in: objects)
        guard !box.isNull else { return }
        switch way {
        case .horizontal:
            reshape(ids, by: CGAffineTransform(translationX: 2 * box.midX, y: 0).scaledBy(x: -1, y: 1))
        case .vertical:
            reshape(ids, by: CGAffineTransform(translationX: 0, y: 2 * box.midY).scaledBy(x: 1, y: -1))
        }
    }

    /// The box round those of the objects that aren't locked, mm.
    private static func box(of ids: Set<StitchObject.ID>, in objects: [StitchObject]) -> CGRect {
        objects.filter { ids.contains($0.id) && !$0.locked }.reduce(CGRect.null) { $0.union($1.bounds) }
    }

    /// What turns objects by `degrees` (the way a clock's hands go) about
    /// the middle of the box round them all.
    private static func turning(_ ids: Set<StitchObject.ID>, in objects: [StitchObject], by degrees: Double) -> CGAffineTransform? {
        let box = box(of: ids, in: objects)
        guard !box.isNull else { return nil }
        return CGAffineTransform(translationX: box.midX, y: box.midY)
            .rotated(by: degrees * .pi / 180)
            .translatedBy(x: -box.midX, y: -box.midY)
    }

    /// Turns objects by `degrees` (the way a clock's hands go; less than
    /// none, the other way), as one change, about the middle of the box
    /// round them all. The locked ones stay.
    func turn(_ ids: Set<StitchObject.ID>, by degrees: Double) {
        guard let by = Self.turning(ids, in: objects, by: degrees) else { return }
        reshape(ids, by: by)
    }

    /// Moves objects, as one change, so the middle of the box round them all
    /// is the middle of the hoop. The locked ones stay.
    func center(_ ids: Set<StitchObject.ID>) {
        let box = Self.box(of: ids, in: objects)
        guard !box.isNull else { return }
        // Places on the cloth are measured from the middle of the hoop.
        move(ids, by: CGVector(dx: -box.midX, dy: -box.midY))
    }

    /// How far what's picked has been turned, degrees: the first of them
    /// that isn't locked speaks for them all.
    var selectionAngle: Double? {
        objects.first { selection.contains($0.id) && !$0.locked }?.angle
    }

    /// Turns what's picked until it's turned `degrees` (as `selectionAngle`
    /// has it). Meant to be called over and over as an angle is tried out:
    /// until `endTurning`, it all counts as one change.
    func turnSelection(to degrees: Double) {
        endAdjusting()
        let from = turningFrom ?? (objects: objects, angle: selectionAngle ?? 0)
        turningFrom = from
        // From what it was at first each time, so nothing drifts.
        guard let by = Self.turning(selection, in: from.objects, by: degrees - from.angle) else { return }
        objects = from.objects.map { selection.contains($0.id) && !$0.locked ? $0.reshaped(by: by) : $0 }
        touch()
    }

    /// The angle tried out is the one kept: one change, to undo.
    func endTurning() {
        guard let from = turningFrom else { return }
        turningFrom = nil
        guard from.objects != objects else { return }
        past.append(Step(objects: from.objects, references: references))
        future.removeAll()
    }

    /// Which way objects are turned over.
    enum Flip {
        /// Left to right, as in a mirror stood beside them.
        case horizontal
        /// Top to bottom, as in water under them.
        case vertical
    }

    /// How far from an object its copy is put, mm each way.
    private static let copyOffsetMm = 5.0

    /// Takes objects out of the design, as one change. The locked ones stay.
    func remove(_ ids: Set<StitchObject.ID>) {
        let kept = objects.filter { !ids.contains($0.id) || $0.locked }
        guard kept.count < objects.count else { return }
        change { objects = kept }
    }

    func remove(_ id: StitchObject.ID) {
        remove([id])
    }

    func clear() {
        column = []
        path = []
        continuing = nil
        curve = []
        wentOnFrom = nil
        guard !objects.isEmpty else { return }
        change { objects.removeAll() }
    }

    func undo() {
        // In the middle of a column, it's the last point that's taken back.
        guard column.isEmpty else {
            column.removeLast()
            return
        }
        // In the middle of a path, it's the last point that's taken back.
        guard path.isEmpty else {
            if wentOnFrom == nil, !curve.isEmpty {
                // The curvature tool's: the curve through the points left.
                curve.removeLast()
                path = curve.isEmpty ? [] : Stitcher.curve(curve, closed: false)
            } else {
                path.removeLast()
            }
            if path.isEmpty || path.count < wentOnFrom ?? 0 {
                // (None of it left, or less than there was to go on with:
                // there's nothing to go on with.)
                path = []
                continuing = nil
                curve = []
                wentOnFrom = nil
            }
            return
        }
        endTurning()
        endAdjusting()
        guard let before = past.popLast() else { return }
        future.append(now)
        (objects, references) = (before.objects, before.references)
        touch()
        keepPicked()
    }

    func redo() {
        endTurning()
        endAdjusting()
        guard let after = future.popLast() else { return }
        past.append(now)
        (objects, references) = (after.objects, after.references)
        touch()
        keepPicked()
    }

    /// Shows the whole hoop: in the middle of the screen, or between the
    /// bars and panels over it, as large as fits there.
    func fitHoop(betweenPanels: Bool = false) {
        fitsBetween = betweenPanels
        fitRequests += 1
    }

    /// Shows the cloth at `scale`, points a mm.
    func zoom(to scale: CGFloat) {
        zoomTarget = scale
        zoomRequests += 1
    }

    /// Sets what the design is called, whose it is and the notes on it.
    func setDetails(name: String, author: String, notes: String) {
        guard name != self.name || author != self.author || notes != self.notes else { return }
        self.name = name
        self.author = author
        self.notes = notes
        touch()
    }

    /// Sets the unit the design's sizes are shown in (and its grid ruled
    /// in).
    func setUnit(_ unit: LengthUnit) {
        guard unit != self.unit else { return }
        self.unit = unit
        touch()
    }

    /// Sets how far apart the grid on the cloth is ruled, or takes it off.
    func setGrid(_ grid: Grid) {
        guard grid != self.grid else { return }
        if self.grid != .off {
            gridShown = self.grid
        }
        self.grid = grid
        touch()
    }

    /// Takes the grid off the cloth, or puts it back as it last was.
    func toggleGrid() {
        setGrid(grid == .off ? gridShown : .off)
    }

    /// Gives the design another hoop, and shows the whole of it. What's
    /// been drawn stays where it is from the middle of the hoop.
    func setHoop(_ hoop: Hoop) {
        guard hoop != self.hoop else { return }
        self.hoop = hoop
        touch()
        fitHoop()
    }

    /// Sets the color of the cloth the design is shown on.
    func setCloth(_ cloth: Cloth) {
        guard cloth != self.cloth else { return }
        self.cloth = cloth
        touch()
    }

    /// Sets the weave of the cloth the design is shown on; none, for a
    /// cloth of its color and nothing more. What's sewn stays as it is.
    func setWeave(_ weave: Weave?) {
        guard weave != self.weave else { return }
        self.weave = weave
        touch()
    }

    private func change(_ edit: () -> Void) {
        endTurning()
        endAdjusting()
        past.append(now)
        future.removeAll()
        edit()
        touch()
        // What's picked may be gone now.
        keepPicked()
    }
}

#if DEBUG
extension DesignModel {
    /// A few strokes to look at, for screenshots and for the simulator, where
    /// there's no pen to press with (`-demo` on the command line).
    func addDemo() {
        func stroke(_ kind: Tool, _ color: Int, _ path: (Float) -> (Float, Float, Float)) {
            let samples = (0...300).map { i -> PenSample in
                let (x, y, pressure) = path(Float(i) / 300)
                return PenSample(x: x, y: y, pressure: pressure)
            }
            tool = kind
            thread = ThreadColor.palette[color]
            add(samples: samples, sewn: Stitcher.sew(samples, settings: settings, thread: thread))
        }
        // A satin wave, pressed harder in the middle.
        stroke(.satin, 9) { t in (-38 + 76 * t, -22 + 9 * sin(t * 2 * .pi), 0.15 + 0.85 * sin(t * .pi)) }
        // A running-stitch spiral.
        stroke(.running, 3) { t in
            let (turn, reach) = (t * 5 * .pi, 2 + 14 * t)
            return (-20 + reach * cos(turn), 16 + reach * sin(turn), 1)
        }
        // An even satin arc.
        pressureSetsWidth = false
        stroke(.satin, 6) { t in (22 + 14 * cos(.pi * (1 - t)), 26 - 20 * sin(.pi * t), 1) }
        pressureSetsWidth = true
        past.removeAll()
    }

    /// A round drawn with the fill tool and not quite closed, as a hand
    /// leaves it (`-demoFill` on the command line): for the tests, which
    /// can only draw straight lines, and those go round nothing.
    func addDemoFill() {
        tool = .fill
        let samples = (0...200).map { i -> PenSample in
            let turn = Float(i) / 200 * 1.9 * .pi
            return PenSample(x: 16 * cos(turn), y: 12 * sin(turn), pressure: 1)
        }
        add(samples: samples, sewn: Stitcher.sew(samples, settings: settings, thread: thread))
        past.removeAll()
    }
}
#endif
