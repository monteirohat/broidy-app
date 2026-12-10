import SwiftUI
import BroidyCore

/// What the engine sews where a setting is left to it, on its standard fabric:
/// what a setting shows until it's set.
private enum Usual {
    static let runLength = 2.5
    static let fillSpacing = 0.25
    static let fillLength = 3.0
    static let fillPull = 0.2
    static let inset = 0.4
    static let satinWidth = 4.0
    static let satinSpacing = 0.4
    static let satinPull = 0.15
    static let satinSplit = 7.0
    static let contourSpacing = 0.45
    static let blanketSpacing = 2.5
    static let blanketProng = 2.5
    static let appliqueCover = 3.0
    static let meanderSpacing = 3.0
    static let rippleSpacing = 2.5
    static let cell = 2.5
    static let motifSize = 1.0...30.0
    static let motifTile = 1.0...50.0

    /// What's sewn under a fill: rows.
    static let fillUnderlay: UInt8 = 2

    /// What's sewn under a satin this wide (mm): nothing under a narrow
    /// one, a walk down the middle of most, a contour and a zigzag under a
    /// wide one.
    static func satinUnderlay(width: Double) -> UInt8 {
        width < 1.5 ? 0 : width <= 4 ? 1 : 6
    }
}

/// How the kind of stitch what's picked is sewn in is sewn, to set: the
/// rows there are for it. Each change sews what's picked again.
struct StitchSettingsForm: View {
    let model: DesignModel
    /// How what's picked is sewn now.
    let settings: StitchSettings
    /// The patterns of sashiko are out, to choose one for the fill picked.
    @State private var choosingSashiko = false

