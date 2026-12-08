import SwiftUI

/// Along the bottom while the pen tool is in the middle of a path: ends the
/// path where it is, as a line. (A tap on its last point does the same, and
/// one on its first closes it into a shape.) And while the satin column
/// tool is in the middle of a column: ends that.
struct PathBar: View {
    let model: DesignModel

    var body: some View {
        Button {
            if model.tool == .column {
                model.finishColumn()
            } else {
                model.finishPath(closed: false)
            }
        } label: {
            Label("Finish", systemImage: "checkmark")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .disabled(model.tool == .column ? !model.canFinishColumn : !model.canFinishPath)
        .floatingPanel()
    }
}
