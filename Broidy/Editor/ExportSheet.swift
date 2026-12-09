import SwiftUI

/// What a design is written out as, to choose: the files machines read,
/// a picture of it, and the drawing itself as a design is kept (an SVG,
/// which opens again and is sewn the same). As many as are wanted at once;
/// then where they go is chosen as they're shared.
struct ExportSheet: View {
    let model: DesignModel
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    /// The files written, while they're being shared.
    @State private var sharing: Shared?
    @State private var failed = false

    private struct Shared: Identifiable {
        let id = UUID()
        let files: [URL]
    }

    private var picked: [ExportFormat] {
        ExportFormat.allCases.filter { settings.exportFormats.contains($0.rawValue) }
    }

    /// How many files that is.
    private var count: Int {
        picked.reduce(0) { $0 + $1.extensions.count }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Machine file", .machine)
                    section("Image", .image)
                    section("Artwork", .artwork)
                }
                .padding(18)
            }
            .safeAreaInset(edge: .bottom) { footer }
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .sheet(item: $sharing) { shared in
            ShareSheet(files: shared.files)
        }
        .alert("The design couldn't be exported.", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func section(_ title: LocalizedStringKey, _ kind: ExportFormat.Kind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(ExportFormat.allCases.filter { $0.kind == kind }) { format in
                    tile(format)
                }
            }
        }
    }

    /// A kind of file: what it's called and whose it is, marked while it's
    /// one of the ones picked.
    private func tile(_ format: ExportFormat) -> some View {
        let on = settings.exportFormats.contains(format.rawValue)
        return Button {
            if on {
                settings.exportFormats.removeAll { $0 == format.rawValue }
            } else {
                settings.exportFormats.append(format.rawValue)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: format.title)
                    .font(.system(.headline, design: .monospaced).weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                // (The picture has the design's fabric behind it, if it's
                // previewed on one.)
                Text(format == .png && model.weave != nil ? "Preview on its fabric" : format.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(
                on ? AnyShapeStyle(.tint.opacity(0.14)) : AnyShapeStyle(.quaternary.opacity(0.6)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 2)
            )
            .overlay(alignment: .topTrailing) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.tint)
                    .background(Circle().fill(Color(uiColor: .systemBackground)).padding(2))
                    .offset(x: 5, y: -5)
                    .opacity(on ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("export-\(format.rawValue)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Where they go, and the button that writes them and shares them.
    private var footer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.tint, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Destination")
                        .font(.subheadline.weight(.semibold))
                    Text("Choose when sharing")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Button {
                let files = model.write(picked)
                if files.isEmpty {
                    failed = true
                } else {
                    sharing = Shared(files: files)
                }
            } label: {
                Text("Export \(count) files")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .disabled(count == 0 || model.stitchCount == 0)
            .accessibilityIdentifier("export-files")
            Text(model.stitchCount == 0 ? "Nothing drawn yet." : "Your selection is remembered.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.regularMaterial)
    }
}

/// The system's own way of sending files somewhere: to the Files app, by
/// AirDrop, to another app.
private struct ShareSheet: UIViewControllerRepresentable {
    let files: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
