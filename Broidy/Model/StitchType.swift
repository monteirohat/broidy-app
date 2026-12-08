import Foundation
import BroidyCore

/// The kinds of stitch ZigZag sews, in the order its panel shows them.
enum StitchType: CaseIterable, Identifiable {
    case fill, satin, run, contour
    case blanket, applique, meander, ripple
    case crossStitch, tartan, motif, manual

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .fill: "Fill"
        case .satin: "Satin"
        case .run: "Run"
        case .contour: "Contour"
        case .blanket: "Blanket"
        case .applique: "Appliqué"
        case .meander: "Meander"
        case .ripple: "Ripple"
        case .crossStitch: "Cross-stitch"
        case .tartan: "Tartan"
        case .motif: "Motif"
        case .manual: "Manual"
        }
    }

    /// What the engine sews it as.
    var kind: StitchKind? {
        switch self {
        case .fill: .fill
        case .satin: .satin
        case .run: .running
        case .contour: .contour
        case .blanket: .blanket
        case .applique: .applique
        case .meander: .meander
        case .ripple: .ripple
        case .crossStitch: .cross
        case .tartan: .tartan
        case .motif: .motif
        case .manual: .manual
        }
    }
}
