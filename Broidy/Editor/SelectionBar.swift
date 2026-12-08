import SwiftUI

/// Along the bottom while the arrow has something picked: what can be done
/// to it.
struct SelectionBar: View {
    let model: DesignModel
    @State private var settingAngle = false

    var body: some View {
        HStack(spacing: 4) {
            // The points of what's picked, to reshape it by, instead of
            // the frame that resizes it.
            BarButton("Nodes", name: "Nodes", symbol: "point.3.connected.trianglepath.dotted", isOn: model.nodes) {
                model.nodes.toggle()
            }
            if model.nodes {
                // A point the outline goes smoothly through (a ball), made
                // a corner (a square): its handles each their own way.
                BarButton("Split", name: "Split", symbol: "arrow.triangle.branch") { model.splitNode() }
                    .disabled(!model.canSplitNode)
            }
            divider
            BarButton("Copy", symbol: "doc.on.doc") { model.copy(model.selection) }
            Group {
                BarButton("Center in hoop", symbol: "scope") { model.center(model.selection) }
                divider
                BarButton("Flip horizontal", symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                    model.flip(model.selection, .horizontal)
                }
                BarButton("Flip vertical", symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                    model.flip(model.selection, .vertical)
                }
                divider
                BarButton("Turn left", symbol: "rotate.left") { model.turn(model.selection, by: -90) }
                BarButton("Turn right", symbol: "rotate.right") { model.turn(model.selection, by: 90) }
                angle
                divider
                BarButton("Delete", symbol: "trash", color: .red) { model.remove(model.selection) }
            }
            // A locked object can only be copied.
            .disabled(!model.canChangeSelection)
        }
        .floatingPanel(cornerRadius: 22)
    }

    /// A line between one group of buttons and the next.
    private var divider: some View {
        Divider()
            .frame(height: 28)
            .padding(.horizontal, 4)
    }

    /// How far what's picked is turned, in whole degrees.
    private var degrees: String {
        let whole = Int((model.selectionAngle ?? 0).rounded())
        return "\(whole)°"
    }

    /// The angle, as a field; tapped, it opens a slider to set it by.
    private var angle: some View {
        Button {
            settingAngle = true
        } label: {
            Text(verbatim: degrees)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(width: 58, height: 34)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .frame(height: 44)
                .padding(.horizontal, 4)
        }
        .accessibilityLabel("Angle")
        .accessibilityValue(Text(verbatim: degrees))
        .help("Angle")
        .popover(isPresented: $settingAngle) {
            AngleSlider(model: model)
        }
    }
}

/// A slider that turns what's picked: to the right the way a clock's hands
/// go, to the left the other way.
private struct AngleSlider: View {
    let model: DesignModel

    var body: some View {
        let angle = Binding<Double> {
            (model.selectionAngle ?? 0).rounded()
        } set: {
            // A whole number of degrees.
            model.turnSelection(to: $0.rounded())
        }
        VStack(spacing: 10) {
            Text(verbatim: "\(Int(angle.wrappedValue))°")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Slider(value: angle, in: -180...180) {
                Text("Angle")
            } minimumValueLabel: {
                Text(verbatim: "-180°")
            } maximumValueLabel: {
                Text(verbatim: "180°")
            } onEditingChanged: { editing in
                // However far it was dragged, it's one change to undo.
                if !editing {
                    model.endTurning()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 340)
        .onDisappear { model.endTurning() }
    }
}
