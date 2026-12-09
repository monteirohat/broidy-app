import QuartzCore
import UIKit
import BroidyCore

/// The stitches of one object, drawn as thread: the thread itself, a line of
/// shine along it, and (close up) a dot where the needle goes down. Where
/// the thread is cut, between one piece of it and the next, nothing is
/// drawn; each piece is in its own color.
/// How what's on the cloth is shown.
enum ClothView: Hashable {
    /// As it was drawn: each object its shape, flat, with no stitches.
    case shapes
    /// As it's sewn: thread.
    case thread
    /// As the needle goes: a thin line from each needle point to the
    /// next, and a dot at each.
    case lines
}

final class ThreadLayer {
    /// The width of a 40 wt thread as it lies on cloth, mm.
    static let threadWidth: CGFloat = 0.4
    /// Needle points show from this zoom up, points per mm: closer
    /// together, they can't be told apart.
    static let needlesFromScale: CGFloat = 3

    /// How it's shown: see `ClothView`.
    var view = ClothView.thread
    /// Thread has a dot where the needle goes down at each stitch.
    /// (Stitch lines have them whatever this says: they're what's shown.)
    var needlePoints = false
    /// Thread is drawn as yarn, each stitch a length of it: not here, but
    /// by the one who draws yarn (`YarnRenderer`), who's given what
    /// there is to draw (`yarn`) and where (`placed`). Off, it's a line
    /// with the light along it.
    var realistic = false
    /// Its stitches are yarn to draw now.
    var yarnShown: Bool {
        realistic && view == .thread && !layer.isHidden
    }
    /// Where it was last shown: mm to the view's points.
    private(set) var placed: (origin: CGPoint, scale: CGFloat) = (.zero, 1)
    /// It was shown again: something of it may have changed.
    var onShown: (() -> Void)?
    /// Another number whenever its stitches are others.
    private(set) var yarnVersion = 0
    private var spun: (version: Int, yarn: [YarnStitch])?
    /// The object as a shape, for when shapes are what's shown: what's
    /// filled of it (mm), or the line along it and how wide that is (mm;
    /// none, as thin as a line is drawn).
    private let shape = CAShapeLayer()
    private var outline = CGMutablePath()
    private var filled = false
    private var across: CGFloat = 0
    /// The needle points as dots to show with stitch lines, and the zoom
    /// they were made for: they're as large on the screen at any.
    private var marks: (scale: CGFloat, paths: [CGPath])?

    /// What to put in the view's layer tree.
    let layer = CALayer()
    /// One for each color of thread, in the order they're first sewn.
    private var strands: [Strand] = []

    /// All that's sewn in one color.
    private final class Strand {
        let body = CAShapeLayer()
        let shine = CAShapeLayer()
        let needles = CAShapeLayer()
        /// The stitches as paths in mm, made once; what's shown is these
        /// under the view's zoom.
        var line = CGMutablePath()

        init(under layer: CALayer) {
            for thread in [body, shine] {
                thread.fillColor = nil
                thread.lineCap = .round
                thread.lineJoin = .round
                layer.addSublayer(thread)
            }
            needles.strokeColor = nil
            layer.addSublayer(needles)
        }

        func remove() {
            [body, shine, needles].forEach { $0.removeFromSuperlayer() }
        }
    }

    /// The pieces of thread as they were last given, and their thread: for
    /// showing only so much of them (see `sewn`).
    private var whole: (threads: [(stitches: ArraySlice<CGPoint>, color: UInt32?)], thread: ThreadColor)?
    /// How many of its stitches show, the first of them: all, with none
    /// said. (The player sews it a stitch at a time.)
    var sewn: Int? {
        didSet {
            guard sewn != oldValue, let whole else { return }
            lay(whole.threads, thread: whole.thread)
        }
    }

    /// `threads`: the pieces of thread, each its needle points (mm, in
    /// sewing order) and its color where that isn't `thread`.
    func set(_ threads: [(stitches: ArraySlice<CGPoint>, color: UInt32?)], thread: ThreadColor) {
        whole = (threads, thread)
        yarnVersion += 1
        lay(threads, thread: thread)
    }

