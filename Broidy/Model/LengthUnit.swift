import SwiftUI

/// The unit a design's sizes are shown in. (They're kept in mm either way.)
enum LengthUnit: String, CaseIterable, Identifiable {
    case mm, inch

    static let mmPerInch = 25.4

    var id: String { rawValue }

    /// What it's called where there's room: on the switch between the two.
    var title: LocalizedStringKey {
        switch self {
        case .mm: "mm"
        case .inch: "inch"
        }
    }

    /// What follows a number.
    var symbol: String {
        switch self {
        case .mm: "mm"
        case .inch: String(localized: "in", comment: "Inches, abbreviated, after a number: 3.9 in")
        }
    }

    /// The unit people measure in where the iPad is set up for.
    static var local: LengthUnit {
        Locale.current.measurementSystem == .us ? .inch : .mm
    }

    func value(mm: Double) -> Double {
        self == .mm ? mm : mm / Self.mmPerInch
    }

    func mm(_ value: Double) -> Double {
        self == .mm ? value : value * Self.mmPerInch
    }

    /// A length with its unit: "2.5 mm", "0.10 in". `places` is how many
    /// decimals it has in mm; in inches it takes one more to say as much.
    func text(mm: Double, places: Int) -> String {
        let shown = self == .mm ? places : places + 1
        return value(mm: mm).formatted(.number.precision(.fractionLength(shown))) + " " + symbol
    }

    /// The side of a hoop, without its unit: "100" (or "114.3"), "3.9".
    func side(mm: Double) -> String {
        switch self {
        case .mm:
            let whole = abs(mm - mm.rounded()) < 0.05
            return mm.formatted(.number.precision(.fractionLength(whole ? 0 : 1)).grouping(.never))
        case .inch:
            return value(mm: mm).formatted(.number.precision(.fractionLength(1)))
        }
    }

    /// A length as it's typed into a field: no more decimals than it needs.
    func entry(mm: Double) -> String {
        value(mm: mm).formatted(.number.precision(.fractionLength(0...(self == .mm ? 1 : 2))).grouping(.never))
    }

    /// The length typed into a field, in this unit, or nothing if it isn't
    /// a number. Either decimal mark will do.
    func parsed(_ typed: String) -> Double? {
        guard let value = Double(typed.replacingOccurrences(of: ",", with: ".")), value.isFinite else {
            return nil
        }
        return value
    }
}
