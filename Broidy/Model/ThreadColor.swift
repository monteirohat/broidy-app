import SwiftUI
import BroidyCore

/// A color of thread: one of the app's own few, or a thread of a maker's
/// chart.
struct ThreadColor: Identifiable, Hashable {
    /// What it's called. One of the app's own: in English, as the string
    /// catalog has it. A chart's: as the chart has it, if it names its
    /// threads at all.
    let name: String
    /// The chart it's a thread of, and its number there; neither, for one
    /// of the app's own.
    let chart: String
    let code: String
    let red: Double
    let green: Double
    let blue: Double

    var id: String { "\(chart)|\(code)|\(name)" }
    var color: Color { Color(red: red, green: green, blue: blue) }
    var cgColor: CGColor { CGColor(red: red, green: green, blue: blue, alpha: 1) }

    /// What to call it: "Red"; "Madeira Polyneon 1624"; "Brother 800 Red".
    var title: Text {
        chart.isEmpty ? Text(LocalizedStringKey(name)) : Text(verbatim: "\(chart) \(known)")
    }

    /// What it's known by in its chart: its number and its name, as far as
    /// it has them ("1624", "800 Red").
    var known: String {
        [code, name].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// What goes under a swatch of it: its number in its chart, or its
    /// name.
    var caption: Text {
        chart.isEmpty ? Text(LocalizedStringKey(name)) : Text(verbatim: code.isEmpty ? name : code)
    }

    /// A little lighter, for the shine along a thread.
    var sheen: CGColor {
        let lift = { (c: Double) in c + (1 - c) * 0.55 }
        return CGColor(red: lift(red), green: lift(green), blue: lift(blue), alpha: 0.55)
    }

    /// Darker, for where the needle goes down.
    var shade: CGColor {
        CGColor(red: red * 0.45, green: green * 0.45, blue: blue * 0.45, alpha: 0.9)
    }

    /// As 0xRRGGBB: how the engine is told of it.
    var rgb: UInt32 {
        let part = { (c: Double) in UInt32((c * 255).rounded()) }
        return part(red) << 16 | part(green) << 8 | part(blue)
    }

    /// A thread that's no one's choice, and has no name: the engine's, for
    /// the other stripe of a tartan.
    init(rgb: UInt32) {
        self.init("", rgb)
    }

    private init(_ name: String, _ hex: UInt32) {
        self.init(chart: "", code: "", name: name, rgb: hex)
    }

    init(chart: String, code: String, name: String, rgb hex: UInt32) {
        self.chart = chart
        self.code = code
        self.name = name
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    /// The threads to choose from until thread charts are in.
    static let palette: [ThreadColor] = [
        ThreadColor("Black", 0x1F1F1F),
        ThreadColor("Gray", 0x8A8D91),
        ThreadColor("White", 0xFAFAF7),
        ThreadColor("Red", 0xC8102E),
        ThreadColor("Orange", 0xF28C28),
        ThreadColor("Yellow", 0xF6C324),
        ThreadColor("Green", 0x2E8B57),
        ThreadColor("Teal", 0x148F8B),
        ThreadColor("Blue", 0x2B6CC4),
        ThreadColor("Navy", 0x1D2F5F),
        ThreadColor("Purple", 0x7A3E9D),
        ThreadColor("Pink", 0xE86A9A),
        ThreadColor("Brown", 0x7B4A2B),
    ]

    static let initial = palette[9]

    /// A color of the person's own, known by its hex code: "#C81E3A".
    init(own rgb: UInt32) {
        self.init(chart: "", code: "", name: String(format: "#%06X", rgb & 0xFFFFFF), rgb: rgb)
    }

    /// It's one the person added, not one of the app's or of a chart.
    var isOwn: Bool {
        chart.isEmpty && name.hasPrefix("#")
    }

    /// As it's kept from one launch to the next, and back.
    var kept: [String: String] {
        ["chart": chart, "code": code, "name": name, "rgb": String(rgb)]
    }

    init?(kept: Any) {
        guard let kept = kept as? [String: String], let rgb = kept["rgb"].flatMap({ UInt32($0) }) else { return nil }
        self.init(chart: kept["chart"] ?? "", code: kept["code"] ?? "", name: kept["name"] ?? "", rgb: rgb)
    }
}

/// The charts of thread there are to choose from: the app's own few
/// colors, and the makers' charts the engine has.
enum ThreadCharts {
    /// What the app's own colors go by.
    static let basic = "Basic"

    static let all: [(name: String, threads: [ThreadColor])] = [(basic, ThreadColor.palette)] + threadCharts().map { chart in
        (chart.name, chart.threads.map { ThreadColor(chart: chart.name, code: $0.code, name: $0.name, rgb: $0.color) })
    }

    /// A chart's name to show: a maker's is its own in any language.
    static func title(_ name: String) -> Text {
        name == basic ? Text("Basic") : Text(verbatim: name)
    }

    static func threads(of name: String) -> [ThreadColor] {
        all.first { $0.name == name }?.threads ?? ThreadColor.palette
    }
}

extension StitchObject {
    /// Its thread as lines to draw, each piece of it in its color: `place`
    /// says where on the picture a place on the cloth (mm) is.
    func strands(_ place: (CGPoint) -> CGPoint) -> [(color: Color, line: Path)] {
        var strands: [(color: Color, line: Path)] = []
        var colors: [UInt32?] = []
        for piece in threads where piece.stitches.count >= 2 {
            let at: Int
            if let have = colors.firstIndex(of: piece.color) {
                at = have
            } else {
                at = colors.count
                colors.append(piece.color)
                strands.append((piece.color.map { ThreadColor(rgb: $0).color } ?? thread.color, Path()))
            }
            strands[at].line.addLines(piece.stitches.map(place))
        }
        return strands
    }
}
