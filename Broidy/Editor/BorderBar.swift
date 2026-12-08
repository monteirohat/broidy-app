import SwiftUI

/// Along the bottom while the border tool is in hand: what it does.
struct BorderBar: View {
    var body: some View {
        Text("Tap a shape, a satin or a text to sew a border round it")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 360)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .floatingPanel()
            .accessibilityIdentifier("border-hint")
    }
}
