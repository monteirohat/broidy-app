import UIKit
import BroidyCore

/// The cloth: shows the hoop and what's been drawn, and turns the pen's
/// strokes into stitches as they're drawn.
///
/// Positions on the cloth are in mm from the middle of the hoop. The view
/// shows them at `scale` points per mm, the middle of the hoop at `origin`.
final class StitchCanvasView: UIView, UIGestureRecognizerDelegate {
    /// A stroke was finished: the pen's path and its stitches.
    var onStroke: (([PenSample], Stitching) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    /// These objects were picked, and no others (none: the cloth beside
    /// them all).
    var onSelect: ((Set<UUID>) -> Void)?
    /// Objects were carried `by` (mm) from where they were, and let go.
    var onMove: ((Set<UUID>, CGVector) -> Void)?
    /// Objects were resized, stretched or turned, and let go: each place on
    /// the cloth (mm) went where the transform takes it.
    var onReshape: ((Set<UUID>, CGAffineTransform) -> Void)?
    /// The pen tool placed a point of its path.
    var onPathPoint: ((PathPoint) -> Void)?
    /// The pen tool's path was ended: at its first point (true), which
    /// closes it into a shape, or where it is, as a line.
    var onPathEnd: ((Bool) -> Void)?
    /// The cloth is shown at another size, points a mm.
    var onScale: ((CGFloat) -> Void)?

    /// The pen draws. Off, it's the arrow: it picks objects (one by a tap,
    /// several by a box drawn round them), moves them, and resizes,
    /// stretches and turns the ones picked by the handles of their frame.
    var draws = true {
        didSet {
            guard draws != oldValue else { return }
            // Whatever was under way was under the other tool.
            endStroke(keeping: false)
            carried = nil
            band = nil
            endReshaping(keeping: false)
            show()
        }
    }
    /// What the pen draws is a straight line: from where it went down to
    /// where it is, whatever way it got there (the line tool).
    var straight = false {
        didSet {
            guard straight != oldValue else { return }
            endStroke(keeping: false)
        }
    }
    /// The pen places a path point by point (the pen tool) instead of
    /// drawing: a tap is a corner, a touch dragged is a point the curve
    /// goes smoothly through, the drag pulling its handles out. A tap on
    /// the first point closes the path; one on the last ends it there.
    var places = false {
        didSet {
            guard places != oldValue else { return }
            placing = nil
            drawing = nil
            without { showPath() }
        }
    }
    /// The points of the object the pen tool has in hand while it's placing
    /// no path (and whether it's a shape, going back to its first point):
    /// they show, to go on from. A tap on an end of a line goes on with it
    /// from there; one on its outline adds a point; one on a point takes it
    /// away; one anywhere else begins a new path.
    var resting: [PathPoint] = [] {
        didSet { if resting != oldValue { without { showPath() } } }
    }
    var restingCloses = false {
        didSet { if restingCloses != oldValue { without { showPath() } } }
    }
    /// The object in hand is to be gone on with, from its start (true) or
    /// its end; to have a point more, after the one at that place so far
    /// along to the next; or one less, the one at that place.
    var onPathResume: ((Bool) -> Void)?
    var onPathInsert: ((Int, CGFloat) -> Void)?
    var onPathDelete: ((Int) -> Void)?
    /// The pen paints (a brush is in hand): the line under it shows, as
    /// wide as `paintWidth` (mm), and is what's told of once it's let go,
    /// with how large the cloth is shown (points a mm). No stitches as it
    /// goes.
    var paints = false {
        didSet {
            guard paints != oldValue else { return }
            painted = []
            without { showPaint() }
        }
    }
    var paintWidth: CGFloat = 2
    /// What the paint under the pen is shown in: the thread, unless it's
    /// said (the eraser's is a shade of grey).
    var paintColor: UIColor?
    /// What's painted with is a square that stays upright (the eraser,
    /// set so), not a disc: the paint under the pen is what it covers.
    var paintSquare = false
    var onPaint: (([CGPoint], CGFloat) -> Void)?
    private var painted: [CGPoint] = []
    private let paintLayer = CAShapeLayer()
    private let paintLineLayer = CAShapeLayer()

    /// The path is placed with the curvature tool, not the pen tool: a tap
    /// places a point the curve goes smoothly through, with no handles to
    /// pull. A tap on a point turns it between smooth and a corner (on the
    /// first of three or more, it closes the path; on an end of the line
    /// in hand, it goes on from there); a point dragged is moved; a tap on
    /// the outline of the object in hand adds a smooth point.
    var curves = false {
        didSet {
            guard curves != oldValue else { return }
            placing = nil
            without { showPath() }
        }
    }
    /// The satin column tool is in hand (with `curves`: its points are
    /// placed, turned and moved the same way). What shows is the column
    /// being placed: `ladder`, its points in the order they were placed,
    /// one edge's and the other's by turns, and `ladderEdges`, the curve
    /// through each edge's.
    var columns = false {
        didSet { if columns != oldValue { without { showPath() } } }
    }
    var ladder: [CurvePoint] = [] {
        didSet { if ladder != oldValue { without { showPath() } } }
    }
    var ladderEdges: (a: [PathPoint], b: [PathPoint]) = ([], []) {
        didSet {
            if ladderEdges.a != oldValue.a || ladderEdges.b != oldValue.b {
                without { showPath() }
            }
        }
    }
    /// A point was placed there; the point at that place was tapped, to
    /// turn; moved to there; and a smooth point is to be added to the
    /// object in hand, after the one at that place, so far along.
    /// The pen sets which way the rows of the fill picked run (the fill
    /// angle tool): the line across the fill shows, with its points. A
    /// drag from one of them moves it (an end of a straight line turns
    /// it, a point between the ends bends it); a drag from anywhere else
    /// is the way the rows run; a tap on the line is a point more.
    var aims = false {
        didSet {
            guard aims != oldValue else { return }
            aiming = nil
            drawing = nil
            without { showAim() }
        }
    }
    /// The points of the object the arrow reshapes (nodes): they show, in
    /// place of the frame that resizes. A point dragged moves; a stretch
    /// between two dragged bends, a straight one into a curve. None, with
    /// nodes off (or nothing picked to show them of).
    var nodePoints: [PathPoint] = [] {
        didSet {
            guard nodePoints != oldValue else { return }
            // (Another object's points, or fewer: none of them is picked.
            // One more, by a tap: that one is.)
            if nodePoints.count != oldValue.count {
                nodePicked = nodeToPick.flatMap { nodePoints.indices.contains($0) ? $0 : nil }
            }
            nodeToPick = nil
            without { showNodes(); showSelection() }
        }
    }
    var nodesClose = false
    /// Which object they're the points of: another's, and none is picked.
    var nodesOf: UUID? {
        didSet {
            if nodesOf != oldValue {
                nodePicked = nil
                without { showNodes() }
            }
        }
    }
    var onNodeMove: ((Int, CGPoint) -> Void)?
    var onNodeBend: ((Int, CGFloat, CGVector) -> Void)?
    /// A handle of a point (the one the curve leaves it by, or the one it
    /// comes in by) was dragged to a place, mm.
    var onNodeHandle: ((Int, Bool, CGPoint) -> Void)?
    var onNodeEnd: (() -> Void)?
    /// Tapped twice: a point, which goes; or a place on the outline (the
    /// stretch after a point, so far along it), which gets a point.
    var onNodeDelete: ((Int) -> Void)?
    var onNodeInsert: ((Int, CGFloat) -> Void)?
    /// The point to pick once the points are others: the one just added.
    private var nodeToPick: Int?
    /// The point picked of them, by a touch: its two handles show, a line
    /// either side of it with a ball at its end, to set the way the curve
    /// goes through it.
    private var nodePicked: Int? {
        didSet {
            guard nodePicked != oldValue else { return }
            // (Said afterwards: this may be in the middle of the view's update.)
            let picked = nodePicked
            Task { @MainActor [weak self] in self?.onNodePick?(picked) }
        }
    }
    /// Another point is the one picked, or none.
    var onNodePick: ((Int?) -> Void)?
    /// What a touch has hold of.
    private enum NodeHold: Equatable {
        case point(Int)
        /// A handle of a point: the one the curve leaves by, or comes in by.
        case handle(Int, out: Bool)
        /// The stretch after a point, by a place along it.
        case stretch(after: Int, along: CGFloat)
    }
    /// What the touch that's down has hold of; where it went down, on the
    /// cloth; and whether it's moved since.
    private var nodeDrag: (hold: NodeHold, from: CGPoint, moved: Bool)?
    private let nodeLineLayer = CAShapeLayer()
    private let nodeDotsLayer = CAShapeLayer()
    private let nodeArmsLayer = CAShapeLayer()
    private let nodeBallsLayer = CAShapeLayer()

    /// The pen sets text (the type tool): a tap on the cloth says where
    /// (mm), and which object is there, if one is.
    var types = false {
        didSet {
            guard types != oldValue else { return }
            typing = nil
            drawing = nil
        }
    }
    var onTypeTap: ((CGPoint, UUID?) -> Void)?
    /// Where the touch that's down with the type tool went down, in the
    /// view.
    private var typing: CGPoint?
    /// How far a touch can move and still be a tap, points.
    private static let tapSlack: CGFloat = 12

    /// The pen cuts (the scissors): while it's down, the place on an
    /// outline it's nearest shows, with the outline it's on; let go, it's
    /// cut there. `onCutAim` says where that is, for a place on the cloth
    /// (mm) and how far from an outline counts (mm).
    var cuts = false {
        didSet {
            guard cuts != oldValue else { return }
            cutting = nil
            drawing = nil
            without { showCut() }
        }
    }
    var onCutAim: ((CGPoint, CGFloat) -> CutPlace?)?
    var onCut: ((CutPlace) -> Void)?
    private var cutting: CutPlace?
    /// How near an outline the scissors have to be, points.
    private static let cutReach: CGFloat = 16
    private let cutLineLayer = CAShapeLayer()
    private let cutDotLayer = CAShapeLayer()

    private func aimCut(at inView: CGPoint) {
        cutting = onCutAim?(onCloth(inView), Self.cutReach / scale)
        without { showCut() }
    }

    /// The outline the scissors are on, and where they'd cut it.
    private func showCut() {
        guard let cutting, let first = cutting.outline.first else {
            cutLineLayer.path = nil
            cutDotLayer.path = nil
            return
        }
        let toView = toView
        let line = CGMutablePath()
        line.move(to: first.at, transform: toView)
        var pairs = Array(zip(cutting.outline, cutting.outline.dropFirst()))
        if cutting.closed, let last = cutting.outline.last {
            pairs.append((last, first))
        }
        for (a, b) in pairs {
            if a.straight(to: b) {
                line.addLine(to: b.at, transform: toView)
            } else {
                line.addCurve(to: b.at, control1: a.handleOut, control2: b.handleIn, transform: toView)
            }
        }
        cutLineLayer.path = line
        let at = cutting.at.applying(toView)
        cutDotLayer.path = CGPath(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12), transform: nil)
    }

