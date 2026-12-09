import SwiftUI

/// Where the app starts: the designs there are, and the way to a new one.
struct HomeView: View {
    let library: Library
    let settings: AppSettings
    let agents: AgentServer
    @State private var startingDesign = false
    @State private var showingSettings = false
    @State private var showingAgents = false
    @State private var showingConnect = false
    @State private var showingAbout = false
    /// Choosing a drawing among the tablet's files, to open as a design.
    @State private var choosingFile = false
    @State private var couldNotOpen = false
    /// The design asked to be deleted, until it's said to be meant.
    @State private var deleting: DesignModel?
    /// The design being exported from here, without opening it.
    @State private var exporting: DesignModel?
    /// Choosing which of the designs to export, from the bar at the top.
    @State private var choosingExport = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(16)
            if library.designs.isEmpty {
                firstDesign
            } else {
                designs
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .sheet(isPresented: $startingDesign) {
            NewDesignSheet(unit: settings.unit) { name, hoop, unit in
                settings.unit = unit
                library.create(name: name, hoop: hoop, unit: unit)
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(settings: settings)
        }
        .sheet(isPresented: $showingAbout) {
            AboutSheet()
        }
        .sheet(isPresented: $showingAgents) {
            AgentSheet(agents: agents)
        }
        // (The editor's own: the same files, written the same way.)
        .sheet(item: $exporting) { design in
            ExportSheet(model: design, settings: settings)
        }
        // A drawing from the tablet's folders (or anywhere the Files app
        // reaches): an SVG, the way a design is kept as a file.
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.svg]) { chosen in
            guard case .success(let file) = chosen else { return }
            open(file)
        }
        .alert("This file couldn't be opened.", isPresented: $couldNotOpen) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It isn't an SVG drawing, or there's nothing in it to sew.")
        }
        .alert(
            Text("Delete “\(deleting?.name ?? "")”?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Yes", role: .destructive) {
                if let design = deleting {
                    library.delete(design)
                }
                deleting = nil
            }
            Button("No", role: .cancel) { deleting = nil }
        }
    }

    /// Opens the drawing in a file as a design, called what the file is.
    private func open(_ file: URL) {
        let reached = file.startAccessingSecurityScopedResource()
        defer {
            if reached {
                file.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: file),
              library.open(
                  svg: String(decoding: data, as: UTF8.self),
                  name: file.deletingPathExtension().lastPathComponent, unit: settings.unit
              ) != nil else {
            couldNotOpen = true
            return
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            // The app's mark and name: tapped, what there is to know of it.
            Button {
                showingAbout = true
            } label: {
                HStack(spacing: 12) {
                    AppMark()
                        .frame(width: 36, height: 36)
                    Text(verbatim: "Broidy")
                        .font(.title3.weight(.bold))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("About Broidy")
            .accessibilityIdentifier("about-app")
            Spacer(minLength: 0)
            // The AI agents, and how each connects; and the MCP server
            // they connect to, to draw here. (Plain, as the buttons beside
            // them are: whether it runs is said inside.)
            BarButton("AI Agents", symbol: "sparkles") { showingConnect = true }
                .accessibilityIdentifier("agent-connect")
                .popover(isPresented: $showingConnect, arrowEdge: .top) {
                    AgentConnect(agents: agents)
                        .presentationCompactAdaptation(.popover)
                }
            BarButton("MCP Server", symbol: "powerplug") { showingAgents = true }
                .accessibilityValue(agents.state == .running ? Text("Running") : Text("Stopped"))
                .accessibilityIdentifier("mcp-server")
            BarButton("Settings", symbol: "gearshape") { showingSettings = true }
            // The export the editor has, from here: of the only design
            // there is, or of the one chosen among them.
            BarButton("Export", symbol: "square.and.arrow.up") {
                if library.recent.count == 1 {
                    exporting = library.recent.first
                } else {
                    choosingExport = true
                }
            }
            .disabled(library.designs.isEmpty)
            .accessibilityIdentifier("export-design")
            .popover(isPresented: $choosingExport, arrowEdge: .top) {
                ExportChoice(designs: library.recent) { design in
                    choosingExport = false
                    exporting = design
                }
            }
            // A drawing there is already, from among the tablet's files.
            Button {
                choosingFile = true
            } label: {
                Label("Open", systemImage: "folder")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 6)
                    .frame(height: 30)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("open-design")
            Button {
                startingDesign = true
            } label: {
                Label("New", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .padding(.horizontal, 6)
                    .frame(height: 30)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("new-design-bar")
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 2)
        // A bar with corners, not a pill: it runs the width of the screen.
        .floatingPanel(cornerRadius: 16)
    }

    /// Nothing drawn yet: one thing to do, in the middle of the screen.
    private var firstDesign: some View {
        VStack(spacing: 20) {
            ZigzagWave()
                .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: 260, height: 64)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text("Draw your first embroidery")
                    .font(.title.weight(.bold))
                Text("Pick a hoop and draw with Apple Pencil. Your strokes become stitches as you draw.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }
            Button {
                startingDesign = true
            } label: {
                Label("New design", systemImage: "pencil.and.scribble")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .padding(.horizontal, 14)
                    .frame(height: 40)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .accessibilityIdentifier("new-design-center")
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A little above the middle, where the eye rests.
        .offset(y: -40)
    }

    /// How many designs go in a row of the start screen `width` wide: four
    /// with the iPad on its side, fewer where four would be too narrow to
    /// read.
    static func columns(across width: CGFloat) -> Int {
        let (narrowest, gap, margins): (CGFloat, CGFloat, CGFloat) = (230, 20, 48)
        return min(4, max(2, Int((width - margins + gap) / (narrowest + gap))))
    }

    private var designs: some View {
        GeometryReader { screen in
            ScrollView {
                // What "8 minutes ago" says goes out of date by itself.
                TimelineView(.periodic(from: .now, by: 30)) { clock in
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your designs")
                                .font(.title.weight(.bold))
                            if let latest = library.recent.first {
                                Text("\(library.designs.count) designs")
                                    + Text(verbatim: " · ")
                                    + Text("last edited \(DesignCard.ago(latest.edited, at: clock.date))")
                            }
                        }
                        .foregroundStyle(.primary)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)

                        // The columns share the whole width, so the row ends as
                        // far from the right edge as it starts from the left.
                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.flexible(), spacing: 20, alignment: .top),
                                count: Self.columns(across: screen.size.width)
                            ),
                            alignment: .leading,
                            spacing: 20
                        ) {
                            ForEach(library.recent) { design in
                                Button {
                                    library.open = design
                                } label: {
                                    DesignCard(design: design, lastOpened: design.id == library.lastOpened, now: clock.date)
                                }
                                .buttonStyle(.plain)
                                // Held down, it offers to be exported, or
                                // deleted.
                                .contextMenu {
                                    Button {
                                        exporting = design
                                    } label: {
                                        Label("Export", systemImage: "square.and.arrow.up")
                                    }
                                    Button(role: .destructive) {
                                        deleting = design
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// A design on the start screen: a tall picture of what's been sewn, with
/// the hoop's size on it, and under it the design's name and when it was
/// last changed.
private struct DesignCard: View {
    let design: DesignModel
    /// It's the one that was in the editor last.
    let lastOpened: Bool
    let now: Date

    private static let cloth = Color(red: 0.945, green: 0.937, blue: 0.918)

    /// "8 minutes ago".
    static func ago(_ date: Date, at now: Date) -> String {
        // Never "in 2 seconds", for a clock a moment behind.
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            picture
                .aspectRatio(3 / 4, contentMode: .fit)
                .background(Self.cloth, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .topLeading) {
                    // Side by side; one under the other where the text is
                    // set too large for that. Never cut short.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 6) {
                            hoopBadge
                            Spacer(minLength: 0)
                            lastOpenedBadge
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            hoopBadge
                            lastOpenedBadge
                        }
                    }
                    .padding(10)
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: design.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: Self.ago(design.edited, at: now))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 4)
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.tint, lineWidth: lastOpened ? 2 : 0)
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// What's been sewn, the hoop fitted to the picture; the app's mark,
    /// faint, while there's nothing.
    @ViewBuilder private var picture: some View {
        if design.isEmpty {
            Capybara()
                .fill(.black.opacity(0.18))
                .frame(width: 76, height: 46)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        } else {
            Canvas { context, size in
                let hoop = design.hoop.size
                let room = CGSize(width: size.width - 24, height: size.height - 24)
                let scale = min(room.width / hoop.width, room.height / hoop.height)
                let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                for object in design.objects where !object.hidden && object.stitches.count >= 2 {
                    let strands = object.strands {
                        CGPoint(x: middle.x + $0.x * scale, y: middle.y + $0.y * scale)
                    }
                    for strand in strands {
                        context.stroke(strand.line, with: .color(strand.color), lineWidth: max(0.4 * scale, 0.75))
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private var hoopBadge: some View {
        badge(Text(verbatim: design.hoop.label(in: design.unit)), on: AnyShapeStyle(.black.opacity(0.62)), ink: .white)
    }

    @ViewBuilder private var lastOpenedBadge: some View {
        if lastOpened {
            badge(Text("Last opened"), on: AnyShapeStyle(.tint), ink: Color(uiColor: .systemBackground))
        }
    }

    private func badge(_ text: Text, on fill: AnyShapeStyle, ink: Color) -> some View {
        text
            .font(.caption.weight(.semibold))
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(fill, in: Capsule())
    }
}

/// The designs there are, to choose the one to export.
private struct ExportChoice: View {
    let designs: [DesignModel]
    let choose: (DesignModel) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Export which design?")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(designs.enumerated()), id: \.element.id) { index, design in
                        Button {
                            choose(design)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: design.name)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(verbatim: design.hoop.label(in: design.unit))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("export-choice-\(index + 1)")
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 360)
        }
        .frame(width: 280)
        .presentationCompactAdaptation(.popover)
    }
}

/// The app's mark: the capybara of its icon, small, in the icon's colours
/// (its stitches are too fine to show this small).
struct AppMark: View {
    private static let cloth = Color(red: 0x1E / 255, green: 0x3A / 255, blue: 0x66 / 255)
    private static let thread = Color(red: 0xC9 / 255, green: 0x94 / 255, blue: 0x5F / 255)
    private static let eyes = Color(red: 0x1E / 255, green: 0x16 / 255, blue: 0x10 / 255)

    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Self.cloth)
            .overlay {
                ZStack {
                    Capybara().fill(Self.thread)
                    Capybara(features: true).fill(Self.eyes)
                }
                // As wide as on the icon: two thirds of it.
                .scaleEffect(0.68)
            }
            .accessibilityHidden(true)
    }
}

/// A capybara, side on, facing right, in the points scripts/make-icon.swift
/// draws the app's icon with, fitted into the room it's given and kept in
/// its proportions: its body and ear, or, with `features`, its eye and
/// nostril, to fill darker over it.
nonisolated struct Capybara: Shape {
    var features = false

    func path(in rect: CGRect) -> Path {
        let whole = Self.outline
        let bounds = whole.boundingRect
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        let fit = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        return (features ? Self.eyeAndNostril : whole).applying(fit)
    }

    private static var outline: Path {
        var b = Path()
        b.move(to: CGPoint(x: 176, y: 540))
        b.addCurve(to: CGPoint(x: 380, y: 352), control1: CGPoint(x: 172, y: 430), control2: CGPoint(x: 260, y: 356))
        b.addCurve(to: CGPoint(x: 612, y: 368), control1: CGPoint(x: 480, y: 348), control2: CGPoint(x: 572, y: 366))
        b.addCurve(to: CGPoint(x: 806, y: 366), control1: CGPoint(x: 652, y: 370), control2: CGPoint(x: 740, y: 350))
        b.addCurve(to: CGPoint(x: 872, y: 430), control1: CGPoint(x: 846, y: 374), control2: CGPoint(x: 870, y: 396))
        b.addCurve(to: CGPoint(x: 842, y: 530), control1: CGPoint(x: 876, y: 476), control2: CGPoint(x: 870, y: 516))
        b.addCurve(to: CGPoint(x: 740, y: 548), control1: CGPoint(x: 816, y: 546), control2: CGPoint(x: 776, y: 550))
        b.addCurve(to: CGPoint(x: 664, y: 600), control1: CGPoint(x: 704, y: 548), control2: CGPoint(x: 672, y: 566))
        b.addCurve(to: CGPoint(x: 672, y: 724), control1: CGPoint(x: 658, y: 640), control2: CGPoint(x: 672, y: 690))
        b.addCurve(to: CGPoint(x: 604, y: 730), control1: CGPoint(x: 674, y: 744), control2: CGPoint(x: 606, y: 746))
        b.addLine(to: CGPoint(x: 602, y: 668))
        b.addCurve(to: CGPoint(x: 414, y: 672), control1: CGPoint(x: 540, y: 688), control2: CGPoint(x: 470, y: 690))
        b.addLine(to: CGPoint(x: 410, y: 724))
        b.addCurve(to: CGPoint(x: 330, y: 730), control1: CGPoint(x: 410, y: 746), control2: CGPoint(x: 332, y: 746))
        b.addCurve(to: CGPoint(x: 176, y: 540), control1: CGPoint(x: 282, y: 728), control2: CGPoint(x: 184, y: 660))
        b.closeSubpath()
        b.addEllipse(in: CGRect(x: 626, y: 334, width: 44, height: 40))
        return b
    }

    private static var eyeAndNostril: Path {
        var f = Path()
        f.addEllipse(in: CGRect(x: 738, y: 400, width: 20, height: 15))
        f.addEllipse(in: CGRect(x: 846, y: 418, width: 13, height: 9))
        return f
    }
}

/// A zigzag stitch sewn along a wave.
nonisolated struct ZigzagWave: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let turns = 34
        for i in 0...turns {
            let t = CGFloat(i) / CGFloat(turns)
            let x = rect.minX + rect.width * t
            let along = rect.midY - rect.height * 0.26 * sin(t * 2 * .pi)
            let y = along + rect.height * 0.2 * (i.isMultiple(of: 2) ? -1 : 1)
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

#Preview {
    let (library, settings) = (Library(store: nil), AppSettings())
    HomeView(library: library, settings: settings, agents: AgentServer(library: library, settings: settings))
}