    /// All its stitches as yarn, in the order they're sewn: one for each
    /// needle point to the next of each piece of thread. (Made when
    /// they're first asked for.)
    var yarn: [YarnStitch] {
        if let spun, spun.version == yarnVersion {
            return spun.yarn
        }
        var yarn: [YarnStitch] = []
        if let whole {
            yarn.reserveCapacity(whole.threads.reduce(0) { $0 + max($1.stitches.count - 1, 0) })
            for piece in whole.threads where piece.stitches.count >= 2 {
                let thread = piece.color.map { ThreadColor(rgb: $0) } ?? whole.thread
                let color = SIMD4(Float(thread.red), Float(thread.green), Float(thread.blue), 1)
                var last = piece.stitches[piece.stitches.startIndex]
                for point in piece.stitches.dropFirst() {
                    // (Each stitch's twist starts where it happens to:
                    // side by side, they aren't in step.)
                    let seed = Float((last.x * 12.9898 + last.y * 78.233).truncatingRemainder(dividingBy: 6.2832))
                    yarn.append(YarnStitch(
                        from: SIMD2(Float(last.x), Float(last.y)), to: SIMD2(Float(point.x), Float(point.y)), color: color,
                        seed: seed, width: Float(Self.threadWidth)
                    ))
                    last = point
                }
            }
        }
        spun = (yarnVersion, yarn)
        return yarn
    }

    /// How many of `yarn` show: all, or those between the first `sewn`
    /// needle points.
    var yarnCount: Int {
        guard let whole else { return 0 }
        var left = sewn.map { max($0, 0) } ?? Int.max
        var count = 0
        for piece in whole.threads where piece.stitches.count >= 2 {
            let taken = min(piece.stitches.count, left)
            left -= taken
            count += max(taken - 1, 0)
        }
        return count
    }

    /// Makes the lines to show of the pieces of thread: all of them, or
    /// the first `sewn` stitches of them.
    private func lay(_ all: [(stitches: ArraySlice<CGPoint>, color: UInt32?)], thread: ThreadColor) {
        var threads = all
        if let sewn {
            var left = max(sewn, 0)
            threads = all.map { piece in
                let taken = min(piece.stitches.count, left)
                left -= taken
                return (piece.stitches.prefix(taken), piece.color)
            }
        }
        var colors: [UInt32?] = []
        for piece in threads where piece.stitches.count >= 2 && !colors.contains(piece.color) {
            colors.append(piece.color)
        }
        while strands.count > colors.count {
            strands.removeLast().remove()
        }
        while strands.count < colors.count {
            strands.append(Strand(under: layer))
        }
        for (strand, color) in zip(strands, colors) {
            let thread = color.map { ThreadColor(rgb: $0) } ?? thread
            strand.body.strokeColor = thread.cgColor
            strand.shine.strokeColor = thread.sheen
            strand.needles.fillColor = thread.shade
            strand.line = CGMutablePath()
        }
        marks = nil
        for piece in threads where piece.stitches.count >= 2 {
            guard let at = colors.firstIndex(of: piece.color) else { continue }
            strands[at].line.addLines(between: Array(piece.stitches))
        }
    }

    func set(_ object: StitchObject) {
        set(object.threads, thread: object.thread)
        shape.strokeColor = object.thread.cgColor
        shape.fillColor = object.thread.cgColor
        shape.fillRule = object.holes.isEmpty || object.text != nil ? .nonZero : .evenOdd
        (outline, filled, across) = Self.shape(of: object)
    }

    /// The kinds of stitch that cover what the line goes round.
    private static let areas: Set<StitchKind> = [.fill, .contour, .applique, .meander, .ripple, .cross, .tartan]

