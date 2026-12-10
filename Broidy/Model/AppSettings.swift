import Observation
import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// What the app remembers from one launch to the next.
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: "appearance") }
    }

    /// A finger draws too (as the pen does), and it takes two to move the
    /// cloth. Off, only the pen draws.
    var fingerDraws: Bool {
        didSet { defaults.set(fingerDraws, forKey: "fingerDraws") }
    }

    /// The unit the next new design starts in: the one the last was made in.
    var unit: LengthUnit {
        didSet { defaults.set(unit.rawValue, forKey: "unit") }
    }

    /// Rulers are shown along the hoop.
    var showsRulers: Bool {
        didSet { defaults.set(showsRulers, forKey: "rulers") }
    }

    /// A dot shows where the needle goes down, at each stitch.
    var showsNeedlePoints: Bool {
        didSet { defaults.set(showsNeedlePoints, forKey: "needlePoints") }
    }

    /// The way the needle goes without sewing, from one piece of thread
    /// to the next, shows on the cloth.
    var showsJumps: Bool {
        didSet { defaults.set(showsJumps, forKey: "jumps") }
    }

    /// Thread is drawn as yarn: each stitch a length of it, with its
    /// plies, darker where it goes down into the cloth. Off, it's a line
    /// with the light along it.
    var realisticThread: Bool {
        didSet { defaults.set(realisticThread, forKey: "realisticThread") }
    }

    /// The tools down the left of the editor are laid out in two columns,
    /// every one of them there. Off, in one, with some behind others.
    var toolsInTwoColumns: Bool {
        didSet { defaults.set(toolsInTwoColumns, forKey: "toolsInTwoColumns") }
    }

    /// The threads chosen lately, the latest first: a few, to offer again
    /// before the rest. And the chart the last was chosen from.
    private(set) var recentThreads: [ThreadColor] {
        didSet { defaults.set(recentThreads.map(\.kept), forKey: "recentThreads") }
    }

    var threadChart: String {
        didSet { defaults.set(threadChart, forKey: "threadChart") }
    }

    /// The colors the person added to the app's own, the latest first.
    private(set) var ownThreads: [ThreadColor] {
        didSet { defaults.set(ownThreads.map(\.kept), forKey: "ownThreads") }
    }

    /// A color of the person's own to keep.
    func add(_ thread: ThreadColor) {
        ownThreads = [thread] + ownThreads.filter { $0 != thread }
    }

    /// One of the person's own colors isn't wanted any more.
    func remove(_ thread: ThreadColor) {
        ownThreads.removeAll { $0 == thread }
        recentThreads.removeAll { $0 == thread }
    }

    /// How many of them are kept: a row of the threads' popover.
    private static let recentThreadsKept = 8

    /// A thread was chosen to sew with.
    func used(_ thread: ThreadColor) {
        recentThreads = Array(([thread] + recentThreads.filter { $0 != thread }).prefix(Self.recentThreadsKept))
    }

    /// The kinds of file a design was last exported as: the ones picked
    /// to begin with, the next time.
    var exportFormats: [String] {
        didSet { defaults.set(exportFormats, forKey: "exportFormats") }
    }

    /// The ready shapes added lately, the latest first: a few, to offer
    /// again before the rest.
    private(set) var recentShapes: [String] {
        didSet { defaults.set(recentShapes, forKey: "recentShapes") }
    }

    /// The shapes the person added, the latest first.
    private(set) var ownShapes: [OwnShape] {
        didSet { defaults.set(ownShapes.map(\.kept), forKey: "ownShapes") }
    }

    /// The shapes downloaded from the catalog, the latest first.
    private(set) var downloadedShapes: [DownloadedShape] {
        didSet { defaults.set(downloadedShapes.map(\.kept), forKey: "downloadedShapes") }
    }

    /// How many of them are kept: a row of the shapes' popover.
    private static let recentShapesKept = 4

    /// A shape (by its id) was added to a design.
    func used(_ shape: String) {
        recentShapes = Array(([shape] + recentShapes.filter { $0 != shape }).prefix(Self.recentShapesKept))
    }

    /// Shapes of the person's own to keep.
    func add(_ shapes: [OwnShape]) {
        ownShapes.insert(contentsOf: shapes, at: 0)
    }

    /// One of the person's own shapes isn't wanted any more.
    func remove(_ shape: OwnShape.ID) {
        ownShapes.removeAll { $0.id == shape }
        recentShapes.removeAll { $0 == shape }
    }

    /// A shape of the catalog to keep, downloaded. (Once: again, it's
    /// what it is now.)
    func download(_ shape: DownloadedShape) {
        downloadedShapes.removeAll { $0.id == shape.id }
        downloadedShapes.insert(shape, at: 0)
    }

    /// A shape downloaded isn't wanted any more: it's there to download
    /// again.
    func removeDownloaded(_ shape: DownloadedShape.ID) {
        downloadedShapes.removeAll { $0.id == shape }
        recentShapes.removeAll { $0 == shape }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showsRulers = defaults.bool(forKey: "rulers")
        showsNeedlePoints = defaults.bool(forKey: "needlePoints")
        showsJumps = defaults.bool(forKey: "jumps")
        realisticThread = defaults.bool(forKey: "realisticThread")
        toolsInTwoColumns = defaults.bool(forKey: "toolsInTwoColumns")
        recentThreads = (defaults.array(forKey: "recentThreads") ?? []).compactMap(ThreadColor.init(kept:))
        threadChart = defaults.string(forKey: "threadChart") ?? ThreadCharts.basic
        ownThreads = (defaults.array(forKey: "ownThreads") ?? []).compactMap(ThreadColor.init(kept:))
        recentShapes = defaults.stringArray(forKey: "recentShapes") ?? []
        exportFormats = defaults.stringArray(forKey: "exportFormats") ?? [ExportFormat.dst.rawValue]
        ownShapes = (defaults.array(forKey: "ownShapes") ?? []).compactMap(OwnShape.init(kept:))
        downloadedShapes = (defaults.array(forKey: "downloadedShapes") ?? []).compactMap(DownloadedShape.init(kept:))
        unit = defaults.string(forKey: "unit").flatMap(LengthUnit.init) ?? .local
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        if defaults.object(forKey: "fingerDraws") != nil {
            fingerDraws = defaults.bool(forKey: "fingerDraws")
        } else {
            // The simulator has no pen to draw with.
            #if targetEnvironment(simulator)
            fingerDraws = true
            #else
            fingerDraws = false
            #endif
        }
    }
}
