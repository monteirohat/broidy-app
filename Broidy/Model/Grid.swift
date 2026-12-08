import SwiftUI

/// The grid ruled on the cloth: how far apart its lines are, or none. So
/// far apart in the design's unit: a design in inches is ruled in inches.
enum Grid: Int, CaseIterable, Identifiable {
    case off, fine, small, medium, large

    var id: Int { rawValue }

    /// How far apart the lines are, mm; nothing, with no grid.
    func spacing(in unit: LengthUnit) -> Double? {
        switch (self, unit) {
        case (.off, _): nil
        case (.fine, .mm): 1
        case (.small, .mm): 5
        case (.medium, .mm): 10
        case (.large, .mm): 25
        case (.fine, .inch): LengthUnit.mmPerInch / 8
        case (.small, .inch): LengthUnit.mmPerInch / 4
        case (.medium, .inch): LengthUnit.mmPerInch / 2
        case (.large, .inch): LengthUnit.mmPerInch
        }
    }

    /// "Off", "10 mm", "1/2 in".
    func title(in unit: LengthUnit) -> Text {
        let size: String
        switch (self, unit) {
        case (.off, _): return Text("Off")
        case (.fine, .mm): size = "1"
        case (.small, .mm): size = "5"
        case (.medium, .mm): size = "10"
        case (.large, .mm): size = "25"
        case (.fine, .inch): size = "1/8"
        case (.small, .inch): size = "1/4"
        case (.medium, .inch): size = "1/2"
        case (.large, .inch): size = "1"
        }
        return Text(verbatim: "\(size) \(unit.symbol)")
    }
}
