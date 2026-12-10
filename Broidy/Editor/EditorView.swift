import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import BroidyCore

/// A design being drawn: the cloth, with the tools floating over it.
struct EditorView: View {
    let model: DesignModel
    let settings: AppSettings
    /// Back to the start screen.
    let onClose: () -> Void
    @State private var confirmingClear = false
    @State private var showingLayers = false
    @State private var showingStitches = false
    @State private var showingLettering = false
    /// The zoom bar is out of its button, in the corner; and the bar of
    /// how the cloth is looked at, out of the one over it.
    @State private var zoomOpen = false
    @State private var lookOpen = false
    @State private var showingDetails = false
    @State private var showingExport = false
    @State private var showingSequence = false
    @State private var showingSettings = false
    /// Adding to the design from elsewhere (the layers panel's button): a
    /// photo being chosen in the library, a file among the tablet's
    /// folders, the picture chosen being set as a photo, and what
    /// couldn't be added.
    @State private var choosingPhoto = false
    @State private var chosenPhoto: PhotosPickerItem?
    @State private var choosingFile = false
    @State private var settingPhoto: PhotoSource?
    @State private var couldNotAdd = false
    /// The picture being chosen (in the library, or among the folders) is
    /// one to draw over: laid on the cloth as it is, not sewn.
    @State private var addingReference = false
    /// The player's button has put away everything round the cloth: the
    /// bars at the top, the tools, the panels down the side and the bars
    /// in the corner. Until it's tapped again, or the player is closed.
    @State private var panelsHidden = false
    /// How wide the editor is, and how large what floats over it: the bar
    /// at the bottom, the zoom bar in the corner, the bar at the top and
    /// the tools down the left side.
    @State private var size = CGSize.zero
    @State private var bottomBarSize = CGSize.zero
    @State private var zoomBarSize = CGSize.zero
    @State private var lookBarSize = CGSize.zero
    @State private var topBarHeight: CGFloat = 0
    @State private var topLeftWidth: CGFloat = 0
    @State private var topRightWidth: CGFloat = 0
    @State private var viewBarSize = CGSize.zero
    @State private var paletteSize = CGSize.zero

