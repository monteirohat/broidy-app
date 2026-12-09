import SwiftUI
import UniformTypeIdentifiers

/// A picture of a shape: its outline, faintly filled.
struct ShapePicture: View {
    let shape: ShapeItem
    let size: CGFloat

    var body: some View {
        shape.path(size: size)
            .stroke(style: StrokeStyle(lineWidth: size > 48 ? 2.2 : 1.8, lineCap: .round, lineJoin: .round))
            .background(shape.path(size: size).fill(.tint.opacity(0.14)))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// What the Shapes button opens beside it: the shapes added lately (once
/// there are any), a line, the usual shapes, and under another line the
/// way to the gallery of them all.
struct ShapePicker: View {
    let onChoose: (ShapeItem) -> Void
    /// Asked for the gallery: told once this has gone.
    let onGallery: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// The shapes added lately, as they were when this opened: choosing one
    /// doesn't shuffle them on the way out.
    @State private var recent: [ShapeItem]
    @State private var wantsGallery = false

    private static let cell = CGSize(width: 78, height: 76)
    private static let spacing: CGFloat = 6

    init(recent: [ShapeItem], onChoose: @escaping (ShapeItem) -> Void, onGallery: @escaping () -> Void) {
        _recent = State(initialValue: recent)
        self.onChoose = onChoose
        self.onGallery = onGallery
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shapes")
                .font(.headline)
                .padding(.horizontal, 6)

            if !recent.isEmpty {
                Text("Recent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                HStack(spacing: Self.spacing) {
                    ForEach(recent) { shape in
                        cell(shape, identifier: "recent-\(shape.id)")
                    }
                }
                Divider()
            }

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.cell.width), spacing: Self.spacing), count: 4), spacing: Self.spacing) {
                ForEach(ShapeCatalog.usual) { shape in
                    cell(shape, identifier: "shape-\(shape.id)")
                }
            }

            Divider()

            Button {
                wantsGallery = true
                dismiss()
            } label: {
                Label("More shapes…", systemImage: "square.grid.2x2")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("more-shapes")
        }
        .padding(16)
        .frame(width: 4 * Self.cell.width + 3 * Self.spacing + 32)
        .presentationCompactAdaptation(.popover)
        // Thick enough that what's on the cloth behind doesn't show
        // through the shapes.
        .presentationBackground(.thickMaterial)
        .onDisappear {
            if wantsGallery {
                onGallery()
            }
        }
    }

    private func cell(_ shape: ShapeItem, identifier: String) -> some View {
        Button {
            onChoose(shape)
            dismiss()
        } label: {
            VStack(spacing: 6) {
                ShapePicture(shape: shape, size: 40)
                shape.title
                    .font(.caption)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(width: Self.cell.width, height: Self.cell.height)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(shape.title)
        .accessibilityIdentifier(identifier)
    }
}

/// Every shape there is, on a page of its own: the person's own first,
/// then the ones downloaded, then the ready ones (the engine's), one group
/// after another, each shape a tile to tap. The plus at its top adds
/// shapes from a file: a drawing (SVG) or a picture, each thing in it that
/// stands apart a shape. The button beside it opens the catalog of shapes,
/// to download more.
struct ShapeGallery: View {
    let settings: AppSettings
    let onChoose: (ShapeItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choosingFile = false
    @State private var showingCatalog = false
    @State private var reading = false
    @State private var foundNothing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if !settings.ownShapes.isEmpty {
                        group(Text("My shapes")) {
                            ForEach(settings.ownShapes) { shape in
                                tile(shape.item)
                                    .contextMenu {
                                        Button("Delete", systemImage: "trash", role: .destructive) {
                                            settings.remove(shape.id)
                                        }
                                    }
                            }
                        }
                    }
                    if !settings.downloadedShapes.isEmpty {
                        group(Text("Downloaded")) {
                            ForEach(settings.downloadedShapes) { shape in
                                tile(shape.item)
                                    .contextMenu {
                                        Button("Delete", systemImage: "trash", role: .destructive) {
                                            settings.removeDownloaded(shape.id)
                                        }
                                    }
                            }
                        }
                    }
                    ForEach(ShapeCatalog.groups) { group in
                        self.group(Text(verbatim: group.title)) {
                            ForEach(ShapeCatalog.ready.filter { $0.group == group.id }) { shape in
                                tile(shape)
                            }
                        }
                    }
                }
                .padding(24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Shapes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    // More shapes, from the catalog: beside the plus.
                    Button {
                        showingCatalog = true
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .accessibilityLabel("Get shapes")
                    .accessibilityIdentifier("shape-catalog")
                    .help("Get shapes")
                }
                ToolbarItem(placement: .primaryAction) {
                    if reading {
                        ProgressView()
                    } else {
                        Button {
                            choosingFile = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Add a shape")
                        .help("Add a shape")
                    }
                }
            }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.svg, .png, .jpeg], allowsMultipleSelection: true) { result in
                if case let .success(files) = result {
                    add(files)
                }
            }
            .fullScreenCover(isPresented: $showingCatalog) {
                ShapeCatalogView(settings: settings)
            }
            .alert("No shape found", isPresented: $foundNothing) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Choose a drawing (SVG) or a picture with a shape that stands out from what's behind it.")
            }
        }
        .presentationSizing(.page)
    }

    /// Reads the shapes out of the files chosen and keeps them among the
    /// person's own.
    private func add(_ files: [URL]) {
        reading = true
        Task {
            var found = 0
            for file in files {
                let allowed = file.startAccessingSecurityScopedResource()
                let data = try? Data(contentsOf: file)
                if allowed {
                    file.stopAccessingSecurityScopedResource()
                }
                guard let data else { continue }
                let outlines = await Task.detached { ShapeImport.outlines(in: data) }.value
                settings.add(OwnShape.named(file.deletingPathExtension().lastPathComponent, outlines))
                found += outlines.count
            }
            reading = false
            foundNothing = found == 0
        }
    }

    private func group<Tiles: View>(_ title: Text, @ViewBuilder tiles: () -> Tiles) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 12)], spacing: 12) {
                tiles()
            }
        }
    }

    private func tile(_ shape: ShapeItem) -> some View {
        Button {
            onChoose(shape)
            dismiss()
        } label: {
            VStack(spacing: 10) {
                ShapePicture(shape: shape, size: 64)
                shape.title
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .padding(.horizontal, 6)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityLabel(shape.title)
        .accessibilityIdentifier("gallery-\(shape.id)")
    }
}
