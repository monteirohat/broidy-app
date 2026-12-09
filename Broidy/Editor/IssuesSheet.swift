import SwiftUI
import BroidyCore

/// What's likely to go wrong when the design is sewn, the most serious
/// first: what each is, the layer it's about, and what to do about it.
/// One that's about a layer, tapped, picks that layer out (`onPick`) and
/// closes the list.
struct IssuesSheet: View {
    let model: DesignModel
    let onPick: (Issue) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.issues.isEmpty {
                    // (The last of them was put right with the list open.)
                    ContentUnavailableView("No issues", systemImage: "checkmark.circle")
                } else {
                    List(model.issues) { issue in
                        if issue.object == nil {
                            IssueRow(issue: issue, layer: nil)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("issue-\(issue.id + 1)")
                        } else {
                            Button {
                                onPick(issue)
                                dismiss()
                            } label: {
                                IssueRow(issue: issue, layer: layer(of: issue))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("issue-\(issue.id + 1)")
                        }
                    }
                }
            }
            .navigationTitle("Issues")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("issues-done")
                }
            }
        }
        .accessibilityIdentifier("issues-sheet")
    }

    /// The layer an issue is about: where it comes in the sewing, and
    /// what it's called.
    private func layer(of issue: Issue) -> (number: Int, name: String)? {
        guard let index = model.objects.firstIndex(where: { $0.id == issue.object }) else { return nil }
        return (index + 1, model.objects[index].name)
    }
}

/// An issue in the list: its sign, what it is, whose it is, and all there
/// is to say of it.
private struct IssueRow: View {
    let issue: Issue
    let layer: (number: Int, name: String)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: issue.level == .note ? "info.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(issue.level.color)
                .frame(width: 24)
                .accessibilityLabel(issue.level.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: issue.title)
                    .font(.headline)
                if let layer {
                    Text(verbatim: "\(layer.number) · \(layer.name)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.tint)
                } else {
                    Text("The whole design")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: issue.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if layer != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
