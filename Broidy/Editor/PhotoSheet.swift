import SwiftUI
import BroidyCore

/// A picture about to be sewn as a photo: how it will look in thread, and
/// how wide it is, the way it's sewn (Flash's rows, with which way they
/// run and how close they are; or Reef's one wandering line, with how it
/// goes, how close its loops are and how its features stand out), its
/// contrast, the cloth it's for and whether its background is sewn. Placed,
/// it's an object in the middle of the hoop, to move and size, and to set
/// otherwise in the panel of stitches.
struct PhotoSheet: View {
    let model: DesignModel
    let photo: PhotoSource
    @Environment(\.dismiss) private var dismiss
    @State private var width: Double
    @State private var settings: StitchSettings
    /// The photo as it's sewn now, a piece of thread at a time (mm, about
    /// its middle): none yet, or nothing to sew of it this way.
    @State private var lines: [[CGPoint]] = []
    @State private var tried = false
    @State private var showingOriginal = false
    /// How far apart the other style's rows, or loops, were left: each
    /// keeps its own while the other is tried.
    @State private var otherSpacing: Double?

    init(model: DesignModel, photo: PhotoSource) {
        self.model = model
        self.photo = photo
        _width = State(initialValue: Photo.width(aspect: photo.aspect, hoopWidth: model.hoop.width, hoopHeight: model.hoop.height))
        _settings = State(initialValue: Photo.usual(onDark: model.cloth.isDark))
    }

    /// All that what's sewn depends on.
    private struct Asked: Equatable {
        var width: Double
        var settings: StitchSettings
    }

    private var dark: Bool { settings.darkFabric == true }
    private var bare: Bool { settings.removeBackground == true }
    private var reef: Bool { settings.reef == true }
    private var thread: ThreadColor { Photo.thread(onDark: dark) }
    private var stitches: Int { lines.reduce(0) { $0 + $1.count } }

