import SwiftUI
import UIKit
import BroidyCore

/// A weave the cloth a design is shown on can have: a T-shirt's knit, a
/// denim's twill. Only to look at: what's sewn is sewn the same on any.
/// The weaves there are, and what each looks like, are the engine's.
struct Weave: Hashable, Identifiable {
    /// What it's kept as.
    let key: String
    /// What it's called, in English.
    let name: String

    var id: String { key }

    /// All of them, in the order they're offered.
    static let all: [Weave] = previewFabrics().map { Weave(key: $0.key, name: $0.name) }

    /// How far it is from one repeat of a weave to the next, mm.
    static let repeatLength = CGFloat(previewFabricRepeat())

    private init(key: String, name: String) {
        self.key = key
        self.name = name
    }

    /// A weave as it was kept; none, kept as nothing (or as one a later
    /// version of the app has and this one hasn't).
    init?(kept: String) {
        guard let weave = Self.all.first(where: { $0.key == kept }) else { return nil }
        self = weave
    }

    /// What it's called here. (The weaves' names are in a table of
    /// their own: "Canvas" is a cloth there, and nothing else.)
    var title: String {
        String(localized: String.LocalizationValue(name), table: "Fabrics")
    }

    /// What a weave, or none, is called.
    static func title(of weave: Weave?) -> String {
        weave?.title ?? String(localized: "No Fabric")
    }
}

/// The weaves' tiles in a cloth's color, as pictures: each worked out
/// off the main thread the first time it's wanted, and kept for a while.
final class WeaveTiles {
    static let shared = WeaveTiles()

    private struct Key: Hashable {
        let weave: String
        let rgb: UInt32
        let side: Int
    }

    private var made: [Key: CGImage] = [:]
    /// The ones kept, the longest kept first; and how much room they take.
    private var order: [Key] = []
    private var room = 0
    /// No more than this is kept, bytes.
    private static let mostRoom = 24 << 20

    /// A tile, if it's been made: `side` places a side.
    func ready(_ weave: Weave, on cloth: Cloth, side: Int) -> CGImage? {
        made[Key(weave: weave.key, rgb: cloth.rgb, side: side)]
    }

    /// A tile, made if it hasn't been.
    func tile(_ weave: Weave, on cloth: Cloth, side: Int) async -> CGImage? {
        let key = Key(weave: weave.key, rgb: cloth.rgb, side: side)
        if let image = made[key] {
            return image
        }
        let (name, rgb) = (weave.key, cloth.rgb)
        let places = await Task.detached(priority: .userInitiated) {
            previewFabricTile(key: name, rgb: rgb, side: UInt32(side))
        }.value
        if let image = made[key] {
            return image
        }
        guard let image = Self.image(places, side: side) else { return nil }
        made[key] = image
        order.append(key)
        room += side * side * 4
        // (The last one made is always kept.)
        while room > Self.mostRoom, order.count > 1 {
            let old = order.removeFirst()
            made[old] = nil
            room -= old.side * old.side * 4
        }
        return image
    }

    /// A tile as a picture: `places` as the engine gives them, `side` a
    /// side.
    static func image(_ places: Data, side: Int) -> CGImage? {
        guard side > 0, places.count == side * side * 4, let provider = CGDataProvider(data: places as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent
        )
    }
}
