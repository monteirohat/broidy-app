import CoreGraphics

/// An embroidery hoop: the area the machine can sew, mm.
struct Hoop: Hashable, Identifiable {
    var width: Double
    var height: Double

    /// What a hoop can measure a side, mm.
    static let sides = 20.0...500.0

    var id: String { "\(width)x\(height)" }
    var size: CGSize { CGSize(width: width, height: height) }

    var isValid: Bool {
        // A hair of slack: 500 mm typed as 19.69 in is still 500 mm.
        let allowed = (Self.sides.lowerBound - 0.2)...(Self.sides.upperBound + 0.2)
        return allowed.contains(width) && allowed.contains(height)
    }

    /// "100 × 100 mm", "3.9 × 3.9 in".
    func label(in unit: LengthUnit) -> String {
        "\(unit.side(mm: width)) × \(unit.side(mm: height)) \(unit.symbol)"
    }

    /// The hoop a new design starts with.
    static let usual = Hoop(width: 100, height: 100)

    /// The hoop for a design that's `size` mm across and doesn't say which
    /// it's for: the smallest of the standard ones it fits in with a
    /// little room to spare; or, larger than them all, one of its own.
    static func fitting(_ size: CGSize) -> Hoop {
        let (wide, tall) = (Double(size.width) + 10, Double(size.height) + 10)
        if let hoop = standard.first(where: { $0.width >= wide && $0.height >= tall }) {
            return hoop
        }
        let side = { (mm: Double) in min(max((mm / 10).rounded(.up) * 10, sides.lowerBound), sides.upperBound) }
        return Hoop(width: side(wide), height: side(tall))
    }

    /// The standard hoops, smallest first: the sizes ZigZag offers
    /// (`HOOPS` in its studio), so a design means the same hoop in both.
    static let standard = [
        Hoop(width: 20, height: 60),
        Hoop(width: 70, height: 70),
        usual,
        Hoop(width: 110, height: 110),
        Hoop(width: 130, height: 180),
        Hoop(width: 140, height: 200),
        Hoop(width: 160, height: 260),
        Hoop(width: 200, height: 200),
        Hoop(width: 200, height: 300),
        Hoop(width: 240, height: 360),
    ]
}
