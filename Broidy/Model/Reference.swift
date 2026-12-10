import UIKit
import BroidyCore

/// A reference's picture: its image file, as a design keeps it, and the
/// picture read from it, to show. (One picture is itself and no other,
/// however alike two may be.)
nonisolated struct ReferencePicture: Equatable, Identifiable, Sendable {
    let id = UUID()
    /// A PNG or a JPEG (or, of a design made elsewhere, any picture the
    /// engine keeps).
    let file: Data
    /// Its pixels, as they are in the file: the engine lays it by those.
    let image: CGImage

    /// Nothing, of a file that isn't a picture.
    init?(file: Data) {
        guard let image = UIImage(data: file)?.cgImage, image.width > 0, image.height > 0 else { return nil }
        self.file = file
        self.image = image
    }

    static func == (one: ReferencePicture, other: ReferencePicture) -> Bool {
        one.id == other.id
    }
}

/// A picture laid on the cloth to draw over: a sketch, a logo, a photo to
/// follow by hand. It lies under everything that's sewn, and isn't sewn
/// itself: no machine's file has it, nor the picture a design is exported
/// as. It's the engine's own reference picture, kept with the design and
/// written to its SVG.
nonisolated struct ReferenceImage: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// What it's called in the list of layers: what the engine calls it,
    /// which is the name it's been given or, until it has one, its
    /// file's ("sketch"; of a photo from the library, "Reference 1").
    var name: String
    let picture: ReferencePicture
    /// Where it lies: what takes the picture as a square of one by one
    /// (its top left at nothing) to its place on the cloth, mm from the
    /// middle of the hoop.
    var place: CGAffineTransform
    /// How strongly it shows: from 0, not at all, to 1, as it is.
    var opacity: Double
    /// Not shown on the cloth.
    var hidden = false
    /// Not to be moved by hand: kept as a design made elsewhere says it
    /// (nothing here moves one).
    var locked = false
    /// What its picture's file is called, and the engine's own record of
    /// it, whole: kept as they came, and written as they were, so that
    /// what's been done to it elsewhere and isn't shown here (the name
    /// it's been given, how far it's been turned) isn't lost by a save
    /// from here.
    private let file: String
    private let whole: String

    /// A picture's file (a photo from the library, a PNG or a JPEG from
    /// the tablet's folders) laid as the engine lays one: in the middle
    /// of the hoop, as large as goes whole in it with a little to spare
    /// at each side, and pale enough to draw over. Nothing, of what isn't
    /// a picture. (Not the main thread's
    /// work, of a large one.)
    init?(image file: Data, name: String, hoopWidth: Double, hoopHeight: Double) {
        guard let prepared = Photo.prepared(file),
              let laid = layReference(name: name, image: prepared, hoopW: hoopWidth, hoopH: hoopHeight) else { return nil }
        self.init(kept: laid)
    }

    /// A reference as it was kept, or as a design read from a drawing
    /// has it. Nothing, of one whose picture can't be read, or that lies
    /// nowhere.
    init?(kept: KeptReference) {
        guard kept.place.count == 6, kept.place.allSatisfy(\.isFinite), let picture = ReferencePicture(file: kept.image) else { return nil }
        name = kept.name
        self.picture = picture
        place = CGAffineTransform(a: kept.place[0], b: kept.place[1], c: kept.place[2], d: kept.place[3], tx: kept.place[4], ty: kept.place[5])
        opacity = kept.strength.isFinite ? min(max(kept.strength, 0), 1) : Self.usualOpacity
        hidden = kept.hidden
        locked = kept.locked
        file = kept.file
        whole = kept.whole
    }

    /// The reference as it's kept, and as it's written to a design's SVG.
    var kept: KeptReference {
        KeptReference(
            name: name, image: picture.file,
            place: [place.a, place.b, place.c, place.d, place.tx, place.ty].map { Double($0) },
            strength: opacity, hidden: hidden, locked: locked, file: file, whole: whole
        )
    }

    /// How strongly one shows where nothing says: as the engine lays it.
    private static let usualOpacity = 0.5

    #if DEBUG
    /// A picture's file to lay, for the tests, which can't choose one
    /// from the library: a dark ring and a cross on a light ground, three
    /// wide for two tall.
    static var sampleFile: Data {
        let size = CGSize(width: 300, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            let page = context.cgContext
            page.setFillColor(UIColor(red: 0.96, green: 0.90, blue: 0.72, alpha: 1).cgColor)
            page.fill(CGRect(origin: .zero, size: size))
            page.setStrokeColor(UIColor(red: 0.12, green: 0.25, blue: 0.55, alpha: 1).cgColor)
            page.setLineWidth(14)
            page.strokeEllipse(in: CGRect(x: 80, y: 30, width: 140, height: 140))
            page.move(to: CGPoint(x: 20, y: 100))
            page.addLine(to: CGPoint(x: 280, y: 100))
            page.move(to: CGPoint(x: 150, y: 10))
            page.addLine(to: CGPoint(x: 150, y: 190))
            page.strokePath()
        }
    }
    #endif
}
