import SwiftUI
import BroidyCore

/// Down the right side of the editor: the kinds of stitch. Tapping one sews
/// what's picked that way, and under them is how that kind is sewn, to set.
/// As tall as it's given room for, however little there is to set.
struct StitchPanel: View {
    let model: DesignModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Stitch")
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

            // Scrolling once it doesn't all fit.
            ScrollView {
                VStack(spacing: 0) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(StitchType.allCases) { type in
                            tile(type)
                        }
                    }
                    .padding(12)

                    if model.motifPair != nil {
                        // A drawing picked with shapes: theirs to repeat.
                        VStack(spacing: 6) {
                            Button {
                                model.useAsMotif()
                            } label: {
                                Label("Use as Motif", systemImage: "square.grid.3x3")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .accessibilityIdentifier("use-as-motif")
                            Text("The line picked is repeated over the shapes picked with it, in rows of running stitch.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                    }

                    if model.selection.isEmpty {
                        Text("Select an object to change its stitch.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                    } else if let settings = model.selectionSettings, model.canChangeSelection, settings.kind != .manual {
                        Divider()
                        StitchSettingsForm(model: model, settings: settings)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .onDisappear { model.endAdjusting() }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: .infinity)
        }
        .frame(width: SidePanel.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stitch-panel")
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
    }

    /// A kind of stitch: its picture and its name. Marked when it's how
    /// what's picked is sewn; faint when there's nothing to sew that way.
    private func tile(_ type: StitchType) -> some View {
        let chosen = type.kind != nil && type.kind == model.selectionKind
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return Button {
            if let kind = type.kind {
                model.setStitch(kind, for: model.selection)
            }
        } label: {
            VStack(spacing: 5) {
                StitchTypeIcon(type: type)
                    .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                    .frame(width: 30, height: 22)
                // (Smaller, a name that's long for a tile: Portuguese's
                // "Preenchimento".)
                Text(type.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(chosen ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.quaternary.opacity(0.5)), in: shape)
            .overlay(shape.strokeBorder(.tint, lineWidth: chosen ? 1.5 : 0))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // (A photo is sewn as a photo, and as nothing else.)
        .disabled(type.kind == nil || !model.canChangeSelection || model.photoPicked)
        .opacity(type.kind == nil || !model.canChangeSelection || model.photoPicked ? 0.4 : 1)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A small picture of a kind of stitch, to be stroked.
nonisolated struct StitchTypeIcon: Shape {
    let type: StitchType

    func path(in rect: CGRect) -> Path {
        /// A place in the picture, as shares of its width and height.
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        let unit = min(rect.width, rect.height)
        func ring(_ radius: CGFloat, about center: CGPoint) -> CGRect {
            CGRect(x: center.x - radius * unit, y: center.y - radius * unit, width: 2 * radius * unit, height: 2 * radius * unit)
        }
        var path = Path()
        func line(_ points: [CGPoint]) {
            path.addLines(points)
        }
        switch type {
        case .fill:
            // Rows of stitches, each row's set off from the last, as bricks are.
            for (row, y) in [0.14, 0.38, 0.62, 0.86].enumerated() {
                let dashes: [(CGFloat, CGFloat)] = row.isMultiple(of: 2)
                    ? [(0.04, 0.30), (0.38, 0.62), (0.70, 0.96)]
                    : [(0.04, 0.13), (0.21, 0.46), (0.54, 0.79), (0.87, 0.96)]
                for (from, to) in dashes {
                    line([at(from, y), at(to, y)])
                }
            }
        case .satin:
            path = SatinIcon().path(in: rect)
        case .run:
            path = RunningIcon().path(in: rect)
        case .contour:
            // Rings, one inside the next, to the middle.
            for radius in [0.46, 0.28, 0.09] {
                path.addEllipse(in: ring(radius, about: at(0.5, 0.5)))
            }
        case .blanket:
            // An edge, with a stitch standing off it every so far.
            line([at(0.06, 0.82), at(0.94, 0.82)])
            for x in [0.06, 0.28, 0.5, 0.72, 0.94] {
                line([at(x, 0.82), at(x, 0.18)])
            }
        case .applique:
            // A patch, sewn down inside its edge.
            path.addRoundedRect(in: CGRect(origin: at(0.14, 0.04), size: CGSize(width: rect.width * 0.72, height: rect.height * 0.92)), cornerSize: CGSize(width: 3, height: 3))
            path.addRect(CGRect(origin: at(0.32, 0.28), size: CGSize(width: rect.width * 0.36, height: rect.height * 0.44)))
        case .meander:
            // A line that wanders.
            path.move(to: at(0.05, 0.85))
            path.addCurve(to: at(0.36, 0.5), control1: at(0.02, 0.05), control2: at(0.36, 0.0))
            path.addCurve(to: at(0.62, 0.45), control1: at(0.36, 1.0), control2: at(0.62, 1.0))
            path.addCurve(to: at(0.95, 0.75), control1: at(0.62, -0.1), control2: at(0.95, 0.0))
        case .ripple:
            // A ring and the ring it spreads to.
            for radius in [0.46, 0.2] {
                path.addEllipse(in: ring(radius, about: at(0.5, 0.5)))
            }
        case .crossStitch:
            for (x, y) in [(0.3, 0.27), (0.7, 0.27), (0.3, 0.73), (0.7, 0.73)] {
                let arm = 0.15 * unit
                let center = at(x, y)
                line([CGPoint(x: center.x - arm, y: center.y - arm), CGPoint(x: center.x + arm, y: center.y + arm)])
                line([CGPoint(x: center.x - arm, y: center.y + arm), CGPoint(x: center.x + arm, y: center.y - arm)])
            }
        case .tartan:
            // Bands across and bands down.
            for band in [0.24, 0.4, 0.74] {
                line([at(0.1, band), at(0.9, band)])
                line([at(0.14 + band * 0.72, 0.04), at(0.14 + band * 0.72, 0.96)])
            }
        case .motif:
            // The same small shape, over and over, in rows.
            for (top, bottom) in [(0.14, 0.4), (0.6, 0.86)] {
                line((0...6).map { at(0.05 + 0.15 * CGFloat($0), $0.isMultiple(of: 2) ? bottom : top) })
            }
        case .manual:
            // Each stitch put where it's wanted.
            let stitches = [at(0.1, 0.78), at(0.36, 0.3), at(0.62, 0.68), at(0.9, 0.2)]
            line(stitches)
            for stitch in stitches {
                path.addEllipse(in: ring(0.09, about: stitch))
            }
        }
        return path
    }
}
