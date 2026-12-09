import Metal
import QuartzCore
import UIKit

/// A stitch to draw as yarn: from where to where (mm), its color, where
/// its twist starts and how wide the thread is (mm). As the shader has
/// it (`YarnShader`).
struct YarnStitch {
    var from: SIMD2<Float>
    var to: SIMD2<Float>
    var color: SIMD4<Float>
    var seed: Float
    var width: Float
    var unused = SIMD2<Float>(0, 0)
}

/// How what's drawn is placed. As the shader has it.
private struct YarnPlaced {
    var origin: SIMD2<Float>
    var scale: Float
    var dots: Float
    var size: SIMD2<Float>
    var unused = SIMD2<Float>(0, 0)
}

/// Draws thread as yarn: each stitch a length of it, lighter along its
/// middle, with its plies, going down into the cloth at each end (see
/// `YarnShader`). All the thread there is to
/// show goes in one layer, drawn in the order it's sewn, what's sewn
/// later over what's sewn before.
///
/// The thread layers say what there is (`ThreadLayer.yarn`); this keeps
/// their stitches where the shader reads them, and draws them again
/// whenever something of them has changed: with the rest of what's on
/// the screen, not a moment after it.
final class YarnRenderer {
    /// What to put in the view's layer tree.
    let layer = CAMetalLayer()

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    /// The stitches of every piece there is, one after the other; and
    /// which pieces they're of, as they were when they were put there.
    private var stitches: MTLBuffer?
    private var kept: [(piece: ObjectIdentifier, version: Int, start: Int, count: Int)] = []

    /// None, where there's nothing to draw with.
    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: YarnShader.source, options: nil),
              let vertex = library.makeFunction(name: "yarn_vertex"),
              let fragment = library.makeFunction(name: "yarn_fragment")
        else { return nil }
        let described = MTLRenderPipelineDescriptor()
        described.vertexFunction = vertex
        described.fragmentFunction = fragment
        let colors = described.colorAttachments[0]!
        colors.pixelFormat = .bgra8Unorm
        // (Colors come already multiplied by how much of the dot is theirs.)
        colors.isBlendingEnabled = true
        colors.sourceRGBBlendFactor = .one
        colors.sourceAlphaBlendFactor = .one
        colors.destinationRGBBlendFactor = .oneMinusSourceAlpha
        colors.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: described) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.isOpaque = false
        layer.framebufferOnly = true
        // Shown with the layers round it, not when it's ready: or the
        // thread would trail the cloth as it's moved.
        layer.presentsWithTransaction = true
        layer.isHidden = true
    }

    /// Lays the layer over the view: `bounds`, at so many of the screen's
    /// dots a point.
    func fit(_ bounds: CGRect, dots: CGFloat) {
        layer.frame = bounds
        layer.contentsScale = dots
        layer.drawableSize = CGSize(width: (bounds.width * dots).rounded(), height: (bounds.height * dots).rounded())
    }

    /// Draws `pieces`, in that order: the yarn of each that has any to
    /// show. With none, nothing's shown.
    func draw(_ pieces: [ThreadLayer]) {
        let shown = pieces.filter(\.yarnShown)
        guard !shown.isEmpty, layer.drawableSize.width >= 1, layer.drawableSize.height >= 1 else {
            layer.isHidden = true
            return
        }
        keep(shown)
        layer.isHidden = false
        guard let stitches, let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(stitches, offset: 0, index: 0)
        let size = SIMD2(Float(layer.bounds.width), Float(layer.bounds.height))
        for (piece, kept) in zip(shown, kept) {
            let count = min(piece.yarnCount, kept.count)
            guard count > 0 else { continue }
            var placed = YarnPlaced(
                origin: SIMD2(Float(piece.placed.origin.x), Float(piece.placed.origin.y)), scale: Float(piece.placed.scale),
                dots: Float(layer.contentsScale), size: size
            )
            encoder.setVertexBytes(&placed, length: MemoryLayout<YarnPlaced>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count, baseInstance: kept.start)
        }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }

    /// Has the stitches of `pieces` where the shader reads them: put
    /// there again only if they aren't the ones there already.
    private func keep(_ pieces: [ThreadLayer]) {
        let same = kept.count == pieces.count
            && zip(kept, pieces).allSatisfy { $0.piece == ObjectIdentifier($1) && $0.version == $1.yarnVersion }
        guard !same || stitches == nil else { return }
        let all = pieces.map(\.yarn)
        let total = all.reduce(0) { $0 + $1.count }
        let stride = MemoryLayout<YarnStitch>.stride
        // (Room to spare: a stitch more, each time, isn't a buffer more.)
        if stitches == nil || stitches!.length < total * stride {
            stitches = device.makeBuffer(length: max(total * 3 / 2, 1024) * stride, options: .storageModeShared)
        }
        kept = []
        guard let stitches else { return }
        var start = 0
        for (piece, yarn) in zip(pieces, all) {
            yarn.withUnsafeBytes { bytes in
                if let from = bytes.baseAddress, !bytes.isEmpty {
                    stitches.contents().advanced(by: start * stride).copyMemory(from: from, byteCount: bytes.count)
                }
            }
            kept.append((ObjectIdentifier(piece), piece.yarnVersion, start, yarn.count))
            start += yarn.count
        }
    }
}
