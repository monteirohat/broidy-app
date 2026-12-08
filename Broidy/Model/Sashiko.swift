import CoreGraphics
import Foundation
import BroidyCore

/// Sashiko: an area sewn over with one of the patterns of Japanese
/// hand-stitching, in a running stitch along its lines (the engine's side
/// of it lays the pattern out and works the stitches out). What there is
/// to choose of it, and how it comes until it's set otherwise.
nonisolated enum Sashiko {
    /// The patterns, in the order they're offered.
    static let patterns: [SashikoPattern] = [
        .asanoha, .uroko, .kikko, .igeta, .sayagata, .seigaiha, .amime, .shippo, .yabane, .tatewaku,
    ]

    /// How large a pattern is, mm, and how large or small it can be set.
    static let scale = 8.0
    static let scales = 3.0...20.0
    /// How long its stitches are, mm.
    static let length = 2.5
    static let lengths = 1.0...5.0

    /// What a pattern is called: its own name, in any language.
    static func name(_ pattern: SashikoPattern) -> String {
        switch pattern {
        case .asanoha: "Asanoha"
        case .uroko: "Uroko"
        case .kikko: "Kikko"
        case .igeta: "Igeta"
        case .sayagata: "Sayagata"
        case .seigaiha: "Seigaiha"
        case .amime: "Amime"
        case .shippo: "Shippo"
        case .yabane: "Yabane"
        case .tatewaku: "Tatewaku"
        }
    }

    /// A sashiko as it first comes: the hemp leaf, and nothing else of it
    /// set.
    static var usual: StitchSettings {
        StitchSettings(kind: .sashiko, sashiko: .asanoha)
    }

    /// The kinds of running stitch a pattern is sewn in.
    enum Run: CaseIterable, Identifiable {
        /// Each stitch once.
        case running
        /// Once, in short stitches.
        case fine
        /// Each stitch three times: there, back and there again.
        case bean
        /// Five times.
        case heavyBean
        /// Once, in long stitches.
        case basting

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .running: "Running Stitch"
            case .fine: "Fine Run"
            case .bean: "Bean Stitch"
            case .heavyBean: "Heavy Bean"
            case .basting: "Basting"
            }
        }
    }

    /// How short a fine run's stitches are, mm, and how long a basting's;
    /// and the length each is set to as it's chosen.
    private static let fineUnder = 1.75
    private static let bastingOver = 4.0
    private static let fineLength = 1.5
    private static let bastingLength = 4.5

    /// Which of the kinds of running stitch a sashiko set this way is
    /// sewn in: by how often each stitch is sewn and, sewn once, how long
    /// it is.
    static func run(of settings: StitchSettings) -> Run {
        let passes = settings.passes ?? 1
        if passes >= 5 { return .heavyBean }
        if passes >= 2 { return .bean }
        let length = settings.lengthMm ?? Self.length
        return length <= fineUnder ? .fine : length >= bastingOver ? .basting : .running
    }

    /// Sets a sashiko to be sewn in one of them. A bean stitch keeps the
    /// length its stitches have; a fine run and a basting have their own,
    /// and a plain running stitch the usual, where it had one of theirs.
    static func set(_ run: Run, in settings: inout StitchSettings) {
        switch run {
        case .running:
            if Self.run(of: StitchSettings(kind: .sashiko, lengthMm: settings.lengthMm)) != .running {
                settings.lengthMm = nil
            }
            settings.passes = nil
        case .fine:
            (settings.lengthMm, settings.passes) = (fineLength, nil)
        case .basting:
            (settings.lengthMm, settings.passes) = (bastingLength, nil)
        case .bean:
            settings.passes = 3
        case .heavyBean:
            settings.passes = 5
        }
    }

    /// A pattern as it's drawn over a box (mm), `scale` mm large: its
    /// lines, from the box's top left corner. For a picture of it.
    static func drawn(_ pattern: SashikoPattern, over box: CGSize, scale: Double) -> [[CGPoint]] {
        sashikoPreview(pattern: pattern, width: Float(box.width), height: Float(box.height), scale: Float(scale)).map { line in
            line.withUnsafeBytes { raw in
                let size = MemoryLayout<Float>.size
                return stride(from: 0, to: raw.count - 2 * size + 1, by: 2 * size).map { at in
                    CGPoint(
                        x: CGFloat(raw.loadUnaligned(fromByteOffset: at, as: Float.self)),
                        y: CGFloat(raw.loadUnaligned(fromByteOffset: at + size, as: Float.self))
                    )
                }
            }
        }
    }

    /// An area as the engine takes it, to try a sashiko over: its
    /// outline, the lines round its holes, and whether it's as placed.
    struct Area: Sendable {
        var samples: Data
        var holes: [Data]
        var exact: Bool
    }

    /// How many stitches a sashiko set this way takes over areas. (Not
    /// the main thread's work: a small pattern over a large shape takes a
    /// moment.)
    static func stitches(over areas: [Area], settings: StitchSettings) -> Int {
        areas.reduce(0) { count, area in
            let sewn = stitchArea(samples: area.samples, holes: area.holes, settings: settings, thread: 0, exact: area.exact)
            return count + sewn.points.count / (2 * MemoryLayout<Float>.size)
        }
    }
}
