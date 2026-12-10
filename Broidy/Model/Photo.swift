import UIKit
import BroidyCore

/// A photo's picture, as the object sewn from it keeps it: the engine has
/// it, read once, and sews it over whatever frame the object has now.
/// (One picture is itself and no other, however alike two may be.)
nonisolated struct PhotoSource: Equatable, Identifiable, Sendable {
    let id = UUID()
    let picture: PhotoPicture
    /// How tall the picture is for its width.
    let aspect: Double
    /// The picture itself, to show beside its stitches: there, where it
    /// was chosen here (one read from a drawing has none).
    let original: UIImage?

    init(_ picture: PhotoPicture, original: UIImage? = nil) {
        self.picture = picture
        self.original = original
        aspect = picture.aspect()
    }

    /// The picture in an image file (a photo from the library, a PNG or a
    /// JPEG from the tablet's folders), made no larger than a photo's rows
    /// can show. Nothing, of what isn't a picture.
    init?(image file: Data) {
        guard let prepared = Photo.prepared(file), let picture = photoPicture(image: prepared) else { return nil }
        self.init(picture, original: UIImage(data: prepared))
    }

    static func == (one: PhotoSource, other: PhotoSource) -> Bool {
        one.id == other.id
    }
}

/// How a photo is sewn until it's set otherwise, and where it's put.
nonisolated enum Photo {
    /// How far apart its rows are, mm, and how close or far they can be.
    static let spacing = 1.6
    static let spacings = 0.8...4.0
    /// Sewn as Reef, one wandering line: how far apart its loops are
    /// where the picture is darkest, mm, and how close or far they can be;
    /// and how much its features stand out of their shading, and how
    /// little or much they can.
    static let loops = 0.8
    static let loopSpacings = 0.6...3.0
    static let detail = 1.0
    static let details = 0.0...2.0
    /// How unlike its edges a picture can be and still be background.
    static let tolerance = 0.3
    /// The narrowest and the shortest a photo is sewn, mm.
    static let least = 5.0
    /// The thread it's sewn in to begin with: a dark one on light cloth,
    /// a light one on dark.
    static let darkThread: UInt32 = 0x1D2238
    static let lightThread: UInt32 = 0xF0F0F0
    /// The most pixels a side a picture is kept with: more than rows
    /// 0.8 mm apart can show.
    private static let mostPixels: CGFloat = 1400

    /// A photo as it first comes in, for cloth that's dark or isn't.
    static func usual(onDark: Bool) -> StitchSettings {
        StitchSettings(kind: .photo, darkFabric: onDark ? true : nil)
    }

    /// The thread a photo starts in, on cloth that's dark or isn't: one
    /// of the basic ones where it's among them.
    @MainActor static func thread(onDark: Bool) -> ThreadColor {
        let rgb = onDark ? lightThread : darkThread
        return ThreadColor.palette.first { $0.rgb == rgb } ?? ThreadColor(own: rgb)
    }

    /// An image file's picture, the right way up and no larger than it
    /// need be, as a PNG (where some of it is see-through: that's its
    /// background) or a JPEG.
    static func prepared(_ file: Data) -> Data? {
        guard let image = UIImage(data: file), let pixels = image.cgImage else { return nil }
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard size.width >= 1, size.height >= 1 else { return nil }
        let shrink = min(1, mostPixels / max(size.width, size.height))
        let kept = CGSize(width: max((size.width * shrink).rounded(), 1), height: max((size.height * shrink).rounded(), 1))
        let seeThrough = ![CGImageAlphaInfo.none, .noneSkipFirst, .noneSkipLast].contains(pixels.alphaInfo)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !seeThrough
        let renderer = UIGraphicsImageRenderer(size: kept, format: format)
        let draw: (UIGraphicsImageRendererContext) -> Void = { _ in image.draw(in: CGRect(origin: .zero, size: kept)) }
        return seeThrough ? renderer.pngData(actions: draw) : renderer.jpegData(withCompressionQuality: 0.9, actions: draw)
    }

    /// How wide a picture can be sewn on a hoop, mm: from where its
    /// shorter side is the least a photo can be, to where it fills the
    /// hoop one way.
    static func widths(aspect: Double, hoopWidth: Double, hoopHeight: Double) -> ClosedRange<Double> {
        let least = (Self.least / min(1, aspect)).rounded(.up)
        let most = min(hoopWidth, hoopHeight / aspect).rounded(.down)
        return least...max(most, least)
    }

    /// How wide it's sewn until it's said: as large as fits four fifths
    /// of the hoop both ways, to the half mm.
    static func width(aspect: Double, hoopWidth: Double, hoopHeight: Double) -> Double {
        let fits = min(hoopWidth * 0.8, hoopHeight * 0.8 / aspect)
        let range = widths(aspect: aspect, hoopWidth: hoopWidth, hoopHeight: hoopHeight)
        return min(max((fits * 2).rounded() / 2, range.lowerBound), range.upperBound)
    }

    /// A frame `width` mm wide for a picture, its middle at `at`: its four
    /// corners from the picture's top left, clockwise.
    static func frame(width: Double, aspect: Double, at: CGPoint = .zero) -> [CGPoint] {
        let (across, down) = (CGFloat(width) / 2, CGFloat(width * aspect) / 2)
        return [
            CGPoint(x: at.x - across, y: at.y - down), CGPoint(x: at.x + across, y: at.y - down),
            CGPoint(x: at.x + across, y: at.y + down), CGPoint(x: at.x - across, y: at.y + down),
        ]
    }

    /// A picture sewn over a frame, each piece of thread's needle points
    /// (mm): for a picture of it before it's in a design. (Not the main
    /// thread's work: a large photo with close rows takes a moment.)
    static func lines(of photo: PhotoSource, frame: [CGPoint], settings: StitchSettings, thread: UInt32) -> [[CGPoint]] {
        guard frame.count == 4 else { return [] }
        let corners = frame.flatMap { [Float($0.x), Float($0.y)] }.withUnsafeBufferPointer { Data(buffer: $0) }
        let sewn = stitchPhoto(picture: photo.picture, corners: corners, settings: settings, thread: thread)
        let points: [CGPoint] = sewn.points.withUnsafeBytes { raw in
            let size = MemoryLayout<Float>.size
            return stride(from: 0, to: raw.count - 2 * size + 1, by: 2 * size).map { at in
                CGPoint(
                    x: CGFloat(raw.loadUnaligned(fromByteOffset: at, as: Float.self)),
                    y: CGFloat(raw.loadUnaligned(fromByteOffset: at + size, as: Float.self))
                )
            }
        }
        var lines: [[CGPoint]] = []
        var from = 0
        for piece in sewn.pieces {
            let to = min(from + Int(piece.points), points.count)
            if to - from >= 2 {
                lines.append(Array(points[from..<to]))
            }
            from = to
        }
        return lines
    }

    #if DEBUG
    /// A picture to sew, for the tests, which can't choose one from the
    /// library: a dark disc to the left of a plain light ground. Three
    /// wide for two tall.
    static var sample: PhotoSource? {
        let size = CGSize(width: 300, height: 200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let file = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            let page = context.cgContext
            page.setFillColor(UIColor(white: 0.9, alpha: 1).cgColor)
            page.fill(CGRect(origin: .zero, size: size))
            page.setFillColor(UIColor(white: 0.05, alpha: 1).cgColor)
            page.fillEllipse(in: CGRect(x: 40, y: 50, width: 100, height: 100))
        }
        return PhotoSource(image: file)
    }
    #endif
}
