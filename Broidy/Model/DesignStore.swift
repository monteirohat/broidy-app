import Foundation
import UIKit
import BroidyCore

/// Where designs are kept between one opening of the app and the next: a
/// file each, in a folder of the app's own. A design is written a moment
/// after it's changed (once, however many changes come one upon another),
/// and at once when the app is put away.
final class DesignStore {
    /// How long after a change a design is written, with no other since.
    private static let wait = Duration.seconds(1)
    /// What a design's file is: "….broidy".
    private static let kind = "broidy"

    private let folder: URL
    /// Files are written and deleted one after another, in the order
    /// asked for, and not on the main thread.
    private let files = DispatchQueue(label: "designs", qos: .utility)
    /// The designs changed and not written yet, and the wait of each.
    private var waiting: [DesignModel.ID: (design: DesignModel, wait: Task<Void, Never>)] = [:]

    init() {
        let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = home.appendingPathComponent("Designs", isDirectory: true)
        #if DEBUG
        // (For the tests, each of which starts with no designs:
        // `-freshDesigns` on the command line.)
        if ProcessInfo.processInfo.arguments.contains("-freshDesigns") {
            try? FileManager.default.removeItem(at: folder)
        }
        #endif
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(of design: DesignModel.ID) -> URL {
        folder.appendingPathComponent(design.uuidString).appendingPathExtension(Self.kind)
    }

    /// The designs kept, the one changed latest first. (A file that can't
    /// be read is left where it is, and isn't one of them.)
    func designs() -> [DesignModel] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let designs: [DesignModel] = files.filter { $0.pathExtension == Self.kind }.compactMap { file in
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  let written = try? Data(contentsOf: file),
                  let kept = designOfKept(file: written) else { return nil }
            return DesignModel(id: id, kept: kept)
        }
        return designs.sorted { $0.edited > $1.edited }
    }

    /// A design has changed: it's written once it's been left alone a
    /// moment.
    func changed(_ design: DesignModel) {
        waiting[design.id]?.wait.cancel()
        let wait = Task { [weak self] in
            try? await Task.sleep(for: Self.wait)
            guard !Task.isCancelled else { return }
            self?.keep(design)
        }
        waiting[design.id] = (design, wait)
    }

    /// Writes a design as it is now.
    func keep(_ design: DesignModel) {
        waiting.removeValue(forKey: design.id)?.wait.cancel()
        let (kept, file) = (design.kept, file(of: design.id))
        files.async { DesignFile.write(kept, to: file) }
    }

    /// Writes every design that's changed since it was written, and
    /// doesn't come back until they're all in their files: for when the
    /// app is put away, and may not be seen again.
    func keepAll() {
        for design in waiting.values.map(\.design) {
            keep(design)
        }
        files.sync {}
    }

    /// A design is no more: nor is its file.
    func forget(_ design: DesignModel) {
        waiting.removeValue(forKey: design.id)?.wait.cancel()
        let file = file(of: design.id)
        files.async { try? FileManager.default.removeItem(at: file) }
    }
}

/// A design's file, written: all of it or, if it can't be, none of it
/// (what was there before stays).
nonisolated enum DesignFile {
    static func write(_ design: KeptDesign, to file: URL) {
        let written = designKept(design: design)
        guard !written.isEmpty else { return }
        try? written.write(to: file, options: .atomic)
    }
}

// MARK: A design, as it's kept

extension DesignModel {
    /// The design as it's kept: all there is of it but what can be undone.
    var kept: KeptDesign {
        KeptDesign(
            name: name,
            hoopW: hoop.width,
            hoopH: hoop.height,
            unit: unit.rawValue,
            grid: Int32(grid.rawValue),
            cloth: cloth.kept,
            weave: weave?.key ?? "",
            author: author,
            notes: notes,
            edited: edited.timeIntervalSince1970,
            objects: objects.map(\.kept),
            references: references.map(\.kept)
        )
    }

    /// A design as it was kept, itself again. (What a later version of
    /// the app may have set it to that this one hasn't is as a new
    /// design's is.)
    convenience init(id: UUID, kept: KeptDesign) {
        let hoop = Hoop(width: kept.hoopW, height: kept.hoopH)
        self.init(
            id: id,
            name: kept.name,
            hoop: hoop.isValid ? hoop : Hoop.usual,
            unit: LengthUnit(rawValue: kept.unit) ?? .mm,
            grid: kept.grid.flatMap { Grid(rawValue: Int($0)) } ?? .medium,
            cloth: Cloth(kept: kept.cloth),
            weave: Weave(kept: kept.weave),
            author: kept.author,
            notes: kept.notes,
            edited: Date(timeIntervalSince1970: kept.edited),
            objects: kept.objects.compactMap(StitchObject.init(kept:)),
            references: kept.references.compactMap(ReferenceImage.init(kept:))
        )
    }
}

