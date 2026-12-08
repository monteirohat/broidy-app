import SwiftUI
import BroidyCore

/// Along the bottom: how the chosen kind of stitch is sewn, or how the
/// blob brush paints.
struct StitchSettingsBar: View {
    @Bindable var model: DesignModel

    var body: some View {
        HStack(spacing: 18) {
            rows
            if model.tool == .satin {
                // Beside both rows, half way up the bar.
                PressureButton(isOn: $model.pressureSetsWidth)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .floatingPanel()
    }

    private var rows: some View {
        VStack(spacing: 4) {
            if model.tool == .satin {
                // Satins ready to pick, over what there is to set of one.
                HStack(spacing: 8) {
                    ForEach(SatinPreset.all) { preset in
                        PresetButton(preset.name(in: model.unit), picked: model.satinPreset == preset) {
                            model.use(preset)
                        }
                        .accessibilityIdentifier("preset-\(preset.id)")
                    }
                }
                .padding(.top, 4)
            }
            settings
        }
    }

    private var settings: some View {
        HStack(spacing: 20) {
            switch model.tool {
            case .select, .pen, .curvature, .column, .angle, .type, .scissors, .border:
                EmptyView()
            case .running, .line:
                Measure("Stitch length", value: $model.stitchLengthMm, in: 1...5, step: 0.5, places: 1, unit: model.unit)
            case .satin:
                Measure("Width", value: $model.satinWidthMm, in: 1...8, step: 0.5, places: 1, unit: model.unit)
                Measure("Spacing", value: $model.satinSpacingMm, in: 0.3...1, step: 0.05, places: 2, unit: model.unit)
            case .fill:
                // Which way its rows run, and how far apart they are.
                Turn("Angle", value: $model.fillAngle)
                Measure("Spacing", value: $model.fillSpacingMm, in: 0.2...0.8, step: 0.05, places: 2, unit: model.unit)
            case .eraser:
                // How wide it rubs out.
                Measure("Size", value: $model.eraserSizeMm, in: 1...40, step: 0.5, places: 1, unit: model.unit, slider: 170)
                Divider()
                    .frame(height: 28)
                // What it rubs out as it goes: a square, or a disc.
                HStack(spacing: 6) {
                    EraserShape("Square eraser", symbol: "square", isOn: model.eraserSquare) { model.eraserSquare = true }
                    EraserShape("Round eraser", symbol: "circle", isOn: !model.eraserSquare) { model.eraserSquare = false }
                }
            case .blob:
                Measure("Size", value: $model.blobSizeMm, in: 1...40, step: 0.5, places: 1, unit: model.unit, slider: 130)
                Share("Smoothness", value: $model.blobSmoothness)
            }
        }
    }
}

/// Whether how hard the pencil is pressed sets how wide a satin is: a
/// round button, marked while it does, with what it's for under it.
private struct PressureButton: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: "pencil.tip")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isOn ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.plainIcon))
                    .frame(width: 40, height: 40)
                    .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Circle())
                Text("Pressure")
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.plainIcon))
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Pressure sets width")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help("Pressure sets width")
    }
}

/// One of the shapes the eraser can be: drawn, and marked while it's the
/// one it is.
private struct EraserShape: View {
    private let title: LocalizedStringKey
    private let symbol: String
    private let isOn: Bool
    private let action: () -> Void

    init(_ title: LocalizedStringKey, symbol: String, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? symbol + ".fill" : symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.plainIcon))
                .frame(width: 40, height: 40)
                .background(isOn ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear), in: Circle())
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(title)
    }
}

/// One of a row of things ready to pick: its name, marked while it's the
/// one that's set.
private struct PresetButton: View {
    private let name: String
    private let picked: Bool
    private let action: () -> Void

    init(_ name: String, picked: Bool, action: @escaping () -> Void) {
        self.name = name
        self.picked = picked
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(verbatim: name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(picked ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(picked ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.primary.opacity(0.07)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// An angle to set, from a quarter turn one way to a quarter turn the
/// other: its name, a slider and what it's set to, degrees.
private struct Turn: View {
    private let title: LocalizedStringKey
    @Binding private var value: Double

    init(_ title: LocalizedStringKey, value: Binding<Double>) {
        self.title = title
        _value = value
    }

    private var shown: String {
        "\(Int(value.rounded()))°"
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(value: $value, in: -90...90, step: 5)
                .frame(width: 130)
                .accessibilityLabel(title)
                .accessibilityValue(Text(verbatim: shown))
            Text(verbatim: shown)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
    }
}

/// So much of something to set, of all there could be: its name, a slider
/// and what it's set to, percent. (The value itself is 0 to 100.)
private struct Share: View {
    private let title: LocalizedStringKey
    @Binding private var value: Double

    init(_ title: LocalizedStringKey, value: Binding<Double>) {
        self.title = title
        _value = value
    }

    private var shown: String {
        (value / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(value: $value, in: 0...100, step: 5)
                .frame(width: 110)
                .accessibilityLabel(title)
                .accessibilityValue(Text(verbatim: shown))
            Text(verbatim: shown)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
    }
}

/// A length to set: its name, a slider, and what it's set to, in the
/// design's unit. (The value itself is mm.)
private struct Measure: View {
    private let title: LocalizedStringKey
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double
    private let places: Int
    private let unit: LengthUnit
    /// How wide its slider is.
    private let slider: CGFloat

    init(
        _ title: LocalizedStringKey,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double,
        places: Int,
        unit: LengthUnit,
        slider: CGFloat = 150
    ) {
        self.title = title
        _value = value
        self.range = range
        self.step = step
        self.places = places
        self.unit = unit
        self.slider = slider
    }

    private var shown: String {
        unit.text(mm: value, places: places)
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Slider(value: $value, in: range, step: step)
                .frame(width: slider)
                .accessibilityLabel(title)
                .accessibilityValue(Text(verbatim: shown))
            Text(verbatim: shown)
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(width: 72, alignment: .trailing)
        }
    }
}
