import SwiftUI
import BroidyCore

/// The cloth, in SwiftUI.
struct CanvasView: UIViewRepresentable {
    var objects: [StitchObject]
    /// The pictures laid on the cloth to draw over, under everything sewn.
    var references: [ReferenceImage] = []
    var settings: StitchSettings
    var thread: ThreadColor
    var fingerDraws: Bool
    /// The pen draws (off: it's the arrow, and picks and moves objects).
    var draws: Bool
    /// What it draws is a straight line, from where it went down to where
    /// it is (the line tool).
    var straight = false
    /// The pen places a path point by point (the pen tool, or, with
    /// `curves`, the curvature tool), and the path it's in the middle of.
    var places: Bool
    var curves: Bool
    /// The satin column tool is in hand, and the column it's placing: its
    /// points, and the curves through its two edges.
    var columns: Bool
    var ladder: [CurvePoint]
    var ladderEdges: (a: [PathPoint], b: [PathPoint])
    /// The pen paints, with a brush as wide as `paintWidth`, mm.
    var paints: Bool
    var paintWidth: Double
    var path: [PathPoint]
    /// The object the pen tool has in hand while it's placing no path.
    var penObject: PenObject?
    var selection: Set<StitchObject.ID>
    var hoop: CGSize
    var cloth: Cloth
    /// The cloth's weave; none, a cloth of its color and nothing more.
    var weave: Weave?
    /// How far apart the grid on the cloth is ruled, mm; none, with nothing.
    var grid: Double?
    /// Rulers along the hoop, numbered in `unit`.
    var rulers: Bool
    var unit: LengthUnit
    /// Shows the whole hoop again each time this changes: in the middle of
    /// the screen, or (`fitsBetween`) in what's left of it `covered` in from
    /// its edges, where bars and panels are over it.
    var fitRequests: Int
    var fitsBetween: Bool
    var covered: UIEdgeInsets
    /// Shows the cloth at `zoomTarget`, points a mm, each time this changes.
    var zoomRequests: Int
    var zoomTarget: CGFloat
    /// The cloth is shown at another size, points a mm.
    var onScale: (CGFloat) -> Void
    var onStroke: ([PenSample], Stitching) -> Void
    var onUndo: () -> Void
    var onRedo: () -> Void
    var onSelect: (Set<StitchObject.ID>) -> Void
    var onMove: (Set<StitchObject.ID>, CGVector) -> Void
    /// Objects were resized, stretched or turned: each place on the cloth
    /// (mm) went where this takes it.
    var onReshape: (Set<StitchObject.ID>, CGAffineTransform) -> Void
    var onPathPoint: (PathPoint) -> Void
    /// The path was ended: closed into a shape (true), or as a line.
    var onPathEnd: (Bool) -> Void
    /// The object in hand is gone on with from an end, gets a point more,
    /// or loses one (see `StitchCanvasView`).
    var onPathResume: (Bool) -> Void
    var onPathInsert: (Int, CGFloat) -> Void
    var onPathDelete: (Int) -> Void
    /// The curvature tool placed a point, turned one, moved one, or added
    /// one to the object in hand (see `StitchCanvasView`).
    var onCurvePoint: (CGPoint) -> Void
    var onCurveTurn: (Int) -> Void
    var onCurveMove: (Int, CGPoint) -> Void
    var onCurveInsert: (Int, CGFloat) -> Void
    /// A line was painted (mm), with the cloth shown so many points a mm.
    var onPaint: ([CGPoint], CGFloat) -> Void
    /// The fill angle tool is in hand, and the line across the fill it
    /// has: see `StitchCanvasView`.
    var aims = false
    var aimLine: [PathPoint] = []
    var onAim: (Double) -> Void = { _ in }
    var onAimPoint: (Int, CGPoint) -> Void = { _, _ in }
    var onAimEnd: () -> Void = {}
    var onAimTap: (CGPoint, CGFloat) -> Void = { _, _ in }
    /// How what's on the cloth is shown.
    var view = ClothView.thread
    /// Thread has a dot at each needle point; and it's drawn as yarn,
    /// or as a line.
    var needlePoints = false
    var realistic = false
    /// How many stitches of it show, while the player sews it: all, with
    /// none said.
    var played: Int?
    /// And the jumps it shows as it gets past them; or, with the player
    /// shut, all of them (see `StitchCanvasView`).
    var jumps: [PlayerEvent] = []
    /// The ways sewn from one object to the next.
    var links: [StitchLink] = []
    /// The object the arrow reshapes by its points (nodes), and what it
    /// did to one of them or to a stretch (see `StitchCanvasView`).
    var nodeObject: PenObject?
    var onNodeMove: (Int, CGPoint) -> Void = { _, _ in }
    var onNodeBend: (Int, CGFloat, CGVector) -> Void = { _, _, _ in }
    var onNodeHandle: (Int, Bool, CGPoint) -> Void = { _, _, _ in }
    var onNodeDelete: (Int) -> Void = { _ in }
    var onNodePick: (Int?) -> Void = { _ in }
    var onNodeInsert: (Int, CGFloat) -> Void = { _, _ in }
    var onNodeEnd: () -> Void = {}
    /// The paint under the pen is the eraser's: a shade of grey, not thread.
    var erases = false
    /// And it's a square that it rubs out, not a disc.
    var erasesSquare = false
    /// The type tool is in hand, and where it tapped (see
    /// `StitchCanvasView`).
    var types = false
    var onTypeTap: (CGPoint, StitchObject.ID?) -> Void = { _, _ in }
    /// The pen cuts (the scissors): where it would, and that it did.
    var cuts = false
    var onCutAim: (CGPoint, CGFloat) -> CutPlace? = { _, _ in nil }
    var onCut: (CutPlace) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(fitRequests: fitRequests, zoomRequests: zoomRequests)
    }

    func makeUIView(context: Context) -> StitchCanvasView {
        StitchCanvasView()
    }

    func updateUIView(_ canvas: StitchCanvasView, context: Context) {
        canvas.settings = settings
        canvas.thread = thread
        canvas.fingerDraws = fingerDraws
        canvas.hoop = hoop
        canvas.cloth = cloth
        canvas.weave = weave
        canvas.grid = grid.map { CGFloat($0) }
        canvas.unit = unit
        canvas.covered = covered
        canvas.rulers = rulers
        canvas.onStroke = onStroke
        canvas.onUndo = onUndo
        canvas.onRedo = onRedo
        canvas.onSelect = onSelect
        canvas.onMove = onMove
        canvas.onReshape = onReshape
        canvas.onPathPoint = onPathPoint
        canvas.onPathEnd = onPathEnd
        canvas.onScale = onScale
        canvas.draws = draws
        canvas.straight = straight
        canvas.places = places
        canvas.resting = penObject?.points ?? []
        canvas.restingCloses = penObject?.closed ?? false
        canvas.path = path
        canvas.onPathResume = onPathResume
        canvas.onPathInsert = onPathInsert
        canvas.onPathDelete = onPathDelete
        canvas.onCurvePoint = onCurvePoint
        canvas.onCurveTurn = onCurveTurn
        canvas.onCurveMove = onCurveMove
        canvas.onCurveInsert = onCurveInsert
        canvas.curves = curves
        canvas.ladderEdges = ladderEdges
        canvas.ladder = ladder
        canvas.columns = columns
        canvas.onPaint = onPaint
        canvas.paintWidth = CGFloat(paintWidth)
        canvas.paintSquare = erases && erasesSquare
        canvas.paintColor = erases ? UIColor(red: 70 / 255, green: 70 / 255, blue: 70 / 255, alpha: 0.43) : nil
        canvas.paints = paints
        canvas.onAim = onAim
        canvas.onAimPoint = onAimPoint
        canvas.onAimEnd = onAimEnd
        canvas.onAimTap = onAimTap
        canvas.aimLine = aims ? aimLine : []
        canvas.aims = aims
        canvas.onTypeTap = onTypeTap
        canvas.types = types
        canvas.onCutAim = onCutAim
        canvas.onCut = onCut
        canvas.cuts = cuts
        canvas.view = view
        canvas.needlePoints = needlePoints
        canvas.realistic = realistic
        canvas.onNodeMove = onNodeMove
        canvas.onNodeBend = onNodeBend
        canvas.onNodeEnd = onNodeEnd
        canvas.onNodeHandle = onNodeHandle
        canvas.onNodeDelete = onNodeDelete
        canvas.onNodePick = onNodePick
        canvas.onNodeInsert = onNodeInsert
        canvas.nodesOf = nodeObject?.id
        canvas.nodesClose = nodeObject?.closed ?? false
        canvas.nodePoints = nodeObject?.points ?? []
        canvas.setObjects(objects)
        canvas.setReferences(references)
        canvas.jumps = jumps.map { ($0.at, $0.from, $0.to) }
        canvas.links = links
        canvas.played = played
        canvas.selection = selection
        if context.coordinator.fitRequests != fitRequests {
            context.coordinator.fitRequests = fitRequests
            canvas.fitHoop(clearOf: fitsBetween ? covered : nil)
        }
        if context.coordinator.zoomRequests != zoomRequests {
            context.coordinator.zoomRequests = zoomRequests
            canvas.zoom(to: zoomTarget)
        }
    }

    final class Coordinator {
        var fitRequests: Int
        var zoomRequests: Int

        init(fitRequests: Int, zoomRequests: Int) {
            self.fitRequests = fitRequests
            self.zoomRequests = zoomRequests
        }
    }
}