extension StitchObject {
    /// The object as it's kept: what it's sewn of, how, and its stitches
    /// as they are (it's not sewn again to be shown again).
    var kept: KeptObject {
        KeptObject(
            name: name,
            samples: Kept.samples(samples),
            settings: settings,
            thread: KeptThread(name: thread.name, chart: thread.chart, code: thread.code, rgb: thread.rgb),
            stitches: Kept.places(stitches),
            pieces: pieces.map { KeptPiece(count: UInt32(clamping: $0.count), color: $0.color, stop: $0.stop) },
            hidden: hidden,
            locked: locked,
            angle: angle,
            exact: exact,
            path: path?.map {
                KeptPoint(
                    x: $0.at.x, y: $0.at.y, inX: $0.handleIn.x, inY: $0.handleIn.y, outX: $0.handleOut.x, outY: $0.handleOut.y,
                    split: $0.split
                )
            },
            closed: closed,
            column: column?.map { KeptRung(x: $0.at.x, y: $0.at.y, corner: $0.corner) },
            text: text,
            textX: textAt.x,
            textY: textAt.y,
            mirroredAcross: mirroredAcross,
            mirroredDown: mirroredDown,
            photo: photo?.picture.keptAs(),
            photoShown: photo?.original != nil,
            after: after,
            holes: holes.map(Kept.places)
        )
    }

    /// An object as it was kept. Nothing, of a photo whose picture can't
    /// be read: there's nothing to sew it from.
    init?(kept: KeptObject) {
        var photo: PhotoSource?
        if let source = kept.photo {
            guard let picture = photoPictureKept(source: source) else { return nil }
            photo = PhotoSource(picture, original: kept.photoShown ? Kept.image(source) : nil)
        }
        self.init(
            name: kept.name,
            samples: Kept.samples(kept.samples),
            settings: kept.settings,
            thread: ThreadColor(chart: kept.thread.chart, code: kept.thread.code, name: kept.thread.name, rgb: kept.thread.rgb),
            stitches: Kept.places(kept.stitches),
            pieces: kept.pieces.map { ThreadPiece(count: Int($0.count), color: $0.color, stop: $0.stop) }
        )
        hidden = kept.hidden
        locked = kept.locked
        angle = kept.angle
        exact = kept.exact
        path = kept.path?.map {
            var point = PathPoint(
                at: CGPoint(x: $0.x, y: $0.y), handleIn: CGPoint(x: $0.inX, y: $0.inY), handleOut: CGPoint(x: $0.outX, y: $0.outY)
            )
            point.split = $0.split
            return point
        }
        closed = kept.closed
        column = kept.column?.map { CurvePoint(at: CGPoint(x: $0.x, y: $0.y), corner: $0.corner) }
        text = kept.text
        textAt = CGPoint(x: kept.textX, y: kept.textY)
        mirroredAcross = kept.mirroredAcross
        mirroredDown = kept.mirroredDown
        self.photo = photo
        after = kept.after
        holes = kept.holes.map(Kept.places)
    }
}

/// Long runs of numbers as they're kept: their bytes.
private enum Kept {
    /// A stroke: four numbers a reading of the pen.
    static func samples(_ samples: [PenSample]) -> Data {
        var numbers: [Float] = []
        numbers.reserveCapacity(samples.count * 4)
        for sample in samples {
            numbers.append(sample.x)
            numbers.append(sample.y)
            numbers.append(sample.pressure)
            numbers.append(sample.width)
        }
        return numbers.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func samples(_ kept: Data) -> [PenSample] {
        let size = MemoryLayout<Float>.size
        return kept.withUnsafeBytes { raw in
            (0..<raw.count / (4 * size)).map { index in
                let number = { (which: Int) in raw.loadUnaligned(fromByteOffset: (4 * index + which) * size, as: Float.self) }
                return PenSample(x: number(0), y: number(1), pressure: number(2), width: number(3))
            }
        }
    }

    /// Places on the cloth: two numbers each, as they are.
    static func places(_ places: [CGPoint]) -> Data {
        var numbers: [Double] = []
        numbers.reserveCapacity(places.count * 2)
        for place in places {
            numbers.append(Double(place.x))
            numbers.append(Double(place.y))
        }
        return numbers.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func places(_ kept: Data) -> [CGPoint] {
        let size = MemoryLayout<Double>.size
        return kept.withUnsafeBytes { raw in
            (0..<raw.count / (2 * size)).map { index in
                CGPoint(
                    x: raw.loadUnaligned(fromByteOffset: 2 * index * size, as: Double.self),
                    y: raw.loadUnaligned(fromByteOffset: (2 * index + 1) * size, as: Double.self)
                )
            }
        }
    }

    /// The picture a photo was kept with, to show: what's after the comma
    /// of "data:image/png;base64,…" is its file.
    static func image(_ source: String) -> UIImage? {
        guard let comma = source.firstIndex(of: ","),
              let file = Data(base64Encoded: String(source[source.index(after: comma)...])) else { return nil }
        return UIImage(data: file)
    }
}
