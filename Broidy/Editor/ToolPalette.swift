import SwiftUI
import BroidyCore

/// Down the left edge, each with its name under it: what the pen does (the
/// arrow first, then the kinds of stitch it sews, then the tools that place
/// a path point by point), the shapes ready to add, and the thread.
///
/// The tools that place a path share a place: the pen tool, and the
/// curvature tool. The one last in hand shows there, marked in its corner
/// as having more behind it; held down, it offers them all. The running
/// stitch shares its place the same way, with the line tool, which draws
/// it straight, and the border tool, which sews one round what it taps;
/// the satin, with the satin column tool; and the fill, under
/// it, with the blob brush, which paints one. The eraser shares its with
/// the scissors.
///
/// Over them all, two arrows: to the right, they lay the tools out in two
/// columns, every one of them there, two to a row, none behind another;
/// then, to the left, they put them back in one. Whichever it was is how
/// they are the next time the app is opened.
///
/// Where there isn't the room for them top to bottom (a small tablet on
/// its side), they're as they are with nothing between one and the next.
struct ToolPalette: View {
    @Bindable var model: DesignModel
    let settings: AppSettings
    /// How much room there is for them, top to bottom.
    var room: CGFloat = .infinity
    @State private var choosingThread = false
    @State private var choosingShape = false
    @State private var showingGallery = false
    @State private var addingColor = false
    @State private var choosingPathTool = false
    @State private var choosingRun = false
    @State private var choosingSatin = false
    @State private var choosingFill = false
    @State private var choosingEraser = false

    /// How large a button is, its name included.
    private static let cell = CGSize(width: 56, height: 54)
    /// How far apart the buttons are, down and across.
    private static let gap: CGFloat = 4
    /// How tall the arrows over them are.
    private static let arrows: CGFloat = 24

    /// How tall they all are, `gap` apart and with `clear` over and under
    /// the line: the arrows, the rows of buttons, the line, the thread,
    /// and the panel's own edge round them.
    private func height(gap: CGFloat, clear: CGFloat) -> CGFloat {
        let rows: CGFloat = settings.toolsInTwoColumns ? 7 : 8
        return 8 + Self.arrows + rows * Self.cell.height + (1 + 2 * clear) + Self.cell.height + (rows + 2) * gap
    }

    /// There isn't the room for them as they usually are.
    private var tight: Bool {
        height(gap: Self.gap, clear: 4) > room
    }

    /// How wide the tools are: a button, or two side by side.
    private var wide: CGFloat {
        settings.toolsInTwoColumns ? 2 * Self.cell.width + Self.gap : Self.cell.width
    }