    /// An object as a shape: see `outline`.
    private static func shape(of object: StitchObject) -> (CGMutablePath, filled: Bool, across: CGFloat) {
        let path = CGMutablePath()
        // Lettering: its letters.
        if let text = object.text {
            let letters = Stitcher.textOutline(text, at: object.textAt, turned: object.textTurned, mirrored: object.textMirrored)
            for line in letters.lines where line.count >= 2 {
                path.addLines(between: line)
                if letters.filled {
                    path.closeSubpath()
                }
            }
            return (path, letters.filled, 0)
        }
        let area = areas.contains(object.settings.kind)
        // The line it was made by: placed point by point, with its curves;
        // or as the pen drew it.
        let line = object.path.map { PathPoint.flattened($0, closed: object.closed || area) }
            ?? object.samples.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
        guard line.count >= 2 else { return (path, false, 0) }
        path.addLines(between: line)
        if area {
            path.closeSubpath()
            // (Less its holes: see `show`, which fills it that way.)
            for hole in object.holes where hole.count >= 3 {
                path.addLines(between: hole)
                path.closeSubpath()
            }
            return (path, true, 0)
        }
        guard object.settings.kind == .satin else { return (path, false, 0) }
        // A satin: as wide as its column, as near as one width says it.
        if let column = object.column, column.count >= 2 {
            var (total, pairs) = (CGFloat(0), 0)
            for index in stride(from: 0, to: column.count - 1, by: 2) {
                total += hypot(column[index].at.x - column[index + 1].at.x, column[index].at.y - column[index + 1].at.y)
                pairs += 1
            }
            return (path, false, total / CGFloat(max(pairs, 1)))
        }
        let width = CGFloat(object.settings.widthMm ?? 4)
        let shares = object.samples.map { sample -> CGFloat in
            let pressed = object.settings.pressureWidth ? 0.3 + 0.7 * CGFloat(min(max(sample.pressure, 0), 1)) : 1
            return pressed * CGFloat(sample.width)
        }
        let share = shares.isEmpty ? 1 : shares.reduce(0, +) / CGFloat(shares.count)
        return (path, false, min(max(width * share, 1), 12))
    }

    /// Shows the stitches under `toView` (mm to the view's points), which
    /// scales by `scale`.
    func show(under toView: CGAffineTransform, scale: CGFloat) {
        var toView = toView
        placed = (CGPoint(x: toView.tx, y: toView.ty), scale)
        defer { onShown?() }
        if shape.superlayer == nil {
            shape.lineCap = .round
            shape.lineJoin = .round
            layer.insertSublayer(shape, at: 0)
        }
        shape.isHidden = view != .shapes
        // (As yarn, the thread itself is drawn elsewhere: see `realistic`.)
        let yarn = realistic && view == .thread
        for strand in strands {
            strand.body.isHidden = view == .shapes || yarn
        }
        switch view {
        case .thread:
            break
        case .shapes:
            // Flat: what it covers, or the line along it as wide as it's
            // sewn.
            shape.path = outline.copy(using: &toView)
            shape.fillColor = filled ? shape.strokeColor : nil
            shape.lineWidth = filled ? 1 : max(across * scale, 1.5)
            for strand in strands {
                strand.shine.isHidden = true
                strand.needles.isHidden = true
            }
            return
        case .lines:
            // A thin line, and a dot at each needle point once they can
            // be told apart.
            let dotted = scale >= Self.needlesFromScale
            let dots = dotted ? marked(at: scale) : []
            for (index, strand) in strands.enumerated() {
                strand.body.path = strand.line.copy(using: &toView)
                strand.body.lineWidth = 1
                strand.shine.isHidden = true
                strand.needles.isHidden = !dotted
                strand.needles.path = dotted ? dots[index].copy(using: &toView) : nil
            }
            return
        }
        let dotted = needlePoints && scale >= Self.needlesFromScale
        let dots = dotted ? marked(at: scale) : []
        for (index, strand) in strands.enumerated() {
            let shown = strand.line.copy(using: &toView)
            strand.body.path = shown
            strand.body.lineWidth = max(Self.threadWidth * scale, 1)
            strand.shine.path = shown
            strand.shine.lineWidth = max(Self.threadWidth * scale * 0.3, 0.5)
            // Too far out to tell stitches apart, the shine is only noise.
            strand.shine.isHidden = yarn || scale < 3
            strand.needles.isHidden = !dotted
            strand.needles.path = dotted ? dots[index].copy(using: &toView) : nil
        }
    }

    /// A dot at each needle point of each strand, as large on the screen
    /// at any zoom: made once for the zoom it's shown at.
    private func marked(at scale: CGFloat) -> [CGPath] {
        if let marks, marks.scale == scale, marks.paths.count == strands.count {
            return marks.paths
        }
        let r = 1.7 / scale
        let paths: [CGPath] = strands.map { strand in
            let dots = CGMutablePath()
            strand.line.applyWithBlock { element in
                guard element.pointee.type == .moveToPoint || element.pointee.type == .addLineToPoint else { return }
                let p = element.pointee.points[0]
                dots.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            }
            return dots
        }
        marks = (scale, paths)
        return paths
    }
}
