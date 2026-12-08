import UIKit

/// A ruler along a side of the hoop: ticks as far apart as the grid is
/// ruled, numbered from the middle of the hoop in the design's unit, as
/// often as there's room for the numbers.
final class RulerView: UIView {
    /// How thick a ruler is, across its length.
    static let thickness: CGFloat = 22

    /// Up the left side of the hoop: its numbers go up from the middle, and
    /// read up the ruler. (Otherwise, along the top, they go to the right.)
    var upright = false
    /// Where the middle of the hoop is along the ruler, points from its
    /// start; how many points a mm is; and how far apart the grid is, mm.
    var zero: CGFloat = 0
    var scale: CGFloat = 1
    var spacing: CGFloat = 10
    var unit = LengthUnit.mm

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        contentMode = .redraw
        backgroundColor = Self.ground
        layer.cornerRadius = 5
        layer.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// What a ruler is made of: lighter by day, dark by night.
    static let ground = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.17, green: 0.17, blue: 0.18, alpha: 0.94)
            : UIColor(red: 0.985, green: 0.985, blue: 0.98, alpha: 0.94)
    }

    /// The steps there are to choose from, to keep things apart: so many
    /// of the grid's own.
    private static let steps: [CGFloat] = [1, 2, 5, 10, 20, 50, 100, 200, 500]

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), scale > 0, spacing > 0 else { return }
        let length = upright ? bounds.height : bounds.width
        let across = upright ? bounds.width : bounds.height
        // A tick every so many mm: the grid's lines, or every few of them
        // where they're close; and a number at every few ticks.
        let gap = spacing * scale
        let every = Self.steps.first { $0 * gap >= 5 } ?? 500
        let tick = every * gap
        let numbered = Self.steps.first { $0 * tick >= (upright ? 30 : 38) } ?? 500
        // Half way between ticks too, where they're far apart.
        let halves = tick >= 60

        let ink = UIColor.secondaryLabel
        let font = UIFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        context.setLineWidth(1)

        // How far along the ruler a tick is: to the right of the middle, or
        // up from it.
        func place(_ index: CGFloat) -> CGFloat {
            upright ? zero - index * tick : zero + index * tick
        }
        func line(at along: CGFloat, long: CGFloat, color: UIColor) {
            guard along >= -1, along <= length + 1 else { return }
            let at = along.rounded() + 0.5
            context.setStrokeColor(color.cgColor)
            if upright {
                context.move(to: CGPoint(x: across - long, y: at))
                context.addLine(to: CGPoint(x: across, y: at))
            } else {
                context.move(to: CGPoint(x: at, y: across - long))
                context.addLine(to: CGPoint(x: at, y: across))
            }
            context.strokePath()
        }

        let (low, high) = upright
            ? (((zero - length) / tick).rounded(.down), (zero / tick).rounded(.up))
            : ((-zero / tick).rounded(.down), ((length - zero) / tick).rounded(.up))
        guard high - low < 2000 else { return }
        var index = low
        while index <= high {
            let along = place(index)
            let whole = index.truncatingRemainder(dividingBy: numbered) == 0
            // (The middle of the hoop, in the app's own color.)
            let color = index == 0 ? UIColor(named: "Accent") ?? tintColor ?? ink : ink
            line(at: along, long: whole ? 8 : 5, color: index == 0 ? color : ink.withAlphaComponent(whole ? 0.9 : 0.55))
            if halves {
                line(at: place(index + 0.5), long: 3, color: ink.withAlphaComponent(0.45))
            }
            if whole, along >= 0, along <= length {
                let value = unit.value(mm: Double(index * every * spacing))
                var text = value.formatted(.number.precision(.fractionLength(0...3)).grouping(.never))
                if text == "-0" {
                    text = "0"
                }
                let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                let size = label.size()
                // (Not one cut short by the end of the ruler.)
                guard along - size.width / 2 >= 1, along + size.width / 2 <= length - 1 else {
                    index += 1
                    continue
                }
                if upright {
                    // Reading up the ruler.
                    context.saveGState()
                    context.translateBy(x: (across - 8) / 2, y: along)
                    context.rotate(by: -.pi / 2)
                    label.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
                    context.restoreGState()
                } else {
                    label.draw(at: CGPoint(x: along - size.width / 2, y: (across - 8 - size.height) / 2))
                }
            }
            index += 1
        }
    }
}
