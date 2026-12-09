import SwiftUI
import BroidyCore

/// A shape downloaded from the catalog: kept on the iPad, offered in the
/// gallery with the others.
struct DownloadedShape: Identifiable, Equatable {
    /// What it goes by in the catalog: `fox`.
    let id: String
    /// The catalog's group it's in.
    let group: String
    /// What it's called in each language (`en`, `pt-BR`).
    let titles: [String: String]
    let outline: [CGPoint]

    /// What it's called in the language the app is in.
    var title: String {
        ShapeCatalogSource.said(titles)
    }

    var item: ShapeItem {
        ShapeItem(id: id, title: Text(verbatim: title), group: ReadyShape.Group(rawValue: group), outline: outline)
    }

    init(id: String, group: String, titles: [String: String], outline: [CGPoint]) {
        self.id = id
        self.group = group
        self.titles = titles
        self.outline = outline
    }

    init(_ shape: CatalogShapeRead) {
        self.init(id: shape.id, group: shape.group, titles: shape.titles, outline: ShapeItem.outline(shape.outline))
    }

    /// As it's kept from one launch to the next, and back.
    var kept: [String: Any] {
        ["id": id, "group": group, "titles": titles, "outline": ShapeItem.kept(outline)]
    }

    init?(kept: Any) {
        guard let kept = kept as? [String: Any], let id = kept["id"] as? String,
              let titles = kept["titles"] as? [String: String] else { return nil }
        let outline = ShapeItem.outline(kept["outline"] as? String ?? "")
        guard outline.count >= 3 else { return nil }
        self.init(id: id, group: kept["group"] as? String ?? "", titles: titles, outline: outline)
    }
}

/// Where the catalog of shapes is: the `shapes` folder of the engine's
/// repository, read as it is on `main`. Any shape added there since the
/// app was built is there to download.
enum ShapeCatalogSource {
    static let url = URL(string: "https://raw.githubusercontent.com/monteirohat/broidy/main/shapes/index.json")!

    /// What went wrong getting it.
    enum Failure: Error {
        /// It couldn't be reached: no connection, or no answer.
        case unreachable
        /// What came isn't a catalog.
        case unreadable
    }

    /// The catalog as it is now.
    static func load() async throws(Failure) -> ShapeCatalogRead {
        let json: Data
        #if DEBUG
        // A catalog handed over on the command line (`-shapeCatalog` and
        // it in base64), for the tests: they can't reach the repository.
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-shapeCatalog"), arguments.indices.contains(flag + 1) {
            guard let handed = Data(base64Encoded: arguments[flag + 1]) else { throw .unreachable }
            return try read(handed)
        }
        #endif
        do {
            var asking = URLRequest(url: url, timeoutInterval: 20)
            // (As it is now, not as it was the last time.)
            asking.cachePolicy = .reloadRevalidatingCacheData
            let (data, response) = try await URLSession.shared.data(for: asking)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unreachable }
            json = data
        } catch {
            throw .unreachable
        }
        return try read(json)
    }

    private static func read(_ json: Data) throws(Failure) -> ShapeCatalogRead {
        guard let catalog = shapeCatalog(json: json) else { throw .unreadable }
        return catalog
    }

    /// The language the app is in, as the catalog says its names in.
    static var language: String {
        Bundle.main.preferredLocalizations.first ?? "en"
    }

    /// What something's called in the language the app is in, of what
    /// it's called in each.
    static func said(_ titles: [String: String]) -> String {
        catalogTitle(titles: titles, language: language)
    }
}
