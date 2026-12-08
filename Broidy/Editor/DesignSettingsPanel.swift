import SwiftUI

/// What the gear in the top bar opens under it: how this design's cloth is
/// laid out to work on. The unit its sizes are shown in, the grid ruled on
/// it, the color of the cloth and its hoop. Each is set as it's chosen.
struct DesignSettingsPanel: View {
    let model: DesignModel
    /// The custom hoop's sides as typed, in the design's unit.
    @State private var width = ""
    @State private var height = ""
    @State private var tall: CGFloat = 0
    @FocusState private var typing: Bool

    /// The hoop typed in, if it's one a design can have, and not just the
    /// hoop the design has as it's shown there to begin with.
    private var typed: Hoop? {
        guard width != model.unit.entry(mm: model.hoop.width) || height != model.unit.entry(mm: model.hoop.height),
              let wide = model.unit.parsed(width), let tall = model.unit.parsed(height) else { return nil }
        let hoop = Hoop(width: model.unit.mm(wide), height: model.unit.mm(tall))
        return hoop.isValid ? hoop : nil
    }

    var body: some View {
        // What it is stays at the top; the settings under it scroll, where
        // there isn't room for them all (the tablet on its side, or the
        // keyboard up).
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Design settings")
                    .font(.title3.weight(.bold))
                    .accessibilityIdentifier("design-settings-title")
                Text("For this design only.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)
            settings
        }
        .frame(width: 400)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(.thickMaterial)
        .onAppear(perform: fill)
        .onChange(of: model.hoop) { fill() }
        .onChange(of: model.unit) { fill() }
    }

    private var settings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section("Units") {
                    Picker("Units", selection: Binding(get: { model.unit }, set: { model.setUnit($0) })) {
                        ForEach(LengthUnit.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } footer: {
                    Text("A setting of the design: its sizes are shown in this unit.")
                }

                section("Grid") {
                    Picker("Grid", selection: Binding(get: { model.grid }, set: { model.setGrid($0) })) {
                        ForEach(Grid.allCases) { option in
                            option.title(in: model.unit).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                section("Background") {
                    HStack(spacing: 10) {
                        ForEach(Cloth.allCases) { option in
                            swatch(option)
                        }
                        Spacer(minLength: 0)
                    }
                }

                section("Hoop") {
                    HStack(spacing: 8) {
                        side("Width", value: $width)
                        Text(verbatim: "×")
                            .foregroundStyle(.secondary)
                        side("Height", value: $height)
                        Text(verbatim: model.unit.symbol)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Apply") {
                            if let typed {
                                typing = false
                                model.setHoop(typed)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .disabled(typed == nil || typed == model.hoop)
                    }
                    Divider()
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                        ForEach(Hoop.standard) { hoop in
                            let chosen = hoop == model.hoop
                            Button {
                                typing = false
                                model.setHoop(hoop)
                            } label: {
                                Text(verbatim: hoop.label(in: model.unit))
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .foregroundStyle(chosen ? AnyShapeStyle(Color(uiColor: .systemBackground)) : AnyShapeStyle(.tint))
                                    .background(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.12)), in: Capsule())
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }
                } footer: {
                    Text("Custom hoops can be \(limit(Hoop.sides.lowerBound)) to \(limit(Hoop.sides.upperBound)) a side.")
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // As tall as they are, where there's room; less, and they scroll.
        .frame(idealHeight: tall > 0 ? tall : 560, maxHeight: tall > 0 ? tall : 560)
    }

    /// Has the sides to type show the hoop the design has.
    private func fill() {
        width = model.unit.entry(mm: model.hoop.width)
        height = model.unit.entry(mm: model.hoop.height)
    }

    /// The least or the most a hoop's side can be, in the design's unit.
    private func limit(_ mm: Double) -> String {
        "\(model.unit.side(mm: mm)) \(model.unit.symbol)"
    }

    private func section<Content: View, Footer: View>(
        _ title: LocalizedStringKey, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                content()
                footer()
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func side(_ title: LocalizedStringKey, value: Binding<String>) -> some View {
        TextField(title, text: value)
            .keyboardType(.decimalPad)
            .onChange(of: value.wrappedValue) { _, typed in
                // A number and nothing else: digits, and one decimal mark.
                var marked = false
                let number = String(typed.filter { character in
                    if character.isWholeNumber {
                        return true
                    }
                    guard character == "." || character == ",", !marked else { return false }
                    marked = true
                    return true
                }.prefix(6))
                if number != typed {
                    value.wrappedValue = number
                }
            }
            .multilineTextAlignment(.center)
            .focused($typing)
            .frame(width: 72)
            .padding(.vertical, 7)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    /// A color of cloth to choose: ringed, once it's the one.
    private func swatch(_ option: Cloth) -> some View {
        Button {
            model.setCloth(option)
        } label: {
            Circle()
                .fill(option.color)
                .overlay(Circle().strokeBorder(.primary.opacity(0.22), lineWidth: 1))
                .frame(width: 32, height: 32)
                .padding(4)
                .overlay {
                    Circle()
                        .strokeBorder(.tint, lineWidth: 2.5)
                        .opacity(model.cloth == option ? 1 : 0)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(model.cloth == option ? .isSelected : [])
    }
}
