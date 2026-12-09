import SwiftUI

/// In the bottom left corner: what sets how the cloth is shown. Shut,
/// it's one round button with an arrow; that brings the bar out of it,
/// to the right: a glass that shows the cloth larger, how large it is as
/// a percentage of its actual size, and a glass that shows it smaller;
/// then the whole hoop, in the middle of the screen, or in the middle of
/// what the tools and the panels leave clear of it; and last, whether
/// there are rulers along the hoop. The arrow, turned round, puts it away.
struct ZoomBar: View {
    let model: DesignModel
    let settings: AppSettings
    /// The bar is out.
    @Binding var open: Bool

    var body: some View {
        HStack(spacing: 0) {
            ZoomButton(
                title: open ? "Hide zoom bar" : "Show zoom bar",
                symbol: open ? "chevron.left" : "chevron.right", isOn: false
            ) {
                withAnimation(.snappy(duration: 0.25)) {
                    open.toggle()
                }
            }
            .accessibilityIdentifier("zoom-toggle")
            if open {
                HStack(spacing: 0) {
                    Divider()
                        .frame(height: 28)
                        .padding(.horizontal, 4)
                    glass("Zoom in", symbol: "plus.magnifyingglass", to: Zoom.closer(than: model.shownScale))
                    Text(verbatim: (Double(Zoom.percent(model.shownScale)) / 100).formatted(.percent.precision(.fractionLength(0))))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 46, height: 44)
                        .accessibilityLabel("Zoom")
                        .accessibilityValue(Text(verbatim: "\(Zoom.percent(model.shownScale)) %"))
                        .accessibilityIdentifier("zoom-level")
                    glass("Zoom out", symbol: "minus.magnifyingglass", to: Zoom.further(than: model.shownScale))
                    Divider()
                        .frame(height: 28)
                        .padding(.horizontal, 4)
                    button("Fit hoop to screen", symbol: "arrow.up.left.and.arrow.down.right") { model.fitHoop() }
                    button("Fit hoop between the panels", symbol: "arrow.right.and.line.vertical.and.arrow.left") {
                        model.fitHoop(betweenPanels: true)
                    }
                    button("Rulers", symbol: "ruler", isOn: settings.showsRulers) {
                        settings.showsRulers.toggle()
                    }
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        // (Round, shut: a button as wide as it's tall.)
        .floatingPanel()
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
    }

    /// A glass that shows the cloth at `scale`; nothing to do, with none.
    private func glass(_ title: LocalizedStringKey, symbol: String, to scale: CGFloat?) -> some View {
        button(title, symbol: symbol) {
            if let scale {
                model.zoom(to: scale)
            }
        }
        .disabled(scale == nil)
    }

    private func button(
        _ title: LocalizedStringKey, symbol: String, isOn: Bool = false, action: @escaping () -> Void
    ) -> some View {
        ZoomButton(title: title, symbol: symbol, isOn: isOn, action: action)
    }
}

/// A button of the zoom bar, or of the bar over it: plain, in the accent
/// color while it's on, and faint while there's nothing for it to do.
struct ZoomButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.plainIcon))
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 44, height: 44)
                .background(isOn ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear), in: Circle())
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(title)
    }
}
