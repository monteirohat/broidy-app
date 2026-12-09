import SwiftUI
import BroidyCore

/// The catalog of shapes, on the whole screen: every shape there is, in
/// its groups, as it is now in the repository. The ones the app has are
/// marked so; any other is downloaded with a tap, and is then in the
/// gallery with the rest. The new ones (that the app hasn't) are shown
/// first, or all of them.
struct ShapeCatalogView: View {
    let settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var state = Loading.loading
    @State private var showing = Showing.new
    @State private var searching = ""

    private enum Loading {
        case loading
        case failed
        case loaded(ShapeCatalogRead)
    }

    /// Which of them are shown.
    private enum Showing: Hashable {
        /// The ones the app hasn't.
        case new
        case all
    }

    var body: some View {
        NavigationStack {
            Group {
                switch state {
                case .loading:
                    ProgressView("Loading shapes…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed:
                    ContentUnavailableView {
                        Label("Couldn't load the shapes", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("Check the connection and try again.")
                    } actions: {
                        Button("Try again") {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("catalog-retry")
                    }
                case let .loaded(catalog):
                    loaded(catalog)
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Get shapes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("catalog-done")
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        state = .loading
        do {
            let catalog = try await ShapeCatalogSource.load()
            // (All of them, where none is new.)
            showing = catalog.shapes.contains { !ShapeCatalog.readyIds.contains($0.id) } ? .new : .all
            state = .loaded(catalog)
        } catch {
            state = .failed
        }
    }

    /// The shapes shown: new ones or all, and of those what's searched for.
    private func shown(_ catalog: ShapeCatalogRead) -> [CatalogShapeRead] {
        let words = searching.trimmingCharacters(in: .whitespaces)
        return catalog.shapes.filter { shape in
            (showing == .all || !ShapeCatalog.readyIds.contains(shape.id))
                && (words.isEmpty || ShapeCatalogSource.said(shape.titles).localizedStandardContains(words))
        }
    }

    private func loaded(_ catalog: ShapeCatalogRead) -> some View {
        let shapes = shown(catalog)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                Picker("Show", selection: $showing) {
                    Text("New shapes").tag(Showing.new)
                    Text("All shapes").tag(Showing.all)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("catalog-showing")

                if shapes.isEmpty {
                    ContentUnavailableView(
                        searching.isEmpty ? "No new shapes" : "No shapes found",
                        systemImage: searching.isEmpty ? "checkmark.circle" : "magnifyingglass",
                        description: Text(searching.isEmpty ? "The app has every shape there is." : "Try another word.")
                    )
                }
                ForEach(catalog.groups, id: \.id) { group in
                    let theirs = shapes.filter { $0.group == group.id }
                    if !theirs.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(verbatim: ShapeCatalogSource.said(group.titles))
                                .font(.title3.weight(.semibold))
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 12)], spacing: 12) {
                                ForEach(theirs, id: \.id) { shape in
                                    tile(shape)
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .searchable(text: $searching, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search shapes"))
    }

    /// What a shape of the catalog is to the app.
    private enum Kept {
        /// It has it, built in.
        case inApp
        case downloaded
        case notYet
    }

    private func kept(_ shape: CatalogShapeRead) -> Kept {
        if ShapeCatalog.readyIds.contains(shape.id) { return .inApp }
        return settings.downloadedShapes.contains { $0.id == shape.id } ? .downloaded : .notYet
    }

    private func tile(_ shape: CatalogShapeRead) -> some View {
        let item = DownloadedShape(shape).item
        let state = kept(shape)
        return Button {
            withAnimation(.snappy) {
                settings.download(DownloadedShape(shape))
            }
        } label: {
            VStack(spacing: 10) {
                // (In the app's blue, as the gallery has them.)
                ShapePicture(shape: item, size: 64)
                    .foregroundStyle(.tint)
                    .opacity(state == .inApp ? 0.55 : 1)
                item.title
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Group {
                    switch state {
                    case .inApp:
                        Label("In the app", systemImage: "checkmark")
                            .foregroundStyle(.secondary)
                    case .downloaded:
                        Label("Downloaded", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.tint)
                    case .notYet:
                        Label("Download", systemImage: "arrow.down.circle")
                            .foregroundStyle(.tint)
                            .fontWeight(.semibold)
                    }
                }
                .font(.caption)
                .labelStyle(.titleAndIcon)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 6)
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(state != .notYet)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(
            state == .inApp ? Text("In the app") : state == .downloaded ? Text("Downloaded") : Text(verbatim: "")
        )
        .accessibilityHint(state == .notYet ? Text("Downloads it to the gallery") : Text(verbatim: ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("catalog-\(shape.id)")
    }
}
