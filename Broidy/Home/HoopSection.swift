import SwiftUI

/// A hoop being chosen: one of the standard ones, or sides typed in.
struct HoopChoice: Equatable {
    /// The standard hoop chosen; none while it's a custom one.
    var standard: Hoop?
    /// The custom hoop's sides as typed, in the unit they're shown in: read
    /// as they're typed, not only once the field is left.
    var customWidth = ""
    var customHeight = ""

    /// `hoop` chosen: as the standard one it is, or with its sides typed
    /// in, in `unit`.
    init(_ hoop: Hoop, in unit: LengthUnit) {
        if Hoop.standard.contains(hoop) {
            standard = hoop
        } else {
            customWidth = unit.entry(mm: hoop.width)
            customHeight = unit.entry(mm: hoop.height)
        }
    }

    /// The hoop chosen, if it's one a design can have.
    func hoop(in unit: LengthUnit) -> Hoop? {
        if let standard {
            return standard
        }
        guard let width = unit.parsed(customWidth), let height = unit.parsed(customHeight) else { return nil }
        let custom = Hoop(width: unit.mm(width), height: unit.mm(height))
        return custom.isValid ? custom : nil
    }

    /// What was typed is the same hoop in the other unit.
    mutating func convert(from before: LengthUnit, to now: LengthUnit) {
        if let typed = before.parsed(customWidth) {
            customWidth = now.entry(mm: before.mm(typed))
        }
        if let typed = before.parsed(customHeight) {
            customHeight = now.entry(mm: before.mm(typed))
        }
    }
}

/// The part of a form that chooses a hoop: the standard ones, and a custom
/// one to type the sides of, in `unit`.
struct HoopSection: View {
    let unit: LengthUnit
    @Binding var choice: HoopChoice
    @FocusState private var customFocused: Bool

    var body: some View {
        Section {
            ForEach(Hoop.standard) { option in
                Button {
                    choice.standard = option
                    customFocused = false
                } label: {
                    row(option.label(in: unit), chosen: choice.standard == option)
                }
                .accessibilityAddTraits(choice.standard == option ? .isSelected : [])
            }
            HStack(spacing: 8) {
                Text("Custom")
                Spacer(minLength: 12)
                side("Width", value: $choice.customWidth)
                Text(verbatim: "×")
                    .foregroundStyle(.secondary)
                side("Height", value: $choice.customHeight)
                Text(verbatim: unit.symbol)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 30, alignment: .leading)
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .opacity(choice.standard == nil ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .onChange(of: customFocused) { _, focused in
                // Typing a size is choosing it.
                if focused {
                    choice.standard = nil
                }
            }
        } header: {
            Text("Hoop")
        } footer: {
            Text("Custom hoops can be \(limit(Hoop.sides.lowerBound)) to \(limit(Hoop.sides.upperBound)) a side.")
        }
    }

    /// The least or the most a hoop's side can be, in the unit chosen.
    private func limit(_ mm: Double) -> String {
        "\(unit.side(mm: mm)) \(unit.symbol)"
    }

    private func row(_ label: String, chosen: Bool) -> some View {
        HStack {
            Text(verbatim: label)
                .foregroundStyle(Color.primary)
            Spacer()
            Image(systemName: "checkmark")
                .fontWeight(.semibold)
                .opacity(chosen ? 1 : 0)
        }
        .contentShape(Rectangle())
    }

    private func side(_ title: LocalizedStringKey, value: Binding<String>) -> some View {
        TextField(title, text: value)
            .keyboardType(.decimalPad)
            .onChange(of: value.wrappedValue) { _, typed in
                // A number and nothing else (a keyboard attached, or a paste,
                // can send anything): digits, and one decimal mark.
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
            .focused($customFocused)
            .frame(width: 76)
            .padding(.vertical, 6)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
