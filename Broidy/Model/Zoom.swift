import CoreGraphics

/// How large the cloth is shown: points on the screen to a mm of cloth.
enum Zoom {
    /// Actual size, 100 %: an iPad's screen has 132 points to the inch.
    /// (An iPad mini's has 163: there 100 % is four fifths of actual size.)
    static let actual: CGFloat = 132 / 25.4

    /// As far out and as far in as the cloth is shown.
    static let range: ClosedRange<CGFloat> = 1...80

    /// The sizes the buttons step through, percent of actual size.
    private static let stops = [20, 25, 33, 50, 67, 75, 100, 125, 150, 200, 300, 400, 600, 800, 1200, 1500]

    /// A size as a percentage of actual size, to the whole percent.
    static func percent(_ scale: CGFloat) -> Int {
        Int((scale / actual * 100).rounded())
    }

    private static func scale(percent: Int) -> CGFloat {
        min(max(CGFloat(percent) / 100 * actual, range.lowerBound), range.upperBound)
    }

    /// The next size up from `scale`, if it isn't as far in as it goes.
    static func closer(than scale: CGFloat) -> CGFloat? {
        stops.first { $0 > percent(scale) }.map(Self.scale(percent:))
    }

    /// The next size down from `scale`, if it isn't as far out as it goes.
    static func further(than scale: CGFloat) -> CGFloat? {
        stops.last { $0 < percent(scale) }.map(Self.scale(percent:))
    }
}
