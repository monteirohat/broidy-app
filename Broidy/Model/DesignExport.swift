import UIKit
import BroidyCore

/// A kind of file a design is written out as.
enum ExportFormat: String, CaseIterable, Identifiable {
    case dst, exp, expInf = "exp+inf", pes, jef, vp3
    case png
    case svg

    /// What they're for: a machine to sew from, a picture to look at, or
    /// the drawing itself, to go on with.
    enum Kind: CaseIterable {
        case machine, image, artwork
    }

    var id: String { rawValue }

    var kind: Kind {
        switch self {
        case .dst, .exp, .expInf, .pes, .jef, .vp3: .machine
        case .png: .image
        case .svg: .artwork
        }
    }

    /// As it's written on its tile: ".exp + .inf".
    var title: String {
        self == .expInf ? ".exp + .inf" : "." + rawValue
    }

    /// Whose it is, or what it is.
    var caption: LocalizedStringKey {
        switch self {
        case .dst: "Tajima · universal"
        case .exp: "Melco"
        case .expInf: "Bernina EXP"
        case .pes: "Brother · Baby Lock"
        case .jef: "Janome · Elna"
        case .vp3: "Husqvarna · Pfaff"
        case .png: "Transparent preview"
        case .svg: "Broidy design"
        }
    }

    /// The files it is: their extensions. (A BERNINA reads the thread
    /// colors from an `.inf` beside the `.exp`.)
    var extensions: [String] {
        self == .expInf ? ["exp", "inf"] : [rawValue]
    }
}

import SwiftUI

extension DesignModel {
    /// What there is to sew, as the engine takes it to write out: each
    /// object that isn't hidden, in the order they're sewn.
    private var exported: [ExportObject] {
        objects.filter { !$0.hidden && $0.stitches.count >= 2 }.map(Stitcher.exported)
    }

    /// A name for the files: the design's, without what a file's name
    /// can't have.
    var exportName: String {
        let kept = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return kept.isEmpty ? String(localized: "Untitled") : kept
    }

    /// The design written out as `format`: each file's extension and what's
    /// in it. None, where there's nothing to write (no stitches).
    func export(_ format: ExportFormat) -> [(ext: String, data: Data)] {
        let sewn = exported
        guard !sewn.isEmpty else { return [] }
        let files: [(String, Data)]
        switch format {
        case .png:
            files = [("png", DesignPicture.png(of: objects.filter { !$0.hidden }, on: weave, cloth: cloth) ?? Data())]
        case .svg:
            // (The drawing is the design itself: it has the pictures it's
            // drawn over, as nothing else written out does.)
            let drawing = exportSvg(
                name: exportName, hoopW: hoop.width, hoopH: hoop.height, objects: sewn, references: references.map(\.kept)
            )
            files = [("svg", Data(drawing.utf8))]
        default:
            files = format.extensions.map { ($0, exportMachine(name: exportName, objects: sewn, format: $0)) }
        }
        return files.filter { !$0.1.isEmpty }.map { (ext: $0.0, data: $0.1) }
    }

    /// Writes the design out as each of `formats`, into a folder of its
    /// own among the temporary files: where the files are.
    func write(_ formats: [ExportFormat]) -> [URL] {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return [] }
        var written: [URL] = []
        for format in formats {
            for file in export(format) {
                let url = folder.appendingPathComponent(exportName).appendingPathExtension(file.ext)
                if (try? file.data.write(to: url, options: .atomic)) != nil, !written.contains(url) {
                    written.append(url)
                }
            }
        }
        return written
    }
}

/// A picture of a design's stitches: with nothing behind them, or on the
/// fabric the design is previewed on.
enum DesignPicture {
    /// How many pixels a mm, and the most there are a side.
    private static let pixelsAMm: CGFloat = 20
    private static let mostPixels: CGFloat = 4096

    /// `weave`: the fabric behind them, in the color of `cloth`, at its
    /// true size and with more of it round them; none, nothing behind.
    static func png(of objects: [StitchObject], on weave: Weave? = nil, cloth: Cloth = .natural) -> Data? {
        let box = objects.reduce(CGRect.null) { $0.union($1.bounds) }
        guard !box.isNull, box.width > 0 || box.height > 0 else { return nil }
        let margin: CGFloat = weave == nil ? 2 : 6
        let whole = box.insetBy(dx: -margin, dy: -margin)
        let scale = min(pixelsAMm, mostPixels / max(whole.width, whole.height))
        let size = CGSize(width: (whole.width * scale).rounded(.up), height: (whole.height * scale).rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        format.opaque = weave != nil
        format.scale = 1
        // The fabric's tile, as fine as the picture is: laid from the
        // middle of the hoop, as it is on the cloth.
        let tile = weave.flatMap { weave -> CGImage? in
            let side = max(Int((Weave.repeatLength * scale).rounded()), 1)
            return WeaveTiles.image(previewFabricTile(key: weave.key, rgb: cloth.rgb, side: UInt32(side)), side: side)
        }
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            let page = context.cgContext
            if weave != nil {
                page.saveGState()
                if let tile {
                    page.setPatternPhase(CGSize(width: -whole.minX * scale, height: -whole.minY * scale))
                    UIColor(patternImage: UIImage(cgImage: tile, scale: 1, orientation: .up)).setFill()
                } else {
                    cloth.uiColor.setFill()
                }
                page.fill(CGRect(origin: .zero, size: size))
                page.restoreGState()
            }
            page.setLineCap(.round)
            page.setLineJoin(.round)
            page.setLineWidth(max(ThreadLayer.threadWidth * scale, 1))
            for object in objects {
                for piece in object.threads where piece.stitches.count >= 2 {
                    let thread = piece.color.map { ThreadColor(rgb: $0) } ?? object.thread
                    page.setStrokeColor(thread.cgColor)
                    page.addLines(between: piece.stitches.map {
                        CGPoint(x: ($0.x - whole.minX) * scale, y: ($0.y - whole.minY) * scale)
                    })
                    page.strokePath()
                }
            }
        }
    }
}