    /// The line across the fill in hand, mm: none, with no fill in hand.
    var aimLine: [PathPoint] = [] {
        didSet { if aimLine != oldValue { without { showAim() } } }
    }
    /// The rows are to run at so many degrees: called as the drag goes.
    var onAim: ((Double) -> Void)?
    /// A point of the line was dragged to a place (mm): as the drag goes.
    var onAimPoint: ((Int, CGPoint) -> Void)?
    /// The drag is over.
    var onAimEnd: (() -> Void)?
    /// The cloth was tapped at a place (mm): a point more, if the line
    /// passes within so far of it (mm).
    var onAimTap: ((CGPoint, CGFloat) -> Void)?
    /// What the touch that's down is doing with the fill angle tool: it
    /// went down at `from` (in the view), on point `point` of the line or
    /// on none, and has moved far enough to be a drag or hasn't.
    private var aiming: (from: CGPoint, to: CGPoint, point: Int?, moved: Bool)?
    private let aimShadeLayer = CAShapeLayer()
    private let aimLayer = CAShapeLayer()
    private let aimPointsLayer = CAShapeLayer()
    private let aimDragLayer = CAShapeLayer()
    private let aimLabel = CATextLayer()
    /// The colour of the line a fill's rows follow.
    private static let aimColor = UIColor(red: 1, green: 200 / 255, blue: 60 / 255, alpha: 1)
    /// How far a touch moves before it's a drag across the fill, points.
    private static let leastAim: CGFloat = 8
    var onCurvePoint: ((CGPoint) -> Void)?
    var onCurveTurn: ((Int) -> Void)?
    var onCurveMove: ((Int, CGPoint) -> Void)?
    var onCurveInsert: ((Int, CGFloat) -> Void)?
    var path: [PathPoint] = [] {
        didSet {
            guard path != oldValue else { return }
            without { showPath() }
        }
    }
    /// The objects picked out: they have a frame round them.
    /// How what's on the cloth is shown: as shapes, as thread or as stitch
    /// lines. (What's being drawn is thread as it's drawn, whichever.)
    var view = ClothView.thread {
        didSet {
            guard view != oldValue else { return }
            for shown in layers.values {
                shown.view = shownView
                shown.needlePoints = needlePoints
                shown.realistic = asYarn
            }
            show()
        }
    }
    /// Thread has a dot at each needle point; and it's drawn as yarn,
    /// each stitch a length of it, or as a line with the light along it.
    var needlePoints = false {
        didSet { if needlePoints != oldValue { dress() } }
    }
    var realistic = false {
        didSet { if realistic != oldValue { dress() } }
    }
    /// What draws thread as yarn: all of it in one layer, under the
    /// objects' own. None, on a device with nothing to draw it with:
    /// thread is a line there, whatever's asked.
    private let yarn = YarnRenderer()
    private var asYarn: Bool { realistic && yarn != nil }
    /// Something of the thread has changed since the yarn was drawn.
    private var yarnStale = false

    /// Has the yarn drawn again, once, with whatever else is about to
    /// change on the screen.
    private func setNeedsYarn() {
        guard yarn != nil, !yarnStale else { return }
        yarnStale = true
        setNeedsLayout()
    }

    /// Draws the yarn of all the thread there is, in the order it's
    /// sewn: the objects, the ways between them, and what's being drawn.
    private func drawYarn() {
        yarnStale = false
        guard let yarn else { return }
        yarn.fit(bounds, dots: traitCollection.displayScale)
        yarn.draw(asYarn ? objects.compactMap { layers[$0.id] } + linkLayers + [live] : [])
    }

    /// Has every thread there is shown as it's now to be.
    private func dress() {
        for shown in Array(layers.values) + linkLayers + [live] {
            shown.needlePoints = needlePoints
            shown.realistic = asYarn
        }
        show()
        without { showLinks() }
    }

    /// How many stitches of the design show, the first of them in the
    /// order they're sewn: all, with none said. (The player: it sews the
    /// design a stitch at a time, and the needle shows where it's got
    /// to. Nothing's drawn or picked meanwhile.)
    var played: Int? {
        didSet {
            guard played != oldValue else { return }
            if (played == nil) != (oldValue == nil) {
                for shown in layers.values {
                    shown.view = shownView
                    shown.needlePoints = needlePoints
                    shown.realistic = asYarn
                }
                endStroke(keeping: false)
                show()
            } else {
                without {
                    showPlayed()
                    showLinks()
                }
            }
        }
    }
    private let needleLayer = CAShapeLayer()
    /// The ways the needle goes without sewing, between one piece of
    /// thread and the next, to show as the player gets past each: after
    /// how many stitches, and from where to where (mm).
    var jumps: [(at: Int, from: CGPoint, to: CGPoint)] = [] {
        didSet {
            let same = jumps.count == oldValue.count
                && zip(jumps, oldValue).allSatisfy { $0.at == $1.at && $0.from == $1.from && $0.to == $1.to }
            if !same {
                without { showPlayed() }
            }
        }
    }
    private let jumpLayer = CAShapeLayer()
    /// The ways sewn from one object to the next: thread, as the objects
    /// are, shown once the player is past the first of the two (always,
    /// with the player shut).
    var links: [StitchLink] = [] {
        didSet {
            guard links != oldValue else { return }
            while linkLayers.count > links.count {
                linkLayers.removeLast().layer.removeFromSuperlayer()
            }
            while linkLayers.count < links.count {
                let shown = ThreadLayer()
                shown.onShown = { [weak self] in self?.setNeedsYarn() }
                // (Over the objects: it's sewn after what it leaves.)
                shown.layer.zPosition = 100_000
                objectsLayer.addSublayer(shown.layer)
                linkLayers.append(shown)
            }
            for (shown, link) in zip(linkLayers, links) {
                shown.set([(link.stitches[...], nil)], thread: link.thread)
            }
            without { showLinks() }
        }
    }
    private var linkLayers: [ThreadLayer] = []

    private func showLinks() {
        for (shown, link) in zip(linkLayers, links) {
            shown.view = shownView
            shown.needlePoints = needlePoints
            shown.realistic = asYarn
            shown.layer.isHidden = view == .shapes && played == nil || (played.map { $0 < link.at } ?? false)
            shown.show(under: toView, scale: scale)
        }
    }

    /// The view each object is shown in: its stitches, while the player
    /// sews them, whatever else is set.
    private var shownView: ClothView {
        played != nil && view == .shapes ? .thread : view
    }

    /// Shows as much of each object as the player has sewn, and the
    /// needle where it is.
    private func showPlayed() {
        var before = 0
        var needle: CGPoint?
        for object in objects where !object.hidden {
            let count = object.stitches.count
            guard let shown = layers[object.id] else {
                before += count
                continue
            }
            let sewn = played.map { min(max($0 - before, 0), count) }
            if shown.sewn != sewn {
                shown.sewn = sewn
                shown.show(under: placement(of: object.id), scale: scale)
            }
            if let played, let sewn, sewn > 0, played - before <= count {
                needle = object.stitches[sewn - 1]
            }
            before += count
        }
        // The jumps it's past: a dashed line each, from where the thread
        // was to where it's sewn next.
        // (With the player shut: all there are to show.)
        let jumped = CGMutablePath()
        let toView = toView
        for jump in jumps where played.map({ jump.at < $0 || (jump.at == $0 && $0 > 0) }) ?? true {
            jumped.move(to: jump.from, transform: toView)
            jumped.addLine(to: jump.to, transform: toView)
        }
        jumpLayer.path = jumped
        guard played != nil, let at = needle?.applying(toView) else {
            needleLayer.path = nil
            return
        }
        // A ring round where the needle is, and a cross through it.
        let mark = CGMutablePath()
        mark.addEllipse(in: CGRect(x: at.x - 9, y: at.y - 9, width: 18, height: 18))
        for (dx, dy) in [(CGFloat(1), CGFloat(0)), (0, 1)] {
            mark.move(to: CGPoint(x: at.x - 16 * dx, y: at.y - 16 * dy))
            mark.addLine(to: CGPoint(x: at.x - 4 * dx, y: at.y - 4 * dy))
            mark.move(to: CGPoint(x: at.x + 4 * dx, y: at.y + 4 * dy))
            mark.addLine(to: CGPoint(x: at.x + 16 * dx, y: at.y + 16 * dy))
        }
        needleLayer.path = mark
    }
    var selection: Set<UUID> = [] {
        didSet {
            guard selection != oldValue else { return }
            without { showSelection() }
            describe()
        }
    }

    /// How the stroke being drawn is sewn.
    var settings = StitchSettings(kind: .running)
    var thread = ThreadColor.initial
    /// A finger draws as the pen does, and two fingers move the cloth.
    var fingerDraws = false {
        didSet { pan.minimumNumberOfTouches = fingerDraws ? 2 : 1 }
    }
    var hoop = CGSize(width: 100, height: 100) {
        didSet { if hoop != oldValue { setNeedsLayout() } }
    }

    /// How close together, points, the grid's lines are still shown: closer,
    /// they'd crowd, and there's none.
    private static let closestRuling: CGFloat = 6

    /// How far apart the grid on the cloth is ruled, mm; no grid, with
    /// nothing.
    var grid: CGFloat? = 10 {
        didSet { if grid != oldValue { show() } }
    }

    /// The color of the cloth in the hoop.
    var cloth = Cloth.natural {
        didSet {
            if cloth != oldValue {
                showCloth()
                without { showWeave() }
            }
        }
    }

    /// The cloth's weave, shown at its true size; none, a cloth of its
    /// color and nothing more.
    var weave: Weave? {
        didSet {
            if weave != oldValue {
                showCloth()
                without { showWeave() }
            }
        }
    }

