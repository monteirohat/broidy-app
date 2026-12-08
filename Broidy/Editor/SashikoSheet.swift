import SwiftUI
import BroidyCore

/// The fill picked about to be sewn as a sashiko: which of the patterns,
/// the kind of running stitch it's sewn in, how large it is, how long its
/// stitches are and how far it's turned; and how many stitches that
/// takes. Applied, the fill is sewn that way; one that's a sashiko
/// already is set otherwise.
struct SashikoSheet: View {
    let model: DesignModel
    @Environment(\.dismiss) private var dismiss
    @State private var settings: StitchSettings
    /// How many stitches it takes as it's set: not known yet, with none.
    @State private var stitches: Int?
    /// Each pattern drawn over a small box, for its picture.
    private let pictures: [SashikoPattern: [[CGPoint]]]

    /// The box a pattern's picture is of, mm, and how large it's drawn in
    /// it: three or so of it across.
    private static let pictured = CGSize(width: 27, height: 15)
    private static let picturedScale = 8.0

    init(model: DesignModel) {
        self.model = model
        _settings = State(initialValue: model.sashikoSettings)
        pictures = Dictionary(uniqueKeysWithValues: Sashiko.patterns.map {
            ($0, Sashiko.drawn($0, over: Self.pictured, scale: Self.picturedScale))
        })
    }

    private var pattern: SashikoPattern { settings.sashiko ?? .asanoha }
    private var scale: Double { settings.cellMm ?? Sashiko.scale }
    private var length: Double { settings.lengthMm ?? Sashiko.length }
    private var angle: Double { settings.angle ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("The look of Japanese hand-stitching, laid out for the machine: the pattern is sewn along its lines in a running stitch, in one thread wherever its lines meet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    heading("Sashiko pattern")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                        ForEach(Sashiko.patterns, id: \.self) { tile($0) }
                    }

                    heading("Run")
                    Picker("Run", selection: Binding(get: { Sashiko.run(of: settings) }, set: { Sashiko.set($0, in: &settings) })) {
                        ForEach(Sashiko.Run.allCases) { run in
                            Text(run.title).tag(run)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityIdentifier("sashiko-run")

                    VStack(spacing: 0) {
                        SliderRow(title: "Scale", value: scale, range: Sashiko.scales, shown: model.unit.text(mm: scale, places: 1)) { to in
                            settings.cellMm = (to * 2).rounded() / 2
                        } done: {}
                        SliderRow(title: "Stitch length", value: length, range: Sashiko.lengths, shown: model.unit.text(mm: length, places: 1)) { to in
                            settings.lengthMm = (to * 10).rounded() / 10
                        } done: {}
                        SliderRow(title: "Angle", value: angle, range: 0...360, shown: "\(Int(angle.rounded()))°") { to in
                            settings.angle = to.rounded()
                        } done: {}
                    }

                    Group {
                        if stitches == 0 {
                            Text("There's nothing to sew of this pattern here.")
                                .foregroundStyle(.red)
                        } else {
                            Label {
                                Text("\(stitches ?? 0) stitches")
                            } icon: {
                                Image(systemName: "number")
                            }
                            .opacity(stitches == nil ? 0 : 1)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sashiko-stitches")

                    Text("Stitch length is how far apart the needle goes down along each line. The pattern looks the same on the cloth either way: what changes is how many stitches it takes, and how it sews.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Sashiko")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        model.setSashiko(settings)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(stitches == 0)
                    .accessibilityIdentifier("sashiko-apply")
                }
            }
        }
        .presentationSizing(.page)
        // Counted again at each change: off the main thread, the latest
        // asked for kept.
        .task(id: settings) {
            let (areas, settings) = (model.sashikoAreas, settings)
            let count = await Task.detached(priority: .userInitiated) {
                Sashiko.stitches(over: areas, settings: settings)
            }.value
            guard !Task.isCancelled else { return }
            stitches = count
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .textCase(.uppercase)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
    }

    /// A pattern, to choose: its picture and its name. Marked while it's
    /// the one chosen.
    private func tile(_ pattern: SashikoPattern) -> some View {
        let chosen = pattern == self.pattern
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let lines = pictures[pattern] ?? []
        return Button {
            settings.sashiko = pattern
        } label: {
            VStack(spacing: 6) {
                Canvas { context, size in
                    let scale = min(size.width / Self.pictured.width, size.height / Self.pictured.height)
                    let (dx, dy) = ((size.width - Self.pictured.width * scale) / 2, (size.height - Self.pictured.height * scale) / 2)
                    var path = Path()
                    for line in lines where line.count >= 2 {
                        path.addLines(line.map { CGPoint(x: dx + $0.x * scale, y: dy + $0.y * scale) })
                    }
                    context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                }
                .frame(height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(verbatim: Sashiko.name(pattern))
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(chosen ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: shape)
            .overlay(shape.strokeBorder(.tint, lineWidth: chosen ? 1.5 : 0))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: Sashiko.name(pattern)))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("sashiko-\(Sashiko.name(pattern).lowercased())")
    }
}

/// A small picture of a sashiko, to be stroked: one leaf of the hemp
/// leaf, a six-sided star.
nonisolated struct SashikoIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let reach = min(rect.width, rect.height) * 0.48
        func corner(_ k: Int, _ share: CGFloat = 1) -> CGPoint {
            let turn = CGFloat(k) * .pi / 3 - .pi / 2
            return CGPoint(x: center.x + reach * share * cos(turn), y: center.y + reach * share * sin(turn))
        }
        for k in 0..<6 {
            // Round it, out from its middle to each corner, and from the
            // middle of each of its six triangles to the two it's between.
            path.move(to: corner(k))
            path.addLine(to: corner(k + 1))
            path.move(to: center)
            path.addLine(to: corner(k))
            let turn = (CGFloat(k) + 0.5) * .pi / 3 - .pi / 2
            let inward = reach / CGFloat(3).squareRoot()
            let middle = CGPoint(x: center.x + inward * cos(turn), y: center.y + inward * sin(turn))
            path.move(to: corner(k))
            path.addLine(to: middle)
            path.addLine(to: corner(k + 1))
        }
        return path
    }
}
