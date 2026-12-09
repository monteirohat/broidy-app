import SwiftUI

/// In the bottom left corner, over the zoom bar: how the cloth is looked
/// at. Shut, it's one round button; that brings the bar out of it, to
/// the right, as the zoom bar comes out of its arrow: the grid, a dot at
/// each needle point, the jumps from one piece of thread to the next,
/// thread drawn as thread or flat; and what the design is previewed on:
/// the color of the cloth, and its weave.
struct LookBar: View {
    let model: DesignModel
    let settings: AppSettings
    /// The bar is out.
    @Binding var open: Bool
    @State private var choosingFabric = false

    var body: some View {
        HStack(spacing: 0) {
            ZoomButton(title: open ? "Hide view options" : "Show view options", symbol: "eye", isOn: open) {
                withAnimation(.snappy(duration: 0.25)) {
                    open.toggle()
                }
            }
            .accessibilityIdentifier("look-toggle")
            if open {
                HStack(spacing: 0) {
                    Divider()
                        .frame(height: 28)
                        .padding(.horizontal, 4)
                    ZoomButton(title: "Grid", symbol: "grid", isOn: model.grid != .off) { model.toggleGrid() }
                        .accessibilityIdentifier("look-grid")
                    ZoomButton(title: "Needle points", symbol: "circle.dotted", isOn: settings.showsNeedlePoints) {
                        settings.showsNeedlePoints.toggle()
                    }
                    .accessibilityIdentifier("look-needle-points")
                    ZoomButton(
                        title: "Jump stitches", symbol: "point.topleft.down.to.point.bottomright.curvepath", isOn: settings.showsJumps
                    ) {
                        settings.showsJumps.toggle()
                    }
                    .accessibilityIdentifier("look-jumps")
                    ZoomButton(title: "Realistic thread", symbol: "wand.and.sparkles", isOn: settings.realisticThread) {
                        settings.realisticThread.toggle()
                    }
                    .accessibilityIdentifier("look-realistic")
                    Divider()
                        .frame(height: 28)
                        .padding(.horizontal, 4)
                    // What it's previewed on: the cloth's color, and its
                    // weave.
                    Text("Preview on")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.leading, 6)
                        .padding(.trailing, 2)
                    ColorPicker(
                        "Fabric color",
                        selection: Binding(get: { model.cloth.color }, set: { model.setCloth(Cloth($0)) }),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                    .frame(width: 44, height: 44)
                    .accessibilityIdentifier("look-fabric-color")
                    Button {
                        choosingFabric = true
                    } label: {
                        FabricTile(weave: model.weave, cloth: model.cloth)
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.primary.opacity(0.22), lineWidth: 1))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Preview fabric")
                    .accessibilityValue(Weave.title(of: model.weave))
                    .accessibilityIdentifier("look-fabric")
                    .help("Preview fabric")
                    .popover(isPresented: $choosingFabric, arrowEdge: .bottom) {
                        FabricPicker(model: model)
                            .presentationCompactAdaptation(.popover)
                    }
                    .padding(.trailing, 4)
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        // (Round, shut: a button as wide as it's tall.)
        .floatingPanel()
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
    }
}

/// A weave as it looks in a cloth's color: one repeat of it, larger than
/// life, to tell one from another by. None: the color, with a line
/// across it.
struct FabricTile: View {
    let weave: Weave?
    let cloth: Cloth
    /// The tile, once it's made; and what it's a tile of.
    @State private var made: (image: CGImage, weave: Weave, cloth: Cloth)?

    private static let side = 128

    var body: some View {
        ZStack {
            cloth.color
            if let weave {
                if let image = made.flatMap({ $0.weave == weave && $0.cloth == cloth ? $0.image : nil })
                    ?? WeaveTiles.shared.ready(weave, on: cloth, side: Self.side) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                }
            } else {
                GeometryReader { room in
                    Path { path in
                        path.move(to: CGPoint(x: room.size.width * 0.12, y: room.size.height * 0.88))
                        path.addLine(to: CGPoint(x: room.size.width * 0.88, y: room.size.height * 0.12))
                    }
                    .stroke(.red, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
            }
        }
        .task(id: Wanted(weave: weave, cloth: cloth)) {
            guard let weave, let image = await WeaveTiles.shared.tile(weave, on: cloth, side: Self.side) else { return }
            made = (image, weave, cloth)
        }
        .accessibilityHidden(true)
    }

    private struct Wanted: Hashable {
        let weave: Weave?
        let cloth: Cloth
    }
}

/// The weaves there are to preview a design on, each a tile in the
/// cloth's color: the one it's on ringed. The first is none of them: the
/// cloth's color, flat.
struct FabricPicker: View {
    let model: DesignModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Preview fabric")
                .font(.headline)
                .accessibilityIdentifier("fabric-picker-title")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 10), count: 4), spacing: 10) {
                tile(nil)
                ForEach(Weave.all) { weave in
                    tile(weave)
                }
            }
        }
        .padding(16)
    }

    private func tile(_ weave: Weave?) -> some View {
        let chosen = weave == model.weave
        let title = Weave.title(of: weave)
        return Button {
            model.setWeave(weave)
        } label: {
            VStack(spacing: 4) {
                FabricTile(weave: weave, cloth: model.cloth)
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.2)), lineWidth: chosen ? 3 : 1)
                    )
                Text(verbatim: title)
                    .font(.caption2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(chosen ? .primary : .secondary)
            }
            .frame(width: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("fabric-\(weave?.key ?? "none")")
    }
}