    var body: some View {
        VStack(spacing: tight ? 0 : Self.gap) {
            columnsButton
            if settings.toolsInTwoColumns {
                // Every tool, two to a row, in the order of their places:
                // none behind another, and so none to hold down.
                SwiftUI.Grid(horizontalSpacing: Self.gap, verticalSpacing: tight ? 0 : Self.gap) {
                    GridRow {
                        select
                        running(more: false)
                    }
                    GridRow {
                        line(more: false)
                        border(more: false)
                    }
                    GridRow {
                        satin(more: false)
                        column(more: false)
                    }
                    GridRow {
                        fill(more: false)
                        blob(more: false)
                    }
                    GridRow {
                        pen(more: false)
                        curvature(more: false)
                    }
                    GridRow {
                        eraser(more: false)
                        scissors(more: false)
                    }
                    GridRow {
                        shapes
                        type
                    }
                }
            } else {
                select
                place(.runs, choosing: $choosingRun) {
                    if model.runTool == .line {
                        line(more: true)
                    } else if model.runTool == .border {
                        border(more: true)
                    } else {
                        running(more: true)
                    }
                }
                place(.satins, choosing: $choosingSatin) {
                    if model.satinTool == .column {
                        column(more: true)
                    } else {
                        satin(more: true)
                    }
                }
                place(.fills, choosing: $choosingFill) {
                    if model.fillTool == .blob {
                        blob(more: true)
                    } else {
                        fill(more: true)
                    }
                }
                place(.paths, choosing: $choosingPathTool) {
                    if model.pathTool == .curvature {
                        curvature(more: true)
                    } else {
                        pen(more: true)
                    }
                }
                place(.erasers, choosing: $choosingEraser) {
                    if model.eraseTool == .scissors {
                        scissors(more: true)
                    } else {
                        eraser(more: true)
                    }
                }
                shapes
                type
            }

            // (As far across as the tools are, but for their margins.)
            Divider()
                .frame(width: wide - 28)
                .padding(.vertical, tight ? 1 : 4)

            Button {
                choosingThread = true
            } label: {
                Self.named("Color") {
                    Circle()
                        .fill(model.pickedThread.color)
                        .overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: 1))
                }
                .foregroundStyle(Color.plainIcon)
            }
            .accessibilityLabel("Thread color")
            .accessibilityValue(model.pickedThread.title)
            .help("Thread color")
            .popover(isPresented: $choosingThread, arrowEdge: .leading) {
                // (The thread of what's picked, which is sewn in the one
                // chosen; with nothing picked, the next stroke's.)
                ThreadPicker(
                    thread: Binding(get: { model.pickedThread }, set: { model.setPickedThread($0) }), settings: settings
                ) { addingColor = true }
            }
        }
        .floatingPanel(cornerRadius: 22)
        .sheet(isPresented: $showingGallery) {
            ShapeGallery(settings: settings) { add($0) }
        }
        .sheet(isPresented: $addingColor) {
            // A color of the person's own: kept, and the one to sew with.
            NewColorSheet { color in
                settings.add(color)
                settings.used(color)
                model.setPickedThread(color)
            }
        }
    }

    /// The arrows over the tools: to the right, they lay them out in two
    /// columns; then, to the left, they put them back in one.
    private var columnsButton: some View {
        let inTwo = settings.toolsInTwoColumns
        let title: LocalizedStringKey = inTwo ? "Show the tools in one column" : "Show the tools in two columns"
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                settings.toolsInTwoColumns.toggle()
            }
        } label: {
            Image(systemName: inTwo ? "chevron.left.2" : "chevron.right.2")
                .font(.system(size: 11, weight: .bold))
                .frame(width: wide, height: Self.arrows)
                .contentShape(Rectangle())
                .foregroundStyle(Color.plainIcon)
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier("tools-columns")
        .help(title)
    }

    /// A place tools share, in one column: it shows the one last in hand,
    /// and held down, offers them all.
    private func place<Shown: View>(
        _ group: ToolPicker.Group, choosing: Binding<Bool>, @ViewBuilder shown: () -> Shown
    ) -> some View {
        Group(content: shown)
            .accessibilityHint("Hold for more tools")
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.4).onEnded { _ in choosing.wrappedValue = true })
            .popover(isPresented: choosing, arrowEdge: .leading) {
                ToolPicker(model: model, group: group)
            }
    }

    private var select: some View {
        tool(.select, "Select", name: "Select") {
            Image(systemName: "cursorarrow")
                .font(.system(size: 19, weight: .semibold))
        }
    }

    private func running(more: Bool) -> some View {
        tool(.running, "Running stitch", name: "Run", more: more) {
            RunningIcon().stroke(style: Self.line)
        }
    }

    private func line(more: Bool) -> some View {
        tool(.line, "Line", name: "Line", more: more) {
            LineIcon().stroke(style: Self.line)
        }
    }

    private func border(more: Bool) -> some View {
        tool(.border, "Border", name: "Border", more: more) {
            BorderIcon().stroke(style: Self.line)
        }
    }

    private func satin(more: Bool) -> some View {
        tool(.satin, "Satin stitch", name: "Satin", more: more) {
            SatinIcon().stroke(style: Self.line)
        }
    }

    private func column(more: Bool) -> some View {
        tool(.column, "Satin Column", name: "Column", more: more) {
            ColumnIcon().stroke(style: Self.line)
        }
    }

    private func fill(more: Bool) -> some View {
        // (Its name of its own: a button has room for few letters, and
        // in Portuguese the stitch's has many.)
        tool(.fill, "Fill stitch", name: LocalizedStringResource("Fill tool", defaultValue: "Fill"), more: more) {
            FillIcon().stroke(style: Self.line)
        }
    }

    private func blob(more: Bool) -> some View {
        tool(.blob, "Blob Brush", name: "Blob", more: more) {
            Image(systemName: "paintbrush")
                .font(.system(size: 19, weight: .medium))
        }
    }

    private func pen(more: Bool) -> some View {
        tool(.pen, "Pen", name: "Pen", more: more) {
            PenIcon().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }

    private func curvature(more: Bool) -> some View {
        tool(.curvature, "Curvature", name: "Curvature", more: more) {
            CurvatureIcon().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }

    private func eraser(more: Bool) -> some View {
        tool(.eraser, "Eraser", name: "Eraser", more: more) {
            Image(systemName: "eraser")
                .font(.system(size: 19, weight: .medium))
        }
    }

    private func scissors(more: Bool) -> some View {
        tool(.scissors, "Scissors", name: "Scissors", more: more) {
            Image(systemName: "scissors")
                .font(.system(size: 19, weight: .medium))
        }
    }

    /// Not something the pen does: a shape is added as it's chosen.
    private var shapes: some View {
        Button {
            choosingShape = true
        } label: {
            Self.named("Shapes") {
                Image(systemName: "square.on.circle")
                    .font(.system(size: 19, weight: .medium))
            }
            .foregroundStyle(Color.plainIcon)
        }
        .accessibilityLabel("Shapes")
        .help("Shapes")
        .popover(isPresented: $choosingShape, arrowEdge: .leading) {
            ShapePicker(
                recent: settings.recentShapes.compactMap {
                    ShapeCatalog.item($0, own: settings.ownShapes, downloaded: settings.downloadedShapes)
                }
            ) { add($0) } onGallery: { showingGallery = true }
        }
    }

    private var type: some View {
        tool(.type, "Type", name: "Type") {
            Image(systemName: "textformat")
                .font(.system(size: 19, weight: .medium))
        }
    }

    /// Adds a ready shape to the design, and has it among the ones added
    /// lately the next time.
    private func add(_ shape: ShapeItem) {
        model.addShape(shape.outline)
        settings.used(shape.id)
    }

    private static let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)

    /// A picture with its name under it, the size of a button.
    private static func named<Icon: View>(_ name: LocalizedStringResource, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 3) {
            icon()
                .frame(width: 24, height: 24)
            Text(name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 2)
        .frame(width: cell.width, height: cell.height)
        .contentShape(Rectangle())
    }

    private func tool<Icon: View>(
        _ tool: Tool,
        _ title: LocalizedStringKey,
        name: LocalizedStringResource,
        more: Bool = false,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        let chosen = model.tool == tool
        return Button {
            model.tool = tool
        } label: {
            Self.named(name, icon: icon)
                .overlay(alignment: .bottomTrailing) {
                    // More tools behind this one: a corner turned up.
                    if more {
                        MoreMark()
                            .frame(width: 7, height: 7)
                            .padding(5)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(chosen ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.plainIcon))
                .background(
                    chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .help(title)
    }
}

/// The tools that share a place, to choose from: each takes the place the
/// one held down had among the tools, and is taken up.
private struct ToolPicker: View {
    /// The tools that share a place: the running stitch's, the satin's,
    /// the fill's, the one of those that place a path, or the eraser's.
    enum Group {
        case runs, satins, fills, paths, erasers
    }

    let model: DesignModel
    let group: Group
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch group {
            case .runs:
                row(.running, "Run", identifier: "tool-running") {
                    RunningIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                row(.line, "Line", identifier: "tool-line") {
                    LineIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                row(.border, "Border", identifier: "tool-border") {
                    BorderIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            case .satins:
                row(.satin, "Satin", identifier: "tool-satin") {
                    SatinIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                row(.column, "Satin Column", identifier: "tool-column") {
                    ColumnIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            case .fills:
                row(.fill, "Fill", identifier: "tool-fill") {
                    FillIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                row(.blob, "Blob Brush", identifier: "tool-blob") {
                    Image(systemName: "paintbrush")
                        .font(.system(size: 18, weight: .medium))
                }
            case .paths:
                row(.pen, "Pen", identifier: "tool-pen") {
                    PenIcon().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
                row(.curvature, "Curvature", identifier: "tool-curvature") {
                    CurvatureIcon().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            case .erasers:
                row(.eraser, "Eraser", identifier: "tool-eraser") {
                    Image(systemName: "eraser")
                        .font(.system(size: 18, weight: .medium))
                }
                row(.scissors, "Scissors", identifier: "tool-scissors") {
                    Image(systemName: "scissors")
                        .font(.system(size: 18, weight: .medium))
                }
            }
        }
        .padding(8)
        .frame(width: 230)
        .presentationCompactAdaptation(.popover)
    }

    private func row<Icon: View>(
        _ tool: Tool, _ title: LocalizedStringKey, identifier: String, @ViewBuilder icon: () -> Icon
    ) -> some View {
        // The one that has the place now.
        let inPlace = switch group {
        case .runs: model.runTool
        case .satins: model.satinTool
        case .fills: model.fillTool
        case .paths: model.pathTool
        case .erasers: model.eraseTool
        }
        return Button {
            model.tool = tool
            dismiss()
        } label: {
            HStack(spacing: 12) {
                icon()
                    .frame(width: 24, height: 24)
                Text(title)
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.semibold))
                    .opacity(inPlace == tool ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            .contentShape(Rectangle())
            // (The one in place is the one in the accent color.)
            .foregroundStyle(inPlace == tool ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.plainIcon))
        }
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(inPlace == tool ? .isSelected : [])
    }
}

/// The corner of a tool turned up: there are more tools behind it.
private nonisolated struct MoreMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// An area with rows of stitches across it: the fill.
nonisolated struct FillIcon: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        // Its outline, and its rows, slanting.
        var path = Path(roundedRect: CGRect(origin: at(0.10, 0.12), size: CGSize(width: rect.width * 0.80, height: rect.height * 0.76)), cornerRadius: rect.width * 0.18)
        for (from, to) in [((0.10, 0.52), (0.46, 0.12)), ((0.20, 0.88), (0.86, 0.14)), ((0.56, 0.88), (0.90, 0.50))] {
            path.move(to: at(from.0, from.1))
            path.addLine(to: at(to.0, to.1))
        }
        return path
    }
}

/// A ladder: the two edges of a column and the stitches across it, the
/// satin column tool.
nonisolated struct ColumnIcon: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        // Its edges, a little apart at one end and more at the other.
        path.move(to: at(0.08, 0.30))
        path.addQuadCurve(to: at(0.92, 0.14), control: at(0.50, 0.40))
        path.move(to: at(0.08, 0.66))
        path.addQuadCurve(to: at(0.92, 0.86), control: at(0.50, 0.62))
        // And its rungs.
        for (top, bottom) in [((0.08, 0.30), (0.08, 0.66)), ((0.36, 0.33), (0.36, 0.64)), ((0.64, 0.28), (0.64, 0.70)), ((0.92, 0.14), (0.92, 0.86))] {
            path.move(to: at(top.0, top.1))
            path.addLine(to: at(bottom.0, bottom.1))
        }
        return path
    }
}

/// A curve through three points: the curvature tool.
nonisolated struct CurvatureIcon: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        // The curve, from point to point over the top.
        path.move(to: at(0.14, 0.80))
        path.addCurve(to: at(0.50, 0.24), control1: at(0.14, 0.50), control2: at(0.28, 0.24))
        path.addCurve(to: at(0.86, 0.80), control1: at(0.72, 0.24), control2: at(0.86, 0.50))
        // Its three points.
        let radius = rect.width * 0.09
        for point in [at(0.14, 0.80), at(0.50, 0.24), at(0.86, 0.80)] {
            path.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
        }
        return path
    }
}

/// A pen's nib, its point up and to the left: the pen tool, as drawing
/// programs show it.
nonisolated struct PenIcon: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        // The nib.
        path.addLines([at(0.08, 0.08), at(0.56, 0.22), at(0.74, 0.52), at(0.52, 0.74), at(0.22, 0.56)])
        path.closeSubpath()
        // The collar it's held by.
        path.addLines([at(0.80, 0.58), at(0.94, 0.72), at(0.72, 0.94), at(0.58, 0.80)])
        path.closeSubpath()
        // The slit down it, to the hole.
        path.move(to: at(0.08, 0.08))
        path.addLine(to: at(0.38, 0.38))
        let (hole, radius) = (at(0.44, 0.44), rect.width * 0.07)
        path.addEllipse(in: CGRect(x: hole.x - radius, y: hole.y - radius, width: 2 * radius, height: 2 * radius))
        return path
    }
}

