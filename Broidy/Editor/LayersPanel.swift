import SwiftUI
import BroidyCore

/// Down the right side of the editor: what's in the design, in the order
/// it's sewn. Tapping one picks it out on the cloth, alone; its check
/// picks it with the others checked, or lets it go; its eye takes it off
/// the cloth, and its lock keeps the arrow from moving it. Swiped to the
/// left, a layer offers to be deleted (unless it's locked) or copied. As
/// tall as it's given room for, however few its layers.
struct LayersPanel: View {
    let model: DesignModel
    /// Something's to be added to the design: the button beside the one
    /// that closes the panel.
    let onAdd: (LayerAddition) -> Void
    let onClose: () -> Void
    /// The layer being given another name: tapped twice.
    @State private var renaming: StitchObject.ID?
    /// The list of what's likely to go wrong is open.
    @State private var showingIssues = false
    /// The layer an issue was about, to bring into sight.
    @State private var shown: StitchObject.ID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // (A little smaller where there isn't room for it and the
                // buttons beside it, in a language of longer words.)
                Text("Layers")
                    .font(.title3.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                // Something's likely to go wrong when it's sewn: a sign
                // that opens the list of what.
                if let worst = model.issues.worst {
                    Button {
                        showingIssues = true
                    } label: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(worst.color)
                            .frame(width: 30, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Issues")
                    .accessibilityValue(Text(verbatim: "\(model.issues.count)"))
                    .accessibilityIdentifier("layers-issues")
                    .transition(.opacity)
                }
                // What there is to add to the design from elsewhere.
                Menu {
                    Button {
                        onAdd(.photo)
                    } label: {
                        Label("Photo…", systemImage: "photo")
                        Text("From your photo library")
                    }
                    .accessibilityIdentifier("add-photo")
                    Button {
                        onAdd(.file)
                    } label: {
                        Label("File…", systemImage: "folder")
                        Text("An SVG drawing or a picture")
                    }
                    .accessibilityIdentifier("add-file")
                } label: {
                    // (Said in a word, and in the accent color: nothing
                    // like the round grey button beside it, which closes.)
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Add")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(.tint, in: Capsule())
                    .frame(height: 44)
                    .padding(.trailing, 4)
                    .contentShape(Rectangle())
                }
                // (All of its word, whatever else is in the row.)
                .fixedSize()
                .accessibilityLabel("Add")
                .accessibilityIdentifier("layers-add")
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

            if model.isEmpty {
                Text("Nothing drawn yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(28)
                Spacer(minLength: 0)
            } else {
                // Scrolling once they don't fit.
                ScrollViewReader { list in
                    List {
                        rows
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .environment(\.defaultMinListRowHeight, 0)
                    .frame(maxHeight: .infinity)
                    // The layer an issue was about, where it can be seen.
                    .onChange(of: shown) { _, id in
                        guard let id else { return }
                        withAnimation { list.scrollTo(id, anchor: .center) }
                        shown = nil
                    }
                }
            }
        }
        .animation(.default, value: model.issues.worst)
        .sheet(isPresented: $showingIssues) {
            IssuesSheet(model: model) { issue in
                model.show(issue)
                shown = issue.object
            }
        }
        .frame(width: SidePanel.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("layers-panel")
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
    }

    private var rows: some View {
        ForEach(Array(model.objects.enumerated()), id: \.element.id) { index, object in
            let picked = model.selection.contains(object.id)
            HStack(spacing: 0) {
                Button {
                    model.select(object.id)
                } label: {
                    // (Its sign, where something's likely to go wrong with it.)
                    LayerRow(
                        number: index + 1, object: object, picked: picked, counted: true,
                        flag: model.issues.filter { $0.object == object.id }.worst
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
                // Tapped twice, it's given another name: typed, beside it.
                .simultaneousGesture(TapGesture(count: 2).onEnded { renaming = object.id })
                .popover(
                    isPresented: Binding(get: { renaming == object.id }, set: { if !$0 { renaming = nil } }),
                    arrowEdge: .trailing
                ) {
                    LayerName(name: object.name) { name in
                        model.rename(object.id, to: name)
                        renaming = nil
                    }
                }
                // Its check: on, it's one of the ones picked (as many as
                // are checked); off, it isn't.
                Button {
                    model.togglePicked(object.id)
                } label: {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(picked ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                        .frame(width: 34, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(picked ? "Deselect \(object.name)" : "Select \(object.name)")
                .accessibilityAddTraits(picked ? .isSelected : [])
                .accessibilityIdentifier("layer-check-\(index + 1)")
                LayerSwitch(
                    symbol: object.hidden ? "eye.slash" : "eye",
                    isOn: object.hidden,
                    title: object.hidden ? "Show \(object.name)" : "Hide \(object.name)"
                ) {
                    model.setHidden(!object.hidden, for: object.id)
                }
                LayerSwitch(
                    symbol: object.locked ? "lock.fill" : "lock.open",
                    isOn: object.locked,
                    title: object.locked ? "Unlock \(object.name)" : "Lock \(object.name)"
                ) {
                    model.setLocked(!object.locked, for: object.id)
                }
            }
            .padding(.trailing, 4)
            .background(picked ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.clear))
            .overlay(alignment: .bottom) {
                if index < model.objects.count - 1 {
                    Divider()
                        .padding(.leading, 18)
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                // A locked layer stays.
                if !object.locked {
                    Button(role: .destructive) {
                        model.remove(object.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                            .labelStyle(.iconOnly)
                    }
                    // Red, not the app's blue.
                    .tint(.red)
                }
                Button {
                    model.copy(object.id)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .labelStyle(.iconOnly)
                }
            }
        }
    }
}

/// What the panel's button adds to a design: a photo from the library, to
/// sew by its light and dark; or a file from the tablet's folders, a
/// drawing whose shapes are sewn or a picture to sew as a photo.
enum LayerAddition {
    case photo, file
}

/// The eye or the lock of a layer: plain while it's off, tinted once it's on.
private struct LayerSwitch: View {
    let symbol: String
    let isOn: Bool
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

/// A layer's name, to type another: kept as the field is left by its
/// return key, or by the button beside it.
private struct LayerName: View {
    let keep: (String) -> Void
    @State private var typed: String
    @FocusState private var typing: Bool

    init(name: String, keep: @escaping (String) -> Void) {
        self.keep = keep
        _typed = State(initialValue: name)
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("Name", text: $typed)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($typing)
                .onSubmit { keep(typed) }
                .accessibilityIdentifier("layer-name")
            Button("Done") { keep(typed) }
                .fontWeight(.semibold)
                .accessibilityIdentifier("layer-name-done")
        }
        .padding(14)
        .frame(width: 300)
        .presentationCompactAdaptation(.popover)
        .onAppear { typing = true }
    }
}

/// A layer: where it comes in the sewing, its thread, a picture of it, its
/// name and how many stitches it is. Faded while it's hidden.
struct LayerRow: View {
    let number: Int
    let object: StitchObject
    let picked: Bool
    /// How many stitches it is, as the number alone: with room beside it
    /// for the sign of an issue.
    var counted = false
    /// Something's likely to go wrong with it when it's sewn: how
    /// serious the worst of it is.
    var flag: IssueLevel?

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(object.thread.color)
                .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
                .frame(width: 5, height: 42)
            Text(verbatim: "\(number)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 20, alignment: .trailing)
            picture
                .frame(width: 44, height: 44)
                .background(Color(red: 0.945, green: 0.937, blue: 0.918), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .opacity(object.hidden ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 2) {
                // Its name on a line, or a little smaller to be, or else
                // on two: one long for the room the row's buttons leave
                // it, as Portuguese's "Preenchimento 1".
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: object.name).font(.headline).lineLimit(1)
                    Text(verbatim: object.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(verbatim: object.name).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                }
                HStack(spacing: 5) {
                    if counted {
                        // (Still said as so many stitches, read aloud.)
                        Text(object.stitches.count, format: .number)
                            .accessibilityLabel("\(object.stitches.count) stitches")
                    } else {
                        Text("\(object.stitches.count) stitches")
                    }
                    if let flag {
                        // (As tall as nothing, as the row sees it: it
                        // comes and goes without the row moving.)
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(flag.color)
                            .fixedSize()
                            .frame(height: 0)
                            .accessibilityHidden(true)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .opacity(object.hidden ? 0.4 : 1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(flag.map { _ in Text("Has issues") } ?? Text(verbatim: ""))
    }

    /// The object's stitches, fitted to the picture.
    private var picture: some View {
        Canvas { context, size in
            let box = object.bounds
            guard !box.isNull, object.stitches.count >= 2 else { return }
            let room = CGSize(width: size.width - 12, height: size.height - 12)
            let scale = min(room.width / max(box.width, 0.1), room.height / max(box.height, 0.1))
            let strands = object.strands {
                CGPoint(
                    x: size.width / 2 + ($0.x - box.midX) * scale,
                    y: size.height / 2 + ($0.y - box.midY) * scale
                )
            }
            for strand in strands {
                context.stroke(strand.line, with: .color(strand.color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
