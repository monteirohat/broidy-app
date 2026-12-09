import SwiftUI
import BroidyCore

/// A shape there is to add to a design: one of the ready ones, or one the
/// person added. The same outline is what's shown to choose it by and
/// what's sewn.
struct ShapeItem: Identifiable {
    /// "heart", "label-3", or "own-" and something of its own.
    let id: String
    let title: Text
    /// The group it's in (`basic`, `stars`). None: among the person's
    /// own.
    let group: String?
    /// The way round it, back to where it starts: points in a box one unit
    /// a side with its middle at zero, y down.
    let outline: [CGPoint]

    /// The outline as a path `size` a side, for a picture of the shape.
    func path(size: CGFloat) -> Path {
        var path = Path()
        path.addLines(outline.map { CGPoint(x: (0.5 + $0.x) * size, y: (0.5 + $0.y) * size) })
        path.closeSubpath()
        return path
    }

    /// An outline from x, y, x, y…, as the engine gives it.
    nonisolated static func outline(_ numbers: [Double]) -> [CGPoint] {
        stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
    }

    /// An outline from the "x,y x,y" it's kept as, in ten-thousandths; and
    /// the other way.
    nonisolated static func outline(_ kept: String) -> [CGPoint] {
        kept.split(separator: " ").compactMap { pair in
            let numbers = pair.split(separator: ",").compactMap { Double($0) }
            return numbers.count == 2 ? CGPoint(x: numbers[0] / 10000, y: numbers[1] / 10000) : nil
        }
    }

    nonisolated static func kept(_ outline: [CGPoint]) -> String {
        outline.map { "\(Int(($0.x * 10000).rounded())),\(Int(($0.y * 10000).rounded()))" }.joined(separator: " ")
    }
}

/// The shapes the app has without downloading them: the engine's, in
/// its groups, named in the language the app is in.
enum ShapeCatalog {
    /// A group of them, as the gallery lays them out.
    struct Group: Identifiable {
        /// What it goes by: `basic`, `stars`.
        let id: String
        let title: String
    }

    private static let built = readyShapes()

    static let groups: [Group] = built.groups.map { Group(id: $0.id, title: ShapeCatalogSource.said($0.titles)) }

    /// Every ready shape there is.
    static let ready: [ShapeItem] = built.shapes.map { shape in
        ShapeItem(
            id: shape.id,
            title: Text(verbatim: ShapeCatalogSource.said(shape.titles)),
            group: shape.group,
            outline: ShapeItem.outline(shape.outline)
        )
    }

    /// The shapes offered straight from the tools; the gallery has them
    /// all.
    static let usual: [ShapeItem] = zip(built.shapes, ready).filter { $0.0.usual }.map(\.1)

    /// The shape that goes by `id`: a ready one, one of `own`, or one
    /// `downloaded`.
    static func item(_ id: String, own: [OwnShape], downloaded: [DownloadedShape] = []) -> ShapeItem? {
        own.first { $0.id == id }?.item ?? downloaded.first { $0.id == id }?.item ?? ready.first { $0.id == id }
    }

    /// The ids of the ready shapes: the ones the app has without
    /// downloading them.
    static let readyIds = Set(ready.map(\.id))
}

/// A shape the person added, from a file of theirs.
struct OwnShape: Identifiable, Equatable {
    let id: String
    var name: String
    var outline: [CGPoint]

    var item: ShapeItem {
        ShapeItem(id: id, title: Text(verbatim: name), group: nil, outline: outline)
    }

    /// The shapes found in a file called `name`: by that name, numbered if
    /// there's more than one.
    static func named(_ name: String, _ outlines: [[CGPoint]]) -> [OwnShape] {
        outlines.enumerated().map { index, outline in
            OwnShape(
                id: "own-\(UUID().uuidString)",
                name: outlines.count > 1 ? "\(name) \(index + 1)" : name,
                outline: outline
            )
        }
    }

    /// As it's kept from one launch to the next, and back.
    var kept: [String: String] {
        ["id": id, "name": name, "outline": ShapeItem.kept(outline)]
    }

    init(id: String, name: String, outline: [CGPoint]) {
        self.id = id
        self.name = name
        self.outline = outline
    }

    init?(kept: Any) {
        guard let kept = kept as? [String: String], let id = kept["id"], let name = kept["name"] else { return nil }
        let outline = ShapeItem.outline(kept["outline"] ?? "")
        guard outline.count >= 3 else { return nil }
        self.init(id: id, name: name, outline: outline)
    }
}

/// Reads the shapes out of a file someone chose: a drawing (SVG), or a
/// picture.
nonisolated enum ShapeImport {
    static func outlines(in data: Data) -> [[CGPoint]] {
        // A drawing says so near its start.
        let start = String(decoding: data.prefix(2048), as: UTF8.self)
        if start.contains("<svg") || start.contains("<?xml") {
            return ShapeTracer.shapes(svg: data)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
        return ShapeTracer.shapes(picture: picture)
    }
}
