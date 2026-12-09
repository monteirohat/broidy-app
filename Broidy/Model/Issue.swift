import SwiftUI
import BroidyCore

/// Something likely to go wrong when the design is sewn, as the engine's
/// checks find it: what kind it is, how much it matters, and the object
/// it's about.
struct Issue: Identifiable, Equatable {
    /// Where it comes among the ones found, the most serious first.
    let id: Int
    let level: IssueLevel
    let kind: IssueKind
    /// The object it's about: none, the design as a whole.
    let object: StitchObject.ID?
    /// What's measured of it (see `IssueKind`).
    let values: [Double]
    /// In how many places of the object it was found.
    let places: Int

    /// A length as it's said: to a tenth of a millimetre.
    private func mm(_ index: Int) -> String {
        (values.indices.contains(index) ? values[index] : 0).formatted(.number.precision(.fractionLength(0...1)))
    }

    private func count(_ index: Int) -> Int {
        values.indices.contains(index) ? Int(values[index].rounded()) : 0
    }

    /// What it is, in a few words.
    var title: String {
        switch kind {
        case .tooBigForHoop: String(localized: "Bigger than the hoop")
        case .outsideHoop: String(localized: "Past the hoop's edge")
        case .longStitch: String(localized: "Stitch too long")
        case .shortRun: String(localized: "Thread too short to hold")
        case .dense: String(localized: "Thread piles up")
        case .narrowSatin: String(localized: "Satin too narrow")
        case .wideSatin: String(localized: "Satin too wide")
        case .tinyFill: String(localized: "Too small to fill")
        case .tooManyThreads: String(localized: "Too many threads")
        case .smallLettering: String(localized: "Lettering too small")
        case .narrowFill: String(localized: "Narrow for a fill")
        case .gap: String(localized: "Gap between fills")
        case .travelShows: String(localized: "Thread shows on top")
        case .knot: String(localized: "Needle holes bunched")
        case .smallMotif: String(localized: "Motif too small")
        case .shortStitch: String(localized: "Stitches too short")
        case .tinyStitches: String(localized: "Tiny stitches in a row")
        case .covered: String(localized: "Completely covered")
        }
    }

    /// All there is to say of it: what was found, why it matters, and
    /// what to do about it.
    var detail: String {
        let said: String
        switch kind {
        case .tooBigForHoop:
            said = String(localized: "The design is \(mm(0)) × \(mm(1)) mm, and its hoop sews \(mm(2)) × \(mm(3)) mm.")
        case .outsideHoop:
            said = String(localized: "The design fits the hoop, but reaches past its edge where it is. Move it towards the middle.")
        case .longStitch:
            said = String(localized: "A stitch \(mm(0)) mm long: more than a machine sews as one. Shorten the stitch length.")
        case .shortRun:
            said = String(localized: "A piece of thread \(mm(1)) mm long between two cuts: it may pull out, and a trimmer can miss it.")
        case .dense:
            said = String(localized: "\(mm(0)) mm of thread over one square millimetre (a layer of satin is about 5): stitching that thick is stiff and breaks needles. Open the spacing, or keep objects from lying on each other there.")
        case .narrowSatin:
            said = String(localized: "This satin is only \(mm(0)) mm wide: too narrow to sew smooth. A running stitch does better.")
        case .wideSatin:
            said = String(localized: "This satin is up to \(mm(0)) mm wide: stitches that long get loose and snag. Split them, or use a fill.")
        case .tinyFill:
            said = String(localized: "Only \(mm(0)) mm across: too small to hold a row of stitches. Make it bigger, or use a running stitch.")
        case .tooManyThreads:
            said = String(localized: "\(count(0)) threads: more than a machine's file can name.")
        case .smallLettering:
            said = String(localized: "Its capitals are \(mm(0)) mm tall: under 4 mm, letters don't read once they're sewn.")
        case .narrowFill:
            said = String(localized: "It's only \(mm(0)) mm wide: satin along it would sew cleaner.")
        case .gap:
            said = String(localized: "A sliver of cloth \(mm(0)) mm wide shows between this fill and one sewn before it. Let them overlap a little.")
        case .travelShows:
            said = String(localized: "\(mm(0)) mm of its thread is sewn across the open, where nothing sewn after covers it.")
        case .knot:
            said = String(localized: "\(count(0)) needle holes in a row in all but the same place: the cloth is cut there, and the thread knots.")
        case .smallMotif:
            said = String(localized: "A motif \(mm(0)) mm across: too small for its figure to be made out.")
        case .shortStitch:
            said = String(localized: "Stitches too short for a machine to keep: \(count(0)) of them, the shortest \(mm(1)) mm. A machine that drops short stitches drops them.")
        case .tinyStitches:
            said = String(localized: "\(count(0)) stitches one after another that average \(mm(1)) mm: so little thread moves with each that it frays at the needle and breaks.")
        case .covered:
            said = String(localized: "All of it is under fills sewn after it: none of it shows.")
        }
        return places > 1 ? said + " " + String(localized: "Found in \(places) places; this is the worst.") : said
    }
}

extension IssueLevel {
    /// The most serious first.
    var rank: Int {
        switch self {
        case .error: 0
        case .warning: 1
        case .note: 2
        }
    }

    /// The color its sign is in: red for what can't be sewn, orange for
    /// what's likely to come out badly, grey for what's worth knowing.
    var color: Color {
        switch self {
        case .error: .red
        case .warning: .orange
        case .note: .secondary
        }
    }

    var name: String {
        switch self {
        case .error: String(localized: "Error")
        case .warning: String(localized: "Warning")
        case .note: String(localized: "Note")
        }
    }
}

extension [Issue] {
    /// How serious the worst of them is: none, of none.
    var worst: IssueLevel? {
        map(\.level).min { $0.rank < $1.rank }
    }
}

/// The engine's checks, run where they don't hold the screen up.
nonisolated enum IssueCheck {
    /// (What's handed over and back is only read there.)
    private struct Handed<Value>: @unchecked Sendable {
        let value: Value
    }

    /// What's found wrong with a design: its name, its hoop, and what
    /// there is to sew of it, in order.
    static func found(name: String, hoop: Hoop, objects: [ExportObject]) async -> [DesignIssue] {
        let handed = Handed(value: objects)
        let (width, height) = (Double(hoop.width), Double(hoop.height))
        return await Task.detached(priority: .utility) {
            Handed(value: designIssues(name: name, hoopW: width, hoopH: height, objects: handed.value))
        }.value.value
    }
}
