import SwiftUI

/// Along the bottom while the fill angle tool is in hand: what it does,
/// and a way out of it, back to the arrow.
struct AngleBar: View {
    let model: DesignModel

    var body: some View {
        HStack(spacing: 14) {
            Text(model.aimedFill == nil
                ? "Pick a fill to set which way its stitches run"
                : "Drag across the fill to set its angle. Drag a point of the line to bend it, or tap the line for another point.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 330, alignment: .leading)
            Button {
                model.tool = .select
            } label: {
                Label("Done", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("angle-done")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .floatingPanel()
    }
}