    var body: some View {
        VStack(spacing: 0) {
            rows
            Button("Reset to Defaults") { model.resetSelection() }
                .font(.subheadline)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 8)
        }
        .sheet(isPresented: $choosingSashiko) {
            SashikoSheet(model: model)
        }
    }

    /// Opens the patterns of sashiko, for the fill picked to be sewn as
    /// one: said with the pattern it's in, of one that is already.
    @ViewBuilder private var sashiko: some View {
        if model.canSashiko {
            Button {
                choosingSashiko = true
            } label: {
                HStack(spacing: 8) {
                    SashikoIcon()
                        .stroke(style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                        .frame(width: 22, height: 22)
                    Text("Sashiko")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    if settings.kind == .sashiko {
                        Text(verbatim: Sashiko.name(settings.sashiko ?? .asanoha))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.vertical, 4)
            .accessibilityIdentifier("sashiko-button")
        }
    }

    @ViewBuilder private var rows: some View {
        switch settings.kind {
        case .fill:
            sashiko
            rowShapes
            degrees("Angle", \.angle, in: -90...90)
            length("Spacing", \.spacingMm, usual: Usual.fillSpacing, in: 0.15...0.8, step: 0.01)
            fade
            length("Length", \.lengthMm, usual: Usual.fillLength, in: 1.5...7, step: 0.1)
            length("Pull comp.", \.pullMm, usual: Usual.fillPull, in: 0...0.6, step: 0.05)
            // A fill that fades has nothing under it: it would show through.
            if (settings.fade ?? 0) == 0 {
                underlay(usual: Usual.fillUnderlay, parts: [(1, "Edge walk"), (2, "Rows")])
                if (settings.underlay ?? Usual.fillUnderlay) != 0 {
                    length("Inset", \.insetMm, usual: Usual.inset, in: 0...3, step: 0.05)
                }
            }
        case .satin:
            let sewnUnder = settings.underlay ?? Usual.satinUnderlay(width: settings.widthMm ?? Usual.satinWidth)
            choice("Stitch", [(nil, "Satin"), (.sStitch, "S-stitch"), (.zigzag, "Zig-zag")], settings.look == .plain ? nil : settings.look) { look in
                model.setSelection { $0.look = look }
            }
            length("Width", \.widthMm, usual: Usual.satinWidth, in: 1...10, step: 0.1)
            length("Density", \.spacingMm, usual: Usual.satinSpacing, in: 0.2...1, step: 0.01)
            length("Pull comp.", \.pullMm, usual: Usual.satinPull, in: 0...0.6, step: 0.05)
            underlay(
                usual: Usual.satinUnderlay(width: settings.widthMm ?? Usual.satinWidth),
                parts: [(1, "Center"), (2, "Contour"), (4, "Zigzag")]
            )
            // (The walk down the middle is nowhere near the edge.)
            if sewnUnder & 6 != 0 {
                length("Inset", \.insetMm, usual: Usual.inset, in: 0...3, step: 0.05)
            }
            toggle("Curves", "Short stitches", settings.shortStitches ?? true) { on in
                model.setSelection { $0.shortStitches = on }
            }
            toggle("Stitches", "Even", settings.even ?? true) { on in
                model.setSelection { $0.even = on }
            }
            degrees("Lean", \.lean, in: -60...60)
            toggle("Auto split", nil, (settings.splitMm ?? Usual.satinSplit) > 0) { on in
                model.setSelection { $0.splitMm = on ? Usual.satinSplit : 0 }
            }
            if (settings.splitMm ?? Usual.satinSplit) > 0 {
                length("Split over", \.splitMm, usual: Usual.satinSplit, in: 3...12, step: 0.1)
            }
            toggle("Pressure sets width", nil, settings.pressureWidth) { on in
                model.setSelection { $0.pressureWidth = on }
            }
        case .running:
            length("Length", \.lengthMm, usual: Usual.runLength, in: 1...5, step: 0.1)
            choice("Passes", [(1, "Single"), (3, "Triple")], settings.passes == 3 ? 3 : 1) { passes in
                model.setSelection { $0.passes = passes }
            }
        case .border:
            // As a running stitch is set: how long its stitches are (on
            // the straight: they're shorter round a curve) and how often
            // it goes over them.
            length("Length", \.lengthMm, usual: Border.length, in: Border.lengths, step: 0.1)
            choice("Passes", [(1, "Single"), (2, "Double"), (3, "Triple")], min(max(settings.passes ?? Border.passes, 1), 3)) { passes in
                model.setSelection { $0.passes = passes }
            }
            Text("Stitches are shorter round a curve, with one in each corner. Each pass goes through the same holes.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        case .contour:
            ringsOrSpiral
            length("Spacing", \.spacingMm, usual: Usual.contourSpacing, in: 0.25...1.5, step: 0.05)
            length("Length", \.lengthMm, usual: Usual.runLength, in: 1...5, step: 0.1)
        case .blanket:
            length("Spacing", \.spacingMm, usual: Usual.blanketSpacing, in: 1...6, step: 0.1)
            length("Prong", \.widthMm, usual: Usual.blanketProng, in: 0.8...6, step: 0.1)
        case .applique:
            length("Cover", \.widthMm, usual: Usual.appliqueCover, in: 1.5...6, step: 0.1)
            length("Density", \.spacingMm, usual: Usual.satinSpacing, in: 0.2...1, step: 0.01)
            toggle("Underlay", "Under the cover", (settings.underlay ?? 1) != 0) { on in
                model.setSelection { $0.underlay = on ? 1 : 0 }
            }
        case .meander:
            length("Spacing", \.spacingMm, usual: Usual.meanderSpacing, in: 1...8, step: 0.1)
            length("Length", \.lengthMm, usual: Usual.runLength, in: 1...5, step: 0.1)
        case .ripple:
            ringsOrSpiral
            length("Spacing", \.spacingMm, usual: Usual.rippleSpacing, in: 0.5...6, step: 0.1)
            length("Length", \.lengthMm, usual: Usual.runLength, in: 1...5, step: 0.1)
        case .cross:
            length("Cell", \.cellMm, usual: Usual.cell, in: 1...8, step: 0.1)
        case .tartan:
            degrees("Angle", \.angle, in: -90...90)
            length("Spacing", \.spacingMm, usual: Usual.fillSpacing, in: 0.2...0.8, step: 0.01)
        case .motif:
            motifRows
            length("Length", \.lengthMm, usual: Usual.runLength, in: 1...5, step: 0.1)
            // How it gets a drawing of the person's own.
            Text("To use a drawing of your own: draw a small line, select it with this shape, and tap Use as Motif.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
        case .manual:
            EmptyView()
        case .sashiko:
            // (Set where it's chosen: its pattern, its size, its stitches.)
            sashiko
        case .photo:
            let bare = settings.removeBackground == true
            let reef = settings.reef == true
            // The way it's sewn (Flash's rows, Reef's one wandering line:
            // their own names, in any language), then what there is to
            // set of that way.
            choice("Style", [(false, "Flash"), (true, "Reef")], reef) { reef in
                model.setPhotoStyle(reef: reef)
            }
            if reef {
                choice("Line", [(false, "Coral"), (true, "Maze")], settings.maze == true) { maze in
                    model.setSelection { $0.maze = maze ? true : nil }
                }
                length("Spacing", \.spacingMm, usual: Photo.loops, in: Photo.loopSpacings, step: 0.05)
                let detail = settings.detail ?? Photo.detail
                SliderRow(title: "Detail", value: detail, range: Photo.details, shown: detail.formatted(.number.precision(.fractionLength(1)))) { to in
                    model.adjustSelection { $0.detail = (to * 10).rounded() / 10 }
                } done: {
                    model.endAdjusting()
                }
            } else {
                degrees("Angle", \.angle, in: -90...90)
                length("Spacing", \.spacingMm, usual: Photo.spacing, in: Photo.spacings, step: 0.05)
            }
            SliderRow(
                title: "Contrast", value: (settings.contrast ?? 0).rounded(), range: -100...100,
                shown: "\(Int((settings.contrast ?? 0).rounded()))"
            ) { to in
                model.adjustSelection { $0.contrast = to.rounded() }
            } done: {
                model.endAdjusting()
            }
            choice("Fabric", [(false, "Light"), (true, "Dark")], settings.darkFabric == true) { dark in
                model.setPhotoFabric(dark: dark)
            }
            toggle("Remove background", nil, bare) { on in
                model.setSelection { $0.removeBackground = on ? true : nil }
            }
            if bare {
                let tolerance = settings.tolerance ?? Photo.tolerance
                SliderRow(title: "Tolerance", value: tolerance, range: 0...1, shown: "\(Int((tolerance * 100).rounded()))%") { to in
                    model.adjustSelection { $0.tolerance = (to * 100).rounded() / 100 }
                } done: {
                    model.endAdjusting()
                }
            }
            Text(
                reef
                    ? "One line of running stitch wandering over the photo, never crossing itself: its loops close together where it's dark, far apart where it's light. Resize it or change these, and it's sewn again."
                    : "One thread in rows across the photo: wide where it's dark, a single line where it's light. Resize it or change these, and it's sewn again."
            )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
        }
    }

    /// A motif fill's motif: a picture of it repeated as it's laid out,
    /// how large it is, how far apart its copies are and how they're laid
    /// out.
    @ViewBuilder private var motifRows: some View {
        let size = settings.motifSize
        let longer = Double(max(size.width, size.height))
        let own = settings.motifOwnTile
        SettingRow(title: "Motif") {
            MotifPreview(lines: settings.motifLines, tile: settings.motifTile, layout: settings.layout ?? .brick)
                .frame(height: 52)
                .frame(maxWidth: .infinity)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel("Motif")
                .accessibilityIdentifier("motif-preview")
        }
        .padding(.vertical, 4)
        if longer > 0.001 {
            SliderRow(
                title: "Size",
                value: longer,
                range: min(Usual.motifSize.lowerBound, longer)...max(Usual.motifSize.upperBound, longer),
                shown: model.unit.text(mm: longer, places: 1)
            ) { to in
                let stepped = (to * 10).rounded() / 10
                model.adjustSelection { $0.sizeMotif(to: stepped) }
            } done: {
                model.endAdjusting()
            }
        }
        length("Tile width", \.tileWMm, usual: Double(own.width), in: Usual.motifTile, step: 0.1)
        length("Tile height", \.tileHMm, usual: Double(own.height), in: Usual.motifTile, step: 0.1)
        SettingRow(title: "Layout") {
            Picker("Layout", selection: Binding {
                settings.layout ?? .brick
            } set: { layout in
                model.setSelection { $0.layout = layout == .brick ? nil : layout }
            }) {
                Text("Grid").tag(MotifLayout.grid)
                Text("Brick").tag(MotifLayout.brick)
                Text("Brick (columns)").tag(MotifLayout.brickColumn)
                Text("Hexagon").tag(MotifLayout.hex)
                Text("Hexagon (columns)").tag(MotifLayout.hexColumn)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier("motif-layout")
            Spacer(minLength: 0)
            if settings.tileWMm != nil || settings.tileHMm != nil {
                // The copies touching again: as far apart as the motif is
                // wide and tall.
                Button("Fit") {
                    model.setSelection {
                        $0.tileWMm = nil
                        $0.tileHMm = nil
                    }
                }
                .font(.subheadline)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .accessibilityIdentifier("motif-fit")
            }
        }
    }

    /// A length, in the design's unit. (What's kept is mm.)
    private func length(
        _ title: LocalizedStringKey,
        _ setting: WritableKeyPath<StitchSettings, Double?>,
        usual: Double,
        in range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        let value = settings[keyPath: setting] ?? usual
        return SliderRow(
            title: title,
            value: value,
            // (Room for what it's set to, should that be past the usual ends.)
            range: min(range.lowerBound, value)...max(range.upperBound, value),
            shown: model.unit.text(mm: value, places: step < 0.1 ? 2 : 1)
        ) { to in
            // To the step, and no stray thousandths.
            let stepped = ((to / step).rounded() * step * 100).rounded() / 100
            model.adjustSelection { $0[keyPath: setting] = stepped }
        } done: {
            model.endAdjusting()
        }
    }

    /// An angle, in whole degrees: none until it's set.
    private func degrees(
        _ title: LocalizedStringKey,
        _ setting: WritableKeyPath<StitchSettings, Double?>,
        in range: ClosedRange<Double>
    ) -> some View {
        let value = (settings[keyPath: setting] ?? 0).rounded()
        return SliderRow(title: title, value: value, range: range, shown: "\(Int(value))°") { to in
            model.adjustSelection { $0[keyPath: setting] = to.rounded() }
        } done: {
            model.endAdjusting()
        }
    }

    /// The way a fill's rows go: straight across, or along a line laid
    /// across it as an arc, a peak or a wave (again, the other way up).
    /// And, after them, the tool that sets it on the cloth: a drag across
    /// the fill for its angle, and the line across it to bend.
    private var rowShapes: some View {
        let laid = settings.guide == nil ? nil : model.rowsLaid
        let aiming = model.tool == .angle
        return SettingRow(title: "Direction") {
            HStack(spacing: 6) {
                RowsButton("Sew Straight", rows: .straight, lit: settings.guide == nil) {
                    model.sewStraight()
                }
                ForEach([RowShape.arc, .peak, .wave], id: \.self) { shape in
                    let on = laid?.shape == shape
                    RowsButton(Self.name(of: shape), rows: .shape(shape), over: on && laid?.over == true, lit: on) {
                        model.layRows(shape)
                    }
                }
                Button {
                    model.tool = aiming ? .select : .angle
                } label: {
                    Image(systemName: "angle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(aiming ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                        .frame(width: 34, height: 34)
                        .background(aiming ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fill Angle")
                .accessibilityAddTraits(aiming ? .isSelected : [])
                .help("Drag across the shape to set the angle; tap its line to add points and bend it")
                Spacer(minLength: 0)
            }
        }
    }

    private static func name(of shape: RowShape) -> LocalizedStringKey {
        switch shape {
        case .arc: "Arc"
        case .peak: "Peak"
        case .wave: "Wave"
        }
    }

    /// How far a fill thins out across itself, and a button that has it
    /// thin out from the other side.
    private var fade: some View {
        let fade = settings.fade ?? 0
        return HStack(spacing: 4) {
            SliderRow(title: "Fade", value: abs(fade).rounded(), range: 0...100, shown: "\(Int(abs(fade).rounded()))%") { to in
                // It keeps the side it thins out from.
                model.adjustSelection { $0.fade = fade < 0 ? -to.rounded() : to.rounded() }
            } done: {
                model.endAdjusting()
            }
            if fade != 0 {
                Button {
                    model.setSelection { $0.fade = -fade }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(.quaternary, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Flip")
                .help("Flip")
            }
        }
    }

    /// Rings, each sewn on its own, or all of them as one spiral.
    private var ringsOrSpiral: some View {
        choice("Style", [(false, "Rings"), (true, "Spiral")], settings.spiral == true) { spiral in
            model.setSelection { $0.spiral = spiral ? true : nil }
        }
    }

    /// One of a few ways, side by side (or, where their names are too
    /// long for that, as in Portuguese, in a menu).
    private func choice<Way: Hashable>(
        _ title: LocalizedStringKey,
        _ ways: [(way: Way, name: LocalizedStringResource)],
        _ chosen: Way,
        set: @escaping @MainActor (Way) -> Void
    ) -> some View {
        SettingRow(title: title) {
            SideBySideOrMenu(title, selection: Binding(get: { chosen }, set: set), ways: ways)
        }
    }

    /// Something that's sewn or isn't, with what it is beside its switch.
    private func toggle(
        _ title: LocalizedStringKey,
        _ what: LocalizedStringKey?,
        _ isOn: Bool,
        set: @escaping @MainActor (Bool) -> Void
    ) -> some View {
        SettingRow(title: title, wide: what == nil) {
            HStack(spacing: 8) {
                if let what {
                    Text(what)
                        .font(.subheadline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                Toggle(what ?? title, isOn: Binding(get: { isOn }, set: set))
                    .labelsHidden()
                    .controlSize(.small)
            }
        }
    }

    /// What's sewn under it first: as the engine sees fit for it, or the
    /// parts ticked (their bits, as the engine counts them).
    private func underlay(usual: UInt8, parts: [(bit: UInt8, name: LocalizedStringKey)]) -> some View {
        let sewn = settings.underlay ?? usual
        return SettingRow(title: "Underlay") {
            Menu {
                Toggle("Automatic", isOn: Binding {
                    settings.underlay == nil
                } set: { automatic in
                    // Left to itself, or what that came to, to change.
                    model.setSelection { $0.underlay = automatic ? nil : usual }
                })
                Divider()
                ForEach(parts, id: \.bit) { part in
                    Toggle(part.name, isOn: Binding {
                        sewn & part.bit != 0
                    } set: { on in
                        model.setSelection { $0.underlay = on ? sewn | part.bit : sewn & ~part.bit }
                    })
                }
            } label: {
                HStack(spacing: 6) {
                    Group {
                        if settings.underlay == nil {
                            Text("Automatic")
                        } else if sewn == 0 {
                            Text("None")
                        } else {
                            // Their names, one after another.
                            parts.filter { sewn & $0.bit != 0 }.enumerated().reduce(Text(verbatim: "")) { all, part in
                                all + Text(verbatim: part.offset == 0 ? "" : ", ") + Text(part.element.name)
                            }
                        }
                    }
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
            }
            .menuActionDismissBehavior(.disabled)
            .buttonStyle(.plain)
            .accessibilityLabel("Underlay")
        }
    }
}

/// A setting: what it's called, and beside that what sets it. `wide`: its
/// name has the row but for a switch at its end.
struct SettingRow<Control: View>: View {
    let title: LocalizedStringKey
    var wide = false
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 8) {
            // Its name on a line, or a little smaller to be, or else on
            // two (Portuguese's are longer).
            ViewThatFits(in: .horizontal) {
                name(.subheadline, lines: 1)
                name(.footnote, lines: 1)
                name(.subheadline, lines: 2)
                    .padding(.vertical, 3)
            }
            .frame(width: wide ? nil : 84, alignment: .leading)
            control
        }
        .frame(minHeight: 40)
    }

    private func name(_ font: Font, lines: Int) -> some View {
        Text(title)
            .font(font)
            .foregroundStyle(.secondary)
            .lineLimit(lines)
            .minimumScaleFactor(0.75)
    }
}

/// A few ways to choose among: side by side, where each of their names
/// fits in its share of the room, and otherwise (as in Portuguese, where
/// they're longer) a menu of them.
struct SideBySideOrMenu<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let ways: [(way: Value, name: LocalizedStringResource)]
    var identifier: String?

    @State private var room: CGFloat = 0

    init(
        _ title: LocalizedStringKey, selection: Binding<Value>, ways: [(way: Value, name: LocalizedStringResource)],
        identifier: String? = nil
    ) {
        self.title = title
        _selection = selection
        self.ways = ways
        self.identifier = identifier
    }

    private var sideBySide: Bool {
        guard room > 0, !ways.isEmpty else { return true }
        // Each name, in the letters the segments show it in (at their
        // boldest, picked), and clear of its segment's edges.
        let font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        let share = room / CGFloat(ways.count)
        return ways.allSatisfy { way in
            (String(localized: way.name) as NSString).size(withAttributes: [.font: font]).width + 2 * 8 <= share
        }
    }

    var body: some View {
        Group {
            if sideBySide {
                picker.pickerStyle(.segmented)
            } else {
                picker.pickerStyle(.menu)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
    }

    private var picker: some View {
        Picker(title, selection: $selection) {
            ForEach(ways, id: \.way) { way in
                Text(way.name).tag(way.way)
            }
        }
        .labelsHidden()
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// A motif as it's sewn over an area: its copies, laid out, in a window.
private struct MotifPreview: View {
    let lines: [[CGPoint]]
    let tile: CGSize
    let layout: MotifLayout

    var body: some View {
        Canvas { context, size in
            guard tile.width > 0.01, tile.height > 0.01 else { return }
            // About two rows of it, however large it is.
            let scale = size.height / (max(tile.width, tile.height) * 2.2)
            let (columns, rows) = (Int(size.width / (tile.width * scale * 0.7)) + 3, Int(size.height / (tile.height * scale * 0.7)) + 3)
            var path = Path()
            for row in -1..<min(rows, 40) {
                for column in -1..<min(columns, 80) {
                    let at = Motif.offset(layout, tile: tile, column: column, row: row)
                    for line in lines where line.count >= 2 {
                        path.addLines(line.map { CGPoint(x: ($0.x + at.x) * scale + 6, y: ($0.y + at.y) * scale + 6) })
                    }
                }
            }
            context.stroke(path, with: .color(.primary), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// A setting that's a number: a slider, and what it's at.
struct SliderRow: View {
    let title: LocalizedStringKey
    let value: Double
    let range: ClosedRange<Double>
    /// The value as it's read: "0.25 mm".
    let shown: String
    let set: @MainActor (Double) -> Void
    /// The slider was let go of.
    let done: () -> Void

    var body: some View {
        SettingRow(title: title) {
            Slider(value: Binding(get: { value }, set: set), in: range) { editing in
                // However far it was dragged, it's one change to undo.
                if !editing {
                    done()
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(Text(verbatim: shown))
            Text(verbatim: shown)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 62, alignment: .trailing)
        }
    }
}

/// One of the ways a fill's rows can go, to pick: a few rows drawn that
/// way, marked while it's the fill's.
private struct RowsButton: View {
    private let title: LocalizedStringKey
    private let rows: RowsIcon.Rows
    private let over: Bool
    private let lit: Bool
    private let action: () -> Void

    init(_ title: LocalizedStringKey, rows: RowsIcon.Rows, over: Bool = false, lit: Bool, action: @escaping () -> Void) {
        self.title = title
        self.rows = rows
        self.over = over
        self.lit = lit
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            RowsIcon(rows: rows, over: over)
                .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .foregroundStyle(lit ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                .frame(width: 22, height: 20)
                .frame(width: 38, height: 34)
                .background(lit ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(lit ? .isSelected : [])
        .help(title)
    }
}

/// Three rows of a fill, the way they go: straight across, or in arcs,
/// chevrons or waves (`over`: the other way up).
nonisolated struct RowsIcon: Shape {
    enum Rows: Equatable {
        case straight
        case shape(RowShape)
    }

    var rows: Rows
    var over = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // How far a row rises from its ends to its middle (down, the
        // other way up).
        let rise = rect.height * 0.2 * (over ? -1 : 1)
        for step in [-1.0, 0.0, 1.0] {
            let y = rect.midY + step * rect.height * 0.3
            let (from, to) = (CGPoint(x: rect.minX, y: y), CGPoint(x: rect.maxX, y: y))
            switch rows {
            case .straight:
                path.move(to: from)
                path.addLine(to: to)
            case .shape(.arc):
                path.move(to: CGPoint(x: from.x, y: y + rise / 2))
                path.addQuadCurve(to: CGPoint(x: to.x, y: y + rise / 2), control: CGPoint(x: rect.midX, y: y - 1.5 * rise))
            case .shape(.peak):
                path.move(to: CGPoint(x: from.x, y: y + rise / 2))
                path.addLine(to: CGPoint(x: rect.midX, y: y - rise / 2))
                path.addLine(to: CGPoint(x: to.x, y: y + rise / 2))
            case .shape(.wave):
                path.move(to: from)
                path.addCurve(
                    to: to,
                    control1: CGPoint(x: rect.minX + rect.width / 3, y: y - 2 * rise),
                    control2: CGPoint(x: rect.maxX - rect.width / 3, y: y + 2 * rise)
                )
            }
        }
        return path
    }
}
