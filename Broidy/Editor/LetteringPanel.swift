import SwiftUI
import BroidyCore

/// Down the right side with the type tool: a text and how it's set, as
/// ZigZag's Lettering panel has it. It's the text picked that's set (and
/// sewn again at each change); with none picked, the next one to be put
/// on the cloth, by a tap there or from here.
struct LetteringPanel: View {
    let model: DesignModel
    @Bindable var settings: AppSettings
    let onClose: () -> Void
    @State private var choosingFont = false
    /// Which of the fonts there are to pick from: stays as it was set
    /// while the panel is open.
    @State private var fontKinds = FontKinds.all
    @State private var choosingThread = false
    /// The pair of letters whose kerning shows: the one before this
    /// character.
    @State private var pair = 1
    @FocusState private var typing: Bool

    private var text: TextSettings { model.lettering }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Lettering")
                    .font(.title3.weight(.bold))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(.quaternary, in: Circle())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close")
            }
            .padding(.leading, 18)
            .padding(.trailing, 6)
            .padding(.vertical, 4)

            Divider()

            ScrollView {
                VStack(spacing: 2) {
                    rows
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .scrollBounceBehavior(.basedOnSize)

            if model.pickedText == nil {
                Divider()
                VStack(spacing: 6) {
                    Button {
                        typing = false
                        model.addText()
                    } label: {
                        Label("Add to Design", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(text.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Text("Or tap the cloth where the text goes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .frame(width: SidePanel.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lettering-panel")
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
        .onChange(of: typing) { _, typing in
            model.typingText = typing
            // However much was typed, it's one change to undo.
            if !typing {
                model.endAdjusting()
            }
        }
        // (A tap on the cloth while typing: done typing.)
        .onChange(of: model.typingText) { _, still in
            if !still {
                typing = false
            }
        }
        .onDisappear { model.typingText = false }
    }

    @ViewBuilder private var rows: some View {
        SettingRow(title: "Text") {
            TextField("Your text", text: Binding(get: { text.text }, set: { typed in
                model.adjustLettering { $0.text = typed }
            }), axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($typing)
                .accessibilityIdentifier("lettering-text")
        }
        SettingRow(title: "Font") {
            Button {
                choosingFont = true
            } label: {
                HStack {
                    Text(verbatim: text.family)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Font")
            .accessibilityValue(Text(verbatim: text.family))
            .popover(isPresented: $choosingFont, arrowEdge: .trailing) {
                FontPicker(chosen: text.family, kinds: $fontKinds) { family in
                    model.setLetteringFont(family)
                    choosingFont = false
                }
            }
        }
        SettingRow(title: "Style") {
            HStack(spacing: 6) {
                mark("Bold", on: text.bold) { model.setLettering { $0.bold.toggle() } } label: {
                    Text(verbatim: "B").font(.system(size: 16, weight: .heavy))
                }
                mark("Italic", on: text.italic) { model.setLettering { $0.italic.toggle() } } label: {
                    Text(verbatim: "I").font(.system(size: 16, weight: .semibold, design: .serif)).italic()
                }
                Button {
                    choosingThread = true
                } label: {
                    Circle()
                        .fill(model.letteringThread.color)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 1))
                        .frame(width: 26, height: 26)
                        .frame(width: 38, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Thread color")
                .popover(isPresented: $choosingThread, arrowEdge: .trailing) {
                    ThreadPicker(
                        thread: Binding(get: { model.letteringThread }, set: { model.setLetteringThread($0) }),
                        settings: settings
                    ) {}
                }
                Spacer(minLength: 0)
            }
        }
        length("Height", \.sizeMm, in: 3...40, step: 0.5)
        length("Tracking", \.spacingMm, in: -1...5, step: 0.1)
        kerning
        if text.text.contains(where: \.isNewline) {
            number("Leading", value: text.leading, in: 0.5...5, shown: String(format: "%.2f ×", text.leading)) { to in
                model.adjustLettering { $0.leading = (to * 20).rounded() / 20 }
            }
        }
        // Stretched (by the handles of its frame, say): how much, and a
        // way back to the font's own shape.
        if text.path == nil, text.hScale != 100 || text.vScale != 100 {
            HStack(spacing: 4) {
                number("Width", value: text.hScale, in: 50...200, shown: "\(Int(text.hScale.rounded()))%") { to in
                    model.adjustLettering { $0.hScale = to.rounded() }
                }
                Button("Reset") {
                    model.setLettering {
                        $0.hScale = 100
                        $0.vScale = 100
                    }
                }
                .font(.footnote)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
        }
        SettingRow(title: "Align") {
            HStack(spacing: 6) {
                ForEach([TextAlign.left, .center, .right], id: \.self) { align in
                    mark(Self.name(of: align), on: text.align == align) {
                        model.setLettering { $0.align = align }
                    } label: {
                        Image(systemName: Self.symbol(of: align)).font(.system(size: 15, weight: .semibold))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        baseline
        SettingRow(title: "Stitch") {
            SideBySideOrMenu(
                "Stitch", selection: Binding(get: { model.letteringKind }, set: { model.setLetteringKind($0) }),
                ways: [(.satin, "Satin"), (.fill, "Fill"), (.running, "Run")], identifier: "lettering-stitch"
            )
        }
    }

    /// The room between a pair of letters, more or less than the font
    /// gives them: which pair, and how much.
    @ViewBuilder private var kerning: some View {
        let letters = Array(text.text)
        if letters.count >= 2 {
            let at = min(max(pair, 1), letters.count - 1)
            number("Kern", value: text.kern(at: at), in: -3...3, shown: model.unit.text(mm: text.kern(at: at), places: 2)) { to in
                model.adjustLettering { $0.setKern((to * 20).rounded() / 20, at: at) }
            }
            SettingRow(title: "Pair") {
                HStack(spacing: 4) {
                    Button {
                        pair = at <= 1 ? letters.count - 1 : at - 1
                    } label: {
                        Image(systemName: "chevron.left").frame(width: 34, height: 34)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .accessibilityLabel("Previous pair")
                    Text(verbatim: Self.shown(letters[at - 1]) + " " + Self.shown(letters[at]))
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44)
                        .accessibilityIdentifier("kern-pair")
                    Button {
                        pair = at >= letters.count - 1 ? 1 : at + 1
                    } label: {
                        Image(systemName: "chevron.right").frame(width: 34, height: 34)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .accessibilityLabel("Next pair")
                    Spacer(minLength: 0)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private static func shown(_ letter: Character) -> String {
        letter.isNewline ? "⏎" : letter == " " ? "␣" : String(letter)
    }

    /// What the text's letters stand on: a straight line, an arc (over
    /// the top of it or under the bottom), or a path it was put on.
    @ViewBuilder private var baseline: some View {
        if text.path != nil {
            SettingRow(title: "Baseline") {
                Text("On a path")
                    .font(.subheadline)
                Spacer(minLength: 4)
                Button("Straighten") { model.straightenLettering() }
                    .font(.footnote)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .help("Take the text off its path")
            }
            let (from, to) = (text.pathStart * 100, (text.pathEnd ?? 1) * 100)
            number("Start", value: from, in: 0...100, shown: "\(Int(from.rounded()))%") { start in
                model.adjustLettering {
                    $0.pathStart = start.rounded() / 100
                    if !$0.pathClosed, let end = $0.pathEnd, end < $0.pathStart {
                        $0.pathEnd = $0.pathStart
                    }
                }
            }
            number("End", value: to, in: 0...100, shown: "\(Int(to.rounded()))%") { end in
                model.adjustLettering {
                    $0.pathEnd = $0.pathClosed ? end.rounded() / 100 : max(end.rounded() / 100, $0.pathStart)
                }
            }
            SettingRow(title: "Side") {
                Toggle("Flip", isOn: Binding(get: { text.pathFlip }, set: { _ in
                    model.setLettering {
                        // (Where it is along the path, from its other end.)
                        let (start, end) = ($0.pathStart, $0.pathEnd ?? 1)
                        $0.pathFlip.toggle()
                        $0.pathStart = min(max(1 - end, 0), 1)
                        $0.pathEnd = min(max(1 - start, 0), 1)
                    }
                }))
                .font(.subheadline)
                .help("Letters on the other side of the path")
            }
        } else {
            let way = text.arcMm > 0 ? 1 : text.arcMm < 0 ? -1 : 0
            SettingRow(title: "Baseline") {
                Picker("Baseline", selection: Binding(get: { way }, set: { to in
                    model.setLettering { $0.arcMm = Double(to) * ($0.arcMm == 0 ? 20 : abs($0.arcMm)) }
                })) {
                    Text("Straight").tag(0)
                    Text("Arc Over").tag(1)
                    Text("Arc Under").tag(-1)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityIdentifier("lettering-baseline")
                Spacer(minLength: 0)
            }
            if way != 0 {
                number("Radius", value: abs(text.arcMm), in: 8...80, shown: model.unit.text(mm: abs(text.arcMm), places: 1)) { to in
                    model.adjustLettering { $0.arcMm = Double(way) * (to * 2).rounded() / 2 }
                }
            }
            // On a path: the text picked, and the next object tapped.
            if model.pickedText != nil {
                SettingRow(title: "") {
                    Button {
                        model.pickingTextPath.toggle()
                        if model.pickingTextPath {
                            model.tool = .type
                        }
                    } label: {
                        Label(
                            model.pickingTextPath ? "Tap the path it should follow" : "Put on a Path",
                            systemImage: "point.topleft.down.to.point.bottomright.curvepath"
                        )
                        .font(.footnote.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(model.pickingTextPath ? .orange : nil)
                    .accessibilityIdentifier("lettering-path")
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private static func name(of align: TextAlign) -> LocalizedStringKey {
        switch align {
        case .left: "Align Left"
        case .center: "Align Center"
        case .right: "Align Right"
        }
    }

    private static func symbol(of align: TextAlign) -> String {
        switch align {
        case .left: "text.alignleft"
        case .center: "text.aligncenter"
        case .right: "text.alignright"
        }
    }

    /// A button that's on or off, marked while it's on.
    private func mark<Label: View>(
        _ title: LocalizedStringKey, on: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .foregroundStyle(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                .frame(width: 38, height: 34)
                .background(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A length of the text's, in the design's unit. (What's kept is mm.)
    private func length(
        _ title: LocalizedStringKey, _ setting: WritableKeyPath<TextSettings, Double>, in range: ClosedRange<Double>, step: Double
    ) -> some View {
        let value = text[keyPath: setting]
        return number(title, value: value, in: range, shown: model.unit.text(mm: value, places: 1)) { to in
            let stepped = ((to / step).rounded() * step * 100).rounded() / 100
            model.adjustLettering { $0[keyPath: setting] = stepped }
        }
    }

    /// A number of the text's: a slider, and what it's at. However far
    /// it's dragged, it's one change.
    private func number(
        _ title: LocalizedStringKey, value: Double, in range: ClosedRange<Double>, shown: String,
        set: @escaping @MainActor (Double) -> Void
    ) -> some View {
        SliderRow(
            title: title, value: value,
            // (Room for what it's set to, should that be past the usual ends.)
            range: min(range.lowerBound, value)...max(range.upperBound, value),
            shown: shown, set: set
        ) {
            model.endAdjusting()
        }
    }
}

/// Which fonts the font picker lists: all there are, only the ones made
/// for embroidery (single lines, sewn as a running stitch), or only the
/// others (outlines, sewn as satin).
private enum FontKinds: Hashable {
    case all, run, satin

    func takes(_ font: Lettering.Font) -> Bool {
        switch self {
        case .all: true
        case .run: font.embroidery
        case .satin: !font.embroidery
        }
    }
}

/// The fonts there are, to pick one: found by typing some of its name,
/// all of them or only those of a kind. The ones made for embroidery say
/// so.
private struct FontPicker: View {
    let chosen: String
    @Binding var kinds: FontKinds
    let pick: (String) -> Void
    @State private var search = ""

    private var found: [Lettering.Font] {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        return Lettering.fonts.filter {
            kinds.takes($0) && (wanted.isEmpty || $0.family.localizedCaseInsensitiveContains(wanted))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search fonts", text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("font-search")
                .padding([.horizontal, .top], 12)
            Picker("Fonts", selection: $kinds) {
                Text("All").tag(FontKinds.all)
                Text("Run").tag(FontKinds.run)
                Text("Satin").tag(FontKinds.satin)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("font-kinds")
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            List(found) { font in
                Button {
                    pick(font.family)
                } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: font.family)
                            .lineLimit(1)
                        if font.embroidery {
                            RunningIcon()
                                .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round, dash: [3, 3]))
                                .foregroundStyle(.tint)
                                .frame(width: 20, height: 12)
                                .accessibilityLabel("Made for embroidery")
                        }
                        Spacer(minLength: 4)
                        if font.family.caseInsensitiveCompare(chosen) == .orderedSame {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(.tint)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("font-\(font.family)")
            }
            .listStyle(.plain)
        }
        .frame(width: 300, height: 460)
    }
}
