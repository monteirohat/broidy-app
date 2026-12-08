import CoreGraphics
import Foundation
import BroidyCore

/// The fonts there are to set text in, and how a text is set to begin
/// with. (The fonts are the tablet's own and the ones the app comes with,
/// which are ZigZag's: see `Fonts/fonts.json`.)
nonisolated enum Lettering {
    /// A font to pick: its family, and whether it's made for embroidery
    /// (drawn as single lines, to sew as a running stitch).
    struct Font: Identifiable, Hashable, Sendable {
        let family: String
        let embroidery: Bool
        var id: String { family }
    }

    private struct Listed: Decodable {
        struct Entry: Decodable {
            let family: String
            let embroidery: Bool
        }

        let fonts: [Entry]
    }

    /// What's read of the fonts, once: finding the tablet's takes a moment.
    private static let read: (fonts: [Font], usual: String) = {
        if let folder = Bundle.main.resourcePath {
            useTextFonts(folder: folder)
        }
        var made: Set<String> = []
        if let list = Bundle.main.url(forResource: "fonts", withExtension: "json"),
           let data = try? Data(contentsOf: list),
           let listed = try? JSONDecoder().decode(Listed.self, from: data) {
            made = Set(listed.fonts.filter(\.embroidery).map(\.family))
        }
        let fonts = textFonts().map { Font(family: $0, embroidery: made.contains($0)) }
        return (fonts, textFont())
    }()

    static var fonts: [Font] { read.fonts }

    /// A plain font for lettering, whatever fonts there are.
    static var usualFont: String { read.usual }

    /// Finds the fonts ahead of their being asked for.
    static func prepare() {
        _ = read
    }

    /// Whether a font is one made for embroidery.
    static func isEmbroidery(_ family: String) -> Bool {
        fonts.contains { $0.embroidery && $0.family.caseInsensitiveCompare(family) == .orderedSame }
    }

    /// A text as it's set to begin with (ZigZag's): in the usual font (no
    /// font named), bold, its capitals 8 mm tall.
    static let usual = TextSettings(
        text: "Text", font: "", sizeMm: 8, spacingMm: 0.4, bold: true, italic: false, leading: 1.5,
        align: .center, hScale: 100, vScale: 100, arcMm: 0, path: nil, pathClosed: false,
        pathStart: 0, pathEnd: nil, pathFlip: false, kern: []
    )

    /// What a text object is called among the layers: its first line, cut
    /// short.
    static func name(of text: TextSettings) -> String {
        let line = text.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return String(localized: "Text") }
        return trimmed.count > 24 ? trimmed.prefix(24) + "…" : trimmed
    }
}

extension TextSettings {
    /// The font it's set in: the usual one, where none is named.
    var family: String {
        font.isEmpty ? Lettering.usualFont : font
    }

    /// How much more room there is before character `at` than the font
    /// gives it, mm.
    func kern(at index: Int) -> Double {
        kern.first { $0.at == UInt32(index) }?.mm ?? 0
    }

    /// Sets it (none takes it away).
    mutating func setKern(_ mm: Double, at index: Int) {
        kern.removeAll { $0.at == UInt32(index) }
        if abs(mm) >= 0.005, index > 0 {
            kern.append(TextKern(at: UInt32(index), mm: (mm * 100).rounded() / 100))
            kern.sort { $0.at < $1.at }
        }
    }
}
