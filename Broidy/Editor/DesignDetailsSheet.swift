import SwiftUI

/// What there is to say of a design, to change: its name, whose it is and
/// the notes on it. Nothing changes until it's saved. (How its cloth is
/// laid out is in the design's settings: see `DesignSettingsPanel`.)
struct DesignDetailsSheet: View {
    let model: DesignModel
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var author: String
    @State private var notes: String

    /// How long the notes can be.
    private static let notesLimit = 2000

    init(model: DesignModel) {
        self.model = model
        _name = State(initialValue: model.name)
        _author = State(initialValue: model.author)
        _notes = State(initialValue: model.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("design-name")
                }
                Section("Author") {
                    TextField("Your name", text: $author)
                        .textContentType(.name)
                        .accessibilityIdentifier("design-author")
                }
                Section {
                    TextEditor(text: $notes)
                        .frame(minHeight: 110)
                        .accessibilityLabel("Notes")
                        .accessibilityIdentifier("design-notes")
                        .onChange(of: notes) { _, typed in
                            if typed.count > Self.notesLimit {
                                notes = String(typed.prefix(Self.notesLimit))
                            }
                        }
                } header: {
                    Text("Notes")
                } footer: {
                    Text("\(notes.count) / \(Self.notesLimit) characters")
                        .monospacedDigit()
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let called = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        model.setDetails(
                            name: called.isEmpty ? String(localized: "Untitled") : called,
                            author: author.trimmingCharacters(in: .whitespacesAndNewlines),
                            notes: notes
                        )
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

#Preview {
    DesignDetailsSheet(model: DesignModel(name: "Preview", hoop: Hoop.usual, unit: .mm))
}