    /// The cloth it's shown on: the design's, where that's the kind the
    /// photo is set for; a dark one or a light one otherwise (a light
    /// thread on light cloth wouldn't show).
    private var cloth: Color {
        model.cloth.isDark == dark ? model.cloth.color : (dark ? Cloth.black : Cloth.natural).color
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    picture
                    if photo.original != nil {
                        Picker("Preview", selection: $showingOriginal) {
                            Text("Stitched").tag(false)
                            Text("Original").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 280)
                        .accessibilityIdentifier("photo-shown")
                    }
                    Group {
                        if tried, lines.isEmpty {
                            Text("There's nothing to sew of this photo as it's set.")
                                .foregroundStyle(.red)
                        } else {
                            Text("\(stitches) stitches")
                                + Text(verbatim: " · \(model.unit.text(mm: width, places: 1)) × \(model.unit.text(mm: width * photo.aspect, places: 1))")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("photo-stitches")

                    VStack(spacing: 0) {
                        let widths = Photo.widths(aspect: photo.aspect, hoopWidth: model.hoop.width, hoopHeight: model.hoop.height)
                        SliderRow(title: "Width", value: width, range: widths, shown: model.unit.text(mm: width, places: 1)) { to in
                            width = (to * 2).rounded() / 2
                        } done: {}
                        // The way it's sewn (their own names, in any
                        // language), then what there is to set of that way.
                        SettingRow(title: "Style") {
                            Picker("Style", selection: Binding(get: { reef }, set: { to in
                                guard to != reef else { return }
                                settings.reef = to ? true : nil
                                (settings.spacingMm, otherSpacing) = (otherSpacing, settings.spacingMm)
                            })) {
                                Text("Flash").tag(false)
                                Text("Reef").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityIdentifier("photo-style")
                        }
                        if reef {
                            SettingRow(title: "Line") {
                                Picker("Line", selection: Binding(get: { settings.maze == true }, set: { settings.maze = $0 ? true : nil })) {
                                    Text("Coral").tag(false)
                                    Text("Maze").tag(true)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .accessibilityIdentifier("photo-line")
                            }
                            SliderRow(
                                title: "Spacing", value: settings.spacingMm ?? Photo.loops, range: Photo.loopSpacings,
                                shown: model.unit.text(mm: settings.spacingMm ?? Photo.loops, places: 2)
                            ) { to in
                                settings.spacingMm = (to * 20).rounded() / 20
                            } done: {}
                            let detail = settings.detail ?? Photo.detail
                            SliderRow(title: "Detail", value: detail, range: Photo.details, shown: detail.formatted(.number.precision(.fractionLength(1)))) { to in
                                settings.detail = (to * 10).rounded() / 10
                            } done: {}
                        } else {
                            SliderRow(title: "Angle", value: settings.angle ?? 0, range: -90...90, shown: "\(Int((settings.angle ?? 0).rounded()))°") { to in
                                settings.angle = to.rounded()
                            } done: {}
                            SliderRow(
                                title: "Spacing", value: settings.spacingMm ?? Photo.spacing, range: Photo.spacings,
                                shown: model.unit.text(mm: settings.spacingMm ?? Photo.spacing, places: 2)
                            ) { to in
                                settings.spacingMm = (to * 20).rounded() / 20
                            } done: {}
                        }
                        SliderRow(title: "Contrast", value: settings.contrast ?? 0, range: -100...100, shown: "\(Int((settings.contrast ?? 0).rounded()))") { to in
                            settings.contrast = to.rounded()
                        } done: {}
                        SettingRow(title: "Fabric") {
                            Picker("Fabric", selection: Binding(get: { dark }, set: { settings.darkFabric = $0 ? true : nil })) {
                                Text("Light").tag(false)
                                Text("Dark").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityIdentifier("photo-fabric")
                        }
                        SettingRow(title: "Remove background", wide: true) {
                            Spacer(minLength: 0)
                            Toggle("Remove background", isOn: Binding(get: { bare }, set: { settings.removeBackground = $0 ? true : nil }))
                                .labelsHidden()
                                .accessibilityIdentifier("photo-background")
                        }
                        if bare {
                            let tolerance = settings.tolerance ?? Photo.tolerance
                            SliderRow(title: "Tolerance", value: tolerance, range: 0...1, shown: "\(Int((tolerance * 100).rounded()))%") { to in
                                settings.tolerance = (to * 100).rounded() / 100
                            } done: {}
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
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Place") {
                        if model.addPhoto(photo, width: width, settings: settings, thread: thread) {
                            dismiss()
                        } else {
                            (lines, tried) = ([], true)
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(tried && lines.isEmpty)
                    .accessibilityIdentifier("photo-place")
                }
            }
        }
        // (Tall enough for the picture and all there is to set under it.)
        .presentationSizing(.page)
        // Sewn again at each change: off the main thread (a large photo
        // with close rows takes a moment), the latest asked for kept.
        .task(id: Asked(width: width, settings: settings)) {
            let (photo, settings, rgb) = (photo, settings, thread.rgb)
            let frame = Photo.frame(width: width, aspect: photo.aspect)
            let made = await Task.detached(priority: .userInitiated) {
                Photo.lines(of: photo, frame: frame, settings: settings, thread: rgb)
            }.value
            guard !Task.isCancelled else { return }
            (lines, tried) = (made, true)
        }
    }

    /// The photo as it's sewn, on its cloth; or the picture it's sewn from.
    private var picture: some View {
        let (lines, width, height, color) = (lines, width, width * photo.aspect, thread.color)
        return ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(showingOriginal ? Color(white: 0.5).opacity(0.15) : cloth)
            if showingOriginal, let original = photo.original {
                Image(uiImage: original)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(14)
            } else {
                Canvas { context, size in
                    guard width > 0, height > 0 else { return }
                    let scale = min((size.width - 28) / width, (size.height - 28) / height)
                    var thread = Path()
                    for line in lines {
                        thread.addLines(line.map { CGPoint(x: size.width / 2 + $0.x * scale, y: size.height / 2 + $0.y * scale) })
                    }
                    context.stroke(
                        thread, with: .color(color),
                        style: StrokeStyle(lineWidth: max(ThreadLayer.threadWidth * scale, 0.7), lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }
        .frame(height: 400)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.black.opacity(0.08), lineWidth: 0.5))
        .accessibilityElement()
        .accessibilityLabel(showingOriginal ? "Original" : "Stitched")
        .accessibilityIdentifier("photo-preview")
    }
}
