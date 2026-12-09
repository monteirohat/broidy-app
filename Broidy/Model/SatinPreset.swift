import BroidyCore

/// A satin ready to pick for the satin tool: how wide its column is, how
/// far apart its stitches lie, and what they look like.
struct SatinPreset: Identifiable, Equatable {
    let id: String
    let widthMm: Double
    let spacingMm: Double
    let look: SatinLook

    /// The ones there are: three solid satins, narrow to wide, and a
    /// column left open, as a zigzag. (The engine sews a zigzag three times as
    /// far apart as it's set: this one's peaks are about 2 mm apart.)
    static let all = [
        SatinPreset(id: "satin-2", widthMm: 2, spacingMm: 0.4, look: .plain),
        SatinPreset(id: "satin-3", widthMm: 3, spacingMm: 0.4, look: .plain),
        SatinPreset(id: "satin-5", widthMm: 5, spacingMm: 0.4, look: .plain),
        SatinPreset(id: "open-zigzag", widthMm: 3, spacingMm: 0.65, look: .zigzag),
    ]

    /// What it's called: a solid satin after its width, in the design's
    /// unit ("Satin 2 mm", "Satin 0.08 in").
    func name(in unit: LengthUnit) -> String {
        switch look {
        case .zigzag:
            String(localized: "Open Zigzag")
        case .plain, .sStitch:
            String(localized: "Satin \(unit.text(mm: widthMm, places: unit == .mm ? 0 : 1))")
        }
    }
}
