import SwiftUI

/// Along the bottom while the scissors are in hand: what they do.
struct ScissorsBar: View {
    var body: some View {
        Text("Tap a line to cut it in two, or a shape's outline to open it there")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 360)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .floatingPanel()
            .accessibilityIdentifier("scissors-hint")
    }
}
