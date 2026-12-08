import SwiftUI
import UIKit

/// The color of the cloth a design is shown on: what it's to be sewn on,
/// or just a ground its threads stand out against.
enum Cloth: String, CaseIterable, Identifiable {
    case natural, white, blue, pink, green, gray, black

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .natural: "Natural"
        case .white: "White"
        case .blue: "Blue"
        case .pink: "Pink"
        case .green: "Green"
        case .gray: "Gray"
        case .black: "Black"
        }
    }

    private var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .natural: (0.985, 0.976, 0.955)
        case .white: (1, 1, 1)
        case .blue: (0.82, 0.90, 0.97)
        case .pink: (0.98, 0.86, 0.90)
        case .green: (0.84, 0.93, 0.86)
        case .gray: (0.78, 0.78, 0.79)
        case .black: (0.11, 0.11, 0.12)
        }
    }

    /// A dark cloth: what's sewn on it shows in a light thread.
    var isDark: Bool {
        rgb.red + rgb.green + rgb.blue < 1.2
    }

    var uiColor: UIColor {
        UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }

    var color: Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// The color its grid is ruled in: dark on a light cloth and light on
    /// a dark one, and stronger the more color the cloth has, to show as
    /// well on any of them.
    var ruling: UIColor {
        switch self {
        case .natural: UIColor(white: 0, alpha: 0.07)
        case .white: UIColor(white: 0, alpha: 0.09)
        case .blue, .pink, .green: UIColor(white: 0, alpha: 0.16)
        case .gray: UIColor(white: 0, alpha: 0.22)
        case .black: UIColor(white: 1, alpha: 0.24)
        }
    }
}