/// A straight line of stitches, from one corner to the other.
nonisolated struct LineIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let (from, to) = (
            CGPoint(x: rect.minX + rect.width * 0.08, y: rect.maxY - rect.height * 0.14),
            CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY + rect.height * 0.14)
        )
        let stitches = 4
        for i in 0..<stitches {
            // Each stitch a dash, with a gap before the next.
            let (a, b) = (CGFloat(i) / CGFloat(stitches), (CGFloat(i) + 0.62) / CGFloat(stitches))
            path.move(to: CGPoint(x: from.x + (to.x - from.x) * a, y: from.y + (to.y - from.y) * a))
            path.addLine(to: CGPoint(x: from.x + (to.x - from.x) * b, y: from.y + (to.y - from.y) * b))
        }
        return path
    }
}

/// A line of stitches round a shape: the border.
nonisolated struct BorderIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Round a box with its corners rounded, a stitch at a time: three
        // to a side, and one round each corner.
        let box = rect.insetBy(dx: rect.width * 0.10, dy: rect.height * 0.10)
        let round = min(box.width, box.height) * 0.26
        let outline = Path(roundedRect: box, cornerRadius: round, style: .continuous)
        let stitches = 12
        for i in 0..<stitches {
            // Each stitch a dash, with a gap before the next.
            let (from, to) = ((CGFloat(i) + 0.19) / CGFloat(stitches), (CGFloat(i) + 0.81) / CGFloat(stitches))
            path.addPath(outline.trimmedPath(from: from, to: to))
        }
        return path
    }
}

/// A line of stitches along a curve.
nonisolated struct RunningIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let stitches = 4
        for i in 0..<stitches {
            // Each stitch a dash, with a gap before the next.
            let (from, to) = (CGFloat(i) / CGFloat(stitches), (CGFloat(i) + 0.62) / CGFloat(stitches))
            path.move(to: point(from, in: rect))
            path.addLine(to: point(to, in: rect))
        }
        return path
    }

    private func point(_ t: CGFloat, in rect: CGRect) -> CGPoint {
        CGPoint(
            x: rect.minX + rect.width * (0.04 + 0.92 * t),
            y: rect.midY - rect.height * 0.3 * sin(t * 2 * .pi)
        )
    }
}

/// Stitches side to side across a column.
nonisolated struct SatinIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let turns = 6
        for i in 0...turns {
            let x = rect.minX + rect.width * (0.06 + 0.88 * CGFloat(i) / CGFloat(turns))
            let y = i.isMultiple(of: 2) ? rect.minY + rect.height * 0.14 : rect.maxY - rect.height * 0.14
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}
