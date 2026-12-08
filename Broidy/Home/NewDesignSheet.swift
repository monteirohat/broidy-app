import SwiftUI

/// Asks what a new design is called, what hoop it's for, and what unit its
/// sizes are shown in.
struct NewDesignSheet: View {
    /// The design to make: its name, hoop and unit.
    let onCreate: (String, Hoop, LengthUnit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = String(localized: "Untitled")
    @State private var unit: LengthUnit
    @State private var choice = HoopChoice(Hoop.usual, in: .mm)

    /// `unit`: the one the sheet opens in.
    init(unit: LengthUnit, onCreate: @escaping (String, Hoop, LengthUnit) -> Void) {
        _unit = State(initialValue: unit)
        self.onCreate = onCreate
    }

    /// The hoop chosen, if it's one a design can have.
    private var hoop: Hoop? {
        choice.hoop(in: unit)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("design-name")
                }
                HoopSection(unit: unit, choice: $choice)
                Section {
                    Picker("Units", selection: $unit) {
                        ForEach(LengthUnit.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: {
                    Text("Units")
                } footer: {
                    Text("A setting of the design: its sizes are shown in this unit.")
                }
            }
            .navigationTitle("New design")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard let hoop else { return }
                        let called = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        dismiss()
                        onCreate(called.isEmpty ? String(localized: "Untitled") : called, hoop, unit)
                    }
                    .fontWeight(.semibold)
                    .disabled(hoop == nil)
                }
            }
            .onChange(of: unit) { before, now in
                choice.convert(from: before, to: now)
            }
        }
    }
}

#Preview {
    NewDesignSheet(unit: .mm) { _, _, _ in }
}