    /// How far the edge of the screen is from what floats over the cloth.
    private static let margin: CGFloat = 16
    /// How far apart a panel and a bar are kept.
    private static let gap: CGFloat = 12
    /// How far under the bars at the top the one in the middle is, when
    /// it's under them.
    private static let viewBarDrop: CGFloat = 8
    /// How wide each of its buttons is: as narrow as the longest of
    /// their names lets them be, in the language the app's in (with room
    /// either side of it), for the bar to fit between the bars at the top
    /// with the tablet on its side.
    private static let viewButton: CGFloat = {
        let font = UIFont.systemFont(ofSize: 10, weight: .medium)
        let names: [String.LocalizationValue] = ["Shapes", "Thread", "Stitch Lines", "Player"]
        let longest = names.map { (String(localized: $0) as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        // (A button keeps 8 points clear of its name either side.)
        return max(76, (longest + 18).rounded(.up))
    }()
    /// The least the bar on the left is given, for the sake of the one in
    /// the middle: less than this, and it's the one in the middle that
    /// gives way, and goes under them.
    private static let leastTopLeft: CGFloat = 330

    /// Everything round the cloth is put away: only the cloth and the
    /// player show. (What was open is open still, and is there again as
    /// it was once this is over.)
    private var cleared: Bool {
        panelsHidden && model.player != nil
    }

    /// A panel is open down the right side, and isn't put away.
    private var sidePanels: Bool {
        !cleared && (showingLayers || showingSequence || showingStitches || showingLettering)
    }

    /// There's a bar at the bottom: not for the arrow with nothing picked,
    /// nor for the pen tool before it has begun a path.
    private var hasBottomBar: Bool {
        // (The player's, while it's open, whatever the tool.)
        guard model.player == nil else { return true }
        return switch model.tool {
        case .select: !model.selection.isEmpty
        case .pen, .curvature: !model.path.isEmpty
        case .column: !model.column.isEmpty
        case .running, .line, .satin, .fill, .blob, .angle, .eraser, .scissors, .border: true
        case .type: false
        }
    }

    /// Where what's along the bottom goes: how far aside the bar in the
    /// middle moves, whether the zoom bar in the corner goes up above it,
    /// and whether the panels down the right side end above it too.
    private struct BottomLayout: Equatable {
        var barShift: CGFloat = 0
        var zoomRaised = false
        var panelsEndAbove = false
    }

    /// The bar is in the middle while it's clear there of the zoom bar in
    /// the corner on its left and of the panels on its right, which then
    /// go right down to the bottom of the screen; otherwise it moves aside,
    /// just enough. With no room for it between them, the zoom bar goes up
    /// above it, to leave it the corner; and with none even then, it's the
    /// panels that end above it.
    private var bottom: BottomLayout {
        let bar = hasBottomBar ? bottomBarSize.width : 0
        guard bar > 0 else { return BottomLayout() }
        let panels = sidePanels
        let middle = (size.width - bar) / 2
        // (The bar over the zoom bar is in its way too, where it comes
        // down as far as it goes up.)
        let inCorner = zoomBarSize.height + Self.gap < bottomBarSize.height ? max(zoomBarSize.width, lookBarSize.width) : zoomBarSize.width
        let pastZoom = Self.margin + inCorner + Self.gap
        let edge = size.width - Self.margin
        let beforePanels = panels ? edge - SidePanel.width - Self.gap : edge
        let ways: [(from: CGFloat, to: CGFloat, layout: BottomLayout)] = [
            (pastZoom, beforePanels, BottomLayout()),
            (Self.margin, beforePanels, BottomLayout(zoomRaised: true)),
            (pastZoom, edge, BottomLayout(panelsEndAbove: panels)),
        ]
        for way in ways where way.to - way.from >= bar {
            var layout = way.layout
            layout.barShift = min(max(middle, way.from), way.to - bar) - middle
            return layout
        }
        return BottomLayout(zoomRaised: true, panelsEndAbove: panels)
    }

    /// How far down the screen the bars in the corner begin: the zoom
    /// bar, and the bar over it.
    private var cornerTop: CGFloat {
        size.height - Self.margin - zoomBarSize.height - Self.gap - lookBarSize.height
            - (bottom.zoomRaised ? bottomBarSize.height + Self.gap : 0)
    }

    /// How much room the tools have, top to bottom: from under the bar at
    /// the top to over the bars in the corner, clear of both. (No
    /// telling, before the editor is laid out.)
    private var paletteRoom: CGFloat {
        size.height > 0 ? cornerTop - Self.gap - (Self.margin + topBarHeight + Self.gap) : .infinity
    }

    /// How far up from the middle of the left side the tools go to be
    /// clear of the zoom bar under them, and of the bar over that: no
    /// way, while there's room for them all; and no further up than the
    /// bar at the top lets them.
    private var paletteLift: CGFloat {
        let over = (size.height + paletteSize.height) / 2 + Self.gap - cornerTop
        let room = (size.height - paletteSize.height) / 2 - (Self.margin + topBarHeight + Self.gap)
        return max(0, min(over, room))
    }

    /// How far up the bars in the corner go while they're out, with the
    /// gap under them: the zoom bar, and over it the one for how the
    /// cloth is looked at. Nothing, with both shut.
    private var cornerBars: CGFloat {
        lookOpen
            ? Self.gap + zoomBarSize.height + Self.gap + lookBarSize.height
            : zoomOpen ? Self.gap + zoomBarSize.height : 0
    }

    /// How far in from each edge the cloth is under what floats over it:
    /// the bar at the top, the tools and the zoom bar on the left, the
    /// panels on the right and the bar at the bottom.
    private var covered: UIEdgeInsets {
        // (With all of it put away, there's only the player's bar.)
        guard !cleared else {
            return UIEdgeInsets(top: 0, left: 0, bottom: Self.margin + bottomBarSize.height, right: 0)
        }
        return UIEdgeInsets(
            top: Self.margin + topBarHeight + (viewBarFits ? 0 : viewBarSize.height + Self.viewBarDrop),
            left: Self.margin + paletteSize.width,
            // (The zoom bar counts while it's out, and with it the bar
            // over it while that's out: shut, each is a button in the
            // corner.)
            bottom: hasBottomBar
                ? Self.margin + bottomBarSize.height + (bottom.zoomRaised ? cornerBars : 0)
                : cornerBars > 0 ? Self.margin + cornerBars - Self.gap : 0,
            right: sidePanels ? Self.margin + SidePanel.width : 0
        )
    }

    var body: some View {
        ZStack {
            CanvasView(
                objects: model.objects,
                references: model.references,
                settings: model.settings,
                thread: model.thread,
                fingerDraws: settings.fingerDraws,
                draws: model.tool != .select,
                straight: model.tool == .line,
                places: model.tool.places || model.tool == .column,
                curves: model.tool == .curvature || model.tool == .column,
                columns: model.tool == .column,
                ladder: model.column,
                ladderEdges: model.columnEdges,
                paints: model.tool.paints || model.tool == .eraser,
                paintWidth: model.tool == .eraser ? model.eraserSizeMm : model.blobSizeMm,
                path: model.path,
                penObject: model.penObject,
                selection: model.selection,
                hoop: model.hoop.size,
                cloth: model.cloth,
                weave: model.weave,
                grid: model.grid.spacing(in: model.unit),
                rulers: settings.showsRulers,
                unit: model.unit,
                fitRequests: model.fitRequests,
                fitsBetween: model.fitsBetween,
                covered: covered,
                zoomRequests: model.zoomRequests,
                zoomTarget: model.zoomTarget,
                onScale: { model.shownScale = $0 },
                onStroke: { samples, sewn in model.add(samples: samples, sewn: sewn) },
                onUndo: { model.undo() },
                onRedo: { model.redo() },
                onSelect: { model.select($0) },
                onMove: { ids, by in model.move(ids, by: by) },
                onReshape: { ids, by in model.reshape(ids, by: by) },
                onPathPoint: { model.addPoint($0) },
                onPathEnd: { model.finishPath(closed: $0) },
                onPathResume: { model.resumePath(fromStart: $0) },
                onPathInsert: { model.insertPoint(after: $0, along: $1) },
                onPathDelete: { model.deletePoint($0) },
                onCurvePoint: { model.addCurvePoint($0) },
                onCurveTurn: { model.turnCurvePoint($0) },
                onCurveMove: { model.moveCurvePoint($0, to: $1) },
                onCurveInsert: { model.insertCurvePoint(after: $0, along: $1) },
                onPaint: { model.paint($0, scale: $1) },
                aims: model.tool == .angle,
                aimLine: model.aimLine?.points ?? [],
                onAim: { model.aim($0) },
                onAimPoint: { model.dragAimPoint($0, to: $1) },
                onAimEnd: { model.endAiming() },
                onAimTap: { model.splitAimLine(at: $0, reach: $1) },
                view: model.view,
                needlePoints: settings.showsNeedlePoints,
                realistic: settings.realisticThread,
                played: model.played,
                jumps: model.shownJumps(always: settings.showsJumps),
                links: model.links,
                nodeObject: model.nodeObject,
                onNodeMove: { model.dragNode($0, to: $1) },
                onNodeBend: { model.bendNodes(after: $0, along: $1, by: $2) },
                onNodeHandle: { model.dragHandle(of: $0, out: $1, to: $2) },
                onNodeDelete: { model.deletePoint($0) },
                onNodePick: { model.pickedNode = $0 },
                onNodeInsert: { model.insertPoint(after: $0, along: $1, smooth: true) },
                onNodeEnd: { model.endNodes() },
                erases: model.tool == .eraser,
                erasesSquare: model.eraserSquare,
                // (The border tool taps as the type tool does: a place,
                // and what's there.)
                types: model.tool == .type || model.tool == .border,
                onTypeTap: { at, id in
                    if model.tool == .border {
                        model.addBorder(to: id)
                    } else {
                        model.typeTapped(at: at, on: id)
                    }
                },
                cuts: model.tool == .scissors,
                onCutAim: { model.cutPlace(at: $0, within: $1) },
                onCut: { model.cut($0) }
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topBarHeight = $0 }
                    .putAway(cleared)
                Spacer(minLength: 0)
                // The arrow has nothing to set; with something picked, it has
                // things to do to it. The pen tool, on a path, can end it.
                Group {
                    if model.player != nil {
                        // It comes up from the bottom of the screen.
                        PlayerBar(model: model, panelsHidden: $panelsHidden)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if hasBottomBar {
                        switch model.tool {
                        case .select: SelectionBar(model: model)
                        case .pen, .curvature, .column: PathBar(model: model)
                        case .angle: AngleBar(model: model)
                        case .type: EmptyView()
                        case .scissors: ScissorsBar()
                        case .border: BorderBar()
                        case .running, .line, .satin, .fill, .blob, .eraser: StitchSettingsBar(model: model)
                        }
                    }
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { bottomBarSize = $0 }
                .offset(x: bottom.barShift)
            }
            .padding(Self.margin)

            // Down the right side, from under the bar at the top to the
            // bottom of the screen: the layers and, under them, the kinds
            // of stitch. Whichever is open is as tall as there's room for;
            // both open, each has half of it.
            VStack(alignment: .trailing, spacing: 12) {
                if showingLayers {
                    LayersPanel(model: model, onAdd: add) { showingLayers = false }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if showingSequence {
                    SequencePanel(model: model) { showingSequence = false }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if showingStitches {
                    StitchPanel(model: model) { showingStitches = false }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if showingLettering {
                    LetteringPanel(model: model, settings: settings) {
                        showingLettering = false
                        if model.tool == .type {
                            model.tool = .select
                        }
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.trailing, Self.margin)
            .padding(.top, Self.margin + max(topBarHeight, 52) + Self.margin)
            // (Clear of the bar at the bottom, however tall that is: the
            // player's is three rows.)
            .padding(.bottom, bottom.panelsEndAbove ? Self.margin + bottomBarSize.height + Self.gap : Self.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .putAway(cleared)

            // In the middle at the top, or under the bars there.
            viewBar
                .onGeometryChange(for: CGSize.self) { $0.size } action: { viewBarSize = $0 }
                .offset(x: viewBarShift)
                .padding(.top, Self.margin + (viewBarFits ? 0 : topBarHeight + Self.viewBarDrop))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .putAway(cleared)

            HStack(spacing: 0) {
                ToolPalette(model: model, settings: settings, room: paletteRoom)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { paletteSize = $0 }
                    .offset(y: -paletteLift)
                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .putAway(cleared)

            // In the bottom left corner; above the bar at the bottom, when
            // that has no room beside it. Over it, how the cloth is
            // looked at.
            VStack(alignment: .leading, spacing: Self.gap) {
                LookBar(model: model, settings: settings, open: $lookOpen)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { lookBarSize = $0 }
                ZoomBar(model: model, settings: settings, open: $zoomOpen)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { zoomBarSize = $0 }
            }
            .padding(.leading, Self.margin)
            .padding(.bottom, Self.margin + (bottom.zoomRaised ? bottomBarSize.height + Self.gap : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .putAway(cleared)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .animation(.snappy(duration: 0.25), value: showingLayers)
        .animation(.snappy(duration: 0.25), value: showingStitches)
        .animation(.snappy(duration: 0.25), value: showingSequence)
        .animation(.snappy(duration: 0.3), value: model.player != nil)
        .animation(.snappy(duration: 0.25), value: showingLettering)
        .animation(.snappy(duration: 0.25), value: cleared)
        // The player closed, what it had put away is back: as it was.
        .onChange(of: model.player == nil) { _, closed in
            if closed {
                panelsHidden = false
            }
        }
        // The type tool comes with the lettering panel, which has the
        // side to itself: a text's settings are many.
        .onChange(of: model.tool) { _, tool in
            if tool == .type {
                showingLettering = true
                showingLayers = false
                showingSequence = false
                showingStitches = false
            }
        }
        .task {
            // (Finding the tablet's fonts takes a moment: ahead of the
            // type tool's asking for them.)
            await Task.detached(priority: .utility) { Lettering.prepare() }.value
        }
        .animation(.snappy(duration: 0.25), value: bottom.zoomRaised)
        // A question, answered yes or no.
        .alert("Clear the whole design?", isPresented: $confirmingClear) {
            Button("Yes", role: .destructive) { model.clear() }
            Button("No", role: .cancel) {}
        }
        .sheet(isPresented: $showingDetails) {
            DesignDetailsSheet(model: model)
        }
        .sheet(isPresented: $showingExport) {
            ExportSheet(model: model, settings: settings)
        }
        // A picture from the library, to sew as a photo (or to lay on
        // the cloth and draw over)…
        .photosPicker(isPresented: $choosingPhoto, selection: $chosenPhoto, matching: .images, preferredItemEncoding: .compatible)
        .onChange(of: chosenPhoto) { _, chosen in
            guard let chosen else { return }
            chosenPhoto = nil
            Task {
                let file = try? await chosen.loadTransferable(type: Data.self)
                if addingReference {
                    await layReference(from: file)
                } else {
                    await setPhoto(from: file)
                }
            }
        }
        // …or a file from the tablet's folders: a drawing, whose shapes
        // are sewn, or a picture again. (To draw over, a picture only.)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: addingReference ? [.image] : [.svg, .image]) { chosen in
            guard case .success(let file) = chosen else { return }
            let reached = file.startAccessingSecurityScopedResource()
            defer {
                if reached {
                    file.stopAccessingSecurityScopedResource()
                }
            }
            let data = try? Data(contentsOf: file)
            if addingReference {
                // (Called by its file's name, without what kind it is.)
                let name = file.deletingPathExtension().lastPathComponent
                Task { await layReference(from: data, named: name) }
            } else if UTType(filenameExtension: file.pathExtension)?.conforms(to: .svg) == true {
                place(drawing: data)
            } else {
                Task { await setPhoto(from: data) }
            }
        }
        .sheet(item: $settingPhoto) { photo in
            PhotoSheet(model: model, photo: photo)
        }
        .alert("This couldn't be added.", isPresented: $couldNotAdd) {
            Button("OK", role: .cancel) {}
        } message: {
            if addingReference {
                Text("It isn't a picture.")
            } else {
                Text("It isn't a picture or an SVG drawing, or there's nothing in it to sew.")
            }
        }
    }

    /// The layers panel's button: what's to be added is chosen.
    private func add(_ what: LayerAddition) {
        #if DEBUG
        // (For the tests, which can't choose among the tablet's photos or
        // files: `-pickPhoto` has a picture chosen, and `-pickFile` with a
        // drawing in base64, that drawing.)
        let arguments = ProcessInfo.processInfo.arguments
        if what == .photo, arguments.contains("-pickPhoto") {
            settingPhoto = Photo.sample
            return
        }
        if what == .file, let flag = arguments.firstIndex(of: "-pickFile"), arguments.indices.contains(flag + 1) {
            place(drawing: Data(base64Encoded: arguments[flag + 1]))
            return
        }
        // (And `-pickReference`, a picture chosen to draw over, wherever
        // it was to be chosen from.)
        if what == .referencePhoto || what == .referenceFile, arguments.contains("-pickReference") {
            addingReference = true
            Task { await layReference(from: ReferenceImage.sampleFile) }
            return
        }
        #endif
        addingReference = what == .referencePhoto || what == .referenceFile
        switch what {
        case .photo, .referencePhoto: choosingPhoto = true
        case .file, .referenceFile: choosingFile = true
        }
    }

    /// A picture's file was chosen to draw over: it's read (not the main
    /// thread's work, of a large one) and laid on the cloth, in the
    /// middle of the hoop, as large as goes whole in it with a little to
    /// spare. It's called by its file's name; one from the library, which
    /// shows none, "Reference 1".
    private func layReference(from file: Data?, named: String? = nil) async {
        let named = named?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = named.isEmpty ? model.newReferenceName : named
        let (wide, tall) = (model.hoop.width, model.hoop.height)
        let laid: ReferenceImage? = if let file {
            await Task.detached(priority: .userInitiated) {
                ReferenceImage(image: file, name: name, hoopWidth: wide, hoopHeight: tall)
            }.value
        } else {
            nil
        }
        if let laid {
            model.addReference(laid)
        } else {
            couldNotAdd = true
        }
    }

    /// A picture's file was chosen: it's read (not the main thread's
    /// work, of a large one) and shown to be set as a photo.
    private func setPhoto(from file: Data?) async {
        let photo: PhotoSource? = if let file {
            await Task.detached(priority: .userInitiated) { PhotoSource(image: file) }.value
        } else {
            nil
        }
        if let photo {
            settingPhoto = photo
        } else {
            couldNotAdd = true
        }
    }

    /// A drawing's file was chosen: what's drawn in it is added to the
    /// design, sewn.
    private func place(drawing file: Data?) {
        guard let file, let opened = Stitcher.opened(svg: String(decoding: file, as: UTF8.self)), model.place(opened) > 0 else {
            couldNotAdd = true
            return
        }
    }

    /// In the middle at the top: how what's on the cloth is shown.
    private var viewBar: some View {
        // (Each as wide as the longest of their names needs, with room
        // either side of it.)
        HStack(spacing: 4) {
            BarButton("Shapes view", name: "Shapes", symbol: "seal.fill", isOn: model.view == .shapes, width: Self.viewButton) {
                model.view = .shapes
            }
            .accessibilityIdentifier("view-shapes")
            // (Not while the player's open: it sews stitches.)
            .disabled(model.player != nil)
            BarButton("Thread view", name: "Thread", symbol: "scribble.variable", isOn: model.view == .thread, width: Self.viewButton) {
                model.view = .thread
            }
            .accessibilityIdentifier("view-thread")
            BarButton(
                "Stitch Lines view", name: "Stitch Lines", symbol: "point.topleft.down.to.point.bottomright.curvepath",
                isOn: model.view == .lines, width: Self.viewButton
            ) {
                model.view = .lines
            }
            .accessibilityIdentifier("view-lines")
            // And the design sewn a stitch at a time, to watch.
            BarButton("Player", name: "Player", symbol: "play.circle", isOn: model.player != nil, width: Self.viewButton) {
                if model.player == nil {
                    model.openPlayer()
                } else {
                    model.closePlayer()
                }
            }
            .accessibilityIdentifier("view-player")
        }
        // (Rounded as the bar of named buttons on the right is: its
        // corners go round those of a button at its end.)
        .floatingPanel(cornerRadius: 22)
    }

    /// The bar in the middle at the top is beside the others, where
    /// there's room for it between them; where there isn't (the tablet
    /// upright), under them.
    private var viewBarFits: Bool {
        let half = viewBarSize.width / 2
        return size.width / 2 - half >= Self.margin + topLeftWidth + Self.gap
            && size.width / 2 + half <= size.width - Self.margin - topRightWidth - Self.gap
    }

    /// The most room the bar on the left has, for the one in the middle
    /// to fit beside it (what the design is is cut short, to keep to it):
    /// no limit, where that would leave it too little.
    private var topLeftRoom: CGFloat? {
        guard viewBarSize.width > 0 else { return nil }
        let room = size.width / 2 - viewBarSize.width / 2 - Self.gap - Self.margin
        return room >= Self.leastTopLeft ? room : nil
    }

    /// How far aside of the middle it goes, under the others, to be clear
    /// of the panels down the right side.
    private var viewBarShift: CGFloat {
        guard !viewBarFits, sidePanels else { return 0 }
        let room = size.width - Self.margin - SidePanel.width - Self.gap
        return min(0, room - (size.width + viewBarSize.width) / 2)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
          // On the left, one bar: the way back, undo and redo; and, past
          // a line, what the design is, which is the way to its details.
          HStack(spacing: 4) {
            BarButton("Designs", symbol: "chevron.left", action: onClose)
            BarButton("Undo", symbol: "arrow.uturn.backward") { model.undo() }
                .disabled(!model.canUndo)
            BarButton("Redo", symbol: "arrow.uturn.forward") { model.redo() }
                .disabled(!model.canRedo)
            // Takes everything off the cloth (once it's said to be meant).
            BarButton("Clear design", symbol: "circle.slash") { confirmingClear = true }
                .disabled(model.isEmpty)
            Divider()
                .frame(height: 30)
                .padding(.horizontal, 4)
            Button {
                showingDetails = true
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: model.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    // (On one line, however little room the bars leave it.)
                    (Text(verbatim: model.hoop.label(in: model.unit) + "  ·  ") + Text("\(model.stitchCount) stitches"))
                        .monospacedDigit()
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.leading, 8)
                .padding(.trailing, 14)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(model.name), \(model.hoop.label(in: model.unit)), ") + Text("\(model.stitchCount) stitches"))
            .accessibilityHint("Details")
            .accessibilityIdentifier("design-details")
          }
          // (As tall as the bar of named buttons on the right, and rounded
          // as it is.)
          .frame(height: 50)
          .floatingPanel(cornerRadius: 22)
          .frame(maxWidth: topLeftRoom, alignment: .leading)
          .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { topLeftWidth = $0 }

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                // Each with its name under it.
                BarButton("Draw with finger", name: "Finger", symbol: "hand.draw", isOn: settings.fingerDraws) {
                    settings.fingerDraws.toggle()
                }
                BarButton("Layers", name: "Layers", symbol: "square.3.layers.3d", isOn: showingLayers) {
                    showingLayers.toggle()
                }
                // The order it's all sewn in, a color at a time.
                BarButton("Sequence", name: "Sequence", symbol: "list.number", isOn: showingSequence) {
                    showingSequence.toggle()
                }
                BarButton("Stitches", name: "Stitches", isOn: showingStitches) {
                    showingStitches.toggle()
                } icon: {
                    NeedleIcon()
                }
                // How the cloth is laid out to work on.
                BarButton("Design settings", name: "Design", symbol: "gearshape", isOn: showingSettings) {
                    showingSettings.toggle()
                }
                .popover(isPresented: $showingSettings, arrowEdge: .top) {
                    DesignSettingsPanel(model: model)
                }
                // The design written out: for a machine, as a picture, or
                // as the drawing it is.
                BarButton("Export", name: "Export", symbol: "square.and.arrow.up") { showingExport = true }
            }
            .floatingPanel(cornerRadius: 22)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { topRightWidth = $0 }
        }
    }
}

/// A button of a floating bar: a symbol (or a picture drawn for it), named
/// for VoiceOver and the pointer; and, given a `name`, with that under it
/// for everyone to read.
struct BarButton<Icon: View>: View {
    private let title: LocalizedStringKey
    private let name: LocalizedStringKey?
    private let icon: Icon
    private let isOn: Bool
    /// Its own color, where it has one (red, for what deletes): otherwise
    /// it's plain, and the accent color while it's on.
    private let color: Color?
    /// How wide it is, with its name under it: wider, for a longer name
    /// to have room either side of it.
    private let width: CGFloat
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(
        _ title: LocalizedStringKey,
        name: LocalizedStringKey? = nil,
        isOn: Bool = false,
        color: Color? = nil,
        width: CGFloat = 56,
        action: @escaping () -> Void,
        @ViewBuilder icon: () -> Icon
    ) {
        self.title = title
        self.name = name
        self.icon = icon()
        self.isOn = isOn
        self.color = color
        self.width = width
        self.action = action
    }

    init(
        _ title: LocalizedStringKey,
        name: LocalizedStringKey? = nil,
        symbol: String,
        isOn: Bool = false,
        color: Color? = nil,
        width: CGFloat = 56,
        action: @escaping () -> Void
    ) where Icon == Image {
        self.init(title, name: name, isOn: isOn, color: color, width: width, action: action) { Image(systemName: symbol) }
    }

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(color.map { AnyShapeStyle($0) } ?? (isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.plainIcon)))
                .opacity(isEnabled ? 1 : 0.35)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(title)
    }

    @ViewBuilder private var label: some View {
        Group {
            if let name {
                VStack(spacing: 2) {
                    icon
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 26, height: 26)
                    Text(name)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(.horizontal, width > 56 ? 8 : 2)
                .frame(width: width, height: 50)
                .background(
                    isOn ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .contentShape(Rectangle())
            } else {
                icon
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(isOn ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear), in: Circle())
            }
        }
    }
}

/// A needle with a length of thread through its eye: the kinds of stitch.
struct NeedleIcon: View {
    var body: some View {
        ZStack {
            Needle()
                .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            Thread()
                .stroke(style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }

    /// A place in the picture, as shares of its width and height.
    private nonisolated static func at(_ x: CGFloat, _ y: CGFloat, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
    }

    private nonisolated struct Needle: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            // Point down and to the left.
            path.move(to: at(0.05, 0.95, in: rect))
            path.addLine(to: at(0.56, 0.44, in: rect))
            // Its eye: a long loop at the top of it.
            path.addCurve(to: at(0.88, 0.12, in: rect), control1: at(0.58, 0.26, in: rect), control2: at(0.76, 0.08, in: rect))
            path.addCurve(to: at(0.56, 0.44, in: rect), control1: at(0.92, 0.24, in: rect), control2: at(0.74, 0.42, in: rect))
            return path
        }
    }

    private nonisolated struct Thread: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            // Through the eye, and away in a curl.
            path.move(to: at(0.66, 0.22, in: rect))
            path.addCurve(to: at(0.90, 0.60, in: rect), control1: at(0.86, 0.26, in: rect), control2: at(1.04, 0.44, in: rect))
            path.addCurve(to: at(0.58, 0.78, in: rect), control1: at(0.80, 0.72, in: rect), control2: at(0.70, 0.66, in: rect))
            path.addCurve(to: at(0.46, 0.98, in: rect), control1: at(0.50, 0.86, in: rect), control2: at(0.46, 0.92, in: rect))
            return path
        }
    }
}

/// The panels down the right side of the editor.
enum SidePanel {
    static let width: CGFloat = 324
}

extension Color {
    /// What a bar's or a palette's button is drawn in while it isn't the
    /// one that's on: not the accent color, which says which is.
    static let plainIcon = Color.primary.opacity(0.78)
}

extension View {
    /// Put away, with everything else round the cloth, while the player
    /// has it cleared: not seen, and not touched. It's as it was, once
    /// it's back. (It's still there to be read aloud: hidden from that
    /// here, as a group, where its parts are is no longer told right as
    /// they move.)
    fileprivate func putAway(_ away: Bool) -> some View {
        opacity(away ? 0 : 1)
            .allowsHitTesting(!away)
    }

    /// The look of what floats over the cloth. `cornerRadius`: 26 rounds a
    /// one-row panel's ends right off.
    func floatingPanel(cornerRadius: CGFloat = 26) -> some View {
        padding(4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
    }
}

#Preview {
    EditorView(model: DesignModel(name: "Preview", hoop: Hoop.usual, unit: .mm), settings: AppSettings()) {}
}