    /// Rulers along the top and the left of the hoop, numbered from its
    /// middle in `unit`, and the lines through its middle that they're
    /// numbered from.
    var rulers = false {
        didSet { if rulers != oldValue { show() } }
    }
    var unit = LengthUnit.mm {
        didSet { if unit != oldValue { show() } }
    }
    /// How far in from each edge the view is under what floats over it:
    /// the rulers keep clear of it.
    var covered = UIEdgeInsets.zero {
        didSet { if covered != oldValue, rulers { show() } }
    }
    private let rulerAcross = RulerView()
    private let rulerUp = RulerView()
    private let rulerUnit = UILabel()
    private let axesLayer = CAShapeLayer()
    /// What the hoop lies on: lighter by day, dark by night. (The cloth
    /// stays the color of cloth.)
    private static let table = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.10, blue: 0.11, alpha: 1)
            : UIColor(red: 0.90, green: 0.89, blue: 0.87, alpha: 1)
    }
    /// Pen samples nearer than this to the last one add nothing, mm.
    private static let leastMove: Float = 0.05
    /// How far the frame stands off the object it's round, points.
    private static let frameMargin: CGFloat = 8
    /// A frame is at least this much each way, points, however thin what's
    /// in it: its handles need the room.
    private static let leastFrame: CGFloat = 48
    /// How far above the frame the middle of the knob that turns it is, and
    /// how big the knob is, points.
    private static let knobRise: CGFloat = 34
    private static let knobRadius: CGFloat = 12
    /// A box drawn to pick objects counts from this big, points; less is a tap.
    private static let leastBand: CGFloat = 6
    /// A handle is taken hold of from this near, points, on bare cloth; and
    /// from this near where an object could be taken hold of instead.
    private static let handleReach: CGFloat = 22
    /// The outline of the object the pen tool has in hand is touched from
    /// this near, points.
    private static let outlineReach: CGFloat = 14
    private static let handleCore: CGFloat = 10
    /// An object isn't made smaller than this (its longer side), or
    /// larger than that, mm.
    private static let sizeRange: ClosedRange<CGFloat> = 3...1000
    /// A touch that has moved this far is pulling a point's handles out,
    /// points; less is a tap, for a corner.
    private static let leastPull: CGFloat = 8

    private let hoopLayer = CAShapeLayer()
    /// The cloth's weave, over the hoop: a tile of it laid side by side,
    /// and no further out than the hoop goes.
    private let weaveLayer = CALayer()
    private let weaveEdge = CAShapeLayer()
    /// The tile laid now: of which weave, in which color, and how many
    /// places a side.
    private var woven: (weave: Weave, cloth: Cloth, side: Int)?
    /// The tile being made to lay next.
    private var weaving: Task<Void, Never>?
    /// The tiles there are, places a side: the one laid is the smallest
    /// that isn't shown much larger than it is.
    private static let weaveSides = [16, 32, 64, 128, 256, 512]
    private let gridLayer = CAShapeLayer()
    /// The pictures laid on the cloth to draw over: on the cloth, its
    /// weave and its grid, under everything sewn. A layer each, the first
    /// under the others.
    private let referencesLayer = CALayer()
    private var references: [ReferenceImage] = []
    private var referenceLayers: [UUID: CALayer] = [:]
    private let objectsLayer = CALayer()
    private let live = ThreadLayer()
    private let selectionLayer = CAShapeLayer()
    private let handlesLayer = CAShapeLayer()
    private let knobLayer = CALayer()
    private let bandLayer = CAShapeLayer()
    /// The pen tool's path: its line, the handles of its last point, its
    /// points, and its last point again, filled (the one the line goes on
    /// from).
    private let pathLayer = CAShapeLayer()
    private let pathHandlesLayer = CAShapeLayer()
    private let pathPointsLayer = CAShapeLayer()
    private let pathEndLayer = CAShapeLayer()

    /// What the touch that's down is doing with the pen tool.
    private enum Placing {
        /// Placing this point, which went down at `from` (in the view).
        case point(PathPoint, from: CGPoint)
        /// On the first point: closing the path.
        case close
        /// On the last point: ending the path there.
        case end
        /// On an end of the line in hand: going on with it from there.
        case resume(fromStart: Bool)
        /// On the outline of the object in hand: a point more.
        case insert(after: Int, along: CGFloat)
        /// On a point of the object in hand: that point less.
        case delete(Int)
        /// The curvature tool, on a point (of the path being placed, or of
        /// the object in hand): it went down at `from` (in the view), and
        /// has moved the point to `to` since, if it's moved at all.
        case grab(Int, from: CGPoint, to: CGPoint?)
        /// The curvature tool, on bare cloth: a point to place there.
        case curve(CGPoint)
    }

    private var placing: Placing?

    /// A handle of the frame round what's picked. Corners and sides are
    /// numbered round from the top left and the top, the way a clock's hands
    /// go: the one across from `i` is `(i + 2) % 4`.
    private enum Handle {
        /// A square: resizes, the corner across from it staying put.
        case corner(Int)
        /// A dot in the middle of a side: stretches that way only, the side
        /// across from it staying put.
        case side(Int)
        /// The knob above the top: turns, about the middle.
        case knob
    }

    /// The handle in hand: the objects as they were when it was taken hold
    /// of, the box round them (mm), where it was taken hold of (mm), and
    /// what's been done to them since (`angle`: how far they've been turned).
    private var reshaping: (was: [StitchObject], handle: Handle, box: CGRect, from: CGPoint, by: CGAffineTransform, angle: CGFloat)?
    /// The objects under the arrow now: where they were taken hold of, and
    /// how far they've been carried since, mm.
    private var carried: (ids: Set<UUID>, from: CGPoint, by: CGVector)?
    /// The objects just let go of: shown where they were dropped until the
    /// design says they're there.
    private var settling: (ids: Set<UUID>, by: CGVector)?
    /// The box being drawn round objects to pick them, corner to corner, mm.
    private var band: (from: CGPoint, to: CGPoint)?
    private var objects: [StitchObject] = []
    private var layers: [UUID: ThreadLayer] = [:]

    private var scale: CGFloat = 4
    /// The size the cloth was last said to be shown at (see `onScale`).
    private var toldScale: CGFloat = 0
    private var origin = CGPoint.zero
    private var fitted = false
    private var laidOutSize = CGSize.zero

    private var drawing: UITouch?
    private var samples: [PenSample] = []
    private var sewn = Stitching()

    private let pan = UIPanGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Self.table
        isMultipleTouchEnabled = true

        hoopLayer.strokeColor = UIColor(white: 0.55, alpha: 1).cgColor
        hoopLayer.lineWidth = 1.5
        hoopLayer.shadowColor = UIColor.black.cgColor
        hoopLayer.shadowOpacity = 0.12
        hoopLayer.shadowRadius = 10
        hoopLayer.shadowOffset = CGSize(width: 0, height: 3)
        gridLayer.fillColor = nil
        live.onShown = { [weak self] in self?.setNeedsYarn() }
        weaveLayer.mask = weaveEdge
        weaveLayer.isHidden = true
        for layer in [paintLayer, paintLineLayer] {
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
        }
        paintLineLayer.lineWidth = 1
        axesLayer.fillColor = nil
        axesLayer.lineWidth = 1
        showCloth()
        gridLayer.lineWidth = 1
        let accent = UIColor(named: "Accent") ?? .systemBlue
        selectionLayer.strokeColor = accent.cgColor
        selectionLayer.fillColor = accent.withAlphaComponent(0.06).cgColor
        selectionLayer.lineWidth = 1.5
        selectionLayer.lineDashPattern = [6, 4]
        handlesLayer.strokeColor = accent.cgColor
        handlesLayer.fillColor = UIColor.white.cgColor
        handlesLayer.lineWidth = 2
        // The knob that turns: filled, with a turning arrow, so it isn't
        // taken for one of the dots that stretch.
        let knob = UIGraphicsImageRenderer(size: CGSize(width: 2 * Self.knobRadius, height: 2 * Self.knobRadius)).image { _ in
            let disc = CGRect(x: 0, y: 0, width: 2 * Self.knobRadius, height: 2 * Self.knobRadius)
            accent.setFill()
            UIBezierPath(ovalIn: disc).fill()
            let arrow = UIImage(
                systemName: "arrow.clockwise",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            )?.withTintColor(.white, renderingMode: .alwaysOriginal)
            if let arrow {
                arrow.draw(at: CGPoint(x: disc.midX - arrow.size.width / 2, y: disc.midY - arrow.size.height / 2))
            }
        }
        knobLayer.contents = knob.cgImage
        knobLayer.contentsScale = knob.scale
        knobLayer.bounds = CGRect(origin: .zero, size: knob.size)
        knobLayer.isHidden = true
        bandLayer.strokeColor = accent.cgColor
        bandLayer.fillColor = accent.withAlphaComponent(0.10).cgColor
        bandLayer.lineWidth = 1
        pathLayer.strokeColor = accent.cgColor
        paintLineLayer.strokeColor = accent.cgColor
        pathLayer.fillColor = nil
        pathLayer.lineWidth = 1.5
        pathLayer.lineJoin = .round
        pathHandlesLayer.strokeColor = accent.cgColor
        pathHandlesLayer.fillColor = UIColor.white.cgColor
        pathHandlesLayer.lineWidth = 1
        pathPointsLayer.strokeColor = accent.cgColor
        pathPointsLayer.fillColor = UIColor.white.cgColor
        pathPointsLayer.lineWidth = 1.5
        pathEndLayer.fillColor = accent.cgColor
        jumpLayer.strokeColor = UIColor(white: 0.35, alpha: 0.9).cgColor
        jumpLayer.fillColor = nil
        jumpLayer.lineWidth = 1.5
        jumpLayer.lineDashPattern = [5, 4]
        jumpLayer.lineCap = .round
        needleLayer.strokeColor = UIColor(red: 1, green: 60 / 255, blue: 60 / 255, alpha: 1).cgColor
        needleLayer.fillColor = nil
        needleLayer.lineWidth = 2
        nodeLineLayer.strokeColor = accent.cgColor
        nodeLineLayer.fillColor = nil
        nodeLineLayer.lineWidth = 1.5
        nodeLineLayer.lineJoin = .round
        cutLineLayer.strokeColor = accent.cgColor
        cutLineLayer.fillColor = nil
        cutLineLayer.lineWidth = 1.5
        cutLineLayer.lineJoin = .round
        cutDotLayer.strokeColor = accent.cgColor
        cutDotLayer.fillColor = UIColor.white.cgColor
        cutDotLayer.lineWidth = 2
        nodeDotsLayer.strokeColor = accent.cgColor
        nodeDotsLayer.fillColor = UIColor.white.cgColor
        nodeDotsLayer.lineWidth = 2
        nodeArmsLayer.strokeColor = accent.cgColor
        nodeArmsLayer.fillColor = nil
        nodeArmsLayer.lineWidth = 1.5
        nodeBallsLayer.strokeColor = accent.cgColor
        nodeBallsLayer.fillColor = UIColor.white.cgColor
        nodeBallsLayer.lineWidth = 2
        // The fill angle tool's line: yellow, over a darker one so it
        // reads on any thread; its points, and the way a drag is going.
        for line in [aimShadeLayer, aimLayer, aimDragLayer] {
            line.fillColor = nil
            line.lineCap = .round
            line.lineJoin = .round
        }
        aimShadeLayer.strokeColor = UIColor(white: 0, alpha: 0.45).cgColor
        aimShadeLayer.lineWidth = 5
        aimLayer.strokeColor = Self.aimColor.cgColor
        aimLayer.lineWidth = 3
        aimDragLayer.strokeColor = Self.aimColor.cgColor
        aimDragLayer.lineWidth = 2.5
        aimDragLayer.shadowColor = UIColor.black.cgColor
        aimDragLayer.shadowOpacity = 0.5
        aimDragLayer.shadowRadius = 1
        aimDragLayer.shadowOffset = .zero
        aimPointsLayer.strokeColor = UIColor(white: 0, alpha: 0.6).cgColor
        aimPointsLayer.fillColor = Self.aimColor.cgColor
        aimPointsLayer.lineWidth = 1.5
        aimLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        aimLabel.fontSize = 15
        aimLabel.alignmentMode = .center
        aimLabel.foregroundColor = UIColor.black.cgColor
        aimLabel.backgroundColor = Self.aimColor.cgColor
        aimLabel.cornerRadius = 7
        aimLabel.contentsScale = traitCollection.displayScale
        aimLabel.isHidden = true
        let subs: [CALayer?] = [
            hoopLayer, weaveLayer, gridLayer, axesLayer, referencesLayer, yarn?.layer, objectsLayer, live.layer, paintLayer,
            paintLineLayer,
            pathLayer, pathHandlesLayer, pathPointsLayer, pathEndLayer,
            selectionLayer, handlesLayer, knobLayer, bandLayer,
            nodeLineLayer, nodeArmsLayer, nodeBallsLayer, nodeDotsLayer, cutLineLayer, cutDotLayer, jumpLayer, needleLayer,
            aimShadeLayer, aimLayer, aimPointsLayer, aimDragLayer, aimLabel,
        ]
        for sub in subs.compactMap({ $0 }) {
            layer.addSublayer(sub)
        }

        rulerUp.upright = true
        rulerUnit.font = .systemFont(ofSize: 9, weight: .medium)
        rulerUnit.textColor = .secondaryLabel
        rulerUnit.textAlignment = .center
        rulerUnit.adjustsFontSizeToFitWidth = true
        rulerUnit.backgroundColor = RulerView.ground
        rulerUnit.layer.cornerRadius = 5
        rulerUnit.layer.masksToBounds = true
        for ruler in [rulerAcross, rulerUp, rulerUnit] {
            ruler.isHidden = true
            addSubview(ruler)
        }
        isAccessibilityElement = true
        accessibilityIdentifier = "canvas"
        accessibilityLabel = String(localized: "Canvas")
        accessibilityTraits = .allowsDirectInteraction

        let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pan.addTarget(self, action: #selector(panned))
        pan.allowedTouchTypes = fingers
        pan.allowedScrollTypesMask = .all
        pan.maximumNumberOfTouches = 2
        pan.delegate = self
        addGestureRecognizer(pan)
        pinch.addTarget(self, action: #selector(pinched))
        pinch.allowedTouchTypes = fingers
        pinch.delegate = self
        addGestureRecognizer(pinch)
        // Two fingers tapped: undo. Three: redo.
        for (count, action) in [(2, #selector(tappedUndo)), (3, #selector(tappedRedo))] {
            let tap = UITapGestureRecognizer(target: self, action: action)
            tap.numberOfTouchesRequired = count
            tap.allowedTouchTypes = fingers
            addGestureRecognizer(tap)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: What's shown

    /// The objects of the design, in sewing order.
    func setObjects(_ new: [StitchObject]) {
        guard new != objects else { return }
        let before = Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0) })
        objects = new
        let kept = Set(new.map(\.id))
        for (id, gone) in layers where !kept.contains(id) {
            gone.layer.removeFromSuperlayer()
            layers[id] = nil
        }
        // Deleted while in hand, or just dropped: there's nothing to place.
        carried?.ids.formIntersection(kept)
        settling?.ids.formIntersection(kept)
        // One of them deleted, hidden or locked with a handle in hand: they're
        // let go of, as the design has them.
        if let held = reshaping {
            let free = Set(new.filter { !$0.hidden && !$0.locked }.map(\.id))
            if !free.isSuperset(of: held.was.map(\.id)) {
                reshaping = nil
            }
        }
        without {
            for (index, object) in new.enumerated() {
                let shown: ThreadLayer
                if let have = layers[object.id] {
                    shown = have
                    if before[object.id] != object {
                        // Moved (or changed): the design has it where it was dropped.
                        if settling?.ids.contains(object.id) == true {
                            settling = nil
                        }
                        // Hidden or locked while in hand: it's let go of.
                        if object.hidden || object.locked {
                            carried?.ids.remove(object.id)
                        }
                        shown.set(object)
                        shown.show(under: placement(of: object.id), scale: scale)
                    }
                } else {
                    shown = ThreadLayer()
                    shown.onShown = { [weak self] in self?.setNeedsYarn() }
                    shown.view = shownView
                    shown.needlePoints = needlePoints
                    shown.realistic = asYarn
                    shown.set(object)
                    shown.show(under: toView, scale: scale)
                    layers[object.id] = shown
                    objectsLayer.addSublayer(shown.layer)
                }
                shown.layer.isHidden = object.hidden
                // Sewn later lies on top.
                shown.layer.zPosition = CGFloat(index)
            }
            showSelection()
            if played != nil {
                showPlayed()
            }
        }
        describe()
    }

    /// The pictures the design is drawn over, the first under the others:
    /// each as strongly as it shows, and not at all while it's hidden.
    /// However the cloth is shown (shapes, thread, stitch lines, or sewn
    /// by the player), they're under it.
    func setReferences(_ new: [ReferenceImage]) {
        guard new != references else { return }
        references = new
        let kept = Set(new.map(\.id))
        for (id, gone) in referenceLayers where !kept.contains(id) {
            gone.removeFromSuperlayer()
            referenceLayers[id] = nil
        }
        without {
            for (index, reference) in new.enumerated() {
                let shown: CALayer
                if let have = referenceLayers[reference.id] {
                    shown = have
                } else {
                    // Its pixels, laid from its top left by where it lies.
                    shown = CALayer()
                    shown.anchorPoint = .zero
                    shown.bounds = CGRect(x: 0, y: 0, width: reference.picture.image.width, height: reference.picture.image.height)
                    shown.contents = reference.picture.image
                    shown.minificationFilter = .trilinear
                    referenceLayers[reference.id] = shown
                    referencesLayer.addSublayer(shown)
                }
                shown.isHidden = reference.hidden
                shown.opacity = Float(reference.opacity)
                // Laid later lies on top.
                shown.zPosition = CGFloat(index)
            }
            showReferences()
        }
    }

    /// Lays each reference where it lies on the cloth, as the cloth is
    /// shown now.
    private func showReferences() {
        let toView = toView
        for reference in references {
            guard let shown = referenceLayers[reference.id] else { continue }
            // (From its pixels to a square of one by one, to its place
            // on the cloth, to the view.)
            let unit = CGAffineTransform(scaleX: 1 / shown.bounds.width, y: 1 / shown.bounds.height)
            shown.position = .zero
            shown.setAffineTransform(unit.concatenating(reference.place).concatenating(toView))
        }
    }

    /// Shows the cloth at `target`, points a mm: what's in the middle of
    /// the view stays there.
    func zoom(to target: CGFloat) {
        let to = min(max(target, Zoom.range.lowerBound), Zoom.range.upperBound)
        let (about, by) = (CGPoint(x: bounds.midX, y: bounds.midY), to / scale)
        origin.x = about.x + (origin.x - about.x) * by
        origin.y = about.y + (origin.y - about.y) * by
        scale = to
        show()
    }

    /// Shows the whole hoop, in the middle of the view; or, with so much
    /// of the view `covered` in from its edges by what's over it, in the
    /// middle of what's left, as large as fits there.
    func fitHoop(clearOf covered: UIEdgeInsets? = nil) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let safe = bounds.inset(by: safeAreaInsets)
        var room = safe.insetBy(dx: 40, dy: 90)
        var middle = CGPoint(x: bounds.midX, y: bounds.midY)
        if let covered {
            // A little off what's round it.
            let left = safe.inset(by: covered).insetBy(dx: 14, dy: 14)
            if left.width >= 40, left.height >= 40 {
                room = left
                middle = CGPoint(x: left.midX, y: left.midY)
            }
        }
        let fit = min(room.width / hoop.width, room.height / hoop.height)
        scale = min(max(fit, Zoom.range.lowerBound), Zoom.range.upperBound)
        origin = middle
        fitted = true
        show()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if !fitted {
            fitHoop()
        } else if bounds.size != laidOutSize {
            // Turned, or the window resized: what was in the middle stays there.
            origin.x += (bounds.width - laidOutSize.width) / 2
            origin.y += (bounds.height - laidOutSize.height) / 2
            show()
        }
        laidOutSize = bounds.size
        if yarnStale || yarn?.layer.frame != bounds {
            drawYarn()
        }
    }

    /// mm on the cloth to points in the view.
    private var toView: CGAffineTransform {
        CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: origin.x, ty: origin.y)
    }

    /// `toView` for an object, which may be on its way somewhere under the arrow.
    private func placement(of id: UUID) -> CGAffineTransform {
        let by = offset(of: id)
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: origin.x + by.dx * scale, ty: origin.y + by.dy * scale)
    }

    /// How far the object is shown from where the design has it, mm.
    private func offset(of id: UUID) -> CGVector {
        if let carried, carried.ids.contains(id) {
            return carried.by
        }
        if let settling, settling.ids.contains(id) {
            return settling.by
        }
        return .zero
    }

    /// The objects picked that are on the cloth to see, in sewing order.
    private var picked: [StitchObject] {
        objects.filter { selection.contains($0.id) && !$0.hidden && !$0.bounds.isNull }
    }

    /// The box round objects where they're shown now, mm.
    private func box(of objects: [StitchObject]) -> CGRect {
        objects.reduce(CGRect.null) { box, object in
            let by = offset(of: object.id)
            return box.union(object.bounds.offsetBy(dx: by.dx, dy: by.dy))
        }
    }

    /// The frame for a box on the cloth (mm), in the view: a little off it,
    /// and with room for its handles.
    private func outline(of box: CGRect) -> CGRect {
        let frame = box.applying(toView).insetBy(dx: -Self.frameMargin, dy: -Self.frameMargin)
        return frame.insetBy(
            dx: min(0, (frame.width - Self.leastFrame) / 2),
            dy: min(0, (frame.height - Self.leastFrame) / 2)
        )
    }

    /// The frame round what's picked and, under the arrow, its handles: a
    /// square at each corner to resize by, a dot in the middle of each side
    /// to stretch by, and a knob above the top to turn by.
    private func showSelection() {
        let shown = picked
        // (With its points showing, what's picked has no frame.)
        guard !shown.isEmpty, nodePoints.isEmpty || draws else {
            selectionLayer.path = nil
            handlesLayer.path = nil
            knobLayer.isHidden = true
            return
        }
        var frame = outline(of: box(of: shown))
        var angle: CGFloat = 0
        if let reshaping, case .knob = reshaping.handle {
            // Being turned, the frame they had turns with them. (Let go,
            // they have a frame that's upright again.)
            frame = outline(of: reshaping.box)
            angle = reshaping.angle
        }
        var turned = CGAffineTransform(translationX: frame.midX, y: frame.midY)
            .rotated(by: angle)
            .translatedBy(x: -frame.midX, y: -frame.midY)
        selectionLayer.path = CGPath(roundedRect: frame, cornerWidth: 6, cornerHeight: 6, transform: &turned)

        // A locked object stays as it is, and the pen has no use for handles.
        guard !draws, shown.contains(where: { !$0.locked }) else {
            handlesLayer.path = nil
            knobLayer.isHidden = true
            return
        }
        let handles = CGMutablePath()
        for corner in Self.corners(of: frame) {
            handles.addRect(CGRect(x: corner.x - 5.5, y: corner.y - 5.5, width: 11, height: 11), transform: turned)
        }
        for side in Self.sides(of: frame) {
            handles.addEllipse(in: CGRect(x: side.x - 5.5, y: side.y - 5.5, width: 11, height: 11), transform: turned)
        }
        // The knob's stem, from the dot at the top up to it.
        let knob = Self.knob(of: frame)
        handles.move(to: CGPoint(x: frame.midX, y: frame.minY - 5.5), transform: turned)
        handles.addLine(to: CGPoint(x: knob.x, y: knob.y + Self.knobRadius), transform: turned)
        handlesLayer.path = handles
        knobLayer.isHidden = false
        knobLayer.position = knob.applying(turned)
        knobLayer.setAffineTransform(CGAffineTransform(rotationAngle: angle))
    }

    /// The corners of a box, round from the top left the way a clock's
    /// hands go.
    private static func corners(of box: CGRect) -> [CGPoint] {
        [
            CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY),
        ]
    }

    /// The middles of a box's sides, round from the top the way a clock's
    /// hands go.
    private static func sides(of box: CGRect) -> [CGPoint] {
        [
            CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.maxX, y: box.midY),
            CGPoint(x: box.midX, y: box.maxY), CGPoint(x: box.minX, y: box.midY),
        ]
    }

    /// Where the knob that turns is, for a frame.
    private static func knob(of frame: CGRect) -> CGPoint {
        CGPoint(x: frame.midX, y: frame.minY - knobRise)
    }

    /// Takes hold of the handle of the frame within `reach` of `point` (in
    /// the view), if one is there. `at`: the same place on the cloth, mm.
    private func takeHandle(at point: CGPoint, onCloth at: CGPoint, within reach: CGFloat) -> Bool {
        let shown = picked
        let free = shown.filter { !$0.locked }
        guard !free.isEmpty else { return false }
        let box = self.box(of: shown)
        let frame = outline(of: box)
        // The nearest in reach.
        var handles: [(Handle, CGPoint)] = [(.knob, Self.knob(of: frame))]
        handles += Self.corners(of: frame).enumerated().map { (.corner($0.offset), $0.element) }
        handles += Self.sides(of: frame).enumerated().map { (.side($0.offset), $0.element) }
        let nearest = handles.min { hypot(point.x - $0.1.x, point.y - $0.1.y) < hypot(point.x - $1.1.x, point.y - $1.1.y) }
        guard let (handle, place) = nearest, hypot(point.x - place.x, point.y - place.y) <= reach else {
            return false
        }
        reshaping = (was: free, handle: handle, box: box, from: at, by: .identity, angle: 0)
        return true
    }

    /// The handle in hand has gone to `at` (mm): the objects are shown as
    /// that makes them.
    private func reshape(to at: CGPoint) {
        guard var held = reshaping else { return }
        let (box, from) = (held.box, held.from)
        /// How many times as far from `fixed` the pen is now as when it
        /// took hold, along one axis; kept to what a box `side` long can be.
        func pulled(_ now: CGFloat, _ start: CGFloat, _ fixed: CGFloat, side: CGFloat) -> CGFloat {
            guard abs(start - fixed) > 0.01 else { return 1 }
            let most = max(1, Self.sizeRange.upperBound / max(side, 1))
            return min(max((now - fixed) / (start - fixed), 0.05), most)
        }
        /// Sizes `x` and `y` times, about `fixed`.
        func sized(_ x: CGFloat, _ y: CGFloat, about fixed: CGPoint) -> CGAffineTransform {
            CGAffineTransform(translationX: fixed.x, y: fixed.y).scaledBy(x: x, y: y).translatedBy(x: -fixed.x, y: -fixed.y)
        }
        switch held.handle {
        case .knob:
            let middle = CGPoint(x: box.midX, y: box.midY)
            held.angle = atan2(at.y - middle.y, at.x - middle.x) - atan2(from.y - middle.y, from.x - middle.x)
            held.by = CGAffineTransform(translationX: middle.x, y: middle.y)
                .rotated(by: held.angle)
                .translatedBy(x: -middle.x, y: -middle.y)
        case .corner(let corner):
            // As far along the line it was pulled out on as the pen has gone.
            let fixed = Self.corners(of: box)[(corner + 2) % 4]
            let (dx, dy) = (from.x - fixed.x, from.y - fixed.y)
            guard dx * dx + dy * dy > 0.0001 else { return }
            let along = ((at.x - fixed.x) * dx + (at.y - fixed.y) * dy) / (dx * dx + dy * dy)
            let side = max(box.width, box.height, 0.01)
            let least = min(1, Self.sizeRange.lowerBound / side)
            let most = max(1, Self.sizeRange.upperBound / side)
            let scale = min(max(along, least), most)
            held.by = sized(scale, scale, about: fixed)
        case .side(let side):
            let fixed = Self.sides(of: box)[(side + 2) % 4]
            if side % 2 == 0 {
                // The top or the bottom: taller or shorter.
                held.by = sized(1, pulled(at.y, from.y, fixed.y, side: box.height), about: fixed)
            } else {
                held.by = sized(pulled(at.x, from.x, fixed.x, side: box.width), 1, about: fixed)
            }
        }
        reshaping = held
        for object in held.was {
            put(object.reshaped(by: held.by))
        }
    }

    /// The handle is let go of. `keeping`: the objects stay as they were
    /// made; otherwise they're as they were before.
    private func endReshaping(keeping: Bool) {
        guard let held = reshaping else { return }
        reshaping = nil
        if keeping, !held.by.isIdentity {
            // Shown as the design is about to have them.
            onReshape?(Set(held.was.map(\.id)), held.by)
        } else {
            held.was.forEach(put)
        }
        without { showSelection() }
    }

    /// Shows an object as `object`, whatever the design has it as.
    private func put(_ object: StitchObject) {
        guard let index = objects.firstIndex(where: { $0.id == object.id }) else { return }
        objects[index] = object
        without {
            layers[object.id]?.set(object)
            layers[object.id]?.show(under: placement(of: object.id), scale: scale)
            showSelection()
        }
    }

    /// The box being drawn round objects, as it is now.
    private func showBand() {
        without {
            guard let band else {
                bandLayer.path = nil
                return
            }
            var toView = toView
            bandLayer.path = CGPath(rect: Self.rect(band.from, band.to), transform: &toView)
        }
    }

    private static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The objects a box on the cloth (mm) takes in: those any of whose
    /// stitches is in it or crosses it, of the ones there to pick.
    private func objects(in box: CGRect) -> Set<UUID> {
        Set(objects.filter { object in
            guard !object.hidden, !object.locked, !object.bounds.isNull else { return false }
            // (A flat line's bounds have no height, and would meet nothing.)
            guard object.bounds.insetBy(dx: -0.01, dy: -0.01).intersects(box) else { return false }
            if let only = object.stitches.first, object.stitches.count == 1 {
                return box.contains(only)
            }
            // (Not the gap where the thread is cut: only what's sewn.)
            return object.threads.contains { piece in
                zip(piece.stitches, piece.stitches.dropFirst()).contains { a, b in
                    Self.segment(a, b, meets: box)
                }
            }
        }.map(\.id))
    }

    /// The segment from `a` to `b` has some of itself in `box`.
    private static func segment(_ a: CGPoint, _ b: CGPoint, meets box: CGRect) -> Bool {
        // What's left of it, cut down to each side of the box in turn.
        var (from, to): (CGFloat, CGFloat) = (0, 1)
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        for (going, room) in [(-dx, a.x - box.minX), (dx, box.maxX - a.x), (-dy, a.y - box.minY), (dy, box.maxY - a.y)] {
            if going == 0 {
                if room < 0 { return false }
            } else if going < 0 {
                from = max(from, room / going)
            } else {
                to = min(to, room / going)
            }
            if from > to { return false }
        }
        return true
    }

    /// Says what's picked, for VoiceOver.
    private func describe() {
        let names = objects.filter { selection.contains($0.id) }.map(\.name)
        accessibilityValue = names.isEmpty ? nil : names.formatted(.list(type: .and, width: .narrow))
    }

    /// The object under `point` (mm): the one sewn last, where they overlap.
    /// Hidden and locked ones aren't there to pick: what's under them is.
    private func object(at point: CGPoint) -> StitchObject? {
        // Near enough for a pen's tip, however far out the view is.
        let reach = max(1.5, 14 / scale)
        return objects.last { object in
            guard !object.hidden, !object.locked, object.bounds.insetBy(dx: -reach, dy: -reach).contains(point) else { return false }
            return object.threads.contains { piece in
                zip(piece.stitches, piece.stitches.dropFirst()).contains { a, b in
                    Self.distance(from: point, toSegment: a, b) <= reach
                }
            }
        }
    }

    private static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let (dx, dy) = (b.x - a.x, b.y - a.y)
        let length = dx * dx + dy * dy
        let t = length > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length, 0), 1) : 0
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    private func onCloth(_ inView: CGPoint) -> CGPoint {
        CGPoint(x: (inView.x - origin.x) / scale, y: (inView.y - origin.y) / scale)
    }

    /// Changes layers at once, not eased into as Core Animation would.
    private func without(_ animating: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        animating()
        CATransaction.commit()
        // (Whatever it was, the thread may be shown otherwise for it.)
        if asYarn {
            setNeedsYarn()
        }
    }

    /// Colors the cloth, and rules it in what shows on that color.
    private func showCloth() {
        without {
            hoopLayer.fillColor = cloth.uiColor.cgColor
            // (Stronger over a weave, which has lines of its own.)
            var ruling = cloth.ruling
            if weave != nil {
                ruling = ruling.withAlphaComponent(min(0.5, 2 * ruling.cgColor.alpha))
            }
            gridLayer.strokeColor = ruling.cgColor
            // (The lines through the middle, the same but stronger.)
            axesLayer.strokeColor = ruling.withAlphaComponent(min(1, 3.2 * ruling.cgColor.alpha)).cgColor
        }
    }

    /// Lays the cloth's weave over the hoop, at its true size: tiles as
    /// fine as there's any seeing at the size the cloth is shown. A tile
    /// not made yet is made, and laid when it is; until then, the one
    /// there stays.
    private func showWeave() {
        guard let weave, hoop.width > 0, hoop.height > 0 else {
            weaving?.cancel()
            weaving = nil
            woven = nil
            weaveLayer.isHidden = true
            weaveLayer.backgroundColor = nil
            return
        }
        // How many of the screen's own dots a tile is across.
        let across = Weave.repeatLength * scale * traitCollection.displayScale
        let side = Self.weaveSides.first { CGFloat($0) >= 0.75 * across } ?? Self.weaveSides[Self.weaveSides.count - 1]
        if woven?.weave != weave || woven?.cloth != cloth || woven?.side != side {
            if let tile = WeaveTiles.shared.ready(weave, on: cloth, side: side) {
                weaving?.cancel()
                weaving = nil
                lay(tile, weave: weave, side: side)
            } else {
                let cloth = cloth
                weaving?.cancel()
                weaving = Task { [weak self] in
                    let tile = await WeaveTiles.shared.tile(weave, on: cloth, side: side)
                    guard let self, !Task.isCancelled, tile != nil else { return }
                    self.weaving = nil
                    self.without { self.showWeave() }
                }
            }
        }
        // Where the tile laid goes: each of its places as large as that
        // makes it, from the corner of the hoop.
        guard let woven else {
            weaveLayer.isHidden = true
            return
        }
        let fine = CGFloat(woven.side) / Weave.repeatLength
        let size = CGSize(width: hoop.width * fine, height: hoop.height * fine)
        weaveLayer.isHidden = false
        weaveLayer.setAffineTransform(.identity)
        weaveLayer.bounds = CGRect(origin: .zero, size: size)
        weaveLayer.position = origin
        // (A layer's pattern is laid from the bottom up: turned over, to
        // have its light from the top, as the tile was made.)
        weaveLayer.setAffineTransform(CGAffineTransform(scaleX: scale / fine, y: -scale / fine))
        // (Inside the hoop's own line, its corners as round: 6 mm.)
        let inset = 0.75 * fine / scale
        let corner = max(0, 6 * fine - inset)
        weaveEdge.frame = weaveLayer.bounds
        weaveEdge.path = CGPath(
            roundedRect: weaveLayer.bounds.insetBy(dx: inset, dy: inset), cornerWidth: min(corner, size.width / 2 - inset),
            cornerHeight: min(corner, size.height / 2 - inset), transform: nil
        )
    }

    private func lay(_ tile: CGImage, weave: Weave, side: Int) {
        weaveLayer.backgroundColor = UIColor(patternImage: UIImage(cgImage: tile, scale: 1, orientation: .up)).cgColor
        woven = (weave, cloth, side)
    }

    /// Lays the rulers along the top and the left of the hoop (`hoop`: where
    /// it is in the view): just outside it, or, with that edge of it out of
    /// sight, as near as there's room clear of what floats over the view.
    private func showRulers(round hoop: CGRect) {
        for ruler in [rulerAcross, rulerUp, rulerUnit] {
            ruler.isHidden = !rulers
        }
        guard rulers else { return }
        let thick = RulerView.thickness
        let clear = bounds.inset(by: safeAreaInsets).inset(by: covered).insetBy(dx: 4, dy: 4)
        let top = max(hoop.minY - thick - 3, clear.minY)
        let left = max(hoop.minX - thick - 3, clear.minX)
        // Each as long as the hoop is, as far as that's in sight.
        let across = CGRect(x: hoop.minX, y: top, width: hoop.width, height: thick)
            .intersection(CGRect(x: left + thick + 3, y: top, width: max(0, bounds.maxX - left - thick - 3), height: thick))
        let up = CGRect(x: left, y: hoop.minY, width: thick, height: hoop.height)
            .intersection(CGRect(x: left, y: top + thick + 3, width: thick, height: max(0, bounds.maxY - top - thick - 3)))
        let ruled = grid ?? Grid.medium.spacing(in: unit).map { CGFloat($0) } ?? 10
        for (ruler, frame, zero) in [(rulerAcross, across, origin.x - across.minX), (rulerUp, up, origin.y - up.minY)] {
            ruler.isHidden = frame.isNull || frame.width < 1 || frame.height < 1
            guard !ruler.isHidden else { continue }
            ruler.frame = frame
            if ruler.zero != zero || ruler.scale != scale || ruler.spacing != ruled || ruler.unit != unit {
                (ruler.zero, ruler.scale, ruler.spacing, ruler.unit) = (zero, scale, ruled, unit)
                ruler.setNeedsDisplay()
            }
        }
        rulerUnit.text = unit.symbol
        rulerUnit.frame = CGRect(x: left, y: top, width: thick, height: thick)
    }

    /// Lays everything out for the zoom and position as they are now.
    private func show() {
        without {
            var toView = toView
            let frame = CGRect(x: -hoop.width / 2, y: -hoop.height / 2, width: hoop.width, height: hoop.height)
            let outline = CGPath(roundedRect: frame, cornerWidth: 6, cornerHeight: 6, transform: &toView)
            hoopLayer.path = outline
            hoopLayer.shadowPath = outline
            showWeave()

            // The grid's lines, counted from the middle of the hoop (as
            // the rulers are); none from so far out that they'd crowd.
            let ruled = CGMutablePath()
            if let grid, grid > 0, grid * scale >= Self.closestRuling {
                var x = -(frame.maxX / grid).rounded(.down) * grid
                while x < frame.maxX - 0.01 {
                    if x > frame.minX + 0.01 {
                        ruled.move(to: CGPoint(x: x, y: frame.minY), transform: toView)
                        ruled.addLine(to: CGPoint(x: x, y: frame.maxY), transform: toView)
                    }
                    x += grid
                }
                var y = -(frame.maxY / grid).rounded(.down) * grid
                while y < frame.maxY - 0.01 {
                    if y > frame.minY + 0.01 {
                        ruled.move(to: CGPoint(x: frame.minX, y: y), transform: toView)
                        ruled.addLine(to: CGPoint(x: frame.maxX, y: y), transform: toView)
                    }
                    y += grid
                }
            }
            gridLayer.path = ruled

            // With the rulers, the lines through the middle they're
            // numbered from.
            let axes = CGMutablePath()
            if rulers {
                axes.move(to: CGPoint(x: 0, y: frame.minY), transform: toView)
                axes.addLine(to: CGPoint(x: 0, y: frame.maxY), transform: toView)
                axes.move(to: CGPoint(x: frame.minX, y: 0), transform: toView)
                axes.addLine(to: CGPoint(x: frame.maxX, y: 0), transform: toView)
            }
            axesLayer.path = axes
            showRulers(round: frame.applying(toView))

            showReferences()
            for (id, shown) in layers {
                shown.show(under: placement(of: id), scale: scale)
            }
            live.show(under: toView, scale: scale)
            showPath()
            showPaint()
            showSelection()
            showBand()
            showAim()
            showNodes()
            showPlayed()
            showLinks()
        }
        // (Said afterwards: this may be in the middle of the view's update.)
        if scale != toldScale {
            toldScale = scale
            let shown = scale
            Task { @MainActor [weak self] in self?.onScale?(shown) }
        }
    }

    // MARK: Nodes

    /// The line through the points of the object the arrow reshapes, a
    /// square at each of them, and the handles of the one picked: a line
    /// either side of it, with a ball at its end.
    private func showNodes() {
        guard !draws, nodePoints.count >= 2 else {
            for layer in [nodeLineLayer, nodeDotsLayer, nodeArmsLayer, nodeBallsLayer] {
                layer.path = nil
            }
            return
        }
        let toView = toView
        let line = CGMutablePath()
        line.move(to: nodePoints[0].at, transform: toView)
        var pairs = Array(zip(nodePoints, nodePoints.dropFirst()))
        if nodesClose, let last = nodePoints.last {
            pairs.append((last, nodePoints[0]))
        }
        for (a, b) in pairs {
            if a.straight(to: b) {
                line.addLine(to: b.at, transform: toView)
            } else {
                line.addCurve(to: b.at, control1: a.handleOut, control2: b.handleIn, transform: toView)
            }
        }
        nodeLineLayer.path = line
        let dots = CGMutablePath()
        // A corner is a square; a point the outline goes smoothly through
        // a ball, larger than the ones at the ends of handles.
        for (index, point) in nodePoints.enumerated() {
            let at = point.at.applying(toView)
            if point.isSmooth {
                let half: CGFloat = nodePicked == index ? 9.5 : 8
                dots.addEllipse(in: CGRect(x: at.x - half, y: at.y - half, width: 2 * half, height: 2 * half))
            } else {
                let half: CGFloat = nodePicked == index ? 7 : 5.5
                dots.addRect(CGRect(x: at.x - half, y: at.y - half, width: 2 * half, height: 2 * half))
            }
        }
        nodeDotsLayer.path = dots
        nodeDotsLayer.fillColor = UIColor.white.cgColor

        let (arms, balls) = (CGMutablePath(), CGMutablePath())
        if let picked = nodePicked, nodePoints.indices.contains(picked) {
            let at = nodePoints[picked].at.applying(toView)
            for out in [false, true] {
                guard let end = handle(of: picked, out: out)?.applying(toView) else { continue }
                arms.move(to: at)
                arms.addLine(to: end)
                balls.addEllipse(in: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10))
            }
        }
        nodeArmsLayer.path = arms
        nodeBallsLayer.path = balls
    }

    /// Where the handle of point `index` is, mm: the one the curve leaves
    /// it by (`out`), or comes in by. Of a point with no handle that side
    /// (a corner, a straight stretch), a third of the way to the point
    /// next to it that side, to take hold of. None, at an end of a line,
    /// on the side there's nothing on.
    private func handle(of index: Int, out: Bool) -> CGPoint? {
        let point = nodePoints[index]
        let own = out ? point.handleOut : point.handleIn
        guard own == point.at else { return own }
        let count = nodePoints.count
        let beside = out ? index + 1 : index - 1
        guard nodesClose || nodePoints.indices.contains(beside) else { return nil }
        let other = nodePoints[(beside + count) % count].at
        let far = hypot(other.x - point.at.x, other.y - point.at.y)
        guard far > 1e-6 else { return nil }
        let reach = min(max(far / 3, 3), 15)
        return CGPoint(x: point.at.x + (other.x - point.at.x) / far * reach, y: point.at.y + (other.y - point.at.y) / far * reach)
    }

    /// Takes hold of what a touch at `inView` is on of the object whose
    /// points show: a handle of the point picked, a point, or a stretch
    /// of its outline.
    private func takeNode(at inView: CGPoint) -> Bool {
        guard nodePoints.count >= 2 else { return false }
        let toView = toView
        func far(_ place: CGPoint) -> CGFloat {
            let shown = place.applying(toView)
            return hypot(shown.x - inView.x, shown.y - inView.y)
        }
        let from = onCloth(inView)
        // The balls first: they're what's nearest the eye, and small.
        if let picked = nodePicked, nodePoints.indices.contains(picked) {
            let ends = [false, true].compactMap { out in handle(of: picked, out: out).map { (out: out, far: far($0)) } }
            if let nearest = ends.min(by: { $0.far < $1.far }), nearest.far <= 18 {
                nodeDrag = (.handle(picked, out: nearest.out), from, false)
                return true
            }
        }
        if let nearest = nodePoints.indices.min(by: { far(nodePoints[$0].at) < far(nodePoints[$1].at) }),
           far(nodePoints[nearest].at) <= Self.handleReach {
            nodeDrag = (.point(nearest), from, false)
            nodePicked = nearest
        } else if case .insert(let after, let along) = outline(of: nodePoints, closed: nodesClose, at: inView) {
            nodeDrag = (.stretch(after: after, along: along), from, false)
        } else {
            return false
        }
        without { showNodes() }
        return true
    }

    private func moveNode(to inView: CGPoint) {
        guard var drag = nodeDrag else { return }
        let at = onCloth(inView)
        let by = CGVector(dx: at.x - drag.from.x, dy: at.y - drag.from.y)
        if !drag.moved, hypot(by.dx, by.dy) * scale >= 3 {
            drag.moved = true
            nodeDrag = drag
        }
        guard drag.moved else { return }
        switch drag.hold {
        case .point(let index):
            onNodeMove?(index, at)
        case .handle(let index, let out):
            onNodeHandle?(index, out, at)
        case .stretch(let after, let along):
            onNodeBend?(after, along, by)
        }
    }

    /// `taps`: how many times in a row the touch that's up tapped.
    private func endNode(taps: Int = 1) {
        guard let drag = nodeDrag else { return }
        nodeDrag = nil
        if drag.moved {
            onNodeEnd?()
        } else if taps >= 2 {
            // Tapped twice: a point goes; a place on the outline gets one,
            // with its handles to bend the outline by.
            switch drag.hold {
            case .point(let index):
                nodePicked = nil
                onNodeDelete?(index)
            case .stretch(let after, let along):
                nodeToPick = after + 1
                onNodeInsert?(after, along)
            case .handle:
                break
            }
        }
        without { showNodes() }
    }

    // MARK: The fill angle tool

    /// The line across the fill in hand, a dot at each of its points (its
    /// ends square), and, while a drag across the fill is setting its
    /// angle, an arrow the way it's going and the angle it makes.
    private func showAim() {
        guard aims, aimLine.count >= 2 else {
            for layer in [aimShadeLayer, aimLayer, aimPointsLayer, aimDragLayer] {
                layer.path = nil
            }
            aimLabel.isHidden = true
            return
        }
        let toView = toView
        let line = CGMutablePath()
        line.move(to: aimLine[0].at, transform: toView)
        for (a, b) in zip(aimLine, aimLine.dropFirst()) {
            if a.straight(to: b) {
                line.addLine(to: b.at, transform: toView)
            } else {
                line.addCurve(to: b.at, control1: a.handleOut, control2: b.handleIn, transform: toView)
            }
        }
        aimShadeLayer.path = line
        aimLayer.path = line
        let points = CGMutablePath()
        for (index, point) in aimLine.enumerated() {
            let at = point.at.applying(toView)
            let held = aiming?.point == index
            let half: CGFloat = held ? 9 : 7
            let box = CGRect(x: at.x - half, y: at.y - half, width: 2 * half, height: 2 * half)
            if index == 0 || index == aimLine.count - 1 {
                points.addRoundedRect(in: box, cornerWidth: 3, cornerHeight: 3)
            } else {
                points.addEllipse(in: box)
            }
        }
        aimPointsLayer.path = points

        // A drag across the fill: an arrow from where it began, and the
        // angle beside where it's got to.
        guard let aiming, aiming.point == nil, aiming.moved else {
            aimDragLayer.path = nil
            aimLabel.isHidden = true
            return
        }
        let (dx, dy) = (aiming.to.x - aiming.from.x, aiming.to.y - aiming.from.y)
        let far = hypot(dx, dy)
        let arrow = CGMutablePath()
        arrow.move(to: aiming.from)
        arrow.addLine(to: aiming.to)
        let (ux, uy) = (dx / far, dy / far)
        for side in [CGFloat(1), -1] {
            arrow.move(to: aiming.to)
            arrow.addLine(to: CGPoint(
                x: aiming.to.x - 12 * ux + side * 6 * -uy,
                y: aiming.to.y - 12 * uy + side * 6 * ux
            ))
        }
        aimDragLayer.path = arrow
        let angle = Int(StitchObject.rowAngle(dx: dx, dy: dy, to: 1))
        aimLabel.string = "\(angle)°"
        aimLabel.bounds = CGRect(x: 0, y: 0, width: 54, height: 22)
        aimLabel.position = CGPoint(
            x: min(max(aiming.to.x + 40, 34), bounds.width - 34),
            y: max(aiming.to.y - 34, 18)
        )
        aimLabel.isHidden = false
    }

    private func beginAiming(at inView: CGPoint) {
        // The point of the line it went down nearest, if it's near one.
        var nearest: (index: Int, far: CGFloat)?
        let toView = toView
        for (index, point) in aimLine.enumerated() {
            let at = point.at.applying(toView)
            let far = hypot(at.x - inView.x, at.y - inView.y)
            if far <= Self.handleReach, far < nearest?.far ?? .infinity {
                nearest = (index, far)
            }
        }
        aiming = (from: inView, to: inView, point: nearest?.index, moved: false)
        without { showAim() }
    }

    private func moveAiming(to inView: CGPoint) {
        guard var now = aiming else { return }
        now.to = inView
        if !now.moved, hypot(inView.x - now.from.x, inView.y - now.from.y) >= Self.leastAim {
            now.moved = true
        }
        aiming = now
        guard now.moved else { return }
        if let point = now.point {
            onAimPoint?(point, onCloth(inView))
        } else {
            onAim?(StitchObject.rowAngle(dx: inView.x - now.from.x, dy: inView.y - now.from.y, to: 1))
        }
        without { showAim() }
    }

    private func endAiming(keeping: Bool) {
        guard let was = aiming else { return }
        aiming = nil
        if was.moved {
            onAimEnd?()
        } else if keeping, aimLine.isEmpty {
            // A tap with no fill in hand: what's under it is picked (a
            // fill, to have in hand).
            if let hit = object(at: onCloth(was.from)) {
                onSelect?([hit.id])
            }
        } else if keeping, was.point == nil {
            // A tap: on the line, a point more.
            onAimTap?(onCloth(was.from), Self.outlineReach / scale)
        }
        without { showAim() }
    }

    // MARK: The pen tool

    /// The path being placed, with the point the touch that's down is
    /// placing: a line through its points, a square at each (the last one
    /// filled), the handles of the last, and a ring round the first once
    /// there's a shape to close there.
    /// Shows the column the satin column tool is placing: its two edges, a
    /// rung at each pair, and its points (round where the edge curves
    /// through, square at a corner; the last placed filled in).
    private func showLadder() {
        var points = ladder
        if case .curve(let at) = placing {
            points.append(CurvePoint(at: at))
        }
        if case .grab(let index, _, let to?) = placing, points.indices.contains(index) {
            points[index].at = to
        }
        let toView = toView
        let edges = CGMutablePath()
        for edge in [ladderEdges.a, ladderEdges.b] {
            guard let first = edge.first else { continue }
            edges.move(to: first.at, transform: toView)
            for (a, b) in zip(edge, edge.dropFirst()) {
                if a.straight(to: b) {
                    edges.addLine(to: b.at, transform: toView)
                } else {
                    edges.addCurve(to: b.at, control1: a.handleOut, control2: b.handleIn, transform: toView)
                }
            }
        }
        pathLayer.path = edges
        let rungs = CGMutablePath()
        for pair in stride(from: 0, to: points.count - 1, by: 2) {
            rungs.move(to: points[pair].at, transform: toView)
            rungs.addLine(to: points[pair + 1].at, transform: toView)
        }
        pathHandlesLayer.path = rungs
        func mark(_ point: CurvePoint, _ half: CGFloat, in marks: CGMutablePath) {
            let at = point.at.applying(toView)
            let box = CGRect(x: at.x - half, y: at.y - half, width: 2 * half, height: 2 * half)
            if point.corner {
                marks.addRect(box)
            } else {
                marks.addEllipse(in: box.insetBy(dx: -0.5, dy: -0.5))
            }
        }
        let marks = CGMutablePath()
        for point in points.dropLast() {
            mark(point, 4.5, in: marks)
        }
        pathPointsLayer.path = marks
        let end = CGMutablePath()
        if let last = points.last {
            mark(last, 5, in: end)
        }
        pathEndLayer.path = end
    }

    private func showPath() {
        guard !(columns && places) else {
            showLadder()
            return
        }
        var shown = path
        if case .point(let point, _) = placing {
            shown.append(point)
        }
        if case .curve(let at) = placing {
            // (Where the point will be, until the curve through it comes.)
            shown.append(PathPoint(at))
        }
        // With no path being placed, the object in hand shows instead: its
        // outline and all its points, none of them the one to go on from
        // yet.
        let inHand = path.isEmpty && places && !resting.isEmpty
        if inHand {
            shown = resting
        }
        if case .grab(let index, _, let to?) = placing, shown.indices.contains(index) {
            // A point being moved shows where it's been taken (the curve
            // follows once it's let go).
            let by = CGAffineTransform(translationX: to.x - shown[index].at.x, y: to.y - shown[index].at.y)
            shown[index] = shown[index].applying(by)
        }
        guard places, let first = shown.first, let last = shown.last else {
            for layer in [pathLayer, pathHandlesLayer, pathPointsLayer, pathEndLayer] {
                layer.path = nil
            }
            return
        }
        let toView = toView
        func square(_ at: CGPoint, _ half: CGFloat) -> CGRect {
            let at = at.applying(toView)
            return CGRect(x: at.x - half, y: at.y - half, width: 2 * half, height: 2 * half)
        }
        // The curvature tool's points: round where the curve goes smoothly
        // through, square at a corner.
        func mark(_ point: PathPoint, _ half: CGFloat, in marks: CGMutablePath) {
            let at = point.at.applying(toView)
            let box = CGRect(x: at.x - half, y: at.y - half, width: 2 * half, height: 2 * half)
            if curves, point.handleIn != point.at || point.handleOut != point.at {
                marks.addEllipse(in: box.insetBy(dx: -0.5, dy: -0.5))
            } else {
                marks.addRect(box)
            }
        }
        if inHand {
            let line = CGMutablePath()
            line.move(to: first.at, transform: toView)
            var stretches = Array(zip(shown, shown.dropFirst()))
            if restingCloses, shown.count >= 2 {
                stretches.append((last, first))
            }
            for (a, b) in stretches {
                if a.straight(to: b) {
                    line.addLine(to: b.at, transform: toView)
                } else {
                    line.addCurve(to: b.at, control1: a.handleOut, control2: b.handleIn, transform: toView)
                }
            }
            pathLayer.path = line
            pathHandlesLayer.path = nil
            let points = CGMutablePath()
            for (index, point) in shown.enumerated() {
                // (The ends of a line, where it's gone on from, a little
                // larger.)
                let end = !restingCloses && (index == 0 || index == shown.count - 1)
                mark(point, end ? 5.5 : 4.5, in: points)
            }
            pathPointsLayer.path = points
            pathEndLayer.path = nil
            return
        }
        let line = CGMutablePath()
        line.move(to: first.at, transform: toView)
        for (a, b) in zip(shown, shown.dropFirst()) {
            if a.handleOut == a.at, b.handleIn == b.at {
                line.addLine(to: b.at, transform: toView)
            } else {
                line.addCurve(to: b.at, control1: a.handleOut, control2: b.handleIn, transform: toView)
            }
        }
        // (The first point, ringed once a tap on it closes the path.)
        if shown.count >= (curves ? 3 : 2) {
            line.addEllipse(in: square(first.at, 9))
        }
        pathLayer.path = line

        let handles = CGMutablePath()
        if !curves, last.handleOut != last.at {
            handles.move(to: last.handleIn, transform: toView)
            handles.addLine(to: last.handleOut, transform: toView)
            handles.addEllipse(in: square(last.handleIn, 3.5))
            handles.addEllipse(in: square(last.handleOut, 3.5))
        }
        pathHandlesLayer.path = handles

        let points = CGMutablePath()
        for point in shown.dropLast() {
            mark(point, 4.5, in: points)
        }
        pathPointsLayer.path = points
        let end = CGMutablePath()
        mark(last, 5, in: end)
        pathEndLayer.path = end
    }

    /// The pen tool's touch came down at `inView`: on the first point of
    /// the path (to close it), on its last (to end it), or where a new
    /// point goes.
    private func beginPlacing(at inView: CGPoint) {
        guard !curves else {
            // The curvature tool: a point under the touch is taken hold of;
            // otherwise it's a point more (on the outline of the object in
            // hand, if that's where it is).
            let points = columns ? ladder.map(\.at) : (path.isEmpty ? resting : path).map(\.at)
            let toView = toView
            func far(_ index: Int) -> CGFloat {
                let shown = points[index].applying(toView)
                return hypot(shown.x - inView.x, shown.y - inView.y)
            }
            if let nearest = points.indices.min(by: { far($0) < far($1) }), far(nearest) <= Self.handleReach {
                placing = .grab(nearest, from: inView, to: nil)
            } else if !columns, path.isEmpty, let onOutline = restingOutline(at: inView) {
                placing = onOutline
            } else {
                placing = .curve(onCloth(inView))
            }
            without { showPath() }
            return
        }
        func near(_ point: PathPoint) -> Bool {
            let shown = point.at.applying(toView)
            return hypot(shown.x - inView.x, shown.y - inView.y) <= Self.handleReach
        }
        if path.count >= 2, let first = path.first, near(first) {
            placing = .close
        } else if let last = path.last, near(last) {
            placing = .end
        } else if path.isEmpty, let touched = restingTouch(at: inView) {
            placing = touched
        } else {
            placing = .point(PathPoint(onCloth(inView)), from: inView)
        }
        without { showPath() }
    }

    /// What a touch at `inView` does to the object in hand, if it's on it:
    /// on a point first (an end of a line goes on with it, any other point
    /// goes), then on the outline (a point more).
    private func restingTouch(at inView: CGPoint) -> Placing? {
        guard resting.count >= 2 else { return nil }
        let toView = toView
        func far(_ place: CGPoint) -> CGFloat {
            let shown = place.applying(toView)
            return hypot(shown.x - inView.x, shown.y - inView.y)
        }
        if let nearest = resting.indices.min(by: { far(resting[$0].at) < far(resting[$1].at) }),
           far(resting[nearest].at) <= Self.handleReach {
            if !restingCloses, nearest == resting.count - 1 {
                return .resume(fromStart: false)
            }
            if !restingCloses, nearest == 0 {
                return .resume(fromStart: true)
            }
            return .delete(nearest)
        }
        return restingOutline(at: inView)
    }

    /// The place on the outline of the object in hand that a touch at
    /// `inView` is on, if it's on it: a point more, there.
    private func restingOutline(at inView: CGPoint) -> Placing? {
        outline(of: resting, closed: restingCloses, at: inView)
    }

    /// The same, of any path's points.
    private func outline(of resting: [PathPoint], closed restingCloses: Bool, at inView: CGPoint) -> Placing? {
        guard resting.count >= 2 else { return nil }
        let toView = toView
        func far(_ place: CGPoint) -> CGFloat {
            let shown = place.applying(toView)
            return hypot(shown.x - inView.x, shown.y - inView.y)
        }
        // Each stretch of it walked in steps, for the place nearest the
        // touch.
        var best: (far: CGFloat, after: Int, along: CGFloat)?
        let stretches = restingCloses ? resting.count : resting.count - 1
        for index in 0..<stretches {
            let (a, b) = (resting[index], resting[(index + 1) % resting.count])
            let steps = 32
            for step in 1..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                let place: CGPoint
                if a.straight(to: b) {
                    place = CGPoint(x: a.at.x + (b.at.x - a.at.x) * t, y: a.at.y + (b.at.y - a.at.y) * t)
                } else {
                    let u = 1 - t
                    let (wa, wb, wc, wd) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                    place = CGPoint(
                        x: wa * a.at.x + wb * a.handleOut.x + wc * b.handleIn.x + wd * b.at.x,
                        y: wa * a.at.y + wb * a.handleOut.y + wc * b.handleIn.y + wd * b.at.y
                    )
                }
                let away = far(place)
                if away <= Self.outlineReach, away < best?.far ?? .infinity {
                    best = (away, index, t)
                }
            }
        }
        return best.map { .insert(after: $0.after, along: $0.along) }
    }

    /// The touch moved to `inView`: far enough, it's pulling the handles
    /// of the point it's placing out.
    private func movePlacing(to inView: CGPoint) {
        if case .grab(let index, let from, let to) = placing {
            // Far enough, the point comes along.
            if to != nil || hypot(inView.x - from.x, inView.y - from.y) >= Self.leastPull {
                placing = .grab(index, from: from, to: onCloth(inView))
                without { showPath() }
            }
            return
        }
        guard case .point(let point, let from) = placing else { return }
        if hypot(inView.x - from.x, inView.y - from.y) >= Self.leastPull {
            placing = .point(PathPoint(point.at, pulledTo: onCloth(inView)), from: from)
        } else {
            placing = .point(PathPoint(point.at), from: from)
        }
        without { showPath() }
    }

    private func endPlacing() {
        let placed = placing
        placing = nil
        switch placed {
        case .point(let point, _):
            // (Shown at once; the design says the same in a moment.)
            path.append(point)
            onPathPoint?(point)
        case .close:
            onPathEnd?(true)
        case .end:
            onPathEnd?(false)
        case .resume(let fromStart):
            onPathResume?(fromStart)
        case .insert(let after, let along):
            if curves {
                onCurveInsert?(after, along)
            } else {
                onPathInsert?(after, along)
            }
        case .curve(let at):
            onCurvePoint?(at)
        case .grab(let index, _, let to):
            if let to {
                onCurveMove?(index, to)
            } else if columns {
                // (A column's point tapped turns, wherever it is in it.)
                onCurveTurn?(index)
            } else if !path.isEmpty {
                // Tapped: the first of three or more closes the path; any
                // other turns between smooth and a corner.
                if index == 0, path.count >= 3 {
                    onPathEnd?(true)
                } else {
                    onCurveTurn?(index)
                }
            } else if !restingCloses, index == 0 || index == resting.count - 1 {
                onPathResume?(index == 0)
            } else {
                onCurveTurn?(index)
            }
        case .delete(let index):
            onPathDelete?(index)
        case nil:
            break
        }
        without { showPath() }
    }

    // MARK: Drawing

    /// The touch is the pen's, or a finger's standing in for it.
    private func isPen(_ touch: UITouch) -> Bool {
        switch touch.type {
        case .pencil: true
        case .direct, .indirectPointer: fingerDraws
        default: false
        }
    }

    /// How hard the pen pressed, 0–1. A finger (or a mouse) has no pressure
    /// to speak of: it counts as pressed all the way.
    private func pressure(of touch: UITouch) -> Float {
        guard touch.type == .pencil, touch.maximumPossibleForce > 0 else { return 1 }
        // A firm stroke is about half of what the pen can measure.
        return Float(min(max(touch.force / (touch.maximumPossibleForce * 0.5), 0), 1))
    }

    private func take(_ touch: UITouch) {
        let at = onCloth(touch.preciseLocation(in: self))
        let sample = PenSample(x: Float(at.x), y: Float(at.y), pressure: pressure(of: touch))
        if straight, let first = samples.first {
            // Only its two ends: where it began, and where the pen is now.
            let moved = abs(first.x - sample.x) >= Self.leastMove || abs(first.y - sample.y) >= Self.leastMove
            samples = moved ? [first, sample] : [first]
            return
        }
        if let last = samples.last, abs(last.x - sample.x) < Self.leastMove, abs(last.y - sample.y) < Self.leastMove {
            return
        }
        samples.append(sample)
    }

    /// Stitches the stroke so far, all of it, and shows it.
    private func restitch() {
        sewn = Stitcher.sew(samples, settings: settings, thread: thread)
        without {
            live.set(sewn.threads, thread: thread)
            live.show(under: toView, scale: scale)
        }
    }

    private func endStroke(keeping: Bool) {
        let (drawn, sewn) = (samples, self.sewn)
        drawing = nil
        samples = []
        self.sewn = Stitching()
        if keeping, sewn.stitches.count >= 2 {
            // The object's own layer takes over from the live one.
            onStroke?(drawn, sewn)
        }
        without {
            live.set([], thread: thread)
            live.show(under: toView, scale: scale)
        }
    }

    /// Shows the line being painted: as wide as it will be, in the thread's
    /// color, and a fine line along the middle of it.
    private func showPaint() {
        guard paints, let first = painted.first else {
            paintLayer.path = nil
            paintLineLayer.path = nil
            return
        }
        let toView = toView
        let line = CGMutablePath()
        line.move(to: first, transform: toView)
        // (A dab: a line too short to see, for its round ends.)
        line.addLine(to: painted.count > 1 ? painted[1] : CGPoint(x: first.x + 0.001, y: first.y), transform: toView)
        for place in painted.dropFirst(2) {
            line.addLine(to: place, transform: toView)
        }
        paintLineLayer.isHidden = paintColor != nil
        guard !paintSquare else {
            // A square taken along the line: at each stretch of it, all
            // there is between the square at one end and at the other.
            let half = max(paintWidth * scale, 1.5) / 2
            let places = painted.map { $0.applying(toView) }
            // (All of them one path, each going round the same way: filled
            // once where they lap, not darker there.)
            let whole = CGMutablePath()
            func stamp(_ from: CGPoint, _ to: CGPoint) {
                let sx: CGFloat = to.x >= from.x ? 1 : -1
                let sy: CGFloat = to.y >= from.y ? 1 : -1
                // The corners of the two squares that are on the outside.
                var round = [
                    CGPoint(x: from.x - sx * half, y: from.y - sy * half), CGPoint(x: from.x + sx * half, y: from.y - sy * half),
                    CGPoint(x: to.x + sx * half, y: to.y - sy * half), CGPoint(x: to.x + sx * half, y: to.y + sy * half),
                    CGPoint(x: to.x - sx * half, y: to.y + sy * half), CGPoint(x: from.x - sx * half, y: from.y + sy * half),
                ]
                if sx * sy < 0 {
                    round.reverse()
                }
                whole.addLines(between: round)
                whole.closeSubpath()
            }
            if places.count == 1 {
                stamp(places[0], places[0])
            } else {
                var last = places[0]
                for place in places.dropFirst() where hypot(place.x - last.x, place.y - last.y) >= 1 || place == places.last {
                    stamp(last, place)
                    last = place
                }
            }
            paintLayer.strokeColor = nil
            paintLayer.fillColor = paintColor?.cgColor ?? thread.cgColor.copy(alpha: 0.55)
            paintLayer.path = whole
            paintLineLayer.path = nil
            return
        }
        paintLayer.fillColor = nil
        paintLayer.strokeColor = paintColor?.cgColor ?? thread.cgColor.copy(alpha: 0.55)
        paintLayer.lineWidth = max(paintWidth * scale, 1.5)
        paintLayer.path = line
        paintLineLayer.path = painted.count > 1 ? line : nil
    }

    private func paint(_ touch: UITouch) {
        let at = onCloth(touch.preciseLocation(in: self))
        if let last = painted.last, hypot(at.x - last.x, at.y - last.y) * scale < 0.75 {
            return
        }
        painted.append(at)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // (While the player sews the design, the pen does nothing to it.)
        guard played == nil else { return }
        guard drawing == nil, let touch = touches.first(where: isPen) else { return }
        drawing = touch
        if paints {
            painted = []
            paint(touch)
            without { showPaint() }
        } else if types {
            typing = touch.preciseLocation(in: self)
        } else if cuts {
            aimCut(at: touch.preciseLocation(in: self))
        } else if aims {
            beginAiming(at: touch.preciseLocation(in: self))
        } else if places {
            beginPlacing(at: touch.preciseLocation(in: self))
        } else if draws {
            samples = []
            take(touch)
        } else {
            let inView = touch.preciseLocation(in: self)
            let at = onCloth(inView)
            settling = nil
            carried = nil
            // With the points of what's picked showing: one of them, or a
            // stretch between two, is what's taken hold of.
            if !nodePoints.isEmpty, takeNode(at: inView) {
                return
            }
            // The arrow: a handle of the frame resizes, stretches or turns
            // what's picked. Right on a handle, it's the handle that's meant;
            // near one, an object under the arrow comes first.
            if nodePoints.isEmpty, takeHandle(at: inView, onCloth: at, within: Self.handleCore) {
                return
            }
            if let hit = object(at: at) {
                // What's under it comes along if it moves: with the rest of
                // what's picked, if it's one of them; otherwise it alone is
                // picked.
                if selection.contains(hit.id) {
                    carried = (ids: Set(picked.filter { !$0.locked }.map(\.id)), from: at, by: .zero)
                } else {
                    carried = (ids: [hit.id], from: at, by: .zero)
                    onSelect?([hit.id])
                }
            } else if nodePoints.isEmpty, takeHandle(at: inView, onCloth: at, within: Self.handleReach) {
                return
            } else {
                // On the cloth beside them all, nothing is picked, and a box
                // drawn from here picks what it takes in.
                band = (from: at, to: at)
                onSelect?([])
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = drawing, touches.contains(touch) else { return }
        guard !paints else {
            for reading in event?.coalescedTouches(for: touch) ?? [touch] {
                paint(reading)
            }
            without { showPaint() }
            return
        }
        // (A tap is all the type tool takes.)
        guard !types else { return }
        guard !cuts else {
            aimCut(at: touch.preciseLocation(in: self))
            return
        }
        guard !aims else {
            moveAiming(to: touch.preciseLocation(in: self))
            return
        }
        guard !places else {
            movePlacing(to: touch.preciseLocation(in: self))
            return
        }
        guard draws else {
            guard nodeDrag == nil else {
                moveNode(to: touch.preciseLocation(in: self))
                return
            }
            let at = onCloth(touch.preciseLocation(in: self))
            guard reshaping == nil else {
                reshape(to: at)
                return
            }
            if band != nil {
                band?.to = at
                showBand()
                return
            }
            guard var carrying = carried else { return }
            carrying.by = CGVector(dx: at.x - carrying.from.x, dy: at.y - carrying.from.y)
            carried = carrying
            without {
                for id in carrying.ids {
                    layers[id]?.show(under: placement(of: id), scale: scale)
                }
                showSelection()
            }
            return
        }
        // Every reading the pen took since the last frame, not only the latest.
        for reading in event?.coalescedTouches(for: touch) ?? [touch] {
            take(reading)
        }
        restitch()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = drawing, touches.contains(touch) else { return }
        guard !paints else {
            drawing = nil
            paint(touch)
            let line = painted
            painted = []
            without { showPaint() }
            onPaint?(line, scale)
            return
        }
        guard !types else {
            drawing = nil
            let up = touch.preciseLocation(in: self)
            if let down = typing, hypot(up.x - down.x, up.y - down.y) <= Self.tapSlack {
                let at = onCloth(down)
                onTypeTap?(at, object(at: at)?.id)
            }
            typing = nil
            return
        }
        guard !cuts else {
            // Cut where it was let go.
            drawing = nil
            aimCut(at: touch.preciseLocation(in: self))
            let place = cutting
            cutting = nil
            without { showCut() }
            if let place {
                onCut?(place)
            }
            return
        }
        guard !aims else {
            drawing = nil
            moveAiming(to: touch.preciseLocation(in: self))
            endAiming(keeping: true)
            return
        }
        guard !places else {
            drawing = nil
            movePlacing(to: touch.preciseLocation(in: self))
            endPlacing()
            return
        }
        guard draws else {
            drawing = nil
            guard nodeDrag == nil else {
                moveNode(to: touch.preciseLocation(in: self))
                endNode(taps: touch.tapCount)
                return
            }
            guard reshaping == nil else {
                reshape(to: onCloth(touch.preciseLocation(in: self)))
                endReshaping(keeping: true)
                return
            }
            if let drawn = band {
                band = nil
                showBand()
                // Smaller than this, it was a tap on the cloth.
                let box = Self.rect(drawn.from, onCloth(touch.preciseLocation(in: self)))
                if max(box.width, box.height) * scale >= Self.leastBand {
                    onSelect?(objects(in: box))
                }
                return
            }
            // A tap picks; only a real move moves.
            if let dropped = carried, !dropped.ids.isEmpty, hypot(dropped.by.dx, dropped.by.dy) > 0.2 {
                settling = (ids: dropped.ids, by: dropped.by)
                carried = nil
                onMove?(dropped.ids, dropped.by)
            } else {
                carried = nil
                show()
            }
            return
        }
        take(touch)
        restitch()
        endStroke(keeping: true)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = drawing, touches.contains(touch) else { return }
        // A second finger came down to move the cloth, or the system took over.
        guard !paints else {
            // What was painted so far isn't kept.
            drawing = nil
            painted = []
            without { showPaint() }
            return
        }
        guard !types else {
            drawing = nil
            typing = nil
            return
        }
        guard !cuts else {
            drawing = nil
            cutting = nil
            without { showCut() }
            return
        }
        guard !aims else {
            // What the drag did so far stays done, as one change.
            drawing = nil
            endAiming(keeping: false)
            return
        }
        guard !places else {
            // The point it was placing isn't placed.
            drawing = nil
            placing = nil
            without { showPath() }
            return
        }
        guard draws else {
            drawing = nil
            carried = nil
            band = nil
            // (What a point's drag did so far stays done, as one change.)
            endNode()
            endReshaping(keeping: false)
            show()
            return
        }
        endStroke(keeping: false)
    }

    // MARK: Moving the cloth

    @objc private func panned() {
        guard pan.state == .began || pan.state == .changed else { return }
        let moved = pan.translation(in: self)
        pan.setTranslation(.zero, in: self)
        origin.x += moved.x
        origin.y += moved.y
        show()
    }

    @objc private func pinched() {
        guard pinch.state == .began || pinch.state == .changed else { return }
        let about = pinch.location(in: self)
        let to = min(max(scale * pinch.scale, Zoom.range.lowerBound), Zoom.range.upperBound)
        let by = to / scale
        pinch.scale = 1
        // What's under the fingers stays under them.
        origin.x = about.x + (origin.x - about.x) * by
        origin.y = about.y + (origin.y - about.y) * by
        scale = to
        show()
    }

    @objc private func tappedUndo() {
        onUndo?()
    }

    @objc private func tappedRedo() {
        onRedo?()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        // Two fingers move and zoom at once.
        (gestureRecognizer === pan && other === pinch) || (gestureRecognizer === pinch && other === pan)
    }
}
