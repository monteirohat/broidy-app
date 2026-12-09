import SwiftUI
import UIKit

/// The color of the cloth a design is shown on: what it's to be sewn on,
/// or just a ground its threads stand out against. Any color; a few are
/// ready to choose from.
struct Cloth: Hashable, Identifiable {
    /// 0xRRGGBB.
    var rgb: UInt32

    static let natural = Cloth(rgb: 0xFBF9F4)
    static let white = Cloth(rgb: 0xFFFFFF)
    static let blue = Cloth(rgb: 0xD1E6F7)
    static let pink = Cloth(rgb: 0xFADBE6)
    static let green = Cloth(rgb: 0xD6EDDB)
    static let gray = Cloth(rgb: 0xC7C7C9)
    static let black = Cloth(rgb: 0x1C1C1F)

    /// The ones ready to choose from, and what each is kept as.
    static let ready: [Cloth] = [.natural, .white, .blue, .pink, .green, .gray, .black]
    private static let names = ["natural", "white", "blue", "pink", "green", "gray", "black"]

    var id: UInt32 { rgb }

    init(rgb: UInt32) {
        self.rgb = rgb & 0xFFFFFF
    }

    /// The cloth nearest a color: what a color well hands back.
    init(_ color: Color) {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: nil)
        let part = { (value: CGFloat) in UInt32((min(max(value, 0), 1) * 255).rounded()) }
        self.init(rgb: part(red) << 16 | part(green) << 8 | part(blue))
    }

    /// A cloth as it was kept: one of the ready ones by its name, or any
    /// by its color ("#d1e6f7"). Natural, said any other way.
    init(kept: String) {
        if let ready = Self.names.firstIndex(of: kept) {
            self = Self.ready[ready]
        } else if kept.hasPrefix("#"), kept.count == 7, let rgb = UInt32(kept.dropFirst(), radix: 16) {
            self.init(rgb: rgb)
        } else {
            self = .natural
        }
    }

    var kept: String {
        Self.ready.firstIndex(of: self).map { Self.names[$0] } ?? "#" + String(rgb | 0x1000000, radix: 16).dropFirst()
    }

    var title: LocalizedStringKey {
        switch self {
        case .natural: "Natural"
        case .white: "White"
        case .blue: "Blue"
        case .pink: "Pink"
        case .green: "Green"
        case .gray: "Gray"
        case .black: "Black"
        default: "Custom"
        }
    }

    private var parts: (red: Double, green: Double, blue: Double) {
        (Double(rgb >> 16 & 0xFF) / 255, Double(rgb >> 8 & 0xFF) / 255, Double(rgb & 0xFF) / 255)
    }

    /// A dark cloth: what's sewn on it shows in a light thread.
    var isDark: Bool {
        parts.red + parts.green + parts.blue < 1.2
    }

    var uiColor: UIColor {
        UIColor(red: parts.red, green: parts.green, blue: parts.blue, alpha: 1)
    }

    var color: Color {
        Color(red: parts.red, green: parts.green, blue: parts.blue)
    }

    /// The color its grid is ruled in: dark on a light cloth and light on
    /// a dark one, and stronger the more color the cloth has, to show as
    /// well on any of them.
    var ruling: UIColor {
        switch self {
        case .natural: return UIColor(white: 0, alpha: 0.07)
        case .white: return UIColor(white: 0, alpha: 0.09)
        case .blue, .pink, .green: return UIColor(white: 0, alpha: 0.16)
        case .gray: return UIColor(white: 0, alpha: 0.22)
        case .black: return UIColor(white: 1, alpha: 0.24)
        default: break
        }
        // Any other: by how light it is.
        let light = 0.2126 * parts.red + 0.7152 * parts.green + 0.0722 * parts.blue
        return light < 0.45
            ? UIColor(white: 1, alpha: 0.24)
            : UIColor(white: 0, alpha: min(max(0.08 + (1 - light) * 0.65, 0.08), 0.3))
    }
}
